extends SceneTree
## One picture of the game after a few seconds of the autopilot riding (needs a window: not headless).
## "$G" --path . --audio-driver Dummy --position 400,1500 --resolution 390x844 -s res://tests/shot.gd -- --out=<dir> [--wait=<s>] [--name=<name>] [--breach=<s>] [--at=<x>,<z>,<yaw>] [--wild] (a wild worm put down ahead, across the way, breaching)
## [--props] (a harvester put down 260 m ahead and a flyer 55 m ahead going our way, for a look at them)

var _out := "user://shots"
var _wait := 4.0
var _name := "ride"
var _breach := -1.0
var _at := PackedFloat64Array()
var _wild := false
var _props := false


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.substr(6)
		elif arg.begins_with("--wait="):
			_wait = float(arg.substr(7))
		elif arg.begins_with("--name="):
			_name = arg.substr(7)
		elif arg == "--props":
			_props = true
		elif arg == "--wild":
			_wild = true
		elif arg.begins_with("--at="):
			_at = arg.substr(5).split_floats(",")
		elif arg.begins_with("--breach="):
			_breach = float(arg.substr(9))
	_run()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(_out)
	var main = load("res://main.tscn").instantiate()
	main.autopilot = true
	root.add_child(main)
	if _at.size() == 3:
		await process_frame
		main.worm.settle(Vector2(_at[0], _at[1]), _at[2])
		main.camera.snap()
	if _wild:
		await process_frame
		var w: Worm = main.wild.worms[0]
		var p: Worm = main.worm
		var f := p.forward()
		var at := p.head + f * 75.0 + Vector3(-f.z, 0.0, f.x) * 25.0
		w.settle(Vector2(at.x, at.z), p.heading - 1.3)
	if _props:
		await process_frame
		var p: Worm = main.worm
		var f := p.forward()
		var side := Vector3(-f.z, 0.0, f.x)
		var h: Node3D = main.props._harvesters[0].node
		var at := p.head + f * 260.0 + side * 40.0
		h.global_position = Vector3(at.x, main.desert.height_at(at.x, at.z), at.z)
		var fl: Dictionary = main.props._flyers[2]
		fl.at = p.head + f * 55.0 - side * 8.0 + Vector3.UP * 18.0
		fl.yaw = p.heading
	var began := Time.get_ticks_msec()
	var wild_breached := false
	var breached := false
	while (Time.get_ticks_msec() - began) / 1000.0 < _wait:
		await process_frame
		if _wild and not wild_breached and (Time.get_ticks_msec() - began) / 1000.0 > _wait - 1.6:
			main.wild.worms[0].breach_ready = 1.0
			main.wild.worms[0].breach()
			wild_breached = true
		if _breach >= 0.0 and not breached and (Time.get_ticks_msec() - began) / 1000.0 > _breach:
			main.worm.breach_ready = 1.0
			main.worm.breach()
			breached = true
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var path := _out.path_join(_name + ".png")
	image.save_png(path)
	print("SHOT ", path, " ", image.get_size(), " fps=", Engine.get_frames_per_second(), " biome=", main.desert.biome_at(main.worm.head.x, main.worm.head.z), " rocks=", main.desert.rocks.placed.size())
	quit(0)
