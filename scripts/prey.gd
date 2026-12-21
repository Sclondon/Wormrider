class_name Prey
extends Node3D
## Things to eat, from tiny to huge (the user, 2026-12-20: "And add more things to eat"), all our own designs built
## in Blender by tools/build_prey.py: herds of skimmers (grazers), burrowing delvers, the people's skiffs, survey
## tripods, a caravan of crawler cars, and the colossus. Each walks, rolls or hovers with its own keyed clips.
##
## Shared online (the net agent's arena): every group has a fixed home in the looping square (clear of the massifs) and a
## route worked out from (SEED, group, the clock), so every machine has the same things in the same places; the room clock comes in by
## set_time(t) and eaten ones by set_gone(group, index, seconds). Fleeing from worms, and diving, are local looks on
## top of that. Groups are numbered across all kinds, so [group, index] alone names a thing.
##
## Drawn within its kind's draw distance of the player, grown in over the last stretch of it (small ones grow in far
## off as specks; the big ones only at the haze, Desert.FOG_END, where they can't be seen). No pop-in.
##
## Edible (group "edible"): each drawn copy is an Item with `size`, `food`, `kind`, `slot`, `uid`, and seize(),
## release(), swallowed(). Shakes the sand through desert.pulse(at, strength) (worm sense), if it has it.
##
## In main.gd, after the props:  prey = Prey.new(); add_child(prey)
## It reads `desert`, `worm` and `wild` on its parent.

const SEED := 2026
const GONE := 40.0
## Per kind: the model; how many groups and how many in each; the width that must fit the mouth (m); the food (area
## it adds); speeds (m/s) along its route and running; how near a worm sends it off; its clips and the speeds they
## were keyed at; how it moves; how far off it is drawn; how it shakes the sand.
const KINDS := {
	&"skimmer": {model = "res://models/prey_skimmer.glb", groups = 10, count = Vector2i(6, 9), size = 2.0,
		food = 0.15, walk = 1.6, flee = 5.0, fright = 120.0, idle = &"idle", move = &"walk", run = &"run",
		move_speed = 1.6, run_speed = 5.0, style = &"herd", spread = 3.0, draw = 360.0, grow = 60.0,
		pulse = 0.1, every = 1.0},
	&"delver": {model = "res://models/prey_delver.glb", groups = 6, count = Vector2i(3, 5), size = 2.2, food = 0.3,
		walk = 3.0, flee = 6.0, fright = 90.0, idle = &"idle", move = &"crawl", run = &"crawl", move_speed = 3.0,
		run_speed = 3.0, style = &"burrow", spread = 6.0, draw = 360.0, grow = 60.0, pulse = 0.3, every = 1.2},
	&"skiff": {model = "res://models/prey_skiff.glb", groups = 5, count = Vector2i(1, 2), size = 3.4, food = 0.6,
		walk = 8.0, flee = 20.0, fright = 220.0, idle = &"hover", move = &"hover", run = &"hover", move_speed = 0.0,
		run_speed = 0.0, style = &"hover", spread = 14.0, draw = 700.0, grow = 120.0, pulse = 0.2, every = 1.0},
	&"tripod": {model = "res://models/prey_tripod.glb", groups = 5, count = Vector2i(1, 2), size = 8.0, food = 1.0,
		walk = 2.4, flee = 4.5, fright = 140.0, idle = &"idle", move = &"walk", run = &"walk", move_speed = 2.4,
		run_speed = 2.4, style = &"walker", spread = 16.0, draw = 700.0, grow = 120.0, pulse = 0.6, every = 0.5},
	&"crawler": {model = "res://models/prey_crawler.glb", groups = 3, count = Vector2i(3, 3), size = 9.0, food = 2.0,
		walk = 4.0, flee = 7.0, fright = 200.0, idle = &"roll", move = &"roll", run = &"roll", move_speed = 4.0,
		run_speed = 4.0, style = &"train", spread = 21.0, draw = Desert.FOG_END, grow = 150.0, pulse = 1.0,
		every = 1.0},
	&"colossus": {model = "res://models/prey_colossus.glb", groups = 2, count = Vector2i(1, 1), size = 29.0,
		food = 6.0, walk = 1.7, flee = 2.6, fright = 90.0, idle = &"idle", move = &"walk", run = &"walk",
		move_speed = 1.7, run_speed = 1.7, style = &"giant", spread = 0.0, draw = Desert.FOG_END, grow = 150.0,
		pulse = 3.0, every = 2.5},
}
## Beyond this a drawn copy holds its pose (its clip stops): cheap, and too far to see a leg move.
const STILL_PAST := 450.0
## How deep a delver goes under (m).
const UNDER := 2.6

