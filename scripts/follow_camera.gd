class_name FollowCamera
extends Camera3D
## The game camera, in one of two modes.
##
## SIDE: a fixed-angle side view, as in Inside. It leads the player slightly
## and ignores the vertical bounce of a jump; nothing needs steering.
##
## ORBIT: a third-person camera for open areas. Drag (the upper right of the
## screen, the right mouse button, or a right stick) turns it; left alone it
## drifts round behind the way he is going, and it pulls in rather than pass
## through a wall.
##
## ORBIT with `indoors` set is the same camera under a roof (a tomb that is
## walked through): it looks for room before it settles for coming close. See `_apply_indoors`.
##
## ORBIT with `close` above 0 eases in to a close over-the-shoulder view (inside
## a house, an alley: Gulp sets it from what it finds round him, scripts/indoor_view.gd):
## lower, nearer, off to one shoulder, swapping to the other by itself when that
## one is against a wall (`swap_shoulder` for a button). A sphere is swept out to
## the shoulder and back from it, so no part of the near picture is in a wall.
## README, "Decision: the close shoulder view". See `_apply_close`.

enum Mode { SIDE, ORBIT }

@export var target: Player
@export var mode := Mode.SIDE

@export_group("Side")
## Camera position relative to the point it is watching.
@export var offset := Vector3(0.0, 1.7, 11.0)
@export var look_height := 0.85
## How far ahead of a running player the camera looks, in metres.
@export var look_ahead := 1.3
@export var follow_speed := 5.0
@export var vertical_speed := 3.0
## While airborne the camera only moves vertically beyond this distance.
@export var vertical_dead_zone := 0.9
## How much of the player's movement towards or away from the camera is followed.
@export_range(0.0, 1.0) var depth_follow := 0.5

@export_group("Orbit")
@export var distance := 6.0
@export var orbit_fov := 55.0
## Radians turned per pixel dragged, and per second at full stick.
@export var drag_sensitivity := 0.006
## The stick and the mouse do not turn it while this is set (a game using the stick for something else, as
## Gloaming's crew swarm).
var look_locked := false
@export var stick_speed := 2.4
@export var pitch_limits := Vector2(-0.25, 1.2)
## How quickly it drifts round behind him when left alone, 0 for never.
@export var settle_speed := 0.9
## Under a roof: where the view it is asked for is shut off by a roof or a
## wall, it comes down flatter behind him before it comes in closer, watches
## him lower where he is bent double, and keeps the whole of what it sees
## (not only its middle) this side of the stone.
@export var indoors := false
## What it looks straight past: things too thin to be worth coming in for (a pillar).
var looks_past: Array[RID] = []
## Aiming over his right shoulder, 0..1 (set by whatever aims: Gloaming's
## ItemUser), how far back of it (times his size), and how narrow it looks.
var shoulder := 0.0
var shoulder_distance := 1.35
var shoulder_fov := 42.0
var _shoulder_was := 0.0

## The close shoulder view (indoors, tight places): how far into it, 0..1, as asked (it eases there over
## `close_ease` seconds, smoothly at both ends); how far back of the shoulder (m), how high over his feet the
## shoulder is watched from (m), how far out to the side (m), its field of view, the share of the orbit's tilt kept
## (lower: it looks along more than down), and how long the ease in or out takes (s).
var close := 0.0
var close_distance := 1.7
var close_height := 1.4
var close_side := 0.5
var close_fov := 58.0
var close_tilt := 0.55
var close_ease := 0.7
## Which shoulder the player wants it over: 1 the right, -1 the left (`swap_shoulder`). With `auto_side` it goes to the
## other one by itself while that one is up against a wall, and back once there is room.
var shoulder_side := 1.0
var auto_side := true
## Set when the game uses the close view under roofs: `indoors` then only says so (the game reads it to ask for the
## close view), and the orbit's own way under a roof (`_apply_indoors`) is not used.
var close_for_indoors := false
## How long a swap takes (s), and the ball swept to find room (m: wider than the near plane's corners).
var side_ease := 0.35
var close_probe := 0.2
## How far over and under the shoulder it also looks back from (m).
const BACK_SPREAD := 0.55
## Where it is now: how far into the close view (0..1, eased) and which shoulder (-1..1, eased).
var close_now := 0.0
var side_now := 1.0
var _close_lin := 0.0
var _side_pick := 1.0
var _side_hold := 0.0
var _side_lock := 0.0
var _lock_at := Vector3.INF
var _probe: SphereShape3D

