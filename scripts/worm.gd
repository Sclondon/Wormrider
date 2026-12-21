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
## It has swallowed something (main.swallowed): what kind (&"worm", &"harvester", &"person", or a prey kind).
signal ate(kind: StringName)

## What steers it, one frame at a time: the same for the player (touch, keys, pad), a bot (WormBot) and the network.
## `dive` is held (true: stay under); `breach` is a one-off ask, cleared when the worm takes it.
class Brain:
	extends RefCounted
	var steer := 0.0
	var boost := false
	var dive := false
	var breach := false

const MODEL := "res://models/worm.glb"
const GAP := 0.625
const BONES := 97
const RADIUS := 3.0
## How far back along the path the rider stands (the seventh bone; at size 1).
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
## Diving takes it fully under (the user, 2026-12-20: "When you go underground you should go into \"worm sense\"
## mode"): its middle 1.7 radii down, so the back and the head plates are under the sand.
const DIVE_DEPTH := -1.7 * RADIUS
## The largest it grows (the server's number too), and how fast it grows towards a new size (size a second).
const MAX_SIZE := 14.0
const GROW := 0.5
## The breach: how fast it leaves the sand (more from a dive), gravity, and how long before the next.
const LEAP := 17.0
const LEAP_FROM_DIVE := 22.0
const GRAVITY := 16.0
const RECHARGE := 3.0

var desert: Desert
## What it is asked to do (see Brain): read each frame unless `puppet`.
var brain := Brain.new()
## Moved from outside (a copy of another player's worm, set by the network): it does not steer, sink or breach by
## itself; whoever drives it sets head, heading, speed, airborne and diving each frame, and the body, the mouth and the
## sand follow.
var puppet := false
## Swallowed: hidden and still until it is put down again (settle).
var eaten := false
## As something edible (group `edible`): its kind, and what the network names it by (the worm itself).
var kind := &"worm"
var target: Node:
	get:
		return self
## Its stable id among edible things (the network sets meta net_id; else its node name).
var uid: String:
	get:
		return "worm:" + str(get_meta(&"net_id")) if has_meta(&"net_id") else "worm:" + String(name)
## What it is worth eaten: the server's growth by area (0.5 x size squared).
var food: float:
	get:
		return 0.5 * size * size
## Above 0: something it can eat is just ahead, so the mouth opens (Main sets it).
var bite := 0.0
## What it was asked, last frame (read by the rest of the game).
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
## Above 0 while it swallows something: the mouth is held wide open. Props sets it.
var maw := 0.0

var _climb := 0.0
## Where its middle rides under the sand now: eased between the riding and diving depths.
var _depth := RIDE_DEPTH
## How big it is (1: the ridden worm; wild ones are smaller). Set before it is added.
var size := 1.0
var _size_goal := -1.0
## Whether anyone is close enough to see its bones bend every frame (wild worms far off are posed less often).
var pose_every := 1
var _frame := 0
var _head_trail: StringName
var _tail_trail: StringName
## How far the head is over its riding height (0 on the sand).
var _head_lift := 0.0
## Where each spine bone's middle is in the world this frame (head first): for the camera to keep clear of.
var centres := PackedVector3Array()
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
	add_to_group(&"edible")
	add_to_group(&"worms")
	_size_goal = size
	scale = Vector3.ONE * size
	speed = cruise()
	_head_trail = StringName("worm_head_%d" % get_instance_id())
	_tail_trail = StringName("worm_tail_%d" % get_instance_id())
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
	eaten = false
	visible = true
	airborne = false
	brain.breach = false
	heading = yaw
	var forward := Vector3(-sin(yaw), 0.0, -cos(yaw))
	_points.clear()
	_banks.clear()
	var count := int((GAP * size * BONES + 10.0) / _step())
	for k in count:
		var back := (count - 1 - k) * _step()
		_points.append(Vector3(at.x, 0.0, at.y) - forward * back)
		_banks.append(0.0)
	_depth = RIDE_DEPTH * size
	head = _points[-1]
	head.y = _sand_y(head.x, head.z) + _depth
	_climb = 0.0
	_head_lift = 0.0
	_pose()


## Up out of the sand, if it has come back since the last.
func breach() -> void:
	if airborne or breach_ready < 1.0:
		return
	airborne = true
	breach_ready = 0.0
	_climb = (LEAP_FROM_DIVE if diving else LEAP) * sqrt(size)
	# a breach from a dive comes up out of it
	diving = false
	brain.dive = false
	breached.emit(head)