var desert: Desert
var player: Worm
var wild: WildWorms

## Every group: {kind, spec, home: Vector2, radius, w, p1, p2, members: Array[Dictionary], offset: Vector2,
## fleeing: float, beat: float}; members: {index, slot: Vector2, depth, items: Array[Item]}.
var groups: Array[Dictionary] = []
var _time := 0.0
var _shared := false
var _gone := {}
var _scenes := {}


## One drawn copy of a thing: what the swallow code sees.
class Item:
	extends Node3D
	var size := 1.0
	var food := 0.1
	var kind := &""
	var slot := []
	var uid := ""
	var held := false
	var prey: Prey
	var player: AnimationPlayer
	var clip := &""

	## The swallow has it: I stop moving it.
	func seize() -> void:
		held = true

	## The claim was refused: back to its route.
	func release() -> void:
		held = false

	## Eaten: gone (every copy) for a while.
	func swallowed() -> void:
		held = false
		prey.set_gone(slot[0], slot[1], Prey.GONE)


func _ready() -> void:
	process_priority = 1
	var parent := get_parent()
	if desert == null:
		desert = parent.get(&"desert")
	if player == null:
		player = parent.get(&"worm")
	if wild == null:
		wild = parent.get(&"wild")
	if desert == null or player == null:
		push_warning("Prey: no desert or worm; none made")
		set_process(false)
		return
	for kind: StringName in KINDS:
		var spec: Dictionary = KINDS[kind]
		if not ResourceLoader.exists(spec.model):
			push_warning("Prey: no model for %s" % kind)
			continue
		var scene: PackedScene = load(spec.model)
		_scenes[kind] = scene
		for k in spec.groups:
			_add_group(kind, spec)


func _add_group(kind: StringName, spec: Dictionary) -> void:
	var g := groups.size()
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED * 7919 + g * 104729
	var count := rng.randi_range(spec.count.x, spec.count.y)
	var radius := rng.randf_range(90.0, 220.0)
	var group := {kind = kind, spec = spec, home = _home(rng, radius),
		radius = radius, w = spec.walk / radius, p1 = rng.randf() * TAU, p2 = rng.randf() * TAU,
		offset = Vector2.ZERO, fleeing = 0.0, beat = rng.randf() * spec.every, members = []}
	for i in count:
		var slot := Vector2.ZERO
		if spec.style != &"train" and i > 0:
			slot = Vector2(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0)) * spec.spread
		group.members.append({index = i, slot = slot, depth = 0.0, items = [], phase = rng.randf() * 40.0})
	groups.append(group)


## The room clock (seconds), every frame, online.
func set_time(t: float) -> void:
	_time = t
	_shared = true


## That one is eaten: hidden (all its copies) for `seconds`, then back on its route.
func set_gone(group: int, index: int, seconds: float) -> void:
	_gone[Vector2i(group, index)] = _time + seconds


func is_gone(group: int, index: int) -> bool:
	return _gone.get(Vector2i(group, index), -1.0) > _time


## Where a group's route has it at time t, in the square's own metres (before any copy), and the way it is going.
func _route(group: Dictionary, t: float) -> Array:
	var w: float = group.w
	var r: float = group.radius
	var a: float = w * t + group.p1
	var b: float = 0.7 * w * t + group.p2
	var at: Vector2 = group.home + Vector2(sin(a), sin(b) * 0.8) * r
	var way := Vector2(cos(a) * w, 0.56 * cos(b) * w) * r
	return [at, way.normalized() if way.length() > 1e-5 else Vector2(0, 1)]


