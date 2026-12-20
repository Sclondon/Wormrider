extends SceneTree
## Loads the game, lets the autopilot ride for a while (weaving, boosting, a breach, a dive), prints PASSED or FAILED.
## "$G" --headless --path . --audio-driver Dummy --fixed-fps 60 -s res://tests/smoke.gd </dev/null

const FRAMES := 60 * 25


func _initialize() -> void:
	_run()


func _run() -> void:
	var main = load("res://main.tscn").instantiate()
	main.autopilot = true
	root.add_child(main)
	await process_frame
	var worm = main.worm
	var start: Vector3 = worm.head
	var travelled := 0.0
	var last: Vector3 = start
	var breaches := 0
	var was_air := false
	var highest := -INF
	for i in FRAMES:
		await process_frame
		if i == 60 * 12:
			worm.diving = true
		if i == 60 * 18:
			worm.diving = false
		var step: float = Vector2(worm.head.x - last.x, worm.head.z - last.z).length()
		if step < 50.0:
			travelled += step
		last = worm.head
		if worm.airborne and not was_air:
			breaches += 1
		was_air = worm.airborne
		highest = maxf(highest, worm.head.y - main.desert.height_at(worm.head.x, worm.head.z))
		if i % 300 == 0:
			print("t=%ds head=%s speed=%.1f air=%s dive=%s" % [i / 60, worm.head.snapped(Vector3.ONE * 0.1), worm.speed, worm.airborne, worm.diving])
	var rider_ok: bool = main.rider.global_position.distance_to(worm.rider_frame().origin) < 0.01
	var ok: bool = travelled > 300.0 and breaches >= 1 and highest > 4.0 and rider_ok
	print("travelled=%.0f m breaches=%d highest=%.1f m over the sand rider_on=%s" % [travelled, breaches, highest, rider_ok])
	print("PASSED" if ok else "FAILED")
	quit(0 if ok else 1)
