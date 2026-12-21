class_name Hud
## RETIRED (2026-12-20): the on-screen buttons gave way to gestures with no UI (scripts/gestures.gd). Kept, unused.
extends Control
## The riding controls, all on screen: steer left and right under the left thumb, boost (held), dive (on and off)
## and breach under the right. Every finger is followed by itself (several at once), and a finger that slides from
## one button to another moves the press with it. No words.

var worm: Worm
var buttons: Array[PadButton] = []
var _fingers := {}          # touch index -> PadButton


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for spec in [[PadButton.Kind.LEFT, &"steer_left"], [PadButton.Kind.RIGHT, &"steer_right"],
			[PadButton.Kind.BOOST, &"boost"], [PadButton.Kind.DIVE, &"dive"], [PadButton.Kind.BREACH, &"breach"]]:
		var b := PadButton.new()
		b.kind = spec[0]
		b.action = spec[1]
		add_child(b)
		buttons.append(b)
	resized.connect(_layout)
	_layout()


func _layout() -> void:
	var w := size.x
	var h := size.y
	if w <= 0.0 or h <= 0.0:
		return
	var s := clampf(minf(w, h) * 0.2, 70.0, 128.0)
	var m := maxf(s * 0.22, 16.0)
	var bottom := h - m - s * 0.5 - minf(h * 0.02, 24.0)
	var gap := s * 0.12
	_place(buttons[0], Vector2(m + s * 0.5, bottom), s)
	_place(buttons[1], Vector2(m + s * 1.5 + gap, bottom), s)
	_place(buttons[2], Vector2(w - m - s * 0.55, bottom), s * 1.1)
	_place(buttons[3], Vector2(w - m - s * 1.55 - gap, bottom + s * 0.1), s * 0.8)
	_place(buttons[4], Vector2(w - m - s * 0.55, bottom - s * 1.05 - gap), s * 0.8)


func _place(b: PadButton, centre: Vector2, s: float) -> void:
	b.size = Vector2(s, s)
	b.position = centre - b.size * 0.5
	b.queue_redraw()


func _process(_delta: float) -> void:
	if worm:
		buttons[3].set_state(worm.diving, 1.0)
		buttons[4].set_state(worm.airborne, worm.breach_ready)


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			var b := _button_at(touch.position)
			if b:
				_fingers[touch.index] = b
				_refresh()
				get_viewport().set_input_as_handled()
		elif _fingers.has(touch.index):
			_fingers.erase(touch.index)
			_refresh()
	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		if _fingers.has(drag.index):
			var b := _button_at(drag.position)
			if b and b != _fingers[drag.index]:
				_fingers[drag.index] = b
				_refresh()


func _button_at(point: Vector2) -> PadButton:
	var local := get_global_transform_with_canvas().affine_inverse() * point
	var best: PadButton = null
	var best_d := INF
	for b in buttons:
		var c := b.position + b.size * 0.5
		var d := c.distance_to(local)
		# a little past the drawn rim still counts: thumbs are wide
		if d < b.size.x * 0.62 and d < best_d:
			best = b
			best_d = d
	return best


func _refresh() -> void:
	var held := {}
	for b in _fingers.values():
		held[b] = true
	for b in buttons:
		b.held = held.has(b)


## Lets go of everything (the window lost focus, or a test is done).
func release_all() -> void:
	_fingers.clear()
	_refresh()