var _focus := Vector3.ZERO
var _ahead := Vector3.ZERO
var _lane_z := 0.0
var _yaw := -PI * 0.5 + 0.6
var _pitch := 0.4
var _reach := 6.0
## Indoors: the tilt it has settled for, and how high over his feet it watches.
var _tilt := 0.4
var _watch := 0.9
var _since_look := 10.0
var _swing := false
var _touch: TouchControls


func _ready() -> void:
	# Run after the player has updated its visual position for this frame.
	process_priority = 100
	_add_stick_actions()
	Gamepad.ensure(get_tree())
	if mode == Mode.ORBIT:
		fov = orbit_fov
		_reach = distance
	if target:
		_lane_z = target.global_position.z
		target.respawned.connect(snap)
		snap()
	_find_touch.call_deferred()


func _find_touch() -> void:
	_touch = get_tree().get_first_node_in_group(&"touch_controls") as TouchControls
	if _touch:
		_touch.look_enabled = mode == Mode.ORBIT
		if not _touch.look_reset.is_connected(look_behind):
			_touch.look_reset.connect(look_behind)


## Brings an orbiting camera round behind him, the way he is facing (two quick
## taps where the camera is turned do this).
func look_behind() -> void:
	_swing = true
	_since_look = 0.0


func snap() -> void:
	_focus = target.global_position
	_ahead = Vector3.ZERO
	if indoors:
		_tilt = _pitch
		_reach = distance
	_side_pick = shoulder_side
	side_now = shoulder_side
	_apply()


## The other shoulder (a button): the close view swaps over and stays there, even against a wall (brought in, not
## through it), until he has moved a metre or 4 s have passed; then a wall on that side swaps it back by itself.
func swap_shoulder() -> void:
	shoulder_side = -1.0 if _side_pick > 0.0 else 1.0
	_side_pick = shoulder_side
	_side_hold = 0.0
	_side_lock = 4.0
	_lock_at = target.global_position if target else Vector3.INF


## Moves the camera and the point it follows back by `by` at once: a game with a floating origin calls this
## when it re-centres the world (MontereyBay's WorldOrigin, 2026-11-21).
func shift_origin(by: Vector3) -> void:
	_focus -= by
	_lane_z -= by.z
	global_position -= by
	reset_physics_interpolation()


## Turns an orbiting camera to look the way `along` goes, from behind him.
func look_along(along: Vector3) -> void:
	_yaw = atan2(-along.x, -along.z)
	_since_look = 10.0


func _unhandled_input(event: InputEvent) -> void:
	if mode == Mode.ORBIT and event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_RIGHT and not look_locked:
		_turn(event.relative * drag_sensitivity)
	elif mode == Mode.ORBIT and Gamepad.pressed(event, &"pad_r3"):
		# (the right stick pressed in: round behind him, as two taps of a finger)
		look_behind()


func _process(delta: float) -> void:
	if target == null:
		return
	if mode == Mode.ORBIT:
		_orbit(delta)
	else:
		_follow_side(delta)
	_apply()
	if mode == Mode.ORBIT and (shoulder > 0.0 or _shoulder_was > 0.0):
		_over_shoulder()
	_shoulder_was = shoulder


