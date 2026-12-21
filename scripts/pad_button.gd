class_name PadButton
## RETIRED (2026-12-20): the on-screen buttons gave way to gestures with no UI (scripts/gestures.gd). Kept, unused.
extends Control
## One round button of the riding controls, drawn here: a dark disc, a sand-gold rim and a symbol, lit while held
## (or while on, for a toggle). The HUD finds which button a finger is on and sets `held`; the button presses its
## input action, so touch, keys and pad all go through the same actions.

enum Kind { LEFT, RIGHT, BOOST, DIVE, BREACH }

const FILL := Color(0.1, 0.07, 0.05, 0.5)
const FILL_ON := Color(0.93, 0.74, 0.42, 0.88)
const RIM := Color(0.96, 0.82, 0.58, 0.95)
const MARK := Color(0.98, 0.92, 0.8)
const MARK_ON := Color(0.16, 0.1, 0.06)

var kind := Kind.LEFT
var action := &""
## Lit as on without being held (the dive toggle).
var on := false
## 0..1 round the rim, for something filling back up (the breach); 1 draws the whole rim.
var charge := 1.0

var held := false:
	set(value):
		if value == held:
			return
		held = value
		if action != &"":
			if held:
				Input.action_press(action)
			else:
				Input.action_release(action)
		queue_redraw()


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_state(now_on: bool, now_charge: float) -> void:
	if now_on != on or absf(now_charge - charge) > 0.004:
		on = now_on
		charge = now_charge
		queue_redraw()


func _draw() -> void:
	var r := minf(size.x, size.y) * 0.5
	var c := size * 0.5
	var lit := held or on
	draw_circle(c, r - 2.0, FILL_ON if lit else FILL)
	var width := maxf(r * 0.07, 2.5)
	if charge >= 1.0:
		draw_arc(c, r - width * 0.5, 0.0, TAU, 48, RIM, width, true)
	else:
		draw_arc(c, r - width * 0.5, 0.0, TAU, 48, Color(RIM, 0.25), width, true)
		draw_arc(c, r - width * 0.5, -PI * 0.5, -PI * 0.5 + TAU * charge, 48, RIM, width, true)
	var ink := MARK_ON if lit else MARK
	var s := r * 0.42
	match kind:
		Kind.LEFT:
			_chevron(c + Vector2(s * 0.15, 0.0), s, PI, ink)
		Kind.RIGHT:
			_chevron(c - Vector2(s * 0.15, 0.0), s, 0.0, ink)
		Kind.BOOST:
			_chevron(c + Vector2(0.0, s * 0.42), s * 0.8, -PI * 0.5, ink)
			_chevron(c - Vector2(0.0, s * 0.32), s * 0.8, -PI * 0.5, ink)
		Kind.DIVE:
			# the sand's line, and down under it
			_wave(c - Vector2(0.0, s * 0.45), s, ink)
			_triangle(c + Vector2(0.0, s * 0.42), s * 0.62, PI * 0.5, ink)
		Kind.BREACH:
			# up out of the sand's line, in an arc
			_wave(c + Vector2(0.0, s * 0.62), s, ink)
			var arc_r := s * 0.75
			draw_arc(c + Vector2(0.0, s * 0.45), arc_r, PI, TAU * 0.85, 20, ink, s * 0.2, true)
			var tip := c + Vector2(0.0, s * 0.45) + Vector2(cos(TAU * 0.85), sin(TAU * 0.85)) * arc_r
			_triangle(tip + Vector2(s * 0.1, s * 0.15), s * 0.42, PI * 0.25 + PI * 0.5, ink)


## An open arrowhead pointing at `angle` (0: right).
func _chevron(at: Vector2, s: float, angle: float, ink: Color) -> void:
	var tip := at + Vector2(cos(angle), sin(angle)) * s * 0.55
	var a := at + Vector2(cos(angle + 2.35), sin(angle + 2.35)) * s * 0.75
	var b := at + Vector2(cos(angle - 2.35), sin(angle - 2.35)) * s * 0.75
	draw_polyline(PackedVector2Array([a, tip, b]), ink, s * 0.26, true)


func _triangle(at: Vector2, s: float, angle: float, ink: Color) -> void:
	var points := PackedVector2Array()
	for k in 3:
		var t := angle + TAU * k / 3.0
		points.append(at + Vector2(cos(t), sin(t)) * s)
	draw_colored_polygon(points, ink)


func _wave(at: Vector2, s: float, ink: Color) -> void:
	var points := PackedVector2Array()
	for k in 13:
		var t := float(k) / 12.0
		points.append(at + Vector2((t - 0.5) * s * 2.0, sin(t * TAU * 1.5) * s * 0.1))
	draw_polyline(points, ink, s * 0.16, true)
