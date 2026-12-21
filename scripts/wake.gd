class_name Wake
extends Node3D
## What a worm does to the sand at its size (the user, 2026-12-20: "a wake and more sand thrown up, and liquifactions
## effects as well"). How is Claude's pick. GameCommon's sand shader is not changed: its dents stop at 6.4 cm, so the
## big shapes are meshes of their own.
##
## - **The wake**: two berms of sand pushed up either side of the worm's path, a mesh laid along where each worm near
##   the player went, drawn with the sand's own material (`Sand.surface`, so grain, ripples and light match the
##   ground). They stand up to a sixth of the worm's radius, spread and settle away over WAKE_LIFE s; none on hard
##   ground (salt). The middle dips under the ground, so the ground's own furrow shows between.
## - **Spray**: a second SandSpray (its own 2048 grains, so the worms don't starve the people's kicks) thrown in
##   clumps scaled to the worm: a bow fan off the head, sheets peeling off both flanks, a curtain round a breach, a
##   ring and a cloud on landing; and Dust puffs rolling off the sides.
## - **Liquefaction**: the sand round each worm's front half churns: a ribbon laid over the ground round the body,
##   darkened and wet-looking, rippling out from the body (one small shader of its own: a live effect); sand on the
##   slopes beside it slumps (SandGround.disturb). `liquefied(x, z)` says how churned a place is (0..1) for people to
##   sink and harvesters to sag.

const WAKE_LIFE := 22.0
const SAMPLES := 90
## Across a berm strip: shares of the worm's radius out from the path, and heights as shares of the berm.
const ACROSS: Array[float] = [-1.9, -1.35, -0.9, -0.5, 0.5, 0.9, 1.35, 1.9]
const RISE: Array[float] = [-0.08, 1.0, 0.25, -0.9, -0.9, 0.25, 1.0, -0.08]
## How near the player a worm must be to leave a wake and throw spray, metres.
const NEAR := 700.0
## The churned ribbon: how many of the body's points it covers, and how wide (radii out from the middle).
const CHURN_BONES := 40
const CHURN_WIDE := 2.6

## The worms' spray: deeper than the ground's own kicks (big clumps read white in the sun otherwise).
const SPRAY := Color(0.36, 0.26, 0.17, 0.9)

const CHURN := """
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, shadows_disabled;
uniform float clock = 0.0;
uniform vec3 wet : source_color = vec3(0.32, 0.22, 0.15);
uniform vec3 froth : source_color = vec3(0.95, 0.82, 0.62);
varying float across;
varying float along;
varying float strength;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
void vertex() {
	across = UV.x;
	along = UV.y;
	strength = COLOR.a;
	// the surface heaves: rings running out from the body
	float wave = sin(abs(across) * 9.0 - clock * 5.0 + along * 3.0);
	VERTEX.y += wave * 0.06 * COLOR.r * strength * (1.0 - abs(across));
}
void fragment() {
	float edge = 1.0 - smoothstep(0.15, 1.0, abs(across));
	edge *= edge;
	vec2 p = vec2(across * 6.0, along * 14.0);
	float churn = noise(p + vec2(clock * 0.7, -clock * 1.3)) * 0.6 + noise(p * 2.7 - clock * 0.9) * 0.4;
	float rings = smoothstep(0.75, 1.0, sin(abs(across) * 22.0 - clock * 6.0 + churn * 3.0));
	float a = edge * strength * (0.45 + 0.35 * churn);
	ALBEDO = mix(wet * (0.75 + 0.5 * churn), froth, rings * 0.35);
	ALPHA = clamp(a, 0.0, 0.85);
}
"""

var desert: Desert

## Each worm near the player: its berm samples [x, z, dir x, dir z, radius, born, give, ground heights...].
var _wakes := {}
var _clock := 0.0
var _rebuild := 0.0
var _berms: MeshInstance3D
var _churn: MeshInstance3D
var _churn_material: ShaderMaterial
var _sand_material: ShaderMaterial
var spray: SandSpray
var dust: Cloud


## Dust clouds that hang about (the boy's Dust puffs, living LIFE s instead of half a second).
class Cloud:
	extends Dust
	var life := 2.4

	func _process(delta: float) -> void:
		for i in COUNT:
			if _age[i] >= 1.0:
				continue
			_age[i] = minf(_age[i] + delta / life, 1.0)
			var age := maxf(_age[i], 0.0)
			if _age[i] >= 1.0 or _age[i] < 0.0:
				multimesh.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), _at[i]))
				continue
			_at[i] += _drift[i] * delta
			_drift[i] *= exp(-1.2 * delta)
			var grown := _size[i] * (0.4 + 0.6 * (1.0 - pow(1.0 - minf(age * 2.5, 1.0), 2.0)) + 0.35 * age)
			multimesh.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * grown), _at[i]))
			multimesh.set_instance_custom_data(i, Color(age, _seed[i], 0.0, 0.0))