func _process(delta: float) -> void:
	if not _shared:
		_time += delta
	var head := player.head
	for g in groups.size():
		_update_group(g, groups[g], head, delta)


func _update_group(g: int, group: Dictionary, head: Vector3, delta: float) -> void:
	var spec: Dictionary = group.spec
	var route := _route(group, _time)
	var centre: Vector2 = route[0] + group.offset
	# the copy nearest the player, for fright and for the shakes
	var near := _nearest_copy(centre, head)
	var threat := _nearest_worm(Vector3(near.x, 0.0, near.y))
	if threat.distance < spec.fright:
		var away := Vector2(near.x - threat.at.x, near.y - threat.at.z)
		group.offset += away.normalized() * (spec.flee - spec.walk * 0.5) * delta
		group.fleeing = 3.0
	else:
		group.fleeing = maxf(group.fleeing - delta, 0.0)
		if group.fleeing == 0.0:
			# back towards its route, slowly (out of sight it will long since have got there)
			group.offset = group.offset.move_toward(Vector2.ZERO, spec.walk * 0.5 * delta)
	var speed: float = spec.flee if group.fleeing > 0.0 else spec.walk
	# the shakes in the sand
	group.beat -= delta
	if group.beat <= 0.0:
		group.beat += spec.every
		var at := Vector3(near.x, desert.height_at(near.x, near.y), near.y)
		if desert.has_method(&"pulse") and Vector2(at.x - head.x, at.z - head.z).length() < Desert.FOG_END:
			desert.call(&"pulse", at, spec.pulse * (1.0 if spec.style != &"herd" else group.members.size() * 0.3))
	for m: Dictionary in group.members:
		_update_member(g, group, m, route, speed, head, delta)


func _update_member(g: int, group: Dictionary, m: Dictionary, route: Array, speed: float, head: Vector3,
		delta: float) -> void:
	var spec: Dictionary = group.spec
	var kind: StringName = group.kind
	var pos: Vector2
	var way: Vector2
	if spec.style == &"train":
		# each car on the same route, later by its distance behind the first
		var r := _route(group, _time - m.index * spec.spread / spec.walk)
		pos = r[0] + group.offset
		way = r[1]
	else:
		way = route[1]
		var side := Vector2(-way.y, way.x)
		pos = route[0] + group.offset + way * m.slot.y + side * m.slot.x
		# a little wander of its own, so a herd doesn't move as one block
		var ph: float = _time * 0.4 + m.phase
		pos += Vector2(sin(ph), cos(ph * 1.3)) * spec.spread * 0.25
	# its true way and pace, from where it was a frame ago (the route and any running off together)
	if m.has(&"last") and delta > 0.0:
		var step: Vector2 = (pos - m.last) / delta
		if step.length() < 60.0:
			m.speed = lerpf(m.speed, step.length(), 1.0 - exp(-6.0 * delta))
			if step.length() > 0.3:
				m.way = (m.way as Vector2).slerp(step.normalized(), 1.0 - exp(-4.0 * delta)).normalized()
	m.last = pos
	way = m.way if m.has(&"way") else way
	if not m.has(&"way"):
		m.way = way
		m.speed = spec.walk
	speed = m.speed
	# a delver is under the sand some of the time, and goes under when frightened
	if spec.style == &"burrow":
		var under: bool = fmod(_time + m.phase, 40.0) > 25.0 or group.fleeing > 0.0
		m.depth = move_toward(m.depth, UNDER if under else 0.0, 1.6 * delta)
	var gone := is_gone(g, m.index)
	# drawn at its copy nearest the player, when within its kind's draw distance
	var want: Array[Vector3] = []
	if not gone and m.depth < UNDER - 0.05:
		pos = _nearest_copy(pos, head)
		var d := Vector2(pos.x - head.x, pos.y - head.z).length()
		if d < spec.draw:
			want.append(Vector3(pos.x, d, pos.y))
	var items: Array = m.items
	while items.size() < want.size():
		items.append(_make_item(g, kind, spec, m.index))
	for k in items.size():
		var item: Item = items[k]
		if k >= want.size():
			if item.visible:
				item.visible = false
				item.remove_from_group(&"edible")
				if item.player:
					item.player.pause()
			continue
		if item.held:
			continue
		var c: Vector3 = want[k]
		if not item.visible:
			item.visible = true
			item.add_to_group(&"edible")
		_place(item, spec, Vector2(c.x, c.z), way, m.depth)
		var grow := clampf((spec.draw - c.y) / spec.grow, 0.0, 1.0)
		item.scale = Vector3.ONE * maxf(grow, 0.001)
		_animate(item, spec, speed if spec.style != &"hover" else 0.0, c.y)


