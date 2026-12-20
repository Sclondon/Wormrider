class_name Props
extends Node3D
## The harvesters and the flapping-wing kites (models by the art agent: `tools/build_harvester.py`,
## `tools/build_ornithopter.py`), a handful at a time round the player.
##
## Nothing here knows the models' sizes or bones by heart: feet, hose and hull height are read from each model, the
## clips by name (`WORK`, `FLAP`) or else the first clip, so the models can be rebuilt.
## - Harvesters: two at a time, put down 180-300 m ahead and to one side wherever the desert is dune sea or short
##   sand, walking forward at 4 m/s while their `work` stride plays (so the feet stay planted), taken away past 480 m.
##   The root sits on the sand under its middle (eased). The hose leaves a furrow (an ordinary sand trail: the
##   glow the concept had is not drawn on the sand, that would need a shader of its own).
## - Kites: four at a time, 15-40 m over the sand, flapping (`flap`), banking into their turns: two circle the
##   harvesters, two wander about ahead of the player. Their baskets are empty (a seated boy in each would be three more
##   skinned figures to draw and pose on a phone: left out).
## - Worms and harvesters (Claude's pick): a worm goes under the hull, between the legs; each leg turns a worm aside as
##   a rock does (`push`), and has a capsule collider that follows it.

const HARVESTER := "res://models/harvester.glb"
const KITE := "res://models/ornithopter.glb"
const HARVESTERS := 2
const KITES := 4
## The clips to loop (the first clip in the model is used if these are missing) and how fast a harvester walks while
## its clip plays, metres a second (set to match the clip so its feet stay planted).
const WORK := &"work"
const FLAP := &"flap"
const WALK := 4.0

var desert: Desert
var player: Worm

var _harvesters: Array[Dictionary] = []
var _kites: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()
var _clock := 0.0


func start() -> void:
	_rng.seed = 31
	var harvester_scene := _scene(HARVESTER)
	for k in (HARVESTERS if harvester_scene else 0):
		var node: Node3D = harvester_scene.instantiate()
		node.name = "Harvester%d" % k
		add_child(node)
		var skeleton := node.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
		# whatever its legs are: every bone named foot... is a foot, with a collider from its parent bone down to it;
		# the last bone named hose... is where the hose drinks
		var feet: Array[int] = []
		var hose := -1
		for bone in skeleton.get_bone_count():
			var bone_name := skeleton.get_bone_name(bone).to_lower()
			if bone_name.begins_with("foot"):
				feet.append(bone)
				_leg_collider(skeleton, bone)
			elif bone_name.begins_with("hose"):
				hose = bone
		var mesh := node.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
		var box := mesh.get_aabb()
		var h := {node = node, skeleton = skeleton, feet = feet, hose = hose,
				trail = StringName("hose_%d" % k), yaw = 0.0, under = box.position.y + box.size.y * 0.4}
		_loop(node, WORK)
		_harvesters.append(h)
		_place_harvester(h, k)
	var kite_scene := _scene(KITE)
	for k in (KITES if kite_scene else 0):
		var node: Node3D = kite_scene.instantiate()
		node.name = "Kite%d" % k
		add_child(node)
		var player_anim := _loop(node, FLAP)
		if player_anim:
			player_anim.seek(_rng.randf() * 1.2, true)
		var kite := {node = node, at = Vector3.ZERO, yaw = 0.0, bank = 0.0, height = _rng.randf_range(15.0, 40.0),
				circle = k < 2, centre = Vector3.ZERO, radius = _rng.randf_range(45.0, 80.0), angle = _rng.randf() * TAU,
				speed = _rng.randf_range(14.0, 19.0), wander = _rng.randf() * 50.0}
		_kites.append(kite)
		_place_kite(kite, k)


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
	if not anim.has_animation(clip):
		var names := anim.get_animation_list()
		if names.is_empty():
			return anim
		clip = names[0]
	anim.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	anim.play(clip)
	return anim


# A capsule on the bone above a foot, from it down to the foot, carried by that bone.
func _leg_collider(skeleton: Skeleton3D, foot: int) -> void:
	var bone := skeleton.get_bone_parent(foot)
	if bone < 0:
		return
	var along := skeleton.get_bone_global_rest(foot).origin - skeleton.get_bone_global_rest(bone).origin
	var hold := BoneAttachment3D.new()
	hold.bone_name = skeleton.get_bone_name(bone)
	skeleton.add_child(hold)
	var body := AnimatableBody3D.new()
	body.sync_to_physics = false
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 1.2
	capsule.height = along.length() + 2.4
	shape.shape = capsule
	# the capsule stands along Y; turn it to lie from the knee to the foot (in the bone's own frame)
	var rest := skeleton.get_bone_global_rest(bone)
	var local := rest.basis.inverse() * along
	shape.transform = Transform3D(Basis(Quaternion(Vector3.UP, local.normalized())), local * 0.5)
	body.add_child(shape)
	hold.add_child(body)