## Straight down to its diving depth (a wild worm put down where it could be seen).
func submerge() -> void:
	diving = true
	brain.dive = true
	_depth = DIVE_DEPTH * size


## Moves everything it remembers by `by` (Main does, when the head wraps round the repeating square).
## Its skins: 0 the plain one (the model's), 1 dusk, 2 pale (the picture swapped on a copy of the material).
const SKINS := ["", "res://models/worm_skin_dusk.png", "res://models/worm_skin_pale.png"]


func dress(skin: int) -> void:
	var path: String = SKINS[posmod(skin, SKINS.size())]
	if path == "" or _mesh == null:
		return
	var base := _mesh.get_active_material(0) as BaseMaterial3D
	if base == null:
		return
	var mine := base.duplicate() as BaseMaterial3D
	mine.albedo_texture = load(path)
	_mesh.set_surface_override_material(0, mine)


## Grows (or shrinks) to `s` (clamped 1..MAX_SIZE): smoothly at GROW a second, or at once with `now`. Everything
## measured off `size` (length, girth, speeds, camera, spray, wake) follows it live.
func set_size(s: float, now := false) -> void:
	_size_goal = clampf(s, 1.0, MAX_SIZE)
	if now:
		_apply_size(_size_goal)


## How wide a thing may be (metres) to go down its open mouth whole: the throat measured at size 4 was 20.6 m.
func throat() -> float:
	return 5.15 * size


## How wide it is, eaten (metres): what another worm's throat must take. Set so a worm needs 1.2 times another's
## size to swallow it (the server's rule).
func girth() -> float:
	return 5.15 * 1.2 * size


## Swallowed by `by`: it vanishes (the arena or WildWorms puts it down again later).
func swallowed(_by: Node = null) -> void:
	eaten = true
	visible = false
	airborne = false
	centres.clear()


func _apply_size(s: float) -> void:
	size = s
	scale = Vector3.ONE * size
	# a longer body needs more path behind it: lay it on straight back from the oldest point
	var need := GAP * size * BONES + 12.0
	var have := 0.0
	for k in range(_points.size() - 1, 0, -1):
		have += Vector2(_points[k].x - _points[k - 1].x, _points[k].z - _points[k - 1].z).length()
	if _points.size() >= 2 and have < need:
		var a := _points[0]
		var dir := Vector2(a.x - _points[1].x, a.z - _points[1].z)
		dir = dir.normalized() if dir.length() > 1e-4 else Vector2(-forward().x, -forward().z)
		var gap := _step()
		while have < need:
			a = Vector3(a.x + dir.x * gap, 0.0, a.z + dir.y * gap)
			_points.push_front(a)
			_banks.push_front(0.0)
			have += gap


func shift(by: Vector3) -> void:
	for k in _points.size():
		_points[k] += by
	head += by


## Its cruising and boosting speeds: a bigger worm is faster (with the square root of its size, so it still feels
## quick for its length without running away from everything).
func cruise() -> float:
	return CRUISE * sqrt(size)


func boost_speed() -> float:
	return BOOST * sqrt(size)


## How far apart the points of its path are: a bigger worm keeps them as far apart for its size.
func _step() -> float:
	return STEP * size


## Where its middle rides under the sand just now (eased between riding and diving).
func riding_depth() -> float:
	return _depth


func forward() -> Vector3:
	return Vector3(-sin(heading), 0.0, -cos(heading))


## The frame the rider stands in: on top of its back, 7.5 m behind the head, -Z the way it goes.
func rider_frame() -> Transform3D:
	var frame := frame_at(RIDER_BACK * size)
	return frame.translated_local(Vector3(0.0, RADIUS * size * 0.97, 0.0))


