class_name Worm
extends Node3D
## The sand worm the player rides: models/worm.glb (tools/build_worm.py), one skinned mesh on 25 spine bones 2.5 m
## apart, laid every frame along the path its head has taken, so the whole 60 m body follows the head round every
## turn, over every dune and up through every breach.
##
## The head is steered (`steer` -1..1, `boost`), rides with its back out of the sand or (`diving`) just under it,
## and `breach()` throws it up out of the sand in an arc that the body follows through the air. Sand is thrown off
## its bow, a furrow is left behind it, and it lands with a ring of spray. The mouth (`gape`) opens in the air: the
## action keyed in Blender, held at a point of its length.
##
## Its bones have no parents, so each is set straight in the skeleton's space: for bone i, with its rest Rest_i and
## the frame F_i it had at rest (2.5 i m back along +Z, facing -Z), its pose is S^-1 * W_i * F_i^-1 * Rest_i, where
## W_i is the frame at that distance back along the path and S the skeleton's place in the world.

signal breached(at: Vector3)
signal landed(at: Vector3, speed: float)

const MODEL := "res://models/worm.glb"
const GAP := 2.5
const BONES := 25
const RADIUS := 3.0
## How far back along the path the rider stands (the fourth bone).
const RIDER_BACK := 7.5
## Path points are kept this far apart, metres.
const STEP := 0.5
## Speeds, metres a second.
const CRUISE := 19.0
const BOOST := 32.0
## How fast it turns at full lock, radians a second.
const TURN := 0.75
## Where its middle rides under the sand: with its back out, and diving (its back just under the sand).
const RIDE_DEPTH := -0.6 * RADIUS
const DIVE_DEPTH := -1.04 * RADIUS
## The breach: how fast it leaves the sand (more from a dive), gravity, and how long before the next.
const LEAP := 17.0
const LEAP_FROM_DIVE := 22.0
const GRAVITY := 16.0
const RECHARGE := 3.0

var desert: Desert
## What the player asks for, each frame.
var steer := 0.0
var boost := false
var diving := false
## Read by the rest of the game.
var head := Vector3.ZERO
var heading := 0.0
var speed := CRUISE
var airborne := false
## 0..1: how far the next breach has come back.
var breach_ready := 1.0
var gape := 0.0

var _climb := 0.0
var _bank := 0.0
var _points: Array[Vector3] = []
var _banks: Array[float] = []
var _skeleton: Skeleton3D
var _mesh: MeshInstance3D
var _player: AnimationPlayer
var _bind: Array[Transform3D] = []
var _bones: Array[int] = []
var _spray_clock := 0.0


func _ready() -> void:
	var model: Node3D = (load(MODEL) as PackedScene).instantiate()
	model.name = "Model"
	add_child(model)
	_skeleton = model.find_children("*", "Skeleton3D", true, false)[0]
	_mesh = model.find_children("*", "MeshInstance3D", true, false)[0]
	# it bends a long way from where it rests: never cull it by its rest's box
	_mesh.extra_cull_margin = 80.0
	_mesh.lod_bias = 64.0
	for i in BONES:
		var bone := _skeleton.find_bone("spine_%02d" % i)
		_bones.append(bone)
		var rest_frame := Transform3D(Basis(), Vector3(0.0, 0.0, GAP * i))
		_bind.append(rest_frame.affine_inverse() * _skeleton.get_bone_global_rest(bone))
	var players := model.find_children("*", "AnimationPlayer", true, false)
	if players.size() > 0:
		_player = players[0]
		_keep_lip_tracks()


## Lays it straight behind `at`, facing `yaw`, riding at its usual depth.
func settle(at: Vector2, yaw: float) -> void:
	heading = yaw
	var forward := Vector3(-sin(yaw), 0.0, -cos(yaw))
	_points.clear()
	_banks.clear()
	var count := int((GAP * BONES + 10.0) / STEP)
	for k in count:
		var back := (count - 1 - k) * STEP
		var p := Vector3(at.x, 0.0, at.y) - forward * back
		p.y = desert.smooth_height(p.x, p.z, 3.0) + RIDE_DEPTH
		_points.append(p)
		_banks.append(0.0)
	head = _points[-1]
	_climb = 0.0
	_pose()


## Up out of the sand, if it has come back since the last.
func breach() -> void:
	if airborne or breach_ready < 1.0:
		return
	airborne = true
	breach_ready = 0.0
	_climb = LEAP_FROM_DIVE if diving else LEAP
	var ground := desert.height_at(head.x, head.z)
	desert.ground.spray.ring(Vector3(head.x, ground, head.z), 9.0, 60, desert.ground.spray_colour, 0.35)
	breached.emit(head)


## Moves everything it remembers by `by` (Main does, when the head wraps round the repeating square).
func shift(by: Vector3) -> void:
	for k in _points.size():
		_points[k] += by
	head += by


func forward() -> Vector3:
	return Vector3(-sin(heading), 0.0, -cos(heading))


## The frame the rider stands in: on top of its back, 7.5 m behind the head, -Z the way it goes.
func rider_frame() -> Transform3D:
	var frame := frame_at(RIDER_BACK)
	return frame.translated_local(Vector3(0.0, RADIUS * 0.97, 0.0))


