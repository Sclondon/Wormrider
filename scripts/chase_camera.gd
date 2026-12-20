class_name ChaseCamera
extends Camera3D
## Follows the rider from behind and above, looking past him along the way the worm goes; pulls back a little at
## speed. It keeps out of the sand and out of the worm's body: the place it eases towards is first pushed clear of
## both by a wide margin, and wherever the easing still lags (a breach coming down, a dune rising behind) it is pushed
## clear by a narrower one, so it never goes in. Upright on a phone it frames taller (a wider angle top to bottom).

## How far over the sand, and how far outside the worm's skin, the camera aims to be, and never goes closer than.
const SAND_AIM := 3.0
const SAND_MIN := 1.6
const BODY_AIM := 3.0
const BODY_MIN := 1.4

var worm: Worm
var desert: Desert
var target: Node3D

var _yaw := 0.0
var _shake := 0.0


## A short shake (a swallow): `amount` metres at first, dying away over about a second.
func shake(amount: float) -> void:
	_shake = maxf(_shake, amount)


func _ready() -> void:
	process_priority = 2


func snap() -> void:
	_yaw = worm.heading
	global_position = clear(_wanted(), SAND_AIM, BODY_AIM)
	_aim()


func _process(delta: float) -> void:
	if worm == null or target == null:
		return
	# the view turns after the worm, a little behind it, so a turn is seen
	_yaw = lerp_angle(_yaw, worm.heading, 1.0 - exp(-2.2 * delta))
	var wanted := clear(_wanted(), SAND_AIM, BODY_AIM)
	global_position = clear(global_position.lerp(wanted, 1.0 - exp(-5.0 * delta)), SAND_MIN, BODY_MIN)
	_aim()
	if _shake > 0.01:
		_shake = move_toward(_shake, 0.0, delta * 1.2)
		global_position += Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * _shake
	var upright := get_viewport().get_visible_rect().size.aspect() < 1.0
	keep_aspect = Camera3D.KEEP_HEIGHT
	var want_fov := (80.0 if upright else 60.0) + (worm.speed - worm.cruise()) * 0.25
	fov = lerpf(fov, want_fov, 1.0 - exp(-3.0 * delta))


## `p` moved out of the worm and out of any rock (each bone's middle at least its radius and `body` away; pushed out and up) and up over
## the sand (`sand` over it).
func clear(p: Vector3, sand: float, body: float) -> Vector3:
	var reach := Worm.RADIUS * worm.size + body
	for pass_ in 2:
		for c in worm.centres:
			var out := p - c
			var d := out.length()
			if d < reach:
				out.y = maxf(out.y, d * 0.4)
				p = c + (out.normalized() if out.length() > 0.01 else Vector3.UP) * reach
		if desert.rocks:
			p = desert.rocks.push(p, sand)
		p.y = maxf(p.y, desert.height_at(p.x, p.z) + sand)
	return p


## How far the camera is from the sand under it and from the worm's skin (the nearest bone's middle less its radius).
func clearance() -> Vector2:
	var to_body := INF
	for c in worm.centres:
		to_body = minf(to_body, global_position.distance_to(c) - Worm.RADIUS * worm.size)
	return Vector2(global_position.y - desert.height_at(global_position.x, global_position.z), to_body)


func _wanted() -> Vector3:
	var back := Vector3(sin(_yaw), 0.0, cos(_yaw))
	var upright := get_viewport().get_visible_rect().size.aspect() < 1.0
	# back and up more on a big worm: enough of its back and head in view, the rider still a clear figure
	var distance := (10.5 if upright else 9.5) * (0.55 + 0.45 * worm.size) + (worm.speed - worm.cruise()) * 0.1
	return target.global_position + back * distance + Vector3.UP * 4.2 * (0.5 + 0.5 * worm.size)


func _aim() -> void:
	var ahead := Vector3(-sin(_yaw), 0.0, -cos(_yaw))
	var at := target.global_position + ahead * 12.0 + Vector3.UP * 0.8
	if at.distance_to(global_position) > 0.1:
		look_at(at, Vector3.UP)
