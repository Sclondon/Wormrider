extends SceneTree
## Drives the game for the preview film: the autopilot rides (weaving, boosting, breaching), with a dive in the middle.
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
	if _frame == 30 * 22:
		_main.worm.diving = true
	if _frame == 30 * 30:
		_main.worm.diving = false
	return false
