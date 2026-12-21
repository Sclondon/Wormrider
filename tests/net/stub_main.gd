extends Node3D
## A stand-in for Main with the hooks NetArena uses (worm, props, input_enabled, spawn_worm, drop_worm, make_bot,
## swallowed), so the net layer can be tested before, and apart from, the game's own.

const StubWorm := preload("res://tests/net/stub_worm.gd")

var worm: Node3D
var props := StubThings.new()
var input_enabled := true
var arena: NetArena
## Every swallow played here, as [eater id, kind, target, new size].
var played: Array = []


class StubThings:
	var t := 0.0
	var gone := {}

	func set_time(clock: float) -> void:
		t = clock

	func set_gone(slot: int, seconds: float) -> void:
		gone[slot] = seconds


class StubBot:
	var worm: Node3D
	var _t := 0.0

	func _init(w: Node3D) -> void:
		worm = w

	func think(delta: float) -> void:
		_t += delta
		worm.steer = sin(_t * 0.5)


func start(server: String) -> void:
	worm = StubWorm.new()
	worm.name = "Worm"
	add_child(worm)
	worm.settle(Vector2(0.0, 40.0), 0.0)
	arena = NetArena.new()
	arena.main = self
	add_child(arena)
	arena.start(server)


func spawn_worm(size: float, at: Vector2, yaw: float, _skin: int) -> Node3D:
	var w: Node3D = StubWorm.new()
	w.size = size
	add_child(w)
	w.settle(at, yaw)
	return w


func drop_worm(w: Node3D) -> void:
	w.queue_free()


func make_bot(w: Node3D) -> Object:
	return StubBot.new(w)


func swallowed(eater: Node3D, kind: StringName, target: Variant, new_size: float) -> void:
	eater.set_size(new_size)
	if kind == &"worm" and target is Node3D:
		target.visible = false
	played.append([int(eater.get_meta(&"net_id", 0)), kind, target, new_size])
