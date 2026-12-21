class_name People
extends Node3D
## People in desert suits about the dunes (the user, 2026-12-20: "there should be people in suits running about the
## desert and stuff"): a few small groups at a time round the player, wandering, standing about, jogging, and running
## away when a worm comes near. Each is GameCommon's boy in the suit (models/suited.glb, tools/build_suited.py) on a
## Figure, played from his own walk and run baked into clips (anims/suited.res, tools/bake_people.gd) by BakedMotion,
## not posed live. Standing on the sand by Desert.height_at (the sand here has no collider); footprints are pressed
## into the sand by hand (SandGround.mark) near the player.
##
## In main.gd, after the props:  add_child(People.new())
## It finds the desert, the player's worm and the wild worms on its parent (`desert`, `worm`, `wild`), and follows
## the wrap of the square by itself (the player's head jumping a whole square).

const MODEL := "res://models/suited.glb"
## How many groups at a time, and how many in a group.
const GROUPS := 3
const IN_GROUP := Vector2i(3, 5)
## Their size: the boy is 1.25 m; grown people.
const SIZE := 1.35
## Metres a second (as the boy's: the clips were baked at these): a walk, a run; a jog between.
const WALK := 1.4
const RUN := 4.2
const JOG := 2.6
const FLEE := 5.0
## Where a group is put down: this far from the player's head, ahead or to the side; taken away past GONE.
const NEAR := Vector2(Desert.FOG_END * 0.6, Desert.FOG_END * 0.95)
const GONE := Desert.FOG_END + 100.0
## A worm's body nearer than this (beyond its skin) sends a group running.
const FRIGHT := 140.0
## Footprints only this near the player's head (the dented patch is round the rider).
const PRINTS_WITHIN := 70.0

var desert: Desert
var player: Worm
var wild: WildWorms

var _groups: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()
var _last_head := Vector3.INF
var _model: PackedScene


## The boy's rig as it is, with the one property GameCommon's BakedMotion and bake_motion.gd ask every rig for
## (RaccoonRig's `always_on_fours`, which plain CharacterRig lacks: reading it there is a script error).
class SuitRig:
	extends CharacterRig
	var always_on_fours := false


## A person: a Figure that stands on the sand by its heights, not by physics (there is no collider to stand on).
class Walker:
	extends Figure
	var desert: Desert
	## Read by BakedMotion: on the ground (it never leaves it).
	var air_time := 0.0
	## Where it wants to go, as a velocity (m/s).
	var wish := Vector3.ZERO
	var _step_clock := 0.0
	var _left := false

	func _new_rig() -> CharacterRig:
		var made := SuitRig.new()
		made.baked = true
		return made

	func _physics_process(delta: float) -> void:
		var current := Vector3(velocity.x, 0.0, velocity.z).move_toward(wish, acceleration * delta)
		velocity = current
		var at := global_position + current * delta
		at.y = desert.height_at(at.x, at.z)
		global_position = at
		_prev_pos = _curr_pos
		_curr_pos = at

	## Moves it by a whole square of the world with nothing jumping.
	func shift(by: Vector3) -> void:
		global_position += by
		_prev_pos += by
		_curr_pos += by
		visual_position += by

	## A footfall now and then, pressed into the sand (one a half stride: about 1.4 steps a second walking, 2.8
	## running, as the baked strides go).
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
	var parent := get_parent()
	if desert == null:
		desert = parent.get(&"desert")
	if player == null:
		player = parent.get(&"worm")
	if wild == null:
		wild = parent.get(&"wild")
	_rng.seed = 47
	_model = load(MODEL) if ResourceLoader.exists(MODEL) else null
	if _model == null or desert == null or player == null:
		push_warning("People: no model, desert or worm; none made")
		set_process(false)
		return
	for k in GROUPS:
		var group := {members = [], centre = Vector3.ZERO, heading = 0.0, mode = "walk", clock = 0.0, slots = []}
		var count := _rng.randi_range(IN_GROUP.x, IN_GROUP.y)
		for i in count:
			var person := Walker.new()
			person.name = "Person%d_%d" % [k, i]
			person.model = _model
			person.size = SIZE
			person.cel_shaded = false
			person.dusty = false
			person.walk_speed = WALK * SIZE
			person.run_speed = RUN * SIZE
			person.acceleration = 6.0
			person.desert = desert
			add_child(person)
			group.members.append(person)
			group.slots.append(Vector3(_rng.randf_range(-3.0, 3.0), 0.0, _rng.randf_range(-3.0, 3.0)) +
					Vector3(float(i % 3) - 1.0, 0.0, float(i / 3)) * 2.2)
		_groups.append(group)
		_put_down(group, k)
	_last_head = player.head