## Aiming (a bow, a clawshot): in close over his right shoulder, looking where
## the orbit looks, narrower, as far as `shoulder` (0..1) says.
func _over_shoulder() -> void:
	var size: float = target.get(&"size") if &"size" in target else 1.0
	var right := Vector3(cos(_yaw), 0.0, -sin(_yaw))
	var away := Vector3(sin(_yaw) * cos(_pitch), sin(_pitch), cos(_yaw) * cos(_pitch))
	# (looking up, it goes further out to the side and in closer, or his back fills the view)
	var up := clampf(-_pitch, 0.0, 1.0)
	var pivot := target.visual_position + Vector3.UP * 1.18 * size + right * (0.3 + 0.3 * up) * size
	var back := shoulder_distance * size * (1.0 - 0.4 * up)
	var hit := get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(pivot, pivot + away * (back + 0.2), 1))
	if not hit.is_empty():
		back = maxf(pivot.distance_to(hit.position) - 0.2, 0.3)
	var near := Transform3D(Basis.looking_at(-away, Vector3.UP), pivot + away * back)
	var blend := smoothstep(0.0, 1.0, shoulder)
	global_transform = Transform3D(global_basis.orthonormalized().slerp(near.basis, blend), global_position.lerp(near.origin, blend))
	fov = lerpf(orbit_fov, shoulder_fov, blend)


func _follow_side(delta: float) -> void:
	var player := target.visual_position
	var flat := Vector3(target.velocity.x, 0.0, target.velocity.z)
	_ahead = _ahead.lerp(flat / maxf(target.run_speed, 0.01) * look_ahead, 1.0 - exp(-1.6 * delta))

	var blend := 1.0 - exp(-follow_speed * delta)
	_focus.x = lerpf(_focus.x, player.x + _ahead.x, blend)
	_focus.z = lerpf(_focus.z, _lane_z + (player.z - _lane_z) * depth_follow, blend)

	var rise := player.y - _focus.y
	if target.is_on_floor():
		_focus.y = lerpf(_focus.y, player.y, 1.0 - exp(-vertical_speed * delta))
	elif absf(rise) > vertical_dead_zone:
		_focus.y = lerpf(_focus.y, player.y - signf(rise) * vertical_dead_zone, blend)


func _orbit(delta: float) -> void:
	if _touch:
		_turn(_touch.take_look() * drag_sensitivity)
	var stick := Input.get_vector(&"look_left", &"look_right", &"look_up", &"look_down")
	# (not while input is blocked: see Player.input_blocked. GameCommon: Outside has Loading.busy)
	if stick.length_squared() > 0.0 and not Player.input_blocked and not look_locked:
		# (pushed a little it turns slowly, to aim it; all the way, at its full speed. How fast that is, and
		# which way up and down go, are his to choose: Settings.look_speed, Settings.look_invert)
		stick *= stick.length()
		if Settings.look_invert:
			stick.y = -stick.y
		_turn(stick * stick_speed * Settings.look_speed * delta)
	_since_look += delta
	if _swing:
		var behind_him := target.facing_yaw + PI
		_yaw = lerp_angle(_yaw, behind_him, 1.0 - exp(-9.0 * delta))
		_pitch = lerpf(_pitch, 0.4, 1.0 - exp(-9.0 * delta))
		if absf(angle_difference(_yaw, behind_him)) < 0.03:
			_swing = false

	# Left alone while he is on the move, drift round behind him. (Not on a rope:
	# there he goes back and forth, and the stick means what it meant when he
	# took hold only for as long as the camera stays where it was.)
	var flat := Vector3(target.velocity.x, 0.0, target.velocity.z)
	if settle_speed > 0.0 and _since_look > 1.5 and flat.length() > 1.0 and target.state != Player.State.ROPE:
		var behind := atan2(-flat.x, -flat.z)
		_yaw = lerp_angle(_yaw, behind, 1.0 - exp(-settle_speed * delta))

	var player := target.visual_position
	_focus = _focus.lerp(player, 1.0 - exp(-10.0 * delta))