var _kicks := {}


func _ready() -> void:
	_sand_material = Sand.surface(Desert.SAND)
	_berms = MeshInstance3D.new()
	_berms.name = "Berms"
	_berms.top_level = true
	_berms.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_berms.extra_cull_margin = 4000.0
	add_child(_berms)
	_churn_material = ShaderMaterial.new()
	var shader := Shader.new()
	shader.code = CHURN
	_churn_material.shader = shader
	_churn = MeshInstance3D.new()
	_churn.name = "Churn"
	_churn.top_level = true
	_churn.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_churn.extra_cull_margin = 4000.0
	add_child(_churn)
	spray = SandSpray.new()
	spray.name = "WormSpray"
	add_child(spray)
	dust = Cloud.new()
	dust.name = "WormDust"
	dust.top_level = true
	add_child(dust)
	# sand-coloured clouds, a little see-through (the boy's puffs are pale)
	var puff := (dust.multimesh.mesh as QuadMesh).material as ShaderMaterial
	puff.set_shader_parameter(&"tint", Color(0.8, 0.64, 0.46))
	puff.set_shader_parameter(&"thickness", 0.28)
	desert.wake = self


func _process(delta: float) -> void:
	if desert.ground == null or not desert.ground.is_built():
		return
	delta = minf(delta, 0.05)
	_clock += delta
	var player := _player()
	if player == null:
		return
	var near: Array[Worm] = []
	for w in get_tree().get_nodes_in_group(&"worms"):
		var worm := w as Worm
		if worm.eaten or worm.centres.is_empty():
			continue
		if Vector2(worm.head.x - player.head.x, worm.head.z - player.head.z).length() < NEAR:
			near.append(worm)
			_sample(worm)
			_throw(worm, delta)
	for id in _wakes.keys():
		var list: Array = _wakes[id]
		while not list.is_empty() and _clock - float(list[0][5]) > WAKE_LIFE:
			list.pop_front()
		if list.is_empty():
			_wakes.erase(id)
	_rebuild -= delta
	if _rebuild <= 0.0:
		_rebuild = 0.1
		_build_berms()
	_build_churn(near)
	_churn_material.set_shader_parameter(&"clock", _clock)


func _player() -> Worm:
	var main := get_parent()
	return main.get(&"worm") as Worm if main else null


# A berm sample under the head now and then (the path, as the head ploughs it).
func _sample(worm: Worm) -> void:
	if worm.airborne:
		return
	var id := worm.get_instance_id()
	var list: Array = _wakes.get(id, [])
	var r := Worm.RADIUS * worm.size
	var head := Vector2(worm.head.x, worm.head.z)
	if not list.is_empty():
		var last: Array = list[-1]
		if head.distance_to(Vector2(last[0], last[1])) < r * 0.9:
			return
		if head.distance_to(Vector2(last[0], last[1])) > r * 8.0:
			list.clear()          # a jump (put down elsewhere): a new wake
	var f := worm.forward()
	var sample := [head.x, head.y, f.x, f.z, r, _clock, desert.ground.give_at(head.x, head.y) * (0.6 if worm.diving else 1.0)]
	var side := Vector2(-f.z, f.x)
	for k in ACROSS.size():
		var p := head + side * ACROSS[k] * r * 1.3
		sample.append(desert.height_at(p.x, p.y))
	list.append(sample)
	while list.size() > SAMPLES:
		list.pop_front()
	_wakes[id] = list