func _make_item(g: int, kind: StringName, spec: Dictionary, index: int) -> Item:
	var item := Item.new()
	item.kind = kind
	item.size = spec.size
	item.food = spec.food
	item.slot = [g, index]
	item.uid = "%s_%d_%d" % [kind, g, index]
	item.prey = self
	item.name = item.uid
	var model: Node3D = _scenes[kind].instantiate()
	item.add_child(model)
	item.player = model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if item.player:
		for lib_name in item.player.get_animation_library_list():
			var lib := item.player.get_animation_library(lib_name)
			for anim_name in lib.get_animation_list():
				lib.get_animation(anim_name).loop_mode = Animation.LOOP_LINEAR
	item.visible = false
	add_child(item)
	return item


## Stands it on the sand at `at`, facing `way`, leaning with the ground under a long one, `depth` under it.
func _place(item: Item, spec: Dictionary, at: Vector2, way: Vector2, depth: float) -> void:
	var y := desert.height_at(at.x, at.y)
	var fwd := Vector3(way.x, 0.0, way.y)
	if spec.style == &"train" or spec.style == &"giant" or spec.style == &"burrow":
		var half: float = 9.0 if spec.style == &"train" else (20.0 if spec.style == &"giant" else 3.0)
		var hf := desert.height_at(at.x + way.x * half, at.y + way.y * half)
		var hb := desert.height_at(at.x - way.x * half, at.y - way.y * half)
		fwd.y = (hf - hb) / (2.0 * half)
		y = (y + (hf + hb) * 0.5) * 0.5
	var basis := Basis.looking_at(fwd.normalized(), Vector3.UP)
	if spec.style == &"hover":
		# a skiff banks into its turns
		var turn := (item.basis.z.cross(-fwd.normalized())).y
		basis = basis * Basis(Vector3.BACK, clampf(turn * 30.0, -0.35, 0.35))
	item.global_transform = Transform3D(basis.orthonormalized(), Vector3(at.x, y - depth, at.y))


func _animate(item: Item, spec: Dictionary, speed: float, distance: float) -> void:
	var anim := item.player
	if anim == null:
		return
	if distance > STILL_PAST:
		if anim.is_playing():
			anim.pause()
		return
	var clip: StringName = spec.move
	var rate := 1.0
	if speed > spec.walk * 1.2 and spec.run != spec.move:
		clip = spec.run
		rate = speed / spec.run_speed if spec.run_speed > 0.0 else 1.0
	elif speed > 0.05:
		rate = speed / spec.move_speed if spec.move_speed > 0.0 else 1.0
	elif spec.idle != &"":
		clip = spec.idle
	if not anim.has_animation(clip):
		return
	if anim.current_animation != clip or not anim.is_playing():
		anim.play(clip, 0.25)
		# (copies and herd members out of step with each other)
		anim.seek(fmod(float(item.uid.hash() % 1000) * 0.0137, anim.current_animation_length), true)
	anim.speed_scale = rate


## Main moves the world back a whole square when the head leaves it (main._wrap). Everything here is placed from
## its route every frame, so only one being swallowed (held) needs moving with it.
func shift(by: Vector3) -> void:
	for group: Dictionary in groups:
		for m: Dictionary in group.members:
			for item: Item in m.items:
				if item.held:
					item.global_position += by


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
		for j in range(0, points.size(), 4):
			var d := Vector2(points[j].x - at.x, points[j].z - at.z).length() - skin
			if d < best_d:
				best_d = d
				best_at = points[j]
	return {distance = best_d, at = best_at}
