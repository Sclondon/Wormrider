extends SceneTree
## Two copies of the game in one online room (run by tools/arena_net_test.sh), and one with no server.
## Copy A joins first (so it runs the room's AI worms), eats three harvesters to outgrow B, then swallows B's worm.
## Copy B joins second, watches A move and grow, is swallowed, and comes back. Copy C has no server: its own room.
##   godot --headless --path . --audio-driver Dummy --max-fps 60 -s res://tests/arena_net_test.gd -- --server=<url> --role=a|b|c
## Against the stand-in Main (tests/net/stub_main.gd) unless --game, which loads the real main.tscn.

var main: Node
var role := "a"
var t := 0.0
var steps := {}
var a_first := Vector3.INF
var last_p := Vector3.INF
var worst_step := 0.0
var darkest := 0.0
var input_off_seen := false
var bite_id := 0
var comeback := Vector3.INF
var was_dark := false
## With the real game in a looping world, A and B start 180 m short of the square's +x edge heading across it, so
## both wrap during the run and A's bite of B comes near the seam.
var edge := false
var a_rel := Vector3.INF
var b_last := Vector3.INF
var a_path := 0.0
var crossed := 0
var a_wire_x := 0.0


func _initialize() -> void:
	var game := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--role="):
			role = a.trim_prefix("--role=")
		if a == "--game":
			game = true
	if game:
		main = (load("res://main.tscn") as PackedScene).instantiate()
		root.add_child(main)
	else:
		main = (load("res://tests/net/stub_main.gd") as GDScript).new()
		root.add_child(main)
		main.start(NetArena.server_from_args())


func _once(key: String) -> bool:
	if steps.has(key):
		return false
	steps[key] = true
	return true