func _build_berms() -> void:
	var points := PackedVector3Array()
	var uvs := PackedVector2Array()
	var index := PackedInt32Array()
	var lanes := ACROSS.size()
	for id in _wakes:
		var list: Array = _wakes[id]
		if list.size() < 2:
			continue
		var base := points.size()
		for s: Array in list:
			var age: float = _clock - float(s[5])
			# up as the body leaves it, then settling away
			var up := clampf(age / 1.5, 0.0, 1.0) * exp(-age / (WAKE_LIFE * 0.35))
			var spread := 1.0 + 0.35 * (1.0 - exp(-age / 6.0))
			var r: float = s[4]
			var tall: float = r * 0.17 * up * float(s[6])
			var side := Vector2(-float(s[3]), float(s[2]))
			for k in lanes:
				var x: float = float(s[0]) + side.x * ACROSS[k] * r * 1.3 * spread
				var z: float = float(s[1]) + side.y * ACROSS[k] * r * 1.3 * spread
				points.append(Vector3(x, float(s[7 + k]) + RISE[k] * tall, z))
				uvs.append(Vector2(x, z))
		for i in list.size() - 1:
			for k in lanes - 1:
				var a := base + i * lanes + k
				var b := a + lanes
				# wound so the top faces up (Godot: clockwise from the front)
				index.append_array([a, a + 1, b, a + 1, b + 1, b])
	if index.is_empty():
		_berms.mesh = null
		return
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in points.size():
		tool.set_uv(uvs[i])
		tool.add_vertex(points[i])
	for i in index:
		tool.add_index(i)
	tool.generate_normals()
	var mesh := tool.commit()
	mesh.surface_set_material(0, _sand_material)
	_berms.mesh = mesh


# The churned ribbon round the front of each near worm's body.
func _build_churn(near: Array[Worm]) -> void:
	var points := PackedVector3Array()
	var uvs := PackedVector2Array()
	var colours := PackedColorArray()
	var index := PackedInt32Array()
	var lanes := 7
	for worm in near:
		if worm.airborne:
			continue
		var r := Worm.RADIUS * worm.size
		var count := mini(CHURN_BONES, worm.centres.size())
		var base := points.size()
		for i in count:
			var c := worm.centres[i]
			if i == 0:
				# (the first row a little ahead of the head, where the sand starts to give)
				c += Vector3(worm.forward().x, 0.0, worm.forward().z) * r * 1.4
			var ahead := worm.centres[maxi(i - 1, 0)]
			var behind := worm.centres[mini(i + 1, worm.centres.size() - 1)]
			var f := Vector2(ahead.x - behind.x, ahead.z - behind.z)
			f = f.normalized() if f.length() > 1e-4 else Vector2(worm.forward().x, worm.forward().z)
			var side := Vector2(-f.y, f.x)
			var t := float(i) / float(count - 1)
			# fading in round the head and out down the body
			var strength := smoothstep(0.0, 0.12, t) * (1.0 - t) * (1.0 - t) * (1.15 if worm.diving else 1.0) * 1.3
			# reaches wider near the head
			var wide := r * CHURN_WIDE * (1.25 - 0.45 * t)
			for k in lanes:
				var u := float(k) / float(lanes - 1) * 2.0 - 1.0
				var x := c.x + side.x * u * wide
				var z := c.z + side.y * u * wide
				points.append(Vector3(x, desert.height_at(x, z) + 0.08 * worm.size, z))
				uvs.append(Vector2(u, float(i) * 0.15))
				colours.append(Color(worm.size, 0.0, 0.0, strength))
		for i in count - 1:
			for k in lanes - 1:
				var a := base + i * lanes + k
				var b := a + lanes
				index.append_array([a, b, a + 1, a + 1, b, b + 1])
		_slump(worm, r)
	if index.is_empty():
		_churn.mesh = null
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_COLOR] = colours
	arrays[Mesh.ARRAY_INDEX] = index
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, _churn_material)
	_churn.mesh = mesh


# Sand on the slopes beside the body runs down, now and then.
func _slump(worm: Worm, r: float) -> void:
	if randf() > 0.15:
		return
	var i := randi() % mini(CHURN_BONES, worm.centres.size())
	var c := worm.centres[i]
	var a := randf() * TAU
	var at := Vector3(c.x + cos(a) * r * 2.2, 0.0, c.z + sin(a) * r * 2.2)
	at.y = desert.height_at(at.x, at.z)
	desert.ground.disturb(at, 1.0)


## How churned the sand is at (x, z): 1 at the body's side near the head, nothing past CHURN_WIDE radii.
func liquefied(x: float, z: float) -> float:
	var best := 0.0
	for w in get_tree().get_nodes_in_group(&"worms"):
		var worm := w as Worm
		if worm.eaten or worm.airborne or worm.centres.is_empty():
			continue
		var r := Worm.RADIUS * worm.size
		var head := worm.centres[0]
		if Vector2(head.x - x, head.z - z).length() > r * (CHURN_WIDE + 2.0) + CHURN_BONES * Worm.GAP * worm.size:
			continue
		var count := mini(CHURN_BONES, worm.centres.size())
		for i in range(0, count, 3):
			var c := worm.centres[i]
			var d := Vector2(c.x - x, c.z - z).length() / (r * CHURN_WIDE * (1.25 - 0.45 * float(i) / count))
			if d < 1.0:
				var t := float(i) / count
				best = maxf(best, (1.0 - d) * (1.0 - t) * (1.0 - t) * 1.6)
	return clampf(best, 0.0, 1.0)