func _process(delta: float) -> void:
	if desert == null or _points.is_empty() or eaten:
		return
	delta = minf(delta, 0.05)
	if _size_goal > 0.0 and not is_equal_approx(size, _size_goal):
		_apply_size(move_toward(size, _size_goal, GROW * delta))
	bite = maxf(bite - delta, 0.0)
	if puppet:
		_follow(delta)
		return
	steer = brain.steer
	boost = brain.boost
	diving = brain.dive
	if brain.breach:
		brain.breach = false
		breach()
	heading -= steer * TURN * delta * (0.6 if airborne else 1.0)
	speed = move_toward(speed, boost_speed() if boost else cruise(), (14.0 if boost else 8.0) * sqrt(size) * delta)
	_bank = lerpf(_bank, -steer * 0.22 * speed / cruise(), 1.0 - exp(-3.0 * delta))
	var step := forward() * speed * delta
	head.x += step.x
	head.z += step.z
	# rock turns it aside: out to the rock's foot, and its way bent along it
	if desert.rocks:
		var clear := desert.rocks.push(head, RADIUS * 0.9 * size)
		if desert.props:
			clear = desert.props.push(clear, RADIUS * 0.9 * size)
		var out := Vector2(clear.x - head.x, clear.z - head.z)
		if out.length() > 0.001:
			var n := out.normalized()
			var f := Vector2(forward().x, forward().z)
			if f.dot(n) < 0.0:
				f = (f - n * f.dot(n)).normalized()
				heading = atan2(-f.x, -f.y)
			head.x = clear.x
			head.z = clear.z
	# the storm wall at the world's edge turns it back (the user's bounded arena, 2026-12-20; how: Claude's pick):
	# within 220 m of it the head is turned towards the middle, harder the nearer; it never gets past it
	# (retired while the world repeats: Desert.PERIOD > 0)
	var out := Vector2(head.x, head.z)
	var reach := Desert.EDGE - 220.0
	if Desert.PERIOD <= 0.0 and out.length() > reach:
		var inward := atan2(out.x, out.y)          # (heading such that forward() points to the middle)
		var press := clampf((out.length() - reach) / 200.0, 0.0, 1.0)
		heading = lerp_angle(heading, inward, press * 1.6 * delta)
		if out.length() > Desert.EDGE - 20.0:
			out = out.normalized() * (Desert.EDGE - 20.0)
			head.x = out.x
			head.z = out.y
	# the whole body goes down (or up) together, over about a second
	_depth = move_toward(_depth, (DIVE_DEPTH if diving else RIDE_DEPTH) * size, RADIUS * size * 1.4 * delta)
	var target := _sand_y(head.x, head.z) + _depth
	if airborne:
		_climb -= GRAVITY * delta
		head.y += _climb * delta
		if _climb < 0.0 and head.y <= target:
			airborne = false
			head.y = target
			landed.emit(head, -_climb)
			_climb = 0.0
	else:
		# on the sand: exactly at its height here (no spring, so it never floats over a trough or cuts a crest)
		head.y = target
		breach_ready = minf(breach_ready + delta / RECHARGE, 1.0)
	_after_move(delta, target)


## A puppet's frame: its head was put where it is from outside; lay the body after it.
func _follow(delta: float) -> void:
	_depth = move_toward(_depth, (DIVE_DEPTH if diving else RIDE_DEPTH) * size, RADIUS * size * 1.4 * delta)
	var target := _sand_y(head.x, head.z) + _depth
	if not airborne:
		head.y = target
	_after_move(delta, target)


func _after_move(delta: float, target: float) -> void:
	_head_lift = maxf(head.y - target, 0.0) if airborne else 0.0
	if not puppet:
		# (a puppet's mouth is set from outside, with its head)
		var open := 1.0 if airborne else (0.75 if bite > 0.0 else 0.0)
		gape = move_toward(gape, open, delta * (2.2 if open > gape else 1.2))
	# the path: where the head went over the ground (x, z), and in y how far it was over its riding height then
	# (0 all the time it is on the sand; the breach's arc while it is in the air)
	var last := _points[-1]
	if Vector2(last.x - head.x, last.z - head.z).length() >= _step():
		_points.append(Vector3(head.x, _head_lift, head.z))
		_banks.append(_bank)
		# keep as much path as the body is long (by length: after a growth the older points are closer together)
		var need := GAP * size * BONES + 12.0
		if _points.size() > int(need / _step()) + 2:
			var have := 0.0
			var k := _points.size() - 1
			while k > 0 and have < need:
				have += Vector2(_points[k].x - _points[k - 1].x, _points[k].z - _points[k - 1].z).length()
				k -= 1
			for drop in k:
				_points.pop_front()
				_banks.pop_front()
	_frame += 1
	if pose_every <= 1 or _frame % pose_every == 0:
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