func _process(delta: float) -> void:
	if desert == null or _points.is_empty():
		return
	delta = minf(delta, 0.05)
	heading -= steer * TURN * delta * (0.6 if airborne else 1.0)
	speed = move_toward(speed, BOOST if boost else CRUISE, (14.0 if boost else 8.0) * delta)
	_bank = lerpf(_bank, -steer * 0.22 * speed / CRUISE, 1.0 - exp(-3.0 * delta))
	var step := forward() * speed * delta
	head.x += step.x
	head.z += step.z
	var depth := DIVE_DEPTH if diving else RIDE_DEPTH
	var target := desert.smooth_height(head.x, head.z, 3.0) + depth
	if airborne:
		_climb -= GRAVITY * delta
		head.y += _climb * delta
		if _climb < 0.0 and head.y <= target:
			airborne = false
			var ground := desert.height_at(head.x, head.z)
			desert.ground.spray.ring(Vector3(head.x, ground, head.z), 11.0, 90, desert.ground.spray_colour, 0.4)
			landed.emit(head, -_climb)
	else:
		# a spring to the sand's height, stiff enough to ride over a dune, damped so it never bounces
		var pull := 9.0 * (target - head.y) - 6.0 * _climb
		_climb += pull * delta
		head.y += _climb * delta
		breach_ready = minf(breach_ready + delta / RECHARGE, 1.0)
	gape = move_toward(gape, 1.0 if airborne else 0.0, delta * (2.2 if airborne else 1.2))
	# the path
	if _points[-1].distance_to(head) >= STEP:
		_points.append(head)
		_banks.append(_bank)
		var keep := int((GAP * BONES + 12.0) / STEP)
		while _points.size() > keep:
			_points.pop_front()
			_banks.pop_front()
	_pose()
	_sand(delta)


## The frame at `back` metres back along the path from the head: origin on the path, -Z towards the head.
func frame_at(back: float) -> Transform3D:
	var p := _along(back)
	var ahead := _along(maxf(back - 1.0, 0.0))
	var behind := _along(back + 1.0)
	var f := (ahead - behind)
	if f.length_squared() < 1e-6:
		f = forward()
	f = f.normalized()
	var z := -f
	var x := Vector3.UP.cross(z)
	if x.length_squared() < 1e-6:
		x = Vector3.RIGHT
	x = x.normalized()
	var y := z.cross(x)
	var basis := Basis(x, y, z).rotated(f, _bank_along(back))
	return Transform3D(basis.orthonormalized(), p)


## The point `back` metres back along the path (the head is 0).
func _along(back: float) -> Vector3:
	var left := back
	var here := head
	var k := _points.size() - 1
	while k >= 0:
		var there := _points[k]
		var gap := here.distance_to(there)
		if gap >= left and gap > 1e-5:
			return here.lerp(there, left / gap)
		left -= gap
		here = there
		k -= 1
	return here


func _bank_along(back: float) -> float:
	var k := clampi(_banks.size() - 1 - int(back / STEP), 0, _banks.size() - 1)
	return _banks[k] if back > 0.5 else _bank


func _pose() -> void:
	global_position = head
	var to_skeleton := _skeleton.global_transform.affine_inverse()
	for i in BONES:
		var pose := to_skeleton * frame_at(GAP * i) * _bind[i]
		_skeleton.set_bone_pose_position(_bones[i], pose.origin)
		_skeleton.set_bone_pose_rotation(_bones[i], pose.basis.get_rotation_quaternion())
		_skeleton.set_bone_pose_scale(_bones[i], Vector3.ONE)
	if _player:
		_player.seek(gape * _player.current_animation_length, true)


func _sand(delta: float) -> void:
	var ground := desert.ground
	if ground == null or not ground.is_built():
		return
	var head_sand := desert.height_at(head.x, head.z)
	var buried := head_sand - head.y           # how far the head's middle is under the sand
	_spray_clock -= delta
	if not airborne and buried > -RADIUS * 0.6 and _spray_clock <= 0.0:
		_spray_clock = 0.06
		var f := forward()
		var right := Vector3(-f.z, 0.0, f.x)
		var lift := 3.0 + speed * 0.18
		for side: float in [-1.0, 1.0]:
			var at := head + right * side * RADIUS * 0.95 + f * 1.0
			at.y = desert.height_at(at.x, at.z) + 0.1
			var throw := right * side * (2.5 + speed * 0.12) + Vector3.UP * lift + f * speed * 0.35
			ground.spray.kick(at, throw, 9 if boost else 6, 0.6, ground.spray_colour, 0.3)
	# the furrow: pressed where the body leaves the sand behind, and along the bow when it is under
	var tail := _along(GAP * (BONES - 1))
	var tail_sand := desert.height_at(tail.x, tail.z)
	if tail_sand - tail.y > -RADIUS * 0.8:
		ground.trail(&"worm_tail", Vector3(tail.x, tail_sand, tail.z), 1.4, 0.06, 0.6)
	if not airborne and buried > -RADIUS * 0.8:
		ground.trail(&"worm_head", Vector3(head.x, head_sand, head.z), 2.2, 0.06, 1.0)


## The opening of the mouth is the only thing the clip should move: any spine keys the exporter wrote are dropped,
## since the spine is laid along the path in code.
func _keep_lip_tracks() -> void:
	var names := _player.get_animation_list()
	if names.is_empty():
		_player = null
		return
	var clip := _player.get_animation(names[0])
	for t in range(clip.get_track_count() - 1, -1, -1):
		if not String(clip.track_get_path(t)).contains("lip_"):
			clip.remove_track(t)
	_player.play(names[0])
	_player.pause()
	_player.seek(0.0, true)
