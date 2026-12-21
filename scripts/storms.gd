class_name Storms
extends Node3D
## Sand storms (the user, 2026-12-20: "We also need sand storms"). How is Claude's pick: a haboob. Now and then a
## towering wall of dust shows on the horizon upwind, rolls in over about 45 s, and swallows the player: inside, the
## haze closes in to a couple of hundred metres, everything goes tinted and dim, GameCommon's SandWind blows a STORM
## (its ribbons and grains, faster prints filling); after about 50 s it thins and passes.
##
## No new storm shader: the wall is two curved bands (a mesh) wearing one painted picture of billowing dust (made
## once here, in code) on a plain StandardMaterial3D, its picture slid sideways and up a little each frame so the
## billows roll; everything else is the Environment, the sun and SandWind.
##
## Round the edge of a bounded world the same wall stands for ever (`edge`): `edge_radius` > 0 puts a ring of it
## there, and the storm's closing-in is felt near it.

enum Phase { CLEAR, COMING, INSIDE, PASSING }

## Seconds: clear between storms, the wall coming in, inside, thinning away.
const CLEAR_FOR := Vector2(140.0, 240.0)
const FIRST_AFTER := Vector2(70.0, 110.0)
const COMING_FOR := 45.0
const INSIDE_FOR := 50.0
const PASSING_FOR := 22.0
## How far off the wall first shows, metres, and how tall it stands.
const WALL_FAR := 1300.0
const WALL_TALL := 420.0
## Inside: the haze closes in to this (fog whole), tinted this colour; the sun dims to this share.
const INSIDE_FOG := 230.0
const TINT := Color(0.68, 0.48, 0.31)
const SUN_LEFT := 0.32

var desert: Desert
var player: Worm
var phase := Phase.CLEAR
## 0..1: how far into a storm the air is (1 inside).
var amount := 0.0
## A bounded world's edge (metres from the middle), where a storm stands for ever; 0: none.
var edge_radius := 0.0

var _clock := 0.0
var _next := 0.0
var _rng := RandomNumberGenerator.new()
var _bands: Array[MeshInstance3D] = []
var _ring: MeshInstance3D
var _material: StandardMaterial3D
var _ring_material: StandardMaterial3D
var _wall_far := WALL_FAR
var _base := {}


func _ready() -> void:
	# after SandWind has set the air each frame
	process_priority = 10
	_rng.seed = 77
	_next = _rng.randf_range(FIRST_AFTER.x, FIRST_AFTER.y)
	var picture := _paint()
	_material = _wall_material(picture)
	for k in 2:
		var band := MeshInstance3D.new()
		band.name = "Wall%d" % k
		band.mesh = _arc(1.25, 48)
		band.material_override = _material if k == 0 else _wall_material(picture)
		band.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		band.top_level = true
		band.visible = false
		band.extra_cull_margin = 5000.0
		add_child(band)
		_bands.append(band)


func _wall_material(picture: Texture2D) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = picture
	m.albedo_color = Color(1.0, 1.0, 1.0, 1.0)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.disable_fog = true
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	m.uv1_scale = Vector3(3.0, 1.0, 1.0)
	m.vertex_color_use_as_albedo = true
	return m


## The edge of a bounded world: a ring of storm wall standing for ever at `radius` round the middle.
func make_edge(radius: float) -> void:
	edge_radius = radius
	_ring_material = _wall_material(_bands[0].material_override.albedo_texture)
	# (billows as wide as they are tall: the ring is 2 pi r round, the picture twice as wide as tall)
	_ring_material.uv1_scale = Vector3(roundf(TAU * radius / (WALL_TALL * 1.3 * 2.0)), 1.0, 1.0)
	_ring = MeshInstance3D.new()
	_ring.name = "Edge"
	_ring.mesh = _arc(PI, 160)
	_ring.material_override = _ring_material
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring.extra_cull_margin = 5000.0
	_ring.scale = Vector3(radius, WALL_TALL * 1.3, radius)
	_ring.position = Vector3(0.0, -60.0, 0.0)
	add_child(_ring)


