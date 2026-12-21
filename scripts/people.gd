class_name People
extends Node3D
## People in desert suits about the dunes (the user, 2026-12-20: "there should be people in suits running about the
## desert and stuff"): small groups wandering, standing about and running from worms; some plant a lure beacon,
## wait by it, and when the player's worm comes past they run in, climb on and ride its back until it dives right
## under or breaches, and they tumble off.
##
## Each person is GameCommon's boy in the desert suit (models/suited.glb, tools/build_suited.py) on a Figure, played
## from his own walk and run baked into clips (anims/suited.res, tools/bake_people.gd) by BakedMotion, not posed
## live. They stand on the sand by Desert.height_at (the sand here has no collider); footprints are pressed in by
## hand (SandGround.mark) near the player.
##
## Shared online (the net agent's arena), as Prey: every group has a fixed home in the looping square (clear of the massifs) and a
## route from (SEED, group, the clock); set_time(t) gives the room clock, set_gone(group, index, seconds) the eaten ones.
## Each person's running about, fleeing and riding is local. A person is drawn within SHOWN of the player (a speck
## there).
##
## The lure beacon (Claude's design): a ceramic tuning-fork pylon (models/prey_beacon.glb, tools/build_prey.py),
## struck once a second (its `beat` clip), each beat a strong shake in the sand (desert.pulse) that worm sense shows.
##
## In main.gd, after the props:  people = People.new(); add_child(people)

const MODEL := "res://models/suited.glb"
const BEACON := "res://models/prey_beacon.glb"
const SEED := 2027
const GROUPS := 16
const IN_GROUP := Vector2i(3, 5)
## Their size: the boy is 1.25 m; grown people.
const SIZE := 1.35
## Metres a second (as the boy's: the clips were baked at these): a walk, a run.
const WALK := 1.4
const RUN := 4.2
const FLEE := 5.0
## Drawn within this of the player (a 1.7 m figure is a pixel or two there).
const SHOWN := 360.0
## A worm's body nearer than this (beyond its skin) sends a group running.
const FRIGHT := 140.0
const PRINTS_WITHIN := 70.0
const GONE := 40.0
## Every BEACON_EVERY-th group carries a beacon: on a timetable of CYCLE s it walks PLANT_AT s, plants it, waits by it
## till CYCLE, then takes it up again.
const BEACON_EVERY := 3
const CYCLE := 150.0
const PLANT_AT := 40.0
## The worm's body this near the beacon (beyond its skin) brings the waiting people running to climb on.
const BOARD_NEAR := 30.0
const MAX_RIDERS := 6
const CLIMB_TIME := 1.1
const GRAVITY := 9.8

var desert: Desert
var player: Worm
var wild: WildWorms

var _groups: Array[Dictionary] = []
var _time := 0.0
var _shared := false
var _gone := {}
var _model: PackedScene
var _beacon_scene: PackedScene
var _riders: Array = []


## The boy's rig as it is, with the one property GameCommon's BakedMotion and bake_motion.gd ask every rig for
## (RaccoonRig's `always_on_fours`, which plain CharacterRig lacks: reading it there is a script error).
class SuitRig:
	extends CharacterRig
	var always_on_fours := false