func _process(delta: float) -> bool:
	t += delta
	var arena: NetArena = main.arena
	if arena == null:
		return false
	if _once("place") and main.get(&"world_period") and float(main.world_period) > 0.0 and role != "c":
		edge = true
		var half := float(main.world_period) * 0.5
		main.worm.settle(Vector2(half - 180.0, 40.0 if role == "a" else -60.0), -PI * 0.5)
		if main.get(&"camera") and main.camera.has_method(&"snap"):
			main.camera.snap()
	match role:
		"a":
			if t > 5.0 and _once("eat"):
				for slot in [1, 2, 3]:
					arena.claim(main.worm, &"harvester", slot)
				arena.claim(main.worm, &"person", [0, 0])
				arena.claim(main.worm, &"skimmer", [0, 0])
			if t > 6.5 and _once("bite"):
				var b := _player_puppet(arena)
				_check("A sees B's worm to bite", b != null)
				if b:
					bite_id = int(b.get_meta(&"net_id"))
					if edge:
						var half := arena.period * 0.5
						var from_seam := half - absf(main.worm.head.x)
						_check("A bites near the seam (head %.0f m from the edge, B's %.0f)" % [from_seam, half - absf(b.head.x)], from_seam < 300.0)
					arena.claim(main.worm, &"worm", b)
			if t > 16.0 and _once("end"):
				_check("A is in the room (id %d)" % arena.me, arena.online and arena.me > 0)
				_check("A runs the room's AI worms (%d with two players in)" % arena.bots.size(), arena.bots.size() == NetArena.FILL_TO - 2)
				var me := arena.me
				var mine: Array = arena.eaten.filter(func(p: Array) -> bool: return p[0] == me)
				var crops := mine.filter(func(p: Array) -> bool: return p[1] == &"harvester" and p[2] in ["1", "2", "3"]).size()
				var bites := mine.filter(func(p: Array) -> bool: return p[1] == &"worm" and int(p[2]) == bite_id).size()
				_check("A played its three harvesters (%d) and its bite of B (%d); %d swallows by A in all" % [crops, bites, mine.size()], crops == 3 and bites == 1)
				_check("A grew to %.3f, the server's %.3f (at least sqrt 18 = 4.243)" % [main.worm.size, arena.sizes[me]], absf(main.worm.size - arena.sizes[me]) < 0.01 and arena.sizes[me] >= sqrt(18.0) - 0.002)
				_small_things("A", arena)
				if arena.period > 0.0:
					# a looping world: every AI worm drawn at its copy nearest A's worm (within half a square each way)
					var off := 0.0
					for id in arena.bots:
						var d: Vector3 = arena.worms[id].head - main.worm.head
						off = maxf(off, maxf(absf(d.x), absf(d.z)))
					_check("A's AI worms drawn at their nearest copies (furthest %.0f m off along an axis; half the square is %.0f)" % [off, arena.period * 0.5], off <= arena.period * 0.5 + 60.0)
				elif main.has_method(&"is_playable"):
					var far := 0.0
					for id in arena.bots:
						var h: Vector3 = arena.worms[id].head
						far = maxf(far, Vector2(h.x, h.z).length())
					_check("A's AI worms inside the storm wall (furthest %.0f m from the middle)" % far, far < 2000.0)
				var b := _player_puppet(arena)
				_check("B came back on A's screen", b != null and arena.alive.get(int(b.get_meta(&"net_id")), false) and b.visible)
				quit()
		"b":
			var a: Node3D = arena.worms.get(1)
			if a and a.visible and arena.puppets.has(1) and not arena.puppets[1].samples.is_empty():
				if a_first == Vector3.INF:
					a_first = a.head
				# A's step = how it moved against B's worm + how B's worm moved (B's own wrap taken out: the
				# whole world moves with it), so a puppet jumping a whole square would show
				var rel: Vector3 = a.head - main.worm.head
				if a_rel != Vector3.INF:
					var b_step: Vector3 = main.worm.head - b_last
					if arena.period > 0.0:
						b_step.x -= roundf(b_step.x / arena.period) * arena.period
						b_step.z -= roundf(b_step.z / arena.period) * arena.period
					var d: Vector3 = rel - a_rel + b_step
					d.y = 0.0
					if b_step.length() > 200.0:
						d = Vector3.ZERO          # (the frame B's own worm is put down elsewhere: not A's move)
					a_path += d.length()
					worst_step = maxf(worst_step, d.length() / maxf(delta, 0.001))      # as a speed: frames are slow with three games running
				a_rel = rel
				b_last = main.worm.head
				var wx: float = arena._to_wire(a.head).x
				if arena.period > 0.0 and absf(wx) > arena.period * 0.4 and signf(wx) != signf(a_wire_x) and a_wire_x != 0.0:
					crossed += 1
					print("B: A crossed at t %.2f, B swallowed: %s" % [t, arena._dying >= 0.0])
				a_wire_x = wx
				last_p = a.head
			darkest = maxf(darkest, arena._fade.color.a)
			if arena._fade.color.a > 0.95:
				was_dark = true
			elif was_dark and comeback == Vector3.INF and arena.alive.get(arena.me, false):
				comeback = main.worm.head          # where it came up, as the screen clears
			if not main.input_enabled:
				input_off_seen = true
			if t > 10.0 and _once("end"):
				_check("B is in the room (id %d)" % arena.me, arena.online and arena.me > 1)
				_check("B runs no AI worms", arena.bots.is_empty())
				_check("B sees A and its %d AI worms" % (NetArena.FILL_TO - 2), arena.puppets.size() == NetArena.FILL_TO - 1)
				_check("A's worm moves on B's screen (%.1f m)" % a_path, a != null and a_path > 20.0)
				if edge:
					_check("A crossed the square's edge on B's screen (%d)" % crossed, crossed >= 1)
				_check("A's worm glides, no jumps (fastest it moved between frames %.0f m/s; its boost is %.0f)" % [worst_step, 32.0 * sqrt(a.size if a else 3.0)], a != null and worst_step < 1.5 * 32.0 * sqrt(a.size))
				_check("A's growth seen on B (%.3f, the server's %.3f)" % [a.size if a else 0.0, arena.sizes.get(1, 0.0)], a != null and absf(a.size - arena.sizes.get(1, 0.0)) < 0.01 and a.size >= sqrt(18.0) - 0.002)
				var mine: Array = arena.eaten.filter(func(p: Array) -> bool: return p[1] == &"worm" and int(p[2]) == arena.me)
				_check("B saw its own worm swallowed by A", mine.size() == 1 and mine[0][0] == 1)
				_check("B's screen went dark (%.2f) and input stopped meanwhile" % darkest, darkest > 0.95 and input_off_seen)
				_small_things("B", arena)
				if main.get(&"play_area") is Rect2:
					var spot := Vector2(comeback.x, comeback.z)
					var ok: bool = comeback != Vector3.INF and main.play_area.has_point(spot) and (not main.has_method(&"is_playable") or main.is_playable(spot))
					_check("B came back inside the play area, on open sand (%.0f, %.0f)" % [spot.x, spot.y], ok)
				_check("B came back small (%.2f), input back, screen clear" % main.worm.size, arena.alive.get(arena.me, false) and is_equal_approx(main.worm.size, NetArena.START_SIZE) and main.input_enabled and arena._fade.color.a < 0.01)
			if t > 20.0 and _once("host"):
				_check("B runs the AI worms once A has gone (%d)" % arena.bots.size(), arena.bots.size() == NetArena.FILL_TO - 1 and arena.puppets.is_empty())
				quit()
		"c":
			if t > 4.0 and _once("eat"):
				_check("C plays alone with its own AI worms (%d)" % arena.bots.size(), not arena.online and arena.bots.size() == NetArena.FILL_TO - 1)
				arena.claim(main.worm, &"harvester", 1)
			if t > 4.5 and _once("again"):
				arena.claim(main.worm, &"harvester", 1)
			if t > 5.5 and _once("end"):
				var crop: Array = arena.eaten.filter(func(p: Array) -> bool: return p[0] == arena.me and p[1] == &"harvester" and p[2] == "1")
				_check("C's swallow judged at once, once (%d), grew to %.3f" % [crop.size(), arena.sizes[arena.me]], crop.size() == 1 and arena.sizes[arena.me] >= sqrt(10.5) - 0.002)
				var moving := 0
				for id in arena.bots:
					if arena.worms[id].head.distance_to(Vector3.ZERO) > 1.0:
						moving += 1
				_check("C's AI worms move (%d)" % moving, moving == NetArena.FILL_TO - 1)
				quit()
	return false


## The person and the prey animal A swallowed: told of on this screen, by A, and gone here (with the real game).
func _small_things(who: String, arena: NetArena) -> void:
	for spec in [[&"person", &"people"], [&"skimmer", &"prey"]]:
		var told := arena.eaten.filter(func(p: Array) -> bool: return p[0] == 1 and p[1] == spec[0] and p[2] == "0.0").size()
		var holder: Object = main.get(spec[1])
		var gone: Variant = holder.is_gone(0, 0) if holder and holder.has_method(&"is_gone") else "n/a"
		_check("%s: A's %s [0, 0] swallowed once here (%d), gone here (%s)" % [who, spec[0], told, gone], told == 1 and (not (gone is bool) or gone))


func _player_puppet(arena: NetArena) -> Node3D:
	for id in arena.puppets:
		var w: Node3D = arena.worms[id]
		if not w.get_meta(&"net_bot", false):
			return w
	return null


func _check(what: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ") + role.to_upper() + ": " + what)
