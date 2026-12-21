class_name Props
extends Node3D
## The harvesters and the flyers (models by the art agent: `tools/build_harvester.py`, `tools/build_ornithopter.py`;
## second designs, 2026-12-20: austere far-future ceramic), a handful at a time round the player.
##
## - Harvesters: two at a time, each a ceramic halo (76 m across as drawn, half the model) on four tusk legs with a
##   core on a stem from the sand. Put down 300-450 m off, ahead and to one side, wherever the desert is dune sea or
##   short sand (so a thing that size never appears close by); taken away past 700 m. They walk forward at `WALK` m/s while `walk` plays
##   (that speed keeps the feet planted), stopping now and then to stand and `work`. The root sits on the sand under
##   the middle (eased). The stem's foot leaves a furrow (an ordinary sand trail; nothing glows on the sand).
## - Flyers: four at a time, 15-40 m over the sand, their blades rippling (`flap`), banking into their turns: two
##   circle the harvesters outside their legs, two wander about ahead of the player.
## - Worms and harvesters (Claude's pick): a worm goes under the halo, between the legs; each leg and the stem turn a
##   worm aside as a rock does (`push`), and each leg has a capsule collider carried by its lower bone.
## Legs are found by name (bones ending `_lower`), the hull height from the mesh, clips by name or else the first clip.

const HARVESTER := "res://models/harvester.glb"
const FLYER := "res://models/ornithopter.glb"
const HARVESTERS := 2
const FLYERS := 4
const WALK_CLIP := &"walk"
const WORK_CLIP := &"work"
const FLAP := &"flap"
## The harvester is drawn small enough to be swallowed whole (the user, 2026-12-20: "the harvesters are supposed to
## small enough to swallow"). Measured on the worm at size 4: the throat inside the open plates is about 20.6 m
## across, the ring of plate tips about 41 m. At 0.12 the halo is 18.2 m across and 12.4 m tall, so it goes down the
## throat with a metre each side. The node is scaled, so its rig and clips stay as built; everything measured off the
## model below is in the model's own metres and scaled with it.
const SCALE := 0.12
## Metres a second while `walk` plays: what keeps its feet planted (the art agent's 2 m/s, scaled with the model).
const WALK := 2.0 * SCALE
## A lower leg, from its bone down to the foot, and how thick it is (the art agent's numbers, model metres).
const LEG_LONG := 52.5
const LEG_RADIUS := 1.25
## How wide the core's stem is where it stands in the sand (model metres).
const STEM_RADIUS := 3.0
## How far off a harvester is put down (out in the haze, so it walks in out of it), and how far off it is taken away
## (gone in the haze).
const NEAR := Vector2(Desert.FOG_END + 80.0, Desert.FOG_END + 300.0)
const GONE := Desert.FOG_END + 450.0
## The swallow (the user, 2026-12-20: "We need to be able to swallow the harvesters"; how, Claude's pick): the
## player's worm coming up under a harvester (breaching within `SWALLOW_REACH` m of its middle) or diving under its
## middle takes it. A set piece of `SWALLOW_TIME` s: the mouth held wide, its plates swelling; the harvester tips,
## shrinks and is dragged down into the sand at the mouth; a big ring of sand at the start and as it goes under; a
## short shake. Then it is gone, and another is put down far off `BACK_AFTER` s later. No score, no words.
const SWALLOW_REACH := 30.0
const SWALLOW_TIME := 2.6
const BACK_AFTER := 25.0

## A harvester as something to eat (the group `edible`): the model hangs under it, scaled.
class Hull:
	extends Node3D
	## How wide it is going down a throat (the halo, 152 m in the model, drawn at SCALE), and what it is worth
	## (the server's growth by area).
	var size := 152.0 * SCALE
	var food := 1.5
	var kind := &"harvester"
	var slot := 0
	var uid: String:
		get:
			return "harvester:%d" % slot
	var props: Props

	## Only from under it: a worm breaching or diving (it stands over the sand on its legs).
	func can_take(by: Node) -> bool:
		var h: Dictionary = props._harvesters[slot]
		return (by.airborne or by.diving) and h.swallowed < 0.0 and h.gone <= 0.0

	## How near its middle a worm's mouth must come: its legs are wide apart.
	func reach() -> float:
		return SWALLOW_REACH

	## (the edible contract: it is held still while a claim is out, and let go if refused; nothing to do here)
	func seize() -> void:
		pass

	func release() -> void:
		pass

	func swallowed(by: Node = null) -> void:
		props.take(slot, by)


