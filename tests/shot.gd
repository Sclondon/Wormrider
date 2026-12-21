extends SceneTree
## One picture of the game after a few seconds of the autopilot riding (needs a window: not headless).
## "$G" --path . --audio-driver Dummy --position 400,1500 --resolution 390x844 -s res://tests/shot.gd -- --out=<dir> [--wait=<s>] [--name=<name>] [--breach=<s>] [--at=<x>,<z>,<yaw>] [--wild] (a wild worm put down ahead, across the way, breaching)
## [--people] (a group 120 m ahead) [--swallow] (a harvester just ahead and a breach under it) [--seq=<n>] (also n frames, 0.1 s apart, before the end; with --top=<m> seen from one still place m above)
## [--dive=<s>] (dive at that time and stay under: worm sense) [--size=<s>] (the worm this size)
## [--top=<m>] (the last picture from that high over the head, looking down at its wake)
## [--storm=coming|inside] (a sand storm on its way, half way in, or all round)
## [--props] (a harvester put down 260 m ahead and a flyer 55 m ahead going our way, for a look at them)

var _out := "user://shots"
var _wait := 4.0
var _name := "ride"
var _breach := -1.0
var _at := PackedFloat64Array()
var _wild := false
var _props := false


var _swallow := false
var _people := false
var _seq := 0
var _dive := -1.0
var _size := 0.0
var _top := 0.0
var _storm := ""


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
		elif arg == "--people":
			_people = true
		elif arg == "--swallow":
			_swallow = true
		elif arg.begins_with("--seq="):
			_seq = int(arg.substr(6))
		elif arg.begins_with("--dive="):
			_dive = float(arg.substr(7))
		elif arg.begins_with("--size="):
			_size = float(arg.substr(7))
		elif arg.begins_with("--top="):
			_top = float(arg.substr(6))
		elif arg.begins_with("--storm="):
			_storm = arg.substr(8)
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
	main.no_arena = _wild
	root.add_child(main)
	if _size > 0.0:
		await process_frame
		main.worm.set_size(_size, true)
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
		var at := p.head + f * 200.0 + side * 30.0
		h.global_position = Vector3(at.x, main.desert.height_at(at.x, at.z), at.z)
		var fl: Dictionary = main.props._flyers[2]
		fl.at = p.head + f * 70.0 - side * 10.0 + Vector3.UP * 22.0
		fl.yaw = p.heading
	if _people:
		# a group of people 120 m ahead and a little to the side, for their size against the worm
		await process_frame
		var p: Worm = main.worm
		var f := p.forward()
		var people: Node = main.find_children("*", "People", true, false)[0]
		var group: Dictionary = people._groups[0]
		var centre := p.head + f * 120.0 + Vector3(-f.z, 0.0, f.x) * 30.0
		group.centre = centre
		for i in group.members.size():
			var at: Vector3 = centre + group.slots[i]
			at.y = main.desert.height_at(at.x, at.z)
			group.members[i].place(at, 0.0)
	if _swallow:
		# a harvester 45 m ahead and a breach under it at once: the swallow
		await process_frame
		var p: Worm = main.worm
		var at := p.head + p.forward() * 45.0
		var h: Node3D = main.props._harvesters[0].node
		h.global_position = Vector3(at.x, main.desert.height_at(at.x, at.z), at.z)
		p.breach_ready = 1.0
		p.breach()
	if _storm != "":
		await process_frame
		main.storms.begin(_storm == "inside")
		if _storm == "coming":
			# a few seconds in: the wall well up on the horizon
			main.storms._next = Storms.COMING_FOR * 0.5
	var began := Time.get_ticks_msec()
	var shots := 0
	var wild_breached := false
	var breached := false
	while (Time.get_ticks_msec() - began) / 1000.0 < _wait:
		await process_frame
		if _seq > 0 and (Time.get_ticks_msec() - began) / 1000.0 > _wait - _seq * 0.1 + shots * 0.1:
			if _top > 0.0 and shots == 0:
				# with --top the sequence is seen from one place above, still, so what stays put in the world shows
				var w: Worm = main.worm
				main.camera.worm = null
				main.camera.set_process(false)
				main.desert.sun.shadow_enabled = false     # (from straight above the shadows cost the frame rate)
				var eye := w.head - w.forward() * _top * 0.15 + Vector3.UP * _top
				main.camera.look_at_from_position(eye, w.head - w.forward() * _top * 0.15 + Vector3(0.0, -_top, 0.01), Vector3.UP)
			root.get_texture().get_image().save_png(_out.path_join("%s_%03d.png" % [_name, shots]))
			shots += 1
		if _wild and not wild_breached and (Time.get_ticks_msec() - began) / 1000.0 > _wait - 1.6:
			main.wild.worms[0].breach_ready = 1.0
			main.wild.worms[0].breach()
			wild_breached = true
		if _dive >= 0.0 and (Time.get_ticks_msec() - began) / 1000.0 > _dive:
			main.worm.brain.dive = true
			main.worm.brain.breach = false
			main.autopilot = false
		if _breach >= 0.0 and not breached and (Time.get_ticks_msec() - began) / 1000.0 > _breach:
			main.worm.breach_ready = 1.0
			main.worm.breach()
			breached = true
	if _top > 0.0:
		# from above and behind the head, looking down at the path it left
		var p: Worm = main.worm
		main.camera.worm = null
		var eye := p.head - p.forward() * _top * 0.9 + Vector3.UP * _top
		main.camera.look_at_from_position(eye, p.head - p.forward() * _top * 0.6, Vector3.UP)
		await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var path := _out.path_join(_name + ".png")
	image.save_png(path)
	print("SHOT ", path, " ", image.get_size(), " fps=", Engine.get_frames_per_second(), " biome=", main.desert.biome_at(main.worm.head.x, main.worm.head.z), " rocks=", main.desert.rocks.placed.size())
	quit(0)