## The point `back` metres back along the path (the head is 0), measured over the ground: there, the sand's height
## under it plus the riding depth, plus whatever lift the head had when it went over that spot (a breach's arc).
func _along(back: float) -> Vector3:
	var p := _along_flat(back)
	return Vector3(p.x, _sand_y(p.x, p.z) + _depth + p.y, p.z)


## The same, with y as the lift above the riding height.
func _along_flat(back: float) -> Vector3:
	var here := Vector3(head.x, _head_lift, head.z)
	var left := back
	var k := _points.size() - 1
	while k >= 0:
		var there := _points[k]
		var gap := Vector2(there.x - here.x, there.z - here.z).length()
		if gap >= left and gap > 1e-5:
			return here.lerp(there, left / gap)
		left -= gap
		here = there
		k -= 1
	return here


## The sand's height for the worm's body: the ground at (x, z), a little rounded over the worm's own width so its
## back does not kink on a ripple.
func _sand_y(x: float, z: float) -> float:
	return desert.smooth_height(x, z, 1.2)


## Whether bone `i` is up in a breach's arc.
func bone_in_air(i: int) -> bool:
	return _along_flat(GAP * size * i).y > 0.05


func _bank_along(back: float) -> float:
	var k := clampi(_banks.size() - 1 - int(back / _step()), 0, _banks.size() - 1)
	return _banks[k] if back > 0.5 else _bank


# (2026-12-20 performance pass: the path is walked once for all the bones, one rounded sand height each, the way
# along each bone from its neighbours; it was three walks from the head and eighteen heights a bone, 2.7 ms a worm)
func _pose() -> void:
	global_position = head
	var to_skeleton := _skeleton.global_transform.affine_inverse()
	centres.resize(BONES)
	var gap := GAP * size
	# every bone's place, the path walked once from the head
	var here := Vector3(head.x, _head_lift, head.z)
	var k := _points.size() - 1
	var walked := 0.0
	for i in BONES:
		var want := gap * i
		var at := here
		while k >= 0:
			var there := _points[k]
			var step := Vector2(there.x - here.x, there.z - here.z).length()
			if walked + step >= want and step > 1e-5:
				at = here.lerp(there, (want - walked) / step)
				break
			walked += step
			here = there
			at = here
			k -= 1
		centres[i] = Vector3(at.x, _sand_y(at.x, at.z) + _depth + at.y, at.z)
	for i in BONES:
		var f := centres[maxi(i - 1, 0)] - centres[mini(i + 1, BONES - 1)]
		if f.length_squared() < 1e-6:
			f = forward()
		f = f.normalized()
		var z := -f
		var x := Vector3.UP.cross(z)
		if x.length_squared() < 1e-6:
			x = Vector3.RIGHT
		x = x.normalized()
		var basis := Basis(x, z.cross(x), z).rotated(f, _bank_along(gap * i))
		var frame := Transform3D(basis.orthonormalized(), centres[i])
		var pose := to_skeleton * frame * _bind[i]
		_skeleton.set_bone_pose_position(_bones[i], pose.origin)
		_skeleton.set_bone_pose_rotation(_bones[i], pose.basis.get_rotation_quaternion())
		_skeleton.set_bone_pose_scale(_bones[i], Vector3.ONE)
	if _player:
		# the clip opens over its first half and shuts over its second; hold it at how open it is
		_player.seek(maxf(gape, minf(maw * 3.0, 1.0)) * 0.5 * _player.current_animation_length, true)


func _sand(delta: float) -> void:
	var ground := desert.ground
	if ground == null or not ground.is_built():
		return
	var head_sand := desert.height_at(head.x, head.z)
	var buried := head_sand - head.y           # how far the head's middle is under the sand
	# (the spray, the wake and the churned sand: Wake)
	# the furrow: pressed where the body leaves the sand behind, and along the bow when it is under
	var tail := centres[BONES - 1] if centres.size() == BONES else _along(GAP * size * (BONES - 1))
	var tail_sand := desert.height_at(tail.x, tail.z)
	if tail_sand - tail.y > -RADIUS * size * 0.8:
		ground.trail(_tail_trail, Vector3(tail.x, tail_sand, tail.z), 1.4 * size, 0.06, 0.6)
	if not airborne and buried > -RADIUS * size * 0.8:
		ground.trail(_head_trail, Vector3(head.x, head_sand, head.z), 2.2 * size, 0.06, 1.0)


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