## Puts a group down somewhere ahead of or beside the player, a fresh way to go.
func _put_down(group: Dictionary, k := -1) -> void:
	var fwd := player.forward()
	var ahead := atan2(fwd.x, fwd.z)
	var angle := ahead + _rng.randf_range(-1.3, 1.3)
	if k >= 0:
		angle = ahead + (float(k) - (GROUPS - 1) * 0.5) * 0.9
	var reach := _rng.randf_range(NEAR.x, NEAR.y)
	var centre := player.head + Vector3(sin(angle), 0.0, cos(angle)) * reach
	centre.y = desert.height_at(centre.x, centre.z)
	group.centre = centre
	group.heading = _rng.randf() * TAU
	group.mode = "walk"
	group.clock = _rng.randf_range(6.0, 14.0)
	for i in group.members.size():
		var person: Walker = group.members[i]
		var at: Vector3 = centre + group.slots[i]
		at.y = desert.height_at(at.x, at.z)
		person.place(at, group.heading)
		person.wish = Vector3.ZERO


func _process(delta: float) -> void:
	_follow_wrap()
	var head := player.head
	for group in _groups:
		var centre: Vector3 = group.centre
		if Vector2(centre.x - head.x, centre.z - head.z).length() > GONE:
			_put_down(group)
			continue
		_think(group, delta)
		var speed := _speed_of(group.mode)
		var dir := Vector3(sin(group.heading), 0.0, cos(group.heading))
		group.centre = centre + dir * speed * delta
		for i in group.members.size():
			var person: Walker = group.members[i]
			# (each keeps its place in the group: the group's pace, and a pull back to its slot)
			var slot: Vector3 = group.centre + Basis(Vector3.UP, group.heading) * (group.slots[i] as Vector3)
			var off := slot - person.global_position
			off.y = 0.0
			var wish := dir * speed + off.limit_length(3.0) * 0.8
			person.wish = wish.limit_length(maxf(speed * 1.25, 0.0)) if speed > 0.0 else (off * 0.6 if off.length() > 1.5 else Vector3.ZERO)
			if person.global_position.distance_to(head) < PRINTS_WITHIN:
				person.prints(delta)


func _speed_of(mode: String) -> float:
	match mode:
		"walk":
			return WALK * SIZE
		"jog":
			return JOG * SIZE
		"flee":
			return FLEE * SIZE
	return 0.0


## What a group does next: wander, stand about, jog now and then; run from any worm near it.
func _think(group: Dictionary, delta: float) -> void:
	var threat := _nearest_worm(group.centre)
	if threat.distance < FRIGHT:
		var away: Vector3 = group.centre - threat.at
		away.y = 0.0
		if away.length() > 0.1:
			var want := atan2(away.x, away.z)
			# (not straight away: a little to one side, as people scatter)
			want += 0.35 * sin(float(group.members.size()) * 1.7)
			group.heading = lerp_angle(group.heading, want, 1.0 - exp(-4.0 * delta))
		group.mode = "flee"
		group.clock = _rng.randf_range(4.0, 7.0)
		return
	group.clock -= delta
	if group.clock > 0.0:
		if group.mode != "stand":
			group.heading += _rng.randf_range(-0.25, 0.25) * delta
		return
	var roll := _rng.randf()
	if group.mode == "flee":
		group.mode = "stand"
		group.clock = _rng.randf_range(3.0, 6.0)
	elif roll < 0.55:
		group.mode = "walk"
		group.heading += _rng.randf_range(-1.2, 1.2)
		group.clock = _rng.randf_range(8.0, 16.0)
	elif roll < 0.8:
		group.mode = "stand"
		group.clock = _rng.randf_range(4.0, 9.0)
	else:
		group.mode = "jog"
		group.heading += _rng.randf_range(-0.8, 0.8)
		group.clock = _rng.randf_range(5.0, 9.0)


## The nearest point of any worm's body to `at`, beyond its skin.
func _nearest_worm(at: Vector3) -> Dictionary:
	var best := {distance = INF, at = Vector3.ZERO}
	var worms: Array = [player]
	if wild:
		worms.append_array(wild.worms)
	for worm: Worm in worms:
		if not is_instance_valid(worm):
			continue
		var skin := Worm.RADIUS * worm.size
		var points := worm.centres
		for j in range(0, points.size(), 3):
			var d := Vector2(points[j].x - at.x, points[j].z - at.z).length() - skin
			if d < best.distance:
				best = {distance = d, at = points[j]}
	return best


## The world goes back a whole square when the player's head leaves it (main.gd's _wrap): go with it.
func _follow_wrap() -> void:
	var head := player.head
	if _last_head != Vector3.INF:
		var jump := head - _last_head
		var by := Vector3(roundf(jump.x / Desert.SIDE) * Desert.SIDE, 0.0, roundf(jump.z / Desert.SIDE) * Desert.SIDE)
		if by != Vector3.ZERO:
			for group in _groups:
				group.centre += by
				for person: Walker in group.members:
					person.shift(by)
	_last_head = head
