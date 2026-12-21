extends Node3D
## A stand-in for Worm with the hooks NetArena uses (head, heading, airborne, diving, gape, size, puppet, settle,
## shift, set_size), for testing the net layer on its own. It glides straight at 20 m/s, steered by `steer`.

var head := Vector3.ZERO
var heading := 0.0
var airborne := false
var diving := false
var gape := 0.0
var size := 3.0
var puppet := false
var steer := 0.0
var speed := 20.0


func settle(at: Vector2, yaw: float) -> void:
	head = Vector3(at.x, 0.0, at.y)
	heading = yaw


func shift(by: Vector3) -> void:
	head += by


func set_size(s: float, _now := false) -> void:
	size = s


func _process(delta: float) -> void:
	if puppet:
		return
	heading -= steer * 0.75 * delta
	head += Vector3(-sin(heading), 0.0, -cos(heading)) * speed * delta
