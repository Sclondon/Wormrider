class_name Gestures
extends Node
## The riding controls as gestures, with nothing drawn on screen (the user, 2026-12-20: "The controls should be like
## swiping and moving your finger, with no ui"). The details are Claude's picks:
## - Steer: put a finger down anywhere and slide it left or right. How far it is from where it touched down sets how
##   hard the worm turns (full turn at a quarter of the screen's short side), eased; it straightens when you lift.
## - Breach: a quick flick up (a flick up while diving breaches from the dive).
## - Dive: a quick flick down, on and off.
## - Boost: a second finger down anywhere while the first steers (or the right mouse button). Two fingers was picked
##   over "hold still, then drag" because a still finger is also how steering starts: the two would be confused.
## - A flick is short in time and quick: over within FLICK_TIME and FLICK_SPEED fast, mostly up or down. A slow drag
##   is always steering and never a flick.
## The mouse works the same with its button held (the project turns mouse presses into touches).

## Steering: the dead zone and the slide for a full turn, as shares of the screen's short side.
const DEAD := 0.012
const FULL := 0.25
## A flick: at most this long (s), at least this far (share of the short side), at least this quick (short sides a
## second), and more up/down than sideways by this much.
const FLICK_TIME := 0.3
const FLICK_FAR := 0.07
const FLICK_SPEED := 0.6
const FLICK_UPRIGHT := 1.4

signal flicked_up
signal flicked_down

## -1..1, eased: how hard to turn.
var steer := 0.0
## A second finger is down (or the right mouse button).
var boost := false

var _fingers := {}      # index -> {from, at, began}
var _order: Array[int] = []
var _mouse_boost := false


func _short() -> float:
	var s := get_viewport().get_visible_rect().size
	return maxf(minf(s.x, s.y), 1.0)


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		if t.pressed:
			_fingers[t.index] = {from = t.position, at = t.position, began = Time.get_ticks_msec()}
			_order.append(t.index)
		elif _fingers.has(t.index):
			_flick(_fingers[t.index], t.position)
			_fingers.erase(t.index)
			_order.erase(t.index)
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		if _fingers.has(d.index):
			_fingers[d.index].at = d.position
	elif event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_RIGHT:
		_mouse_boost = event.pressed


func _flick(f: Dictionary, to: Vector2) -> void:
	var took := (Time.get_ticks_msec() - int(f.began)) / 1000.0
	var move: Vector2 = (to - f.from) / _short()
	if took > FLICK_TIME or absf(move.y) < FLICK_FAR or absf(move.y) < absf(move.x) * FLICK_UPRIGHT:
		return
	if absf(move.y) / maxf(took, 0.016) < FLICK_SPEED:
		return
	if move.y < 0.0:
		flicked_up.emit()
	else:
		flicked_down.emit()


func _process(delta: float) -> void:
	var want := 0.0
	if not _order.is_empty():
		var f: Dictionary = _fingers[_order[0]]
		var slide: float = (f.at.x - f.from.x) / _short()
		if absf(slide) > DEAD:
			want = clampf((slide - signf(slide) * DEAD) / FULL, -1.0, 1.0)
	steer = lerpf(steer, want, 1.0 - exp(-10.0 * delta))
	if absf(steer) < 0.002:
		steer = 0.0
	boost = _order.size() >= 2 or _mouse_boost


## Lets go of everything (the window lost focus, or a test is done).
func release_all() -> void:
	_fingers.clear()
	_order.clear()
	_mouse_boost = false
