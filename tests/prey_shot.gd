extends SceneTree
## One picture of each kind of prey (scripts/prey.gd) in the game, from close by. Needs a window (not headless).
## "$G" --path . --audio-driver Dummy --position 400,1500 --resolution 900x900 -s res://tests/prey_shot.gd -- --out=<dir> [--kinds=a,b]

var _out := "user://shots"
var _kinds: Array = []


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.substr(6)
		elif arg.begins_with("--kinds="):
			_kinds = Array(arg.substr(8).split(","))
	_run()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(_out)
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var prey: Prey = main.get(&"prey")
	if prey == null:
		prey = Prey.new()
		main.add_child(prey)
	await process_frame
	var cam := Camera3D.new()
	cam.fov = 50.0
	cam.far = 2000.0
	main.add_child(cam)
	cam.current = true
	if _kinds.is_empty():
		_kinds = Prey.KINDS.keys()
	for kind in _kinds:
		var g := -1
		for k in prey.groups.size():
			if String(prey.groups[k].kind) == String(kind):
				g = k
				break
		if g < 0:
			continue
		var group: Dictionary = prey.groups[g]
		# put the worm a way off from the group, heading away, so it is drawn and not too frightened
		var at: Vector2 = prey._route(group, prey._time)[0] + group.offset
		var spec: Dictionary = group.spec
		var off := minf(spec.fright + 60.0, spec.draw * 0.6)
		main.worm.settle(at + Vector2(off, 0.0), PI * 0.5)
		main.camera.snap()
		var item: Node3D = null
		for i in 90:
			await process_frame
			item = null
			for m in group.members:
				for it in m.items:
					if it.visible:
						item = it
						break
				if item:
					break
			if item:
				var size: float = spec.size
				var look := item.global_position + Vector3.UP * size * 0.4
				var side := item.global_basis.x.normalized()
				var fwd := -item.global_basis.z.normalized()
				var dist := maxf(size * 2.6, 8.0)
				if spec.style == &"herd" or spec.style == &"burrow":
					dist = 14.0
				cam.look_at_from_position(look + (fwd * 0.8 + side).normalized() * dist + Vector3.UP * dist * 0.35, look)
		var path := _out.path_join("prey_%s.png" % kind)
		root.get_texture().get_image().save_png(path)
		print("PICTURE ", path, " drawn ", item != null, " fps ", Engine.get_frames_per_second())
	quit()