func _turn(by: Vector2) -> void:
	if by == Vector2.ZERO:
		return
	_swing = false
	_yaw -= by.x
	_pitch = clampf(_pitch + by.y, pitch_limits.x, pitch_limits.y)
	_since_look = 0.0


func _apply() -> void:
	if mode == Mode.SIDE:
		global_position = _focus + offset
		look_at(_focus + Vector3.UP * look_height)
		return
	if close > 0.0 or _close_lin > 0.0:
		_apply_close()
		return
	if indoors and not close_for_indoors:
		_apply_indoors()
		return
	var watch := _focus + Vector3.UP * 0.9
	var away := Vector3(sin(_yaw) * cos(_pitch), sin(_pitch), cos(_yaw) * cos(_pitch))
	# Come in close rather than sit behind a wall.
	var wanted := distance
	var hit := get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(watch, watch + away * (distance + 0.3), 1))
	if not hit.is_empty():
		wanted = maxf(watch.distance_to(hit.position) - 0.3, 0.8)
	# In at once, back out gently.
	_reach = wanted if wanted < _reach else lerpf(_reach, wanted, 1.0 - exp(-4.0 * get_process_delta_time()))
	global_position = watch + away * _reach
	look_at(watch)


# The close shoulder view, blended with the orbit by how far into it it is (`close_now`): every number (the height
# watched from, the distance, the tilt, how far out to the side, the field of view) goes from the orbit's to the
# close view's together, and the walls are found for the blended view, so it is never in a wall on the way in or out.
# It looks the way the orbit looks (the stick and the mouse turn it as ever), from behind a point out over his
# shoulder, so he stands to one side of the picture and what is ahead of him is clear. A ball is swept from his
# middle out to the shoulder (it comes in rather than go into a wall beside him) and from there back to the eye
# (it comes in rather than go through a wall behind); in at once, back out gently.
func _apply_close() -> void:
	var delta := get_process_delta_time()
	_close_lin = move_toward(_close_lin, clampf(close, 0.0, 1.0), delta / maxf(close_ease, 0.01))
	var c := smoothstep(0.0, 1.0, _close_lin)
	close_now = c
	var space := get_world_3d().direct_space_state
	var tilt := _pitch * lerpf(1.0, close_tilt, c)
	var away := Vector3(sin(_yaw) * cos(tilt), sin(tilt), cos(_yaw) * cos(tilt))
	var right := Vector3(cos(_yaw), 0.0, -sin(_yaw))
	var middle := _focus + Vector3.UP * lerpf(0.9, close_height, c)
	var back := lerpf(distance, close_distance, c)
	_pick_side(space, middle, right, away, back, delta, c)
	side_now = lerpf(side_now, _side_pick, 1.0 - exp(-4.0 / maxf(side_ease, 0.01) * delta))
	var out := close_side * c * side_now
	var aside := 0.0
	if absf(out) > 0.001:
		aside = signf(out) * minf(absf(out), _sweep(space, middle, right * out))
	var pivot := middle + right * aside
	var room := lerpf(_sweep(space, pivot, away * back), _back_room(space, pivot, away, back), c)
	# (with little room behind, out at the shoulder would leave him out of the picture: in towards his middle, as far
	# as the room is short, so the view is over his head rather than past him)
	if absf(aside) > 0.01 and room < back * 0.6:
		var inward := middle + right * aside * room / (back * 0.6)
		var room_in := lerpf(_sweep(space, inward, away * back), _back_room(space, inward, away, back), c)
		if room_in >= room:
			pivot = inward
			room = room_in
	var wanted := maxf(room, lerpf(0.8, 0.05, c))
	_reach = wanted if wanted < _reach else lerpf(_reach, wanted, 1.0 - exp(-4.0 * delta))
	global_transform = Transform3D(Basis.looking_at(-away, Vector3.UP), pivot + away * _reach)
	fov = lerpf(orbit_fov, close_fov, c)