## A person: a Figure that stands on the sand by its heights, not by physics (there is no collider to stand on).
## On the worm's back (mode ride), climbing (climb) and falling off (fall) People places it.
class Walker:
	extends Figure
	var desert: Desert
	## Read by BakedMotion: on the ground unless falling.
	var air_time := 0.0
	## Where it wants to go, as a velocity (m/s).
	var wish := Vector3.ZERO
	var mode := &"ground"
	## Edible: what the swallow code reads.
	var kind := &"person"
	var food := 0.12
	var slot := []
	var uid := ""
	var held := false
	var people: People
	var _step_clock := 0.0
	var _left := false

	func _new_rig() -> CharacterRig:
		var made := SuitRig.new()
		made.baked = true
		return made

	func _physics_process(delta: float) -> void:
		if mode != &"ground" or held:
			return
		# sand churned by a worm (desert.liquefied, 0..1, once the game has it): sunk to the waist at 1 and
		# floundering, barely getting anywhere
		var churned := 0.0
		if desert.has_method(&"liquefied"):
			churned = clampf(desert.call(&"liquefied", global_position.x, global_position.z), 0.0, 1.0)
		var want := wish * (1.0 - 0.75 * churned)
		if churned > 0.2:
			var t := Time.get_ticks_msec() * 0.004 + float(uid.hash() % 100)
			want += Vector3(sin(t * 1.7), 0.0, cos(t * 1.3)) * churned * 1.5
		var current := Vector3(velocity.x, 0.0, velocity.z).move_toward(want, acceleration * delta)
		velocity = current
		var at := global_position + current * delta
		at.y = desert.height_at(at.x, at.z) - churned * 0.62 * size
		global_position = at
		_prev_pos = _curr_pos
		_curr_pos = at

	## Puts it at `at` now (no easing between frames): for riding and falling, placed every frame by People.
	func put(at: Vector3) -> void:
		global_position = at
		_prev_pos = at
		_curr_pos = at
		visual_position = at

	func seize() -> void:
		held = true

	func release() -> void:
		held = false

	func swallowed() -> void:
		held = false
		people.set_gone(slot[0], slot[1], People.GONE)

	## A footfall now and then, pressed into the sand.
	func prints(delta: float) -> void:
		var speed := Vector2(velocity.x, velocity.z).length()
		if speed < 0.3:
			return
		_step_clock -= delta * (1.4 + speed * 0.33)
		if _step_clock > 0.0:
			return
		_step_clock = 1.0
		_left = not _left
		var side := Vector3(cos(facing_yaw), 0.0, -sin(facing_yaw)) * (0.09 * size) * (1.0 if _left else -1.0)
		var at := global_position + side
		at.y = desert.height_at(at.x, at.z)
		desert.ground.mark(at, velocity, 0.08 * size, 0.025)


func _ready() -> void:
	process_priority = 1
	var parent := get_parent()
	if desert == null:
		desert = parent.get(&"desert")
	if player == null:
		player = parent.get(&"worm")
	if wild == null:
		wild = parent.get(&"wild")
	_model = load(MODEL) if ResourceLoader.exists(MODEL) else null
	_beacon_scene = load(BEACON) if ResourceLoader.exists(BEACON) else null
	if _model == null or desert == null or player == null:
		push_warning("People: no model, desert or worm; none made")
		set_process(false)
		return
	for g in GROUPS:
		var rng := RandomNumberGenerator.new()
		rng.seed = SEED * 7919 + g * 104729
		var radius := rng.randf_range(60.0, 160.0)
		var group := {home = _home(rng, radius), radius = radius, w = WALK / radius,
			p1 = rng.randf() * TAU, p2 = rng.randf() * TAU, phase = rng.randf() * CYCLE, offset = Vector2.ZERO,
			fleeing = 0.0, members = [], beacon = null, beacon_at = Vector2.ZERO, boarded_cycle = -1, beat = 0.0}
		var count := rng.randi_range(IN_GROUP.x, IN_GROUP.y)
		for i in count:
			var person := Walker.new()
			person.name = "Person%d_%d" % [g, i]
			person.model = _model
			person.size = SIZE
			person.cel_shaded = false
			person.dusty = false
			person.walk_speed = WALK * SIZE
			person.run_speed = RUN * SIZE
			person.acceleration = 6.0
			person.desert = desert
			person.people = self
			person.slot = [g, i]
			person.uid = "person_%d_%d" % [g, i]
			# (after People, which places riders, so nothing lags a frame behind the worm)
			person.process_priority = 2
			person.visible = false
			add_child(person)
			person.process_mode = Node.PROCESS_MODE_DISABLED
			var a := TAU * float(i) / float(count) + rng.randf() * 0.5
			group.members.append({person = person, slot = Vector2(cos(a), sin(a)) * rng.randf_range(1.5, 4.0),
				ring = Vector2(cos(a), sin(a)) * rng.randf_range(11.0, 15.0), shown = false, fall = Vector3.ZERO,
				climb = 0.0, from = Vector3.ZERO, back = 0.0, across = 0.0, stranded = 0.0})
		if g % BEACON_EVERY == 0 and _beacon_scene:
			var beacon: Node3D = _beacon_scene.instantiate()
			beacon.visible = false
			add_child(beacon)
			var anim := beacon.find_child("AnimationPlayer", true, false) as AnimationPlayer
			if anim and anim.has_animation(&"beat"):
				anim.get_animation(&"beat").loop_mode = Animation.LOOP_LINEAR
			group.beacon = beacon
		_groups.append(group)


