extends SceneTree
## Frame rate over a minute of play with the full room (the arena's AI worms, people, prey, harvesters), in a window
## the size of a phone. Prints the mean and worst frames, and what each part costs: every few seconds a line, then a
## summary. Needs a window (it draws).
## "$G" --path . --audio-driver Dummy --disable-vsync --position 400,1500 --resolution 390x844 -s res://tests/perf.gd -- [--seconds=60] [--off=sense,wake,...]
## --off turns parts off to see what they cost: sense, wake, storms, people, prey, props, wind, spray, rocks, ground,
## arena, worms (the AI worms), player (the player's worm stops).

var _seconds := 60.0
var _off: PackedStringArray = []


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seconds="):
			_seconds = float(arg.substr(10))
		elif arg.begins_with("--off="):
			_off = arg.substr(6).split(",")
	_run()


func _run() -> void:
	var main = load("res://main.tscn").instantiate()
	main.autopilot = true
	root.add_child(main)
	await process_frame
	for part in _off:
		var node: Node = null
		match part:
			"wind":
				node = main.desert.wind
			"rocks":
				node = main.desert.rocks
			"spray":
				node = main.wake.spray
			"ground":
				node = main.desert.ground
			"arena":
				node = main.arena
			"worms":
				for w in main.spawned:
					w.process_mode = Node.PROCESS_MODE_DISABLED
					w.visible = false
				continue
			"player":
				main.worm.process_mode = Node.PROCESS_MODE_DISABLED
				continue
			_:
				node = main.get(part)
		if node:
			node.process_mode = Node.PROCESS_MODE_DISABLED
			if node is Node3D:
				node.visible = false
			if node is Node and node.has_method(&"_draw_rings"):
				node._filter.visible = false
	# a dive now and then, to have worm sense in the mix
	var began := Time.get_ticks_usec()
	var last := began
	var frames := PackedFloat32Array()
	var report := 5.0
	while (Time.get_ticks_usec() - began) / 1e6 < _seconds:
		await process_frame
		var now := Time.get_ticks_usec()
		var ms := (now - last) / 1000.0
		last = now
		var t := (now - began) / 1e6
		if t > 3.0:
			frames.append(ms)
		main.worm.brain.dive = fmod(t, 30.0) > 22.0
		if t > report:
			report += 5.0
			print("t=%2ds fps=%3d draws=%d prims=%dk process=%.1fms worms=%d edible=%d" % [t, Engine.get_frames_per_second(),
					RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
					RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME) / 1000,
					Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
					main.get_tree().get_nodes_in_group(&"worms").size(), main.get_tree().get_nodes_in_group(&"edible").size()])
	var sorted := frames.duplicate()
	sorted.sort()
	var mean := 0.0
	for f in frames:
		mean += f
	mean /= maxf(frames.size(), 1.0)
	print("PERF off=%s frames=%d mean=%.2fms (%.1f fps) median=%.2fms worst1%%=%.2fms worst=%.2fms static=%.0fMB video=%.0fMB" % [
			",".join(_off), frames.size(), mean, 1000.0 / mean, sorted[sorted.size() / 2], sorted[int(sorted.size() * 0.99)], sorted[-1],
			OS.get_static_memory_usage() / 1048576.0, Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0])
	quit(0)
