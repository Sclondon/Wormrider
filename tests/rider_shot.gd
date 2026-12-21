extends SceneTree
## Pictures of the lure beacon and its people (scripts/people.gd): one of a beacon with its people waiting, frames of
## them climbing onto the player's worm as it comes past (for a short GIF), and one riding. Needs a window.
## "$G" --path . --audio-driver Dummy --position 400,1500 --resolution 720x720 -s res://tests/rider_shot.gd -- --out=<dir> --server=off

var _out := "user://shots"


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.substr(6)
	_run()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(_out)
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	var people: People = main.people
	var worm: Worm = main.worm
	# a beacon group in its waiting time
	var group: Dictionary = {}
	for k in 120:
		for g in people._groups:
			if g.beacon and people._cycle(g)[1] > People.PLANT_AT + 3.0 and people._cycle(g)[1] < People.CYCLE - 30.0:
				group = g
				break
		if not group.is_empty():
			break
		await process_frame
	if group.is_empty():
		print("NO BEACON WAITING")
		quit()
		return
	var cam := Camera3D.new()
	cam.fov = 50.0
	cam.far = 3000.0
	main.add_child(cam)
	cam.current = true
	# the worm well off, heading away, so the beacon is drawn and its people with it
	var walked: float = people._cycle(group)[0] * People.PLANT_AT + People.PLANT_AT
	var spot: Vector2 = people._route(group, walked)
	var head := worm.head
	spot = people._nearest_copy(spot, head)
	worm.settle(spot + Vector2(240.0, 0.0), atan2(-1.0, 0.0))
	for i in 60:
		await process_frame
	var beacon: Node3D = group.beacon
	var b := beacon.global_position
	cam.look_at_from_position(b + Vector3(16.0, 7.0, 16.0), b + Vector3.UP * 2.0)
	await process_frame
	_save("beacon_waiting")
	# now the worm comes past alongside the beacon
	var radius := Worm.RADIUS * worm.size
	var way := Vector2(0.0, 1.0)
	var side := Vector2(1.0, 0.0) * (radius + 14.0)
	worm.settle(Vector2(b.x, b.z) - way * 160.0 + side, atan2(-way.x, -way.y))
	var frames := 0
	var boarded := -1
	for i in 600:
		await process_frame
		if people._riders.is_empty():
			cam.look_at_from_position(b + Vector3(-30.0, 22.0, -40.0), b + Vector3.UP * 3.0)
			continue
		if boarded < 0:
			boarded = i
		var m: Dictionary = people._riders[0]
		var top: Transform3D = people._back_point(m)
		var right := top.basis.x.normalized()
		var at := top.origin + right * 30.0 + Vector3.UP * 14.0 - top.basis.z * 10.0
		cam.look_at_from_position(at, top.origin)
		var since := i - boarded
		if since % 6 == 0 and since <= 120:
			_save("climb_%03d" % frames)
			frames += 1
		if since == 200:
			_save("riding")
			print("RIDERS ", people._riders.size(), " modes ", people._riders.map(func(r): return r.person.mode))
			# then dive right under: they should be thrown off and land
			var thrown: Array = people._riders.map(func(r): return r.person)
			worm.brain.dive = true
			for j in 300:
				await process_frame
				if j == 40:
					_save("thrown")
			print("AFTER DIVE riders ", people._riders.size(), " modes ", thrown.map(func(p): return p.mode))
			break
	print("DONE frames ", frames)
	quit()


func _save(name: String) -> void:
	var path := _out.path_join(name + ".png")
	root.get_texture().get_image().save_png(path)
	print("PICTURE ", path)