# Which shoulder: the player's, unless that one has much less room than the other (a wall close on that side, or
# close behind it), then the other until the player's has room again for half a second. Not straight after the
# player has swapped.
func _pick_side(space: PhysicsDirectSpaceState3D, middle: Vector3, right: Vector3, away: Vector3, back: float, delta: float, c: float) -> void:
	_side_lock = maxf(_side_lock - delta, 0.0)
	if _lock_at != Vector3.INF and target.global_position.distance_to(_lock_at) > 1.0:
		_side_lock = 0.0
		_lock_at = Vector3.INF
	if not auto_side or c < 0.05 or _side_lock > 0.0:
		_side_pick = shoulder_side
		_side_hold = 0.0
		return
	var mine := _side_room(space, middle, right, away, shoulder_side, back)
	if _side_pick == shoulder_side:
		if mine < 0.5 and _side_room(space, middle, right, away, -shoulder_side, back) > mine + 0.25:
			_side_pick = -shoulder_side
			_side_hold = 0.0
	else:
		# (back once the player's side has as much room as this one, or near enough, for half a second)
		var ok := mine > 0.8 or (mine > 0.5 and mine >= _side_room(space, middle, right, away, -shoulder_side, back) - 0.1)
		_side_hold = _side_hold + delta if ok else 0.0
		if _side_hold > 0.5:
			_side_pick = shoulder_side


# How much room a shoulder has, 0..1: the least of the share of the way out to it and the share of the way back.
func _side_room(space: PhysicsDirectSpaceState3D, middle: Vector3, right: Vector3, away: Vector3, side: float, back: float) -> float:
	var reach := close_side + 0.15
	var aside := _sweep(space, middle, right * side * reach)
	var pivot := middle + right * side * minf(aside, close_side)
	return minf(aside / reach, _back_room(space, pivot, away, back) / maxf(back, 0.01))


# How far back from the shoulder it can stand close in: the ball swept back from the shoulder, and from points
# BACK_SPREAD over and under it (that start clear), the least of them; so a window or a doorway behind it, which a
# single sweep goes straight through, does not let it out of the room. (Out of doors only the middle one is used:
# `_apply_close` blends from it by how far in it is.)
func _back_room(space: PhysicsDirectSpaceState3D, pivot: Vector3, away: Vector3, back: float) -> float:
	var most := _sweep(space, pivot, away * back)
	for rise: float in [BACK_SPREAD, -BACK_SPREAD]:
		var from := pivot + Vector3.UP * rise
		if _clear(space, from):
			most = minf(most, _sweep(space, from, away * back))
	return most


# Whether the ball is clear of everything but him at `from`.
func _clear(space: PhysicsDirectSpaceState3D, from: Vector3) -> bool:
	return _sweep(space, from, Vector3.UP * 0.001) > 0.0


# How far a ball (close_probe) can go from `from` along `motion` before it touches anything but him (m).
func _sweep(space: PhysicsDirectSpaceState3D, from: Vector3, motion: Vector3) -> float:
	if _probe == null:
		_probe = SphereShape3D.new()
	_probe.radius = close_probe
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = _probe
	query.transform = Transform3D(Basis(), from)
	query.motion = motion
	query.collision_mask = 1
	var skip: Array[RID] = looks_past.duplicate()
	skip.append(target.get_rid())
	query.exclude = skip
	var parts := space.cast_motion(query)
	var share: float = parts[0] if parts.size() > 0 else 1.0
	if share <= 0.0 and close_probe > 0.08 and not space.intersect_shape(query, 1).is_empty():
		# (the ball is in something already where it starts, as when he is up against a wall: a small one instead)
		_probe.radius = 0.08
		parts = space.cast_motion(query)
		share = parts[0] if parts.size() > 0 else 1.0
	return motion.length() * share