func _country_ok(x: float, z: float) -> bool:
	var b := desert.biome_at(x, z)
	return b == Desert.Biome.DUNE_SEA or b == Desert.Biome.SHORT


func _place_harvester(h: Dictionary, k: int) -> void:
	for tries in 40:
		var way := player.heading + (1.0 if (k + tries) % 2 == 0 else -1.0) * _rng.randf_range(0.3, 1.2)
		var far := _rng.randf_range(180.0, 300.0)
		var at := Vector2(player.head.x, player.head.z) + Vector2(-sin(way), -cos(way)) * far
		if _country_ok(at.x, at.y) or tries == 39:
			h.yaw = _rng.randf() * TAU
			var node: Node3D = h.node
			node.global_position = Vector3(at.x, desert.height_at(at.x, at.y), at.y)
			node.rotation = Vector3(0.0, h.yaw, 0.0)
			return


func _place_kite(kite: Dictionary, k: int) -> void:
	if kite.circle and not _harvesters.is_empty():
		kite.centre = (_harvesters[k % _harvesters.size()].node as Node3D).global_position
	else:
		var way := player.heading + _rng.randf_range(-0.8, 0.8)
		kite.centre = player.head + Vector3(-sin(way), 0.0, -cos(way)) * _rng.randf_range(120.0, 220.0)
	kite.at = kite.centre + Vector3(cos(kite.angle), 0.0, sin(kite.angle)) * kite.radius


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
		if Vector2(at.x, at.z).distance_to(me) > 480.0:
			_place_harvester(h, k)
			continue
		var forward := Vector3(-sin(h.yaw), 0.0, -cos(h.yaw))
		at += forward * WALK * delta
		at.y = lerpf(at.y, desert.height_at(at.x, at.z), 1.0 - exp(-1.5 * delta))
		node.global_position = at
		# the hose's furrow, where it reaches the sand
		var skeleton: Skeleton3D = h.skeleton
		var tip := skeleton.global_transform * skeleton.get_bone_global_pose(maxi(h.hose, 0)).origin
		var sand := desert.height_at(tip.x, tip.z)
		if h.hose >= 0 and tip.y - sand < 3.0 and desert.ground:
			desert.ground.trail(h.trail, Vector3(tip.x, sand, tip.z), 1.6, 0.05, 0.6)
	for k in _kites.size():
		var kite := _kites[k]
		var at: Vector3 = kite.at
		if Vector2(at.x, at.z).distance_to(me) > 500.0:
			_place_kite(kite, k)
			at = kite.at
		var turn := 0.0
		if kite.circle:
			if k < _harvesters.size() * 4:
				kite.centre = kite.centre.lerp((_harvesters[k % _harvesters.size()].node as Node3D).global_position, delta * 0.5)
			kite.angle += kite.speed / kite.radius * delta
			var goal: Vector3 = kite.centre + Vector3(cos(kite.angle), 0.0, sin(kite.angle)) * kite.radius
			var heading := atan2(-(goal.x - at.x), -(goal.z - at.z))
			turn = wrapf(heading - kite.yaw, -PI, PI)
		else:
			turn = sin(_clock * 0.13 + kite.wander) * 0.35
			# drift back towards the player when far
			var back := me - Vector2(at.x, at.z)
			if back.length() > 260.0:
				var home := atan2(-back.x, -back.y)
				turn = wrapf(home - kite.yaw, -PI, PI)
		var rate := clampf(turn, -0.5, 0.5)
		kite.yaw += rate * delta
		at += Vector3(-sin(kite.yaw), 0.0, -cos(kite.yaw)) * kite.speed * delta
		var floor_y: float = desert.height_at(at.x, at.z) + kite.height
		at.y = lerpf(at.y, floor_y, 1.0 - exp(-0.6 * delta)) if at.y > -1000.0 else floor_y
		kite.at = at
		kite.bank = lerpf(kite.bank, -rate * 0.9, 1.0 - exp(-2.0 * delta))
		var node: Node3D = kite.node
		node.global_transform = Transform3D(Basis(Vector3.UP, kite.yaw) * Basis(Vector3.FORWARD, kite.bank), at)


## Where a worm's head at `at`, `radius` wide, must go to be clear of the harvesters' legs.
func push(at: Vector3, radius: float) -> Vector3:
	for h in _harvesters:
		var skeleton: Skeleton3D = h.skeleton
		var node: Node3D = h.node
		if at.y > node.global_position.y + h.under:
			continue
		for foot: int in h.feet:
			var p := skeleton.global_transform * skeleton.get_bone_global_pose(foot).origin
			var d := Vector2(at.x - p.x, at.z - p.z)
			var reach := 1.8 + radius
			var far := d.length()
			if far < reach:
				var out := (d / far if far > 0.01 else Vector2.RIGHT) * (reach - far)
				at.x += out.x
				at.z += out.y
	return at


func shift(by: Vector3) -> void:
	for h in _harvesters:
		(h.node as Node3D).global_position += by
	for kite in _kites:
		kite.at += by
		kite.centre += by