var desert: Desert
var player: Worm
## The room's clock (the network sets it each frame with set_time): harvesters then walk fixed rounds by it, the
## same for every player. Below 0: offline, put down round the player as before.
var room_time := -1.0

var _harvesters: Array[Dictionary] = []
var _flyers: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()
var _clock := 0.0
## The camera, to shake when something is swallowed (Main sets it).
var camera: ChaseCamera


func start() -> void:
	_rng.seed = 31
	var harvester_scene := _scene(HARVESTER)
	for k in (HARVESTERS if harvester_scene else 0):
		var node := Hull.new()
		node.name = "Harvester%d" % k
		node.slot = k
		node.props = self
		node.add_to_group(&"edible")
		add_child(node)
		var model: Node3D = harvester_scene.instantiate()
		model.name = "Model"
		model.scale = Vector3.ONE * SCALE
		node.add_child(model)
		var skeleton := node.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
		# its lower legs, each with a collider
		var feet: Array[int] = []
		for bone in skeleton.get_bone_count():
			if skeleton.get_bone_name(bone).to_lower().ends_with("_lower"):
				feet.append(bone)
				_leg_collider(skeleton, bone)
		var mesh := node.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
		var box := mesh.get_aabb()
		var h := {node = node, eater = null, skeleton = skeleton, feet = feet, anim = _loop(node, WALK_CLIP), walking = true,
				trail = StringName("stem_%d" % k), yaw = 0.0, swallowed = -1.0, gone = 0.0, under = (box.position.y + box.size.y * 0.4) * SCALE,
				clock = _rng.randf() * 30.0}
		_harvesters.append(h)
		_place_harvester(h, k)
	var flyer_scene := _scene(FLYER)
	for k in (FLYERS if flyer_scene else 0):
		var node: Node3D = flyer_scene.instantiate()
		node.name = "Flyer%d" % k
		add_child(node)
		var anim := _loop(node, FLAP)
		if anim and anim.current_animation != "":
			anim.seek(_rng.randf() * anim.current_animation_length, true)
		var flyer := {node = node, at = Vector3.ZERO, yaw = 0.0, bank = 0.0, height = _rng.randf_range(15.0, 40.0),
				circle = k < 2, centre = Vector3.ZERO, radius = _rng.randf_range(60.0, 90.0) if k < 2 else 80.0,
				angle = _rng.randf() * TAU, speed = _rng.randf_range(14.0, 19.0), wander = _rng.randf() * 50.0}
		_flyers.append(flyer)
		_place_flyer(flyer, k)


# A model, or null (and a warning) if it can't be loaded: the game goes on without it.
func _scene(path: String) -> PackedScene:
	if not ResourceLoader.exists(path):
		push_warning("no " + path)
		return null
	return load(path) as PackedScene


func _loop(node: Node, clip: StringName) -> AnimationPlayer:
	var players := node.find_children("*", "AnimationPlayer", true, false)
	if players.is_empty():
		return null
	var anim := players[0] as AnimationPlayer
	_play(anim, clip)
	return anim


func _play(anim: AnimationPlayer, clip: StringName) -> void:
	if anim == null:
		return
	if not anim.has_animation(clip):
		var names := anim.get_animation_list()
		if names.is_empty():
			return
		clip = names[0]
	anim.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	anim.play(clip, 0.5)


# A capsule along a lower leg, from its bone down LEG_LONG to the foot, carried by the bone (its +Y runs down the leg).
func _leg_collider(skeleton: Skeleton3D, bone: int) -> void:
	var hold := BoneAttachment3D.new()
	hold.bone_name = skeleton.get_bone_name(bone)
	skeleton.add_child(hold)
	var body := AnimatableBody3D.new()
	body.sync_to_physics = false
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = LEG_RADIUS
	capsule.height = LEG_LONG
	shape.shape = capsule
	shape.position = Vector3(0.0, LEG_LONG * 0.5, 0.0)
	body.add_child(shape)
	hold.add_child(body)