func _process(delta: float) -> void:
	if player == null or desert == null or desert.environment == null:
		return
	if _base.is_empty():
		_remember()
	delta = minf(delta, 0.1)
	_clock += delta
	_next -= delta
	var wall := -1.0
	match phase:
		Phase.CLEAR:
			if _next <= 0.0:
				phase = Phase.COMING
				_next = COMING_FOR
		Phase.COMING:
			var t := 1.0 - _next / COMING_FOR
			wall = lerpf(_wall_far, 0.0, t)
			if _next <= 0.0:
				phase = Phase.INSIDE
				_next = INSIDE_FOR
		Phase.INSIDE:
			if _next <= 0.0:
				phase = Phase.PASSING
				_next = PASSING_FOR
		Phase.PASSING:
			if _next <= 0.0:
				phase = Phase.CLEAR
				_next = _rng.randf_range(CLEAR_FOR.x, CLEAR_FOR.y)
	var want := 0.0
	match phase:
		Phase.COMING:
			want = smoothstep(220.0, 0.0, wall)
		Phase.INSIDE:
			want = 1.0
		Phase.PASSING:
			want = _next / PASSING_FOR
	# near a bounded world's edge, the edge storm is felt
	if edge_radius > 0.0:
		var out := Vector2(player.head.x, player.head.z).length()
		want = maxf(want, smoothstep(edge_radius - 350.0, edge_radius - 60.0, out))
	amount = move_toward(amount, want, delta * 0.5)
	_walls(wall, delta)
	_air()


## Starts a storm coming now (tests, the dev keys).
func begin(inside := false) -> void:
	phase = Phase.INSIDE if inside else Phase.COMING
	_next = INSIDE_FOR if inside else COMING_FOR
	if inside:
		amount = 1.0


# The wall, `wall` metres off upwind (below 0: none); and the edge ring's billows.
func _walls(wall: float, delta: float) -> void:
	var up := -desert.wind.direction.normalized() if desert.wind else Vector2(-1.0, 0.0)
	var yaw := atan2(up.x, up.y)
	var fade := clampf(wall / 180.0, 0.0, 1.0)
	for k in _bands.size():
		var band := _bands[k]
		band.visible = wall > 0.0 and fade > 0.01
		if not band.visible:
			continue
		var d := wall + k * 70.0
		band.global_transform = Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3(d, WALL_TALL * (1.0 - 0.15 * k), d)),
				Vector3(player.head.x, desert.height_at(player.head.x, player.head.z) - 30.0, player.head.z))
		var m := band.material_override as StandardMaterial3D
		# (sideways only: slid upwards, the picture wraps and its dense foot shows as a line along the top)
		m.uv1_offset = Vector3(_clock * (0.004 + 0.003 * k), 0.0, 0.0)
		m.albedo_color = Color(1.0 - 0.12 * k, 1.0 - 0.12 * k, 1.0 - 0.12 * k, fade)
	if _ring_material:
		_ring_material.uv1_offset = Vector3(_clock * 0.0015, 0.0, 0.0)


# The air inside: haze closes in and tints, the sun and sky dim, the wind blows a storm.
func _air() -> void:
	var env := desert.environment
	var t := smoothstep(0.0, 1.0, amount)
	env.fog_depth_end = lerpf(_base.fog_end, INSIDE_FOG, t)
	env.fog_depth_begin = lerpf(_base.fog_begin, 0.0, t)
	env.fog_density = lerpf(env.fog_density, 1.0, t)
	env.fog_light_color = env.fog_light_color.lerp(TINT, t)
	env.fog_sky_affect = t
	env.ambient_light_color = (_base.ambient as Color).lerp(TINT, t * 0.6)
	desert.sun.light_energy = _base.sun * lerpf(1.0, SUN_LEFT, t)
	var sky := env.sky.sky_material as ProceduralSkyMaterial
	if sky:
		sky.sky_top_color = (_base.top as Color).lerp(TINT.darkened(0.1), t)
		sky.sky_horizon_color = (_base.horizon as Color).lerp(TINT, t)
	if desert.wind:
		desert.wind.strength = lerpf(_base.wind, 1.0, t)


