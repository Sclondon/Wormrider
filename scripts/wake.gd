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
## - **Liquefaction**: where a worm's head goes the sand churns: a ribbon laid in the world along the path (pieces put
##   down at the head stay where they were made and settle and fade there over CHURN_LIFE s; the user, 2026-12-20:
##   "These wake effects follow the worm which doesnt make sense"), darkened and wet-looking, rippling (one small
##   shader of its own: a live effect); sand on the slopes beside it slumps (SandGround.disturb). `liquefied(x, z)`
##   says how churned a place is (0..1) for people to sink and harvesters to sag.

const WAKE_LIFE := 22.0
const SAMPLES := 90
## Across a berm strip: shares of the worm's radius out from the path, and heights as shares of the berm.
const ACROSS: Array[float] = [-1.9, -1.35, -0.9, -0.5, 0.5, 0.9, 1.35, 1.9]
const RISE: Array[float] = [-0.08, 1.0, 0.25, -0.9, -0.9, 0.25, 1.0, -0.08]
## How near the player a worm must be to leave a wake and throw spray, metres.
const NEAR := 700.0
## The churned ribbon: how long a piece lasts, s, how wide it is (radii out from the middle), how far apart the
## pieces are (radii) and how many lanes across.
const CHURN_LIFE := 4.5
const CHURN_WIDE := 1.9
const CHURN_STEP := 0.6
const CHURN_LANES := 9

## The worms' spray: deeper than the ground's own kicks (big clumps read white in the sun otherwise).
const SPRAY := Color(0.36, 0.26, 0.17, 0.9)