# Where a lower leg meets the sand: its bone, LEG_LONG on down its +Y.
func _foot(skeleton: Skeleton3D, bone: int) -> Vector3:
	var pose := skeleton.global_transform * skeleton.get_bone_global_pose(bone)
	# (the bone's +Y carries the node's scale, so this is in the world's metres)
	return pose.origin + pose.basis.y * LEG_LONG


func _country_ok(x: float, z: float) -> bool:
	var b := desert.biome_at(x, z)
	return b == Desert.Biome.DUNE_SEA or b == Desert.Biome.SHORT


func _place_harvester(h: Dictionary, k: int) -> void:
	for tries in 40:
		var way := player.heading + (1.0 if (k + tries) % 2 == 0 else -1.0) * _rng.randf_range(0.3, 1.2)
		var far := _rng.randf_range(NEAR.x, NEAR.y)
		var at := Vector2(player.head.x, player.head.z) + Vector2(-sin(way), -cos(way)) * far
		if _country_ok(at.x, at.y) or tries == 39:
			h.yaw = _rng.randf() * TAU
			var node: Node3D = h.node
			node.global_position = Vector3(at.x, desert.height_at(at.x, at.y), at.y)
			node.rotation = Vector3(0.0, h.yaw, 0.0)
			return


func _place_flyer(flyer: Dictionary, k: int) -> void:
	if flyer.circle and not _harvesters.is_empty():
		flyer.centre = (_harvesters[k % _harvesters.size()].node as Node3D).global_position
	else:
		var way := player.heading + _rng.randf_range(-0.8, 0.8)
		flyer.centre = player.head + Vector3(-sin(way), 0.0, -cos(way)) * _rng.randf_range(Desert.FOG_END + 50.0, Desert.FOG_END + 200.0)
	flyer.at = flyer.centre + Vector3(cos(flyer.angle), 0.0, sin(flyer.angle)) * flyer.radius


func _process(delta: float) -> void:
	if player == null:
		return
	delta = minf(delta, 0.05)
	_clock += delta
	var me := Vector2(player.head.x, player.head.z)
	for k in _harvesters.size():
		var h := _harvesters[k]
		var node: Node3D = h.node
		var at := node.global_position
		if h.gone > 0.0:
			# swallowed: back, far off, after a while
			h.gone -= delta
			if h.gone <= 0.0:
				node.visible = true
				node.rotation = Vector3.ZERO
				_place_harvester(h, k)
			continue
		if h.swallowed >= 0.0:
			_swallowing(h, delta)
			continue
		if room_time >= 0.0:
			_on_round(h, k)
			continue
		if Vector2(at.x, at.z).distance_to(me) > GONE:
			_place_harvester(h, k)
			continue
		# walk 40 s, then stand and work 12 s
		h.clock += delta
		var walking: bool = fmod(h.clock, 52.0) < 40.0
		if walking != h.walking:
			h.walking = walking
			_play(h.anim, WALK_CLIP if walking else WORK_CLIP)
		if walking:
			at += Vector3(-sin(h.yaw), 0.0, -cos(h.yaw)) * WALK * delta
		_stamp(h, delta)
		# it sags into sand a worm has churned (liquefied), and comes up again as the sand settles
		var sag := desert.liquefied(at.x, at.z) * 3.0
		at.y = lerpf(at.y, desert.height_at(at.x, at.z) - sag, 1.0 - exp(-1.5 * delta))
		node.global_position = at
		# the stem's furrow, where it stands in the sand
		if desert.ground:
			desert.ground.trail(h.trail, Vector3(at.x, desert.height_at(at.x, at.z), at.z), STEM_RADIUS * SCALE, 0.05, 0.6)
	for k in _flyers.size():
		var flyer := _flyers[k]
		var at: Vector3 = flyer.at
		if Vector2(at.x, at.z).distance_to(me) > Desert.FOG_END + 450.0:
			_place_flyer(flyer, k)
			at = flyer.at
		var turn := 0.0
		if flyer.circle and not _harvesters.is_empty():
			flyer.centre = flyer.centre.lerp((_harvesters[k % _harvesters.size()].node as Node3D).global_position, delta * 0.5)
			flyer.angle += flyer.speed / flyer.radius * delta
			var goal: Vector3 = flyer.centre + Vector3(cos(flyer.angle), 0.0, sin(flyer.angle)) * flyer.radius
			var heading := atan2(-(goal.x - at.x), -(goal.z - at.z))
			turn = wrapf(heading - flyer.yaw, -PI, PI)
		else:
			turn = sin(_clock * 0.13 + flyer.wander) * 0.35
			# drift back towards the player when far
			var back := me - Vector2(at.x, at.z)
			if back.length() > 260.0:
				var home := atan2(-back.x, -back.y)
				turn = wrapf(home - flyer.yaw, -PI, PI)
		var rate := clampf(turn, -0.5, 0.5)
		flyer.yaw += rate * delta
		at += Vector3(-sin(flyer.yaw), 0.0, -cos(flyer.yaw)) * flyer.speed * delta
		var floor_y: float = desert.height_at(at.x, at.z) + flyer.height
		at.y = lerpf(at.y, floor_y, 1.0 - exp(-0.6 * delta))
		flyer.at = at
		flyer.bank = lerpf(flyer.bank, -rate * 0.9, 1.0 - exp(-2.0 * delta))
		var fnode: Node3D = flyer.node
		fnode.global_transform = Transform3D(Basis(Vector3.UP, flyer.yaw) * Basis(Vector3.FORWARD, flyer.bank), at)