## The room clock (seconds), every frame, online.
func set_time(t: float) -> void:
	_time = t
	_shared = true


## That person is eaten: hidden for `seconds`, then back with the group.
func set_gone(group: int, index: int, seconds: float) -> void:
	_gone[Vector2i(group, index)] = _time + seconds


func is_gone(group: int, index: int) -> bool:
	return _gone.get(Vector2i(group, index), -1.0) > _time


## Where a group walks at time t, in the square's own metres.
func _route(group: Dictionary, t: float) -> Vector2:
	var w: float = group.w
	var r: float = group.radius
	return group.home + Vector2(sin(w * t + group.p1), sin(0.7 * w * t + group.p2) * 0.8) * r


## Where a beacon group is in its timetable: [cycle number, seconds into it].
func _cycle(group: Dictionary) -> Array:
	var t: float = _time + group.phase
	return [int(floor(t / CYCLE)), fmod(t, CYCLE)]


## Main moves the world back a whole square when the head leaves it (main._wrap): people on the worm, falling off
## it or stood where they fell keep their places by this. The rest are placed from their routes every frame anyway.
func shift(by: Vector3) -> void:
	for group: Dictionary in _groups:
		for m: Dictionary in group.members:
			var person: Walker = m.person
			if person.mode != &"ground" or m.stranded > 0.0:
				person.put(person.global_position + by)
				m.from = (m.from as Vector3) + by


## The world loops (a 4 km square, Desert.SIDE, joined edge to edge): a place is drawn at its copy nearest the player.
## Nothing is drawn past the haze (Desert.FOG_END, under half the square), so only one copy is ever in view and
## nothing pops at the seam.
func _nearest_copy(at: Vector2, head: Vector3) -> Vector2:
	return at + Vector2(roundf((head.x - at.x) / Desert.SIDE), roundf((head.z - at.y) / Desert.SIDE)) * Desert.SIDE


## A home for a group whose route wanders `radius` round it: anywhere in the looping square, clear of the
## sandstone massifs (desert.massifs: x, z, radius, height). The same on every machine.
func _home(rng: RandomNumberGenerator, radius: float) -> Vector2:
	var at := Vector2.ZERO
	for attempt in 40:
		at = (Vector2(rng.randf(), rng.randf()) - Vector2(0.5, 0.5)) * Desert.SIDE
		var clear := true
		for m: Vector4 in desert.massifs:
			if at.distance_to(Vector2(m.x, m.y)) < m.z + radius + 40.0:
				clear = false
				break
		if clear:
			break
	return at


func _process(delta: float) -> void:
	if not _shared:
		_time += delta
	var head := player.head
	for g in _groups.size():
		_update_group(g, _groups[g], head, delta)
	_update_riders(delta)