# The orbiting camera under a roof. Out of doors it is enough to come in
# along the line of sight until nothing is in the way; in a passage that would
# have it against the back of his head whenever it was tilted up at the roof.
# So it first asks how far it could stand back at the tilt it was given and at
# flatter ones, takes the steepest that leaves it most of its distance (the
# flattest, if none does), eases to that, and only then comes in as far as it
# must. How far it can stand back is asked five times over, at the middle of
# what it sees and towards each corner, so that no edge of the picture is
# inside a wall.
func _apply_indoors() -> void:
	var delta := get_process_delta_time()
	var space := get_world_3d().direct_space_state
	# He is watched at chest height, or lower where the roof is on his back.
	var feet := _focus + Vector3.UP * 0.25
	var over := space.intersect_ray(_ray(feet, feet + Vector3.UP * 1.1))
	var high := 0.9 if over.is_empty() else clampf((over.position as Vector3).y - _focus.y - 0.3, 0.3, 0.9)
	_watch = high if high < _watch else lerpf(_watch, high, 1.0 - exp(-5.0 * delta))
	var watch := _focus + Vector3.UP * _watch
	var wanted := _pitch
	var most := -1.0
	for tilt: float in [_pitch, _pitch * 0.66, _pitch * 0.33, 0.04, -0.12]:
		if tilt > _pitch + 0.001:
			continue
		var room := _room_behind(space, watch, tilt)
		if room >= distance * 0.8:
			wanted = tilt
			most = room
			break
		if room > most + 0.25:
			most = room
			wanted = tilt
	_tilt = lerpf(_tilt, wanted, 1.0 - exp(-7.0 * delta))
	var free := _room_behind(space, watch, _tilt)
	# In at once, back out gently.
	_reach = free if free < _reach else lerpf(_reach, free, 1.0 - exp(-4.0 * delta))
	var away := Vector3(sin(_yaw) * cos(_tilt), sin(_tilt), cos(_yaw) * cos(_tilt))
	global_position = watch + away * _reach
	look_at(watch)


# How far back from `watch` it can stand at a tilt before any of what it sees is in stone.
func _room_behind(space: PhysicsDirectSpaceState3D, watch: Vector3, tilt: float) -> float:
	var away := Vector3(sin(_yaw) * cos(tilt), sin(tilt), cos(_yaw) * cos(tilt))
	var right := Vector3(cos(_yaw), 0.0, -sin(_yaw))
	var up := right.cross(-away).normalized()
	var free := distance
	for corner: Vector2 in [Vector2.ZERO, Vector2(-1.0, -1.0), Vector2(1.0, -1.0), Vector2(-1.0, 1.0), Vector2(1.0, 1.0)]:
		var aside := right * corner.x * 0.32 + up * corner.y * 0.2
		# (out to the side from where he is watched, if there is room there, and then back)
		var from := watch
		if corner != Vector2.ZERO:
			var hit_aside := space.intersect_ray(_ray(watch, watch + aside * 1.15))
			from = watch + aside if hit_aside.is_empty() else watch.lerp(hit_aside.position, 0.7)
		var hit := space.intersect_ray(_ray(from, from + away * (distance + 0.25)))
		if not hit.is_empty():
			free = minf(free, from.distance_to(hit.position) - 0.25)
	return maxf(free, 0.7)


func _ray(from: Vector3, to: Vector3) -> PhysicsRayQueryParameters3D:
	var query := PhysicsRayQueryParameters3D.create(from, to, 1)
	query.exclude = looks_past
	return query


static func _add_stick_actions() -> void:
	for entry: Array in [[&"look_left", JOY_AXIS_RIGHT_X, -1.0], [&"look_right", JOY_AXIS_RIGHT_X, 1.0],
			[&"look_up", JOY_AXIS_RIGHT_Y, -1.0], [&"look_down", JOY_AXIS_RIGHT_Y, 1.0]]:
		if InputMap.has_action(entry[0]):
			continue
		InputMap.add_action(entry[0], 0.2)
		var motion := InputEventJoypadMotion.new()
		motion.axis = entry[1]
		motion.axis_value = entry[2]
		motion.device = Gamepad.device
		InputMap.action_add_event(entry[0], motion)