# Spray at the worm's size, a few times a second.
func _throw(worm: Worm, delta: float) -> void:
	var id := worm.get_instance_id()
	var clock: float = _kicks.get(id, 0.0) - delta
	var was_air: bool = worm.has_meta(&"_was_air") and worm.get_meta(&"_was_air")
	worm.set_meta(&"_was_air", worm.airborne)
	var s := worm.size
	var r := Worm.RADIUS * s
	var colour := SPRAY
	var f := worm.forward()
	var right := Vector3(-f.z, 0.0, f.x)
	if worm.airborne and not was_air:
		_curtain(worm, r, colour)
	elif was_air and not worm.airborne:
		_landing(worm, r, colour)
	if clock > 0.0:
		_kicks[id] = clock
		return
	_kicks[id] = 0.1 if worm == _player() else 0.2
	if worm.airborne:
		return
	var head_sand := desert.height_at(worm.head.x, worm.head.z)
	var under := head_sand - worm.head.y
	if under > r * 1.2:
		# deep: only a bulge of sand heaving over it
		var at := Vector3(worm.head.x, head_sand, worm.head.z) + f * r
		spray.kick(at, Vector3.UP * (2.0 + s) + f * worm.speed * 0.2, 2, 0.8, colour, 1.4 + s * 0.3)
		return
	var lift := 4.0 + worm.speed * 0.25 + s * 1.2
	for side: float in [-1.0, 1.0]:
		# the bow fan: off the front of the head, forward and out
		var bow := worm.head + f * r * 0.9 + right * side * r * 0.55
		bow.y = desert.height_at(bow.x, bow.z) + 0.1
		spray.kick(bow, right * side * (3.0 + worm.speed * 0.25) + Vector3.UP * lift * 1.3 + f * worm.speed * 0.55,
				4 if worm.boost else 3, 0.55, colour, 1.6 + s * 0.35)
		# sheets peeling off the flanks, a little way back
		for back: float in [1.5, 3.5]:
			var flank := worm.frame_at(r * back)
			var at := flank.origin + right * side * r * 1.05
			at.y = desert.height_at(at.x, at.z) + 0.1
			spray.kick(at, right * side * (4.0 + worm.speed * 0.2) + Vector3.UP * lift * 0.8 + f * worm.speed * 0.3,
					2, 0.35, colour, 1.4 + s * 0.3)
		if randf() < 0.2:
			var at := worm.frame_at(r * 2.5).origin + right * side * r * 1.4
			at.y = desert.height_at(at.x, at.z)
			dust.puff(at, right * side * 4.0 + Vector3.UP * 2.0, r * 1.3, 1, 1.0)


func _curtain(worm: Worm, r: float, colour: Color) -> void:
	var at := Vector3(worm.head.x, desert.height_at(worm.head.x, worm.head.z), worm.head.z)
	for k in 14:
		var a := TAU * k / 14.0 + randf() * 0.3
		var out := Vector3(cos(a), 0.0, sin(a))
		spray.kick(at + out * r * 1.1, out * (5.0 + r * 0.3) + Vector3.UP * (12.0 + r * 1.1), 4, 0.3, colour, 1.8 + worm.size * 0.4)
	spray.ring(at, 8.0 + r * 0.8, 80, colour, 1.6 + worm.size * 0.35)
	dust.puff(at, Vector3.UP * 6.0, r * 2.2, 8, 1.6)


func _landing(worm: Worm, r: float, colour: Color) -> void:
	var at := Vector3(worm.head.x, desert.height_at(worm.head.x, worm.head.z), worm.head.z)
	spray.ring(at, 10.0 + r * 1.0, 120, colour, 1.8 + worm.size * 0.4)
	for k in 10:
		var a := TAU * k / 10.0
		var out := Vector3(cos(a), 0.0, sin(a))
		spray.kick(at + out * r * 1.3, out * (6.0 + r * 0.4) + Vector3.UP * (6.0 + r * 0.6), 3, 0.4, colour, 1.8 + worm.size * 0.4)
	dust.puff(at, Vector3.UP * 4.0, r * 2.4, 10, 2.0)
	desert.pulse(at, 1.5 + worm.size * 0.2)


func shift(by: Vector3) -> void:
	for id in _wakes:
		for s: Array in _wakes[id]:
			s[0] += by.x
			s[1] += by.z