func _remember() -> void:
	var env := desert.environment
	var sky := env.sky.sky_material as ProceduralSkyMaterial
	_base = {fog_end = env.fog_depth_end, fog_begin = env.fog_depth_begin, ambient = env.ambient_light_color,
			sun = desert.sun.light_energy, top = sky.sky_top_color if sky else Color.WHITE,
			horizon = sky.sky_horizon_color if sky else Color.WHITE, wind = desert.wind.strength if desert.wind else 0.2}


## A band round part of a circle of radius 1, `half` radians either side of +Z (the full ring for PI), 1 tall,
## its picture running round it (u) and up it (v from the top).
func _arc(half: float, pieces: int) -> ArrayMesh:
	var points := PackedVector3Array()
	var uvs := PackedVector2Array()
	var colours := PackedColorArray()
	var index := PackedInt32Array()
	for i in pieces + 1:
		# a part of a ring thins out at its ends (a whole ring does not end)
		var end := 1.0 if half >= PI else smoothstep(0.0, 0.2, minf(float(i), float(pieces - i)) / pieces)
		colours.append(Color(1.0, 1.0, 1.0, end))
		colours.append(Color(1.0, 1.0, 1.0, end))
		var a := -half + 2.0 * half * i / pieces
		var p := Vector3(sin(a), 0.0, cos(a))
		points.append(p)
		points.append(p + Vector3.UP)
		uvs.append(Vector2(float(i) / pieces, 1.0))
		uvs.append(Vector2(float(i) / pieces, 0.0))
		if i < pieces:
			var b := i * 2
			index.append_array([b, b + 2, b + 1, b + 1, b + 2, b + 3])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_COLOR] = colours
	arrays[Mesh.ARRAY_INDEX] = index
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## The picture of the wall, painted once: billows of dust heaped up to a lumpy top, dark and dense at the foot,
## lit on their tops, see-through only above the billows. It repeats round (u) with no seam.
func _paint() -> ImageTexture:
	var w := 256
	var h := 128
	var rng := RandomNumberGenerator.new()
	rng.seed = 404
	# heaped billows: round domes along the top (wrapping round in u), a smaller row in front of them
	var domes: Array[Vector3] = []
	for k in 16:
		var r := rng.randf_range(16.0, 34.0)
		domes.append(Vector3(rng.randf() * w, h * 0.5 - rng.randf_range(0.0, 0.25) * h + r * 0.3, r))
	for k in 22:
		var r := rng.randf_range(8.0, 16.0)
		domes.append(Vector3(rng.randf() * w, h * 0.62 + rng.randf_range(-0.05, 0.08) * h, r))
	var grain := FastNoiseLite.new()
	grain.seed = 405
	grain.frequency = 0.05
	grain.fractal_octaves = 4
	var noise := grain.get_seamless_image(w, h)
	var image := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var base := h * 0.62
	for y in h:
		for x in w:
			var n := noise.get_pixel(x, y).r
			var light := -1.0
			for d in domes:
				var dx := wrapf(x - d.x, -w * 0.5, w * 0.5)
				var dy := y - d.y
				var r := d.z * (0.92 + 0.16 * n)
				var dist := sqrt(dx * dx + dy * dy)
				if dist < r:
					# lit from above and the left, darker at the dome's foot
					light = maxf(light, clampf(0.55 - dy / r * 0.45 - dx / r * 0.15, 0.0, 1.0))
			var a := 1.0
			if light < 0.0:
				if y < base:
					a = 0.0
				light = clampf(0.35 - (y - base) / h * 0.6, 0.0, 1.0)
			var shade := lerpf(0.55, 1.15, light) * lerpf(0.88, 1.08, n)
			var c := TINT * shade
			# (a clear row at the top and the bottom: the picture repeats round, and must not bleed up and down)
			if y < 2 or y > h - 3:
				a = 0.0
			image.set_pixel(x, y, Color(c.r, c.g, c.b, a))
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


func shift(_by: Vector3) -> void:
	pass
