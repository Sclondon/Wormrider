extends SceneTree
## Loads the game, lets the autopilot ride for a while (weaving, boosting, breaches, a dive), prints PASSED or FAILED.
## Also measures:
## - how far the worm's middle line leaves its riding height over the sand (raw SandGround height, checked every
##   half a bone apart along the body, between bones too, wherever it is not up in a breach): the worst gap;
## - the camera's nearest approach to the sand under it and to the worm's skin, over the whole run (breaches and
##   landings included).
## "$G" --headless --path . --audio-driver Dummy --fixed-fps 60 -s res://tests/smoke.gd </dev/null

const FRAMES := 60 * 40


func _initialize() -> void:
	_run()


func _run() -> void:
	var main = load("res://main.tscn").instantiate()
	main.autopilot = true
	root.add_child(main)
	await process_frame
	var worm = main.worm
	var desert = main.desert
	var camera = main.camera
	var start: Vector3 = worm.head
	var size0: float = worm.size
	var meals := []
	worm.ate.connect(func(kind): meals.append(kind))
	var travelled := 0.0
	var last: Vector3 = start
	var breaches := 0
	var was_air := false
	var highest := -INF
	var worst_gap := 0.0
	var worst_at := ""
	var cam_sand := INF
	var cam_body := INF
	var cam_landing := INF
	var wild_nearest := INF
	var since_landing := 99.0
	for i in FRAMES:
		await process_frame
		if i == 60 * 12:
			worm.brain.dive = true
		if i == 60 * 18:
			worm.brain.dive = false
		var step: float = Vector2(worm.head.x - last.x, worm.head.z - last.z).length()
		if step < 50.0:
			travelled += step
		last = worm.head
		if worm.airborne and not was_air:
			breaches += 1
		if was_air and not worm.airborne:
			since_landing = 0.0
		since_landing += 1.0 / 60.0
		was_air = worm.airborne
		highest = maxf(highest, worm.head.y - desert.height_at(worm.head.x, worm.head.z))
		# the body's middle line, every 1.25 m, against the raw sand height
		var centres: PackedVector3Array = worm.centres
		var depth: float = worm.riding_depth()
		for k in (centres.size() - 1) * 2 + 1:
			var a := k / 2
			var b := mini(a + 1, centres.size() - 1)
			if worm.bone_in_air(a) or worm.bone_in_air(b):
				continue
			var p: Vector3 = centres[a].lerp(centres[b], 0.5 * (k % 2))
			var gap: float = p.y - (desert.height_at(p.x, p.z) + depth)
			if absf(gap) > absf(worst_gap):
				worst_gap = gap
				worst_at = "t=%.1fs %.1f m back" % [i / 60.0, k * 0.5 * Worm.GAP * worm.size]
		if main.wild:
			wild_nearest = minf(wild_nearest, main.wild.nearest_to_player())
		var c: Vector2 = camera.clearance()
		cam_sand = minf(cam_sand, c.x)
		cam_body = minf(cam_body, c.y)
		if since_landing < 3.0:
			cam_landing = minf(cam_landing, minf(c.x, c.y))
		if i % 600 == 0:
			print("t=%ds head=%s speed=%.1f air=%s dive=%s" % [i / 60, worm.head.snapped(Vector3.ONE * 0.1), worm.speed, worm.airborne, worm.diving])
	print("travelled=%.0f m breaches=%d highest=%.1f m over the sand" % [travelled, breaches, highest])
	print("BODY worst gap to riding height = %.2f m (%s)" % [worst_gap, worst_at])
	print("CAMERA min over sand = %.2f m, min outside the worm's skin = %.2f m, min in the 3 s after a landing = %.2f m" % [cam_sand, cam_body, cam_landing])
	print("SIZE %.2f -> %.2f, ate %s" % [size0, worm.size, meals])
	print("WILD closest skin to skin with the player = %.1f m" % wild_nearest)
	var ok: bool = travelled > 300.0 and breaches >= 2 and highest > 4.0 and absf(worst_gap) < 0.6 and cam_sand > 1.0 and cam_body > 1.0
	print("PASSED" if ok else "FAILED")
	quit(0 if ok else 1)
