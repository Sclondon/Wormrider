extends SceneTree
## Drives the game for the preview film, three 16 s parts cut into three portrait columns side by side:
## 0-16 s riding (the autopilot weaves, boosts and breaches); 16-32 s a dive into worm sense, a harvester ahead
## thumping; 32-48 s a harvester swallowed from a breach, then the worm grows.
## Movie Maker ignores --resolution: put the film's size in a temporary override.cfg and delete it after.
## "$G" --path . --audio-driver Dummy --position 400,1500 --fixed-fps 30 --write-movie <dir>/f.png --quit-after 1500 -s res://tests/attract.gd

var _main
var _frame := 0


func _initialize() -> void:
	_main = load("res://main.tscn").instantiate()
	_main.autopilot = true
	root.add_child(_main)


func _process(_delta: float) -> bool:
	_frame += 1
	var worm: Worm = _main.worm
	match _frame:
		30 * 16:
			# a harvester ahead to one side, and down: its stamps ring out in worm sense (passing it, not under it)
			_face_harvester(320.0, 0.45)
			_main.autopilot = false
			worm.brain.dive = true
		30 * 29:
			worm.brain.dive = false
		30 * 32:
			# a bigger worm comes up under a harvester and takes it
			worm.brain.dive = false
			_grow(4.2, true)
			_face_harvester(95.0, 0.0)
		30 * 32 + 25:
			worm.breach_ready = 1.0
			worm.brain.breach = true
		30 * 37:
			_grow(6.5, false)
		30 * 39:
			_main.autopilot = true
	return false


# The worm's size, told to the room as well (offline the arena keeps the sizes and sets them on each swallow).
func _grow(size: float, now: bool) -> void:
	_main.worm.set_size(size, now)
	if _main.arena and _main.arena.get(&"sizes") is Dictionary:
		_main.arena.sizes[_main.arena.me] = size


# Puts the player's worm `far` metres from a harvester that is there (the AI worms eat them too), heading at it,
# turned `off` radians aside.
func _face_harvester(far: float, off: float) -> void:
	var worm: Worm = _main.worm
	var h: Node3D = _main.props._harvesters[0].node
	for one: Dictionary in _main.props._harvesters:
		if one.swallowed < 0.0 and one.gone <= 0.0:
			h = one.node
			break
	var to := Vector2(h.global_position.x, h.global_position.z)
	var from := Vector2(worm.head.x, worm.head.z)
	var way := (to - from).normalized() if to.distance_to(from) > 1.0 else Vector2(0.0, -1.0)
	var at := to - way * far
	worm.settle(at, atan2(-way.x, -way.y) + off)
