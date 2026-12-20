extends SceneTree
## One picture of the game after a few seconds of the autopilot riding (needs a window: not headless).
## "$G" --path . --audio-driver Dummy --position 400,1500 --resolution 390x844 -s res://tests/shot.gd -- --out=<dir> [--wait=<s>] [--name=<name>] [--breach=<s>]

var _out := "user://shots"
var _wait := 4.0
var _name := "ride"
var _breach := -1.0


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.substr(6)
		elif arg.begins_with("--wait="):
			_wait = float(arg.substr(7))
		elif arg.begins_with("--name="):
			_name = arg.substr(7)
		elif arg.begins_with("--breach="):
			_breach = float(arg.substr(9))
	_run()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(_out)
	var main = load("res://main.tscn").instantiate()
	main.autopilot = true
	root.add_child(main)
	var began := Time.get_ticks_msec()
	var breached := false
	while (Time.get_ticks_msec() - began) / 1000.0 < _wait:
		await process_frame
		if _breach >= 0.0 and not breached and (Time.get_ticks_msec() - began) / 1000.0 > _breach:
			main.worm.breach_ready = 1.0
			main.worm.breach()
			breached = true
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var path := _out.path_join(_name + ".png")
	image.save_png(path)
	print("SHOT ", path, " ", image.get_size(), " fps=", Engine.get_frames_per_second())
	quit(0)