const CHURN := """
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, shadows_disabled;
uniform float clock = 0.0;
uniform float life = 4.5;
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
	// (each piece's age from when it was laid, UV2.x: the mesh is only rebuilt when a piece comes or goes)
	float age = clamp((clock - UV2.x) / life, 0.0, 1.0);
	strength = smoothstep(0.0, 0.06, age) * (1.0 - age) * (1.0 - age) * COLOR.a;
	// the surface heaves: rings running out from the body
	float wave = sin(abs(across) * 9.0 - clock * 5.0 + along * 3.0);
	VERTEX.y += wave * 0.06 * COLOR.r * strength * (1.0 - abs(across));
}
void fragment() {
	vec2 p = vec2(across * 6.0, along * 1.4);
	// a soft, wandering edge (no teeth)
	float edge = 1.0 - smoothstep(0.25 + 0.25 * noise(vec2(along * 0.9, across * 2.0)), 1.0, abs(across));
	edge *= edge;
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
## Each near worm's churn pieces, oldest first: [x, z, dir x, dir z, radius, born, along, strength, heights...].
var _churns := {}
var _churn_dirty := false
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
	_churn_material.set_shader_parameter(&"life", CHURN_LIFE)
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
			_lay_churn(worm)
			_throw(worm, delta)
	for id in _churns.keys():
		var pieces: Array = _churns[id]
		while not pieces.is_empty() and _clock - float(pieces[0][5]) > CHURN_LIFE:
			pieces.pop_front()
			_churn_dirty = true
		if pieces.is_empty():
			_churns.erase(id)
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
	for worm in near:
		_slump(worm)
	if _churn_dirty:
		_churn_dirty = false
		_build_churn()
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


# A churn piece at the head now and then, laid in the world where the sand starts to give (a little ahead).
func _lay_churn(worm: Worm) -> void:
	if worm.airborne:
		return
	var id := worm.get_instance_id()
	var pieces: Array = _churns.get(id, [])
	var r := Worm.RADIUS * worm.size
	var f := Vector2(worm.forward().x, worm.forward().z)
	var at := Vector2(worm.head.x, worm.head.z) + f * r * 0.8
	var along := 0.0
	if not pieces.is_empty():
		var last: Array = pieces[-1]
		var gap := at.distance_to(Vector2(last[0], last[1]))
		if gap < r * CHURN_STEP:
			return
		if gap > r * 8.0:
			pieces.clear()          # a jump (put down elsewhere): a new ribbon
		else:
			along = float(last[6]) + gap / r
	var piece := [at.x, at.y, f.x, f.y, r, _clock, along, 1.15 if worm.diving else 1.0]
	var side := Vector2(-f.y, f.x)
	for k in CHURN_LANES:
		var u := float(k) / float(CHURN_LANES - 1) * 2.0 - 1.0
		var p := at + side * u * r * CHURN_WIDE
		piece.append(desert.height_at(p.x, p.y))
	pieces.append(piece)
	_churns[id] = pieces
	_churn_dirty = true


# The churned ribbons: one mesh for all of them, rebuilt only when a piece comes or goes (the shader ages them).
func _build_churn() -> void:
	var points := PackedVector3Array()
	var uvs := PackedVector2Array()
	var births := PackedVector2Array()
	var colours := PackedColorArray()
	var index := PackedInt32Array()
	for id in _churns:
		var pieces: Array = _churns[id]
		if pieces.size() < 2:
			continue
		var base := points.size()
		for piece: Array in pieces:
			var r: float = piece[4]
			var side := Vector2(-float(piece[3]), float(piece[2]))
			for k in CHURN_LANES:
				var u := float(k) / float(CHURN_LANES - 1) * 2.0 - 1.0
				var x: float = float(piece[0]) + side.x * u * r * CHURN_WIDE
				var z: float = float(piece[1]) + side.y * u * r * CHURN_WIDE
				# (lifted clear of the ground between the lanes, so it never pokes through in teeth)
				points.append(Vector3(x, float(piece[8 + k]) + 0.4 + r * 0.03, z))
				uvs.append(Vector2(u, float(piece[6])))
				births.append(Vector2(float(piece[5]), 0.0))
				colours.append(Color(r / Worm.RADIUS, 0.0, 0.0, float(piece[7]) * 1.3))
		for i in pieces.size() - 1:
			for k in CHURN_LANES - 1:
				var a := base + i * CHURN_LANES + k
				var b := a + CHURN_LANES
				index.append_array([a, b, a + 1, a + 1, b, b + 1])
	if index.is_empty():
		_churn.mesh = null
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = births
	arrays[Mesh.ARRAY_COLOR] = colours
	arrays[Mesh.ARRAY_INDEX] = index
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, _churn_material)
	_churn.mesh = mesh


# How strong a churn piece is at its age (as the shader has it), 0..1.3.
func _churn_strength(piece: Array) -> float:
	var age := clampf((_clock - float(piece[5])) / CHURN_LIFE, 0.0, 1.0)
	return smoothstep(0.0, 0.06, age) * (1.0 - age) * (1.0 - age) * float(piece[7]) * 1.3


# Sand on the slopes beside the fresh churn runs down, now and then.
func _slump(worm: Worm) -> void:
	if randf() > 0.15:
		return
	var pieces: Array = _churns.get(worm.get_instance_id(), [])
	if pieces.is_empty():
		return
	var piece: Array = pieces[randi() % pieces.size()]
	var r: float = piece[4]
	var a := randf() * TAU
	var at := Vector3(float(piece[0]) + cos(a) * r * 2.2, 0.0, float(piece[1]) + sin(a) * r * 2.2)
	at.y = desert.height_at(at.x, at.z)
	desert.ground.disturb(at, 1.0)


## How churned the sand is at (x, z): 1 in fresh churn near its middle, nothing past CHURN_WIDE radii or once it
## has settled.
func liquefied(x: float, z: float) -> float:
	var best := 0.0
	for id in _churns:
		var pieces: Array = _churns[id]
		if pieces.is_empty():
			continue
		var last: Array = pieces[-1]
		var reach: float = float(last[4]) * (CHURN_WIDE + 2.0) + pieces.size() * float(last[4]) * CHURN_STEP * 1.5
		if Vector2(float(last[0]) - x, float(last[1]) - z).length() > reach:
			continue
		for piece: Array in pieces:
			var d := Vector2(float(piece[0]) - x, float(piece[1]) - z).length() / (float(piece[4]) * CHURN_WIDE)
			if d < 1.0:
				best = maxf(best, (1.0 - d) * _churn_strength(piece) * 1.4)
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
	for id in _churns:
		for piece: Array in _churns[id]:
			piece[0] += by.x
			piece[1] += by.z
	_churn_dirty = true
	_rebuild = 0.0
	for id in _wakes:
		for s: Array in _wakes[id]:
			s[0] += by.x
			s[1] += by.z
