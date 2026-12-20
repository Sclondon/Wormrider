extends SceneTree
## One picture of a group of the desert people (scripts/people.gd) running, from close by, and one of the same group
## from behind. Needs a window (not headless).
## "$G" --path . --audio-driver Dummy --position 400,1500 --resolution 900x900 -s res://tests/people_shot.gd -- --out=<dir>

var _out := "user://shots"


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.substr(6)
	_run()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(_out)
	var main = load("res://main.tscn").instantiate()
	main.autopilot = true
	root.add_child(main)
	await process_frame
	var people := People.new()
	main.add_child(people)
	await process_frame
	var group: Dictionary = people._groups[0]
	group.mode = "jog"
	group.clock = 99.0
	var cam := Camera3D.new()
	cam.fov = 50.0
	main.add_child(cam)
	cam.current = true
	var fps := 0.0
	for k in 2:
		for i in 60 * 3:
			await process_frame
			var c: Vector3 = group.centre
			var dir := Vector3(sin(group.heading), 0.0, cos(group.heading))
			var side := dir.cross(Vector3.UP)
			var at := c + (dir * 7.0 + side * 6.0 if k == 0 else -dir * 9.0 + side * 2.0) + Vector3.UP * 2.6
			cam.look_at_from_position(at, c + Vector3.UP * 0.9)
		fps = Engine.get_frames_per_second()
		var path := _out.path_join("people_%d.png" % k)
		root.get_texture().get_image().save_png(path)
		print("PICTURE ", path, " fps ", fps, " mode ", group.mode, " members ", group.members.size())
	quit()