## Harvester `slot` is swallowed by `eater` (main.swallowed calls it, through the harvester's swallowed()): the
## set piece, then gone BACK_AFTER s.
func take(slot: int, eater: Node) -> void:
	if slot < 0 or slot >= _harvesters.size():
		return
	var h := _harvesters[slot]
	if h.gone > 0.0 or h.swallowed >= 0.0:
		return
	h.eater = eater if eater is Worm else player
	_swallow(h)


## The room's clock, seconds (the network, every frame): harvesters walk fixed rounds by it.
func set_time(t: float) -> void:
	room_time = t


## Harvester `slot` was eaten before we joined: gone for `seconds` more.
func set_gone(slot: int, seconds: float) -> void:
	if slot < 0 or slot >= _harvesters.size():
		return
	var h := _harvesters[slot]
	h.swallowed = -1.0
	h.gone = seconds
	(h.node as Node3D).visible = false


## Online: slot k walks a fixed round in the repeating square by the room clock: a circle 150 m across round its
## home, a lap in about half an hour at the walking pace, working (standing) 12 s in every 52 as offline. Drawn at the copy of the square
## nearest the player. (Until the world's size is settled, a harvester 384 m off jumps to the far copy: open.)
func _on_round(h: Dictionary, k: int) -> void:
	var homes := [Vector2(300.0, -250.0), Vector2(-500.0, 300.0), Vector2(700.0, 400.0)]
	var home: Vector2 = homes[k % homes.size()]
	var t := room_time + k * 300.0
	var lap := 160.0
	# distance walked: WALK m/s while walking (40 s of each 52)
	var walked: float = (floor(t / 52.0) * 40.0 + minf(fmod(t, 52.0), 40.0)) * WALK
	var angle: float = walked / lap
	var at2 := home + Vector2(cos(angle), sin(angle)) * lap
	var me := Vector2(player.head.x, player.head.z)
	if Desert.PERIOD > 0.0:
		at2.x = me.x + wrapf(at2.x - me.x, -Desert.PERIOD * 0.5, Desert.PERIOD * 0.5)
		at2.y = me.y + wrapf(at2.y - me.y, -Desert.PERIOD * 0.5, Desert.PERIOD * 0.5)
	h.yaw = -angle
	var walking: bool = fmod(t, 52.0) < 40.0
	if walking != h.walking:
		h.walking = walking
		_play(h.anim, WALK_CLIP if walking else WORK_CLIP)
	var node: Node3D = h.node
	var y := desert.height_at(at2.x, at2.y)
	node.global_position = Vector3(at2.x, lerpf(node.global_position.y, y, 0.1) if node.global_position.distance_to(Vector3(at2.x, y, at2.y)) < 20.0 else y, at2.y)
	node.rotation = Vector3(0.0, h.yaw, 0.0)
	if walking:
		_stamp(h, 1.0 / 60.0)


# Worm sense: a harvester's stride is a slow thump in the sand, a foot at a time.
func _stamp(h: Dictionary, delta: float) -> void:
	h.stamp = h.get(&"stamp", 0.0) - delta
	if h.stamp > 0.0 or h.feet.is_empty():
		return
	h.stamp = 1.4
	h.foot = (int(h.get(&"foot", 0)) + 1) % h.feet.size()
	desert.pulse(_foot(h.skeleton, h.feet[h.foot]), 1.0)