func _update_group(g: int, group: Dictionary, head: Vector3, delta: float) -> void:
	# its place: along its route, or (a beacon group in its waiting time) at its beacon
	var waiting := false
	var cycle := [0, 0.0]
	var walked := _time
	if group.beacon:
		cycle = _cycle(group)
		waiting = cycle[1] >= PLANT_AT
		# (its route only goes on while it walks: it waits by the beacon where it planted it)
		walked = cycle[0] * PLANT_AT + minf(cycle[1], PLANT_AT)
	var centre := _route(group, walked)
	centre = _nearest_copy(centre + group.offset, head)
	var threat := _nearest_worm(Vector3(centre.x, 0.0, centre.y))
	# (people waiting by a beacon want the worm: they don't run from it)
	if threat.distance < FRIGHT and not waiting:
		var away := Vector2(centre.x - threat.at.x, centre.y - threat.at.z)
		group.offset += away.normalized() * (FLEE * SIZE) * delta
		group.fleeing = 3.0
	else:
		group.fleeing = maxf(group.fleeing - delta, 0.0)
		if group.fleeing == 0.0:
			group.offset = group.offset.move_toward(Vector2.ZERO, WALK * delta)
	var near := Vector2(centre.x - head.x, centre.y - head.z).length() < SHOWN
	if group.beacon:
		_update_beacon(g, group, cycle, waiting, centre, threat, near, delta)
	var speed := FLEE * SIZE if group.fleeing > 0.0 else WALK * SIZE
	var way := (_route(group, walked + 1.0) - _route(group, walked)).normalized()
	for m: Dictionary in group.members:
		var person: Walker = m.person
		if person.mode != &"ground" or person.held:
			continue
		var show := near and not is_gone(g, person.slot[1])
		if show != m.shown:
			m.shown = show
			person.visible = show
			# (one far off costs nothing: not moved, not posed)
			person.process_mode = Node.PROCESS_MODE_INHERIT if show else Node.PROCESS_MODE_DISABLED
			if show:
				person.add_to_group(&"edible")
			else:
				person.remove_from_group(&"edible")
		var target: Vector2 = centre + (m.ring if waiting else m.slot)
		var at := Vector3(target.x, desert.height_at(target.x, target.y), target.y)
		if m.stranded > 0.0:
			# thrown off a worm: it stands about where it fell, back with its group once out of sight
			if person.global_position.distance_to(head) > SHOWN * 0.9:
				m.stranded = 0.0
			else:
				person.wish = Vector3.ZERO
				continue
		if not show or person.global_position.distance_to(at) > 40.0:
			person.place(at, atan2(way.x, way.y))
			person.wish = Vector3.ZERO
			continue
		var off := at - person.global_position
		off.y = 0.0
		if off.length() < 0.6:
			person.wish = Vector3.ZERO
			if waiting:
				person.face(Vector3(centre.x, at.y, centre.y))
		else:
			person.wish = off.normalized() * minf(speed, maxf(off.length() * 1.5, WALK * SIZE))
		if person.global_position.distance_to(head) < PRINTS_WITHIN:
			person.prints(delta)


## The beacon: up from PLANT_AT to the end of the cycle, beating; the worm coming past brings its people aboard.
func _update_beacon(g: int, group: Dictionary, cycle: Array, waiting: bool, at: Vector2, threat: Dictionary,
		near: bool, delta: float) -> void:
	var beacon: Node3D = group.beacon
	var anim := beacon.find_child("AnimationPlayer", true, false) as AnimationPlayer
	var up := waiting and Vector2(at.x - player.head.x, at.y - player.head.z).length() < Desert.FOG_END
	beacon.visible = up
	if not up:
		if anim and anim.is_playing():
			anim.stop()
		return
	# out of the sand as it is planted, back in at the end
	var into: float = cycle[1] - PLANT_AT
	var rise := clampf(minf(into / 1.5, (CYCLE - cycle[1]) / 1.5), 0.0, 1.0)
	beacon.global_position = Vector3(at.x, desert.height_at(at.x, at.y) - (1.0 - rise) * 6.0, at.y)
	if anim and not anim.is_playing() and anim.has_animation(&"beat"):
		anim.play(&"beat")
	group.beat -= delta
	if group.beat <= 0.0:
		group.beat += 1.0
		if desert.has_method(&"pulse"):
			desert.call(&"pulse", beacon.global_position, 4.0)
	# the player's worm (not a wild one) close by: everyone waiting runs for it, once a cycle
	if group.boarded_cycle == cycle[0] or not near:
		return
	var mine := _worm_distance(player, Vector3(at.x, 0.0, at.y))
	if mine < BOARD_NEAR:
		group.boarded_cycle = cycle[0]
		for m: Dictionary in group.members:
			if _riders.size() >= MAX_RIDERS:
				break
			var person: Walker = m.person
			if person.visible and person.mode == &"ground" and not person.held:
				_board(m)


## A person runs at the worm's side and climbs on: where on the back is the nearest point of it.
func _board(m: Dictionary) -> void:
	var person: Walker = m.person
	var best := INF
	var length := _worm_length()
	var d := 8.0
	while d < length * 0.8:
		var f := player.frame_at(d)
		var gap := f.origin.distance_to(person.global_position)
		if gap < best:
			best = gap
			m.back = d
		d += 4.0
	m.across = randf_range(-0.35, 0.35)
	m.climb = 0.0
	m.from = person.global_position
	person.mode = &"climb"
	person.remove_from_group(&"edible")
	_riders.append(m)


