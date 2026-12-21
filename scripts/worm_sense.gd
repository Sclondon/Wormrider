class_name WormSense
extends Node
## Worm sense (the user, 2026-12-20: "When you go underground you should go into \"worm sense\" mode, and we need a
## screen filter effect, and you should be able see only vibrations"). The look is Claude's pick.
##
## Under the sand the world goes nearly dark: one full-screen pass over the drawn picture (a canvas shader reading
## the screen, which the web's renderer has) darkens it to a deep blue-black and keeps only a faint pale outline of
## the dunes (where the picture's brightness changes), edges first as it eases in over about half a second.
## Over that, every vibration in the sand (`Desert.pulse`) is a ring of light spreading out over the ground from where
## it was felt, drawn in 2D from points on the sand (so it is not darkened, and is felt through dunes): soft teal for
## a light tick, warm white for a heavy blow. Who sends them: people's steps and beacons (the art agent's), the
## harvesters' stamps (Props), and the worms: wild and other worms a rolling rumble, the player's own faintly
## (sent from here). No text, no HUD.

## How long it takes to come and go, seconds.
const EASE := 0.5
## Rings: segments round, how fast the worms' own pulses come (s), and how far off rings are still drawn (m).
const SEGMENTS := 40
const RUMBLE_EVERY := 0.45
const OWN_EVERY := 0.9
const SEEN_WITHIN := 1100.0

const FILTER := """
shader_type canvas_item;
uniform sampler2D screen : hint_screen_texture, filter_linear_mipmap_anisotropic;
uniform float amount = 0.0;
uniform float clock = 0.0;
uniform vec3 deep : source_color = vec3(0.012, 0.016, 0.035);
uniform vec3 outline : source_color = vec3(0.42, 0.62, 0.78);

float lum(vec3 c) { return dot(c, vec3(0.299, 0.587, 0.114)); }
float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 middle = uv - 0.5;
	float out_from = length(middle * vec2(1.0, 1.3));
	// the edges go first, the middle last
	float here = clamp(amount * 1.6 - 0.6 * (1.0 - out_from * 1.4), 0.0, 1.0);
	// a slow swell through the dark, as if seen through sand
	vec2 wobble = vec2(sin(uv.y * 9.0 + clock * 1.3), cos(uv.x * 7.0 + clock * 1.1)) * 0.0025 * here;
	vec3 seen = texture(screen, uv).rgb;
	vec2 px = SCREEN_PIXEL_SIZE * 2.5;
	float lx = lum(texture(screen, uv + wobble + vec2(px.x, 0.0)).rgb) - lum(texture(screen, uv + wobble - vec2(px.x, 0.0)).rgb);
	float ly = lum(texture(screen, uv + wobble + vec2(0.0, px.y)).rgb) - lum(texture(screen, uv + wobble - vec2(0.0, px.y)).rgb);
	float edge = smoothstep(0.03, 0.12, length(vec2(lx, ly)));
	vec3 dark = deep + outline * (edge * 0.22 + lum(seen) * 0.035);
	// darker towards the corners
	dark *= mix(0.35, 1.0, smoothstep(0.85, 0.2, out_from));
	// a fine grain that crawls
	dark += (hash(floor(FRAGCOORD.xy * 0.5) + floor(clock * 24.0)) - 0.5) * 0.018;
	COLOR = vec4(mix(seen, dark, here), 1.0);
}
"""

var desert: Desert
var player: Worm
var camera: Camera3D
## 0 above the sand .. 1 fully in worm sense.
var amount := 0.0

var _filter: ColorRect
var _rings: Control
var _clock := 0.0
var _rumble := 0.0
var _own := 0.0


func _ready() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	_filter = ColorRect.new()
	_filter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_filter.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var shader := Shader.new()
	shader.code = FILTER
	var material := ShaderMaterial.new()
	material.shader = shader
	_filter.material = material
	_filter.visible = false
	layer.add_child(_filter)
	var top := CanvasLayer.new()
	top.layer = 6
	add_child(top)
	_rings = Control.new()
	_rings.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rings.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var add := CanvasItemMaterial.new()
	add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_rings.material = add
	_rings.draw.connect(_draw_rings)
	top.add_child(_rings)


func _process(delta: float) -> void:
	if player == null or desert == null:
		return
	_clock += delta
	var under := player.diving and not player.airborne and not player.eaten
	amount = move_toward(amount, 1.0 if under else 0.0, delta / EASE)
	_filter.visible = amount > 0.001
	_rings.visible = amount > 0.001
	(_filter.material as ShaderMaterial).set_shader_parameter(&"amount", amount)
	(_filter.material as ShaderMaterial).set_shader_parameter(&"clock", _clock)
	if camera is ChaseCamera:
		(camera as ChaseCamera).sense = amount
	_send(delta)
	if _rings.visible:
		_rings.queue_redraw()


# The worms' own vibrations: every other worm a rolling rumble (often, its strength by its size, moving along its
# body), the player's own a faint beat.
func _send(delta: float) -> void:
	_rumble -= delta
	if _rumble <= 0.0:
		_rumble = RUMBLE_EVERY
		for w in get_tree().get_nodes_in_group(&"worms"):
			var other := w as Worm
			if other == player or other.eaten or other.centres.is_empty():
				continue
			if Vector2(other.head.x - player.head.x, other.head.z - player.head.z).length() > SEEN_WITHIN:
				continue
			var k := randi() % other.centres.size()
			desert.pulse(other.centres[k], 0.35 + other.size * 0.12)
	_own -= delta
	if _own <= 0.0:
		_own = OWN_EVERY
		desert.pulse(player.head, 0.08)


func _draw_rings() -> void:
	if camera == null:
		return
	var now := desert.clock
	var eye := camera.global_position
	var points := PackedVector2Array()
	for p in desert.pulses:
		var s := p.w
		var life := 1.6 + 0.7 * sqrt(s)
		var age := now - p.z
		if age < 0.0 or age > life:
			continue
		var t := age / life
		var reach := (30.0 + 70.0 * sqrt(s)) * (1.0 - pow(1.0 - t, 2.4))
		var fade := pow(1.0 - t, 1.6) * clampf(0.25 + s * 0.9, 0.0, 1.0)
		var far := Vector2(p.x - eye.x, p.y - eye.z).length()
		fade *= clampf(1.0 - (far - SEEN_WITHIN * 0.7) / (SEEN_WITHIN * 0.3), 0.0, 1.0) * amount
		if fade < 0.01:
			continue
		var colour := Color(0.45, 0.95, 1.0).lerp(Color(1.0, 0.9, 0.7), clampf(s / 2.0, 0.0, 1.0))
		points.clear()
		for k in SEGMENTS + 1:
			var a := TAU * k / SEGMENTS
			var x := p.x + cos(a) * reach
			var z := p.y + sin(a) * reach
			var at := Vector3(x, desert.height_at(x, z) + 0.6, z)
			if camera.is_position_behind(at):
				_line(points, colour, fade)
				points.clear()
				continue
			points.append(camera.unproject_position(at))
		_line(points, colour, fade)


func _line(points: PackedVector2Array, colour: Color, fade: float) -> void:
	if points.size() < 2:
		return
	_rings.draw_polyline(points, Color(colour, fade * 0.22), 7.0, true)
	_rings.draw_polyline(points, Color(colour, fade), 1.6, true)


func shift(_by: Vector3) -> void:
	pass