func _swallow(h: Dictionary) -> void:
	if h.eater == null:
		h.eater = player
	h.swallowed = 0.0
	h.from = (h.node as Node3D).global_position
	var ground := desert.ground
	if ground:
		ground.spray.ring(h.from, 34.0, 300, ground.spray_colour, 1.8)
	if camera and h.eater == player:
		camera.shake(3.0)
	# its flyers leave it
	for flyer in _flyers:
		if flyer.circle and (flyer.centre as Vector3).distance_to(h.from) < 200.0:
			flyer.circle = false


# The set piece, a frame of it.
func _swallowing(h: Dictionary, delta: float) -> void:
	h.swallowed += delta
	var t: float = clampf(h.swallowed / SWALLOW_TIME, 0.0, 1.0)
	var node: Node3D = h.node
	var eater: Worm = h.eater if is_instance_valid(h.eater) else player
	# the mouth wide open the whole time, closing at the very end
	eater.maw = 1.0 if t < 0.9 else (1.0 - t) / 0.1
	# whole and its own size: drawn to the open mouth feet first, turned to line up with the throat, then down the
	# throat inside the body (its halo fits the throat with room: see SCALE)
	var dir := (eater.head - eater.frame_at(6.0).origin).normalized()
	var mouth := eater.head + dir * Worm.RADIUS * eater.size * 1.1
	var at: Vector3
	var line := smoothstep(0.0, 0.45, t)
	if t < 0.45:
		at = (h.from as Vector3).lerp(mouth, line)
	else:
		at = mouth.lerp(eater.head - dir * Worm.RADIUS * eater.size * 4.0, smoothstep(0.45, 1.0, t))
	node.global_position = at
	var upright := Basis(Vector3.UP, h.yaw)
	var down_throat := Basis(Quaternion(Vector3.UP, dir)) * upright
	node.global_basis = Basis(upright.get_rotation_quaternion().slerp(down_throat.get_rotation_quaternion(), line))
	var ground := desert.ground
	if ground:
		var under := Vector3(eater.head.x, desert.height_at(eater.head.x, eater.head.z), eater.head.z)
		ground.spray.kick(under, Vector3.UP * 14.0, 14, 3.0, ground.spray_colour, 1.0)
	if t >= 1.0:
		if ground:
			ground.spray.ring(Vector3(at.x, desert.height_at(at.x, at.z), at.z), 26.0, 220, ground.spray_colour, 1.6)
		if camera and eater == player:
			camera.shake(1.6)
		eater.maw = 0.0
		node.visible = false
		h.swallowed = -1.0
		h.gone = BACK_AFTER
		h.eater = null


## Where a worm's head at `at`, `radius` wide, must go to be clear of the harvesters' legs and stems.
func push(at: Vector3, radius: float) -> Vector3:
	for h in _harvesters:
		if h.gone > 0.0 or h.swallowed >= 0.0:
			continue
		var skeleton: Skeleton3D = h.skeleton
		var node: Node3D = h.node
		if at.y > node.global_position.y + h.under:
			continue
		var posts: Array[Vector3] = [Vector3(node.global_position.x, node.global_position.z, STEM_RADIUS * SCALE)]
		for foot: int in h.feet:
			var p := _foot(skeleton, foot)
			posts.append(Vector3(p.x, p.z, LEG_RADIUS * 1.6 * SCALE))
		for post in posts:
			var d := Vector2(at.x - post.x, at.z - post.y)
			var reach := post.z + radius
			var far := d.length()
			if far < reach:
				var out := (d / far if far > 0.01 else Vector2.RIGHT) * (reach - far)
				at.x += out.x
				at.z += out.y
	return at


## Where each harvester's feet are (for tests): one Array of Vector3 per harvester.
func feet() -> Array:
	var all := []
	for h in _harvesters:
		var these := []
		for foot: int in h.feet:
			these.append(_foot(h.skeleton, foot))
		all.append(these)
	return all


func shift(by: Vector3) -> void:
	for h in _harvesters:
		(h.node as Node3D).global_position += by
	for flyer in _flyers:
		flyer.at += by
		flyer.centre += by