func _worm_length() -> float:
	return Worm.GAP * player.size * Worm.BONES


func _back_point(m: Dictionary) -> Transform3D:
	var r := Worm.RADIUS * player.size
	var f := player.frame_at(m.back)
	var a: float = m.across
	# on the curve of the back, a little to one side
	return f.translated_local(Vector3(sin(a) * r * 0.97, cos(a) * r * 0.97, 0.0))


func _update_riders(delta: float) -> void:
	if _riders.is_empty():
		return
	var shaken := player.airborne or absf(player.riding_depth() - Worm.DIVE_DEPTH * player.size) < 0.5
	for k in range(_riders.size() - 1, -1, -1):
		var m: Dictionary = _riders[k]
		var person: Walker = m.person
		match person.mode:
			&"climb":
				# run at the side, then up it in an arc
				m.climb += delta / CLIMB_TIME
				var top := _back_point(m)
				var t := clampf(m.climb, 0.0, 1.0)
				var e := t * t * (3.0 - 2.0 * t)
				var at: Vector3 = (m.from as Vector3).lerp(top.origin, e) + Vector3.UP * sin(PI * t) * 3.0
				var run := top.origin - (m.from as Vector3)
				run.y = 0.0
				person.velocity = run.normalized() * RUN * SIZE if t < 0.6 else Vector3.ZERO
				person.put(at)
				person.face(top.origin)
				if m.climb >= 1.0:
					person.mode = &"ride"
			&"ride":
				var top := _back_point(m)
				person.put(top.origin)
				person.velocity = Vector3.ZERO
				var fwd := -top.basis.z
				person.facing_yaw = atan2(fwd.x, fwd.z)
				person.air_time = 0.0
				if shaken:
					_throw(m, top)
			&"fall":
				m.fall += Vector3.DOWN * GRAVITY * delta
				var at: Vector3 = person.global_position + (m.fall as Vector3) * delta
				var ground := desert.height_at(at.x, at.z)
				person.air_time += delta
				person.velocity = Vector3(m.fall.x, 0.0, m.fall.z) * 0.2
				if at.y <= ground and m.fall.y < 0.0:
					at.y = ground
					person.mode = &"ground"
					person.air_time = 0.0
					person.velocity = Vector3.ZERO
					person.wish = Vector3.ZERO
					m.stranded = 30.0
					if person.visible:
						person.add_to_group(&"edible")
					_riders.remove_at(k)
				person.put(at)


## Off the back: thrown to one side, tumbling to the sand.
func _throw(m: Dictionary, top: Transform3D) -> void:
	var person: Walker = m.person
	var side := top.basis.x.normalized() * (1.0 if m.across >= 0.0 else -1.0)
	m.fall = side * randf_range(5.0, 9.0) + Vector3.UP * randf_range(4.0, 7.0) - top.basis.z * randf_range(-2.0, 2.0)
	person.mode = &"fall"
	person.air_time = 0.2


func _worm_distance(worm: Worm, at: Vector3) -> float:
	var best := INF
	var skin := Worm.RADIUS * worm.size
	var points := worm.centres
	for j in range(0, points.size(), 2):
		best = minf(best, Vector2(points[j].x - at.x, points[j].z - at.z).length() - skin)
	return best


## The nearest point of any worm's body to `at`, beyond its skin.
func _nearest_worm(at: Vector3) -> Dictionary:
	var best_d := INF
	var best_at := Vector3.ZERO
	# every worm, the player's, wild ones and other players' (all in the group "worms")
	# (2026-12-20 performance pass: a worm whose head is further off than its whole length cannot be nearer than
	# the best so far, so its body is not walked)
	for worm: Worm in get_tree().get_nodes_in_group(&"worms"):
		if not is_instance_valid(worm) or not worm.visible or worm.get(&"eaten"):
			continue
		var skin := Worm.RADIUS * worm.size
		if Vector2(worm.head.x - at.x, worm.head.z - at.z).length() - Worm.GAP * worm.size * Worm.BONES - skin > best_d:
			continue
		var points := worm.centres
		for j in range(0, points.size(), 3):
			var d := Vector2(points[j].x - at.x, points[j].z - at.z).length() - skin
			if d < best_d:
				best_d = d
				best_at = points[j]
	return {distance = best_d, at = best_at}
