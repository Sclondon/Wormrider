extends SceneTree
## Fake touches on the gesture controls (scripts/gestures.gd), in a real window: steer right and left, boost with two
## fingers, a slow drag up that must fire nothing, dive on and off with flicks down, and a breach from a dive with a
## flick up. Prints a line per check and PASSED or FAILED.
## "$G" --path . --audio-driver Dummy --position 400,1500 --resolution 390x844 -s res://tests/gesture_test.gd

var main
var _fails := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(what: String, ok: bool, detail := "") -> void:
	print("%s %s %s" % ["OK  " if ok else "FAIL", what, detail])
	if not ok:
		_fails += 1


func _touch(index: int, at: Vector2, down: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = index
	e.position = at
	e.pressed = down
	Input.parse_input_event(e)


# A finger from `from` by `by` pixels over `seconds`, then held for `hold`, lifted if `lift`.
func _stroke(index: int, from: Vector2, by: Vector2, seconds: float, hold := 0.0, lift := true) -> void:
	_touch(index, from, true)
	var began := Time.get_ticks_msec()
	while true:
		await process_frame
		var t := clampf((Time.get_ticks_msec() - began) / 1000.0 / seconds, 0.0, 1.0)
		var e := InputEventScreenDrag.new()
		e.index = index
		e.position = from + by * t
		Input.parse_input_event(e)
		if t >= 1.0:
			break
	var held := Time.get_ticks_msec()
	while (Time.get_ticks_msec() - held) / 1000.0 < hold:
		await process_frame
	if lift:
		_touch(index, from + by, false)
	await process_frame


func _wait(seconds: float) -> void:
	var began := Time.get_ticks_msec()
	while (Time.get_ticks_msec() - began) / 1000.0 < seconds:
		await process_frame


func _run() -> void:
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await _wait(1.0)
	var worm: Worm = main.worm
	var mid := Vector2(195, 500)
	var draws := 0
	for n in main.find_children("*", "Control", true, false):
		if (n as Control).is_visible_in_tree():
			draws += 1
	_check("nothing drawn on screen", draws == 0, "(%d controls)" % draws)

	await _stroke(0, mid, Vector2(90, 0), 0.4, 0.4, false)
	_check("steer right", worm.steer > 0.5, "steer=%.2f" % worm.steer)
	_touch(0, mid + Vector2(90, 0), false)
	await _wait(0.6)
	_check("straightens on lift", absf(worm.steer) < 0.05, "steer=%.2f" % worm.steer)
	await _stroke(0, mid, Vector2(-90, 0), 0.4, 0.4, false)
	_check("steer left", worm.steer < -0.5, "steer=%.2f" % worm.steer)
	_touch(0, mid + Vector2(-90, 0), false)
	await _wait(0.6)

	_touch(0, mid, true)
	await _wait(0.2)
	_touch(1, mid + Vector2(0, 150), true)
	await _wait(0.2)
	_check("boost with two fingers", worm.boost)
	_touch(1, mid + Vector2(0, 150), false)
	await _wait(0.2)
	_check("one finger again: no boost", not worm.boost)
	_touch(0, mid, false)
	await _wait(0.3)

	worm.breach_ready = 1.0
	await _stroke(0, mid + Vector2(0, 150), Vector2(0, -300), 1.0)
	await _wait(0.2)
	_check("slow drag up fires nothing", not worm.airborne and not worm.diving)
	await _stroke(0, mid + Vector2(0, -150), Vector2(0, 300), 1.0)
	await _wait(0.2)
	_check("slow drag down fires nothing", not worm.airborne and not worm.diving)

	await _stroke(0, mid, Vector2(0, 120), 0.1)
	await _wait(0.2)
	_check("flick down: dive", worm.diving)
	await _stroke(0, mid, Vector2(0, 120), 0.1)
	await _wait(0.2)
	_check("flick down again: up", not worm.diving)
	await _stroke(0, mid, Vector2(0, 120), 0.1)
	await _wait(0.6)
	worm.breach_ready = 1.0
	await _stroke(0, mid, Vector2(0, -120), 0.1)
	await _wait(0.1)
	_check("flick up while diving: breach", worm.airborne)
	print("PASSED" if _fails == 0 else "FAILED (%d)" % _fails)
	quit(0 if _fails == 0 else 1)
