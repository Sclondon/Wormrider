class_name ChaseCamera
extends Camera3D
## Follows the rider from behind and above, looking past him along the way the worm goes; pulls back a little at
## speed; never drops into the sand. Upright on a phone it frames taller (a wider angle top to bottom).

var worm: Worm
var desert: Desert
var target: Node3D

var _yaw := 0.0


func _ready() -> void:
	process_priority = 2


func snap() -> void:
	_yaw = worm.heading
	global_position = _wanted()
	_aim()


func _process(delta: float) -> void:
	if worm == null or target == null:
		return
	# the view turns after the worm, a little behind it, so a turn is seen
	_yaw = lerp_angle(_yaw, worm.heading, 1.0 - exp(-2.2 * delta))
	global_position = global_position.lerp(_wanted(), 1.0 - exp(-5.0 * delta))
	var low := desert.height_at(global_position.x, global_position.z) + 2.0
	global_position.y = maxf(global_position.y, low)
	_aim()
	var upright := get_viewport().get_visible_rect().size.aspect() < 1.0
	keep_aspect = Camera3D.KEEP_HEIGHT
	var want_fov := (80.0 if upright else 60.0) + (worm.speed - Worm.CRUISE) * 0.35
	fov = lerpf(fov, want_fov, 1.0 - exp(-3.0 * delta))


func _wanted() -> Vector3:
	var back := Vector3(sin(_yaw), 0.0, cos(_yaw))
	var upright := get_viewport().get_visible_rect().size.aspect() < 1.0
	var distance := (10.5 if upright else 9.5) + (worm.speed - Worm.CRUISE) * 0.12
	return target.global_position + back * distance + Vector3.UP * 4.2


func _aim() -> void:
	var ahead := Vector3(-sin(_yaw), 0.0, -cos(_yaw))
	var at := target.global_position + ahead * 12.0 + Vector3.UP * 0.8
	if at.distance_to(global_position) > 0.1:
		look_at(at, Vector3.UP)
