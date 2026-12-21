class_name Desert
extends Node3D
## The desert: one square of country 4160 m a side (the user, 2026-12-20: "Just make the play area bigger") that
## repeats for ever, a torus: ride off one side and you come in on the other (the user, the same day: "The map
## should still loop, not be rimmed by sandstorms"). Main moves everything back a whole square when the head goes
## past an edge; the ground keeps the next square under its own (`SandGround.far_heights`), the dunes, the region
## map and the swells all repeat with it (`SandDunes.wrap`, wrapped distances, waves whose lengths divide the side).
## Its country is laid out once over it in big regions, each a kilometre or more (Claude's picks, after real deserts, our own world and
## names): a great erg of giant star dunes and big mixed dunes, a field of long linear dunes, open sand plains with
## low crescents (the start), rock country of sheer sandstone massifs among the strange red rocks, and a white salt
## pan. On GameCommon's sand: SandDunes for the dunes, SandGround for the sand (its drawn mesh is already coarser
## ring by ring away from the eye), SandWind for the air; a pale dusty sky and a low sun.

## The ground's half side, metres, and its grid (4 m: the worm is 180 m long and more).
const HALF := 2080.0
const CELL := 4.0
const SIDE := HALF * 2.0
## (Retired with the bounded arena: the storm wall's radius. Storms.make_edge and the worm's turn-back are kept, unused.)
const EDGE := 2000.0
## The world repeats every PERIOD metres both ways (the net layer reads main.world_period); 0 would be a world that
## doesn't repeat.
const PERIOD := SIDE
const SAND := Color(0.78, 0.6, 0.41)
## The haze far off: a pale dusty tan (the user, 2026-12-20, earlier: "The distnant dunes are way too bright you can
## see anything": kept a little darker than lit sand). Where it is whole nothing past is seen.
const FOG_END := 1800.0
const HAZE := Color(0.78, 0.7, 0.6)
## What the web's renderer keeps of the sun (GameCommon sand README, "The web's sun").
const WEB_SUN := 0.3

var ground: SandGround
var dunes: SandDunes
var wind: SandWind
var sun: DirectionalLight3D
var environment: Environment
var heights := PackedFloat32Array()


## The kinds of country (the user, 2026-12-20: "There should be different \"biomes\" a dune sea, short sandy, salt
## flats, red sand stone rock outcroppings"; then "lets do a pass on the world to make it look like a real desert
## world"). SHORT is now the sand plains.
enum Biome { DUNE_SEA, SHORT, SALT, RED_ROCK }
## The regions: where each is most itself, and which kind. Nearest site wins, softly; borders bent by noise.
const SITES: Array[Vector3] = [
	Vector3(0.0, 0.0, Biome.SHORT),              # the plains in the middle (the start)
	Vector3(950.0, -850.0, Biome.DUNE_SEA),      # the great erg: giant star dunes, big mixed dunes
	Vector3(1150.0, 750.0, Biome.DUNE_SEA),      # the linear dunes
	Vector3(-1050.0, -750.0, Biome.RED_ROCK),    # the rock country: sandstone massifs, strange rocks
	Vector3(-250.0, 1150.0, Biome.SALT),         # the salt pan
	Vector3(-1250.0, 650.0, Biome.SHORT),        # western plains
	Vector3(250.0, -1500.0, Biome.SHORT),        # northern plains
]
## How wide the change from one to the next is: about 4x this, metres.
const BLEND := 70.0
## How far the borders wander from straight lines, metres.
const WARP := 260.0
## Salt, drawn as the sand shader draws hard dried ground (its DIRT kind: cracked in a net, no ripples, no prints).
const SALT := Color(0.92, 0.9, 0.86)

## How much of each biome there is at each corner of the grid (row by row, four to a corner in Biome's order),
## 0..1, adding up to 1.
var shares := PackedFloat32Array()
var rocks: Rocks
## The harvesters and kites (Main sets it), for worms to keep out of the harvesters' legs.
var props: Props
## The worms' wake, spray and churned sand (Wake sets it).
var wake: Wake
## The sandstone massifs: Vector4(x, z, radius, height). Worms are turned aside at them (Rocks.push).
var massifs: Array[Vector4] = []
## What building took, ms (for the notes on phones).
var build_ms := 0
var _waves: Array[Vector3] = []

## Vibrations in the sand, for worm sense: a small pool (the oldest is given up for a new one). Each is
## (x, z, when, strength): when on `clock`. Anything that shakes the sand calls `pulse`.
const PULSES := 48
var pulses: Array[Vector4] = []
var clock := 0.0
var _next_pulse := 0


## Something shook the sand at `at` (a point in the world): worm sense shows an expanding ring there. `strength`
## about 0.1 a footstep or a small herd, 1 a harvester's stamp or a caravan, 3 a giant; a worm's own rumble is
## sent by the worm. How often a thing pulses is its character (a tick, a thump, a steady beat).
func pulse(at: Vector3, strength: float) -> void:
	if strength <= 0.0:
		return
	var p := Vector4(at.x, at.z, clock, strength)
	if pulses.size() < PULSES:
		pulses.append(p)
	else:
		pulses[_next_pulse] = p
		_next_pulse = (_next_pulse + 1) % PULSES


## How churned (liquefied) the sand is at (x, z) by the worms near it, 0..1: people sink and flounder in it,
## harvesters sag.
func liquefied(x: float, z: float) -> float:
	return wake.liquefied(x, z) if wake else 0.0


## The world moved back a whole square (Main): the pulses go with it.
func shift(by: Vector3) -> void:
	for k in pulses.size():
		pulses[k] += Vector4(by.x, by.z, 0.0, 0.0)


func _process(delta: float) -> void:
	clock += delta


## Builds it all; `focus` is what the fine sand and its furrows follow (the worm's head).
func build(focus: Node3D) -> void:
	var began := Time.get_ticks_msec()
	_air()
	var corners := int(round(SIDE / CELL)) + 1
	var origin := Vector2(-HALF, -HALF)
	shares = _biome_shares(corners)
	var t_shares := Time.get_ticks_msec() - began
	# the big dunes, baked on a grid twice as coarse and filled in between (they are hundreds of metres long)
	var coarse := (corners + 1) / 2
	var big := _upsample(_big_dunes(origin, coarse), coarse, 1, corners)
	var t_big := Time.get_ticks_msec() - began
	# the plains' low crescents, at the full grid, only over the plains
	var low := _low_dunes(origin, corners)
	var t_low := Time.get_ticks_msec() - began
	_lay_massifs()
	heights.resize(corners * corners)
	# the swells change over hundreds of metres: worked out on the shares' coarse grid and filled in between
	var swells := _coarse(corners, 3, func(at: Vector2) -> Array:
		return [_wave(at, 0) * 7.0 + _wave(at, 1) * 2.5, _wave(at, 2) * 1.5, _wave(at, 3) * 3.0])
	for row in corners:
		for column in corners:
			var i := row * corners + column
			var salt := shares[i * 4 + Biome.SALT]
			var rock := shares[i * 4 + Biome.RED_ROCK]
			var h := swells[i * 3] * (1.0 - 0.85 * salt) - 5.0 * salt
			h += big[i] * shares[i * 4 + Biome.DUNE_SEA]
			h += (low[i] + swells[i * 3 + 1]) * shares[i * 4 + Biome.SHORT]
			if rock > 0.001:
				h += (low[i] * 0.4 + swells[i * 3 + 2] + _massif_height(origin + Vector2(column, row) * CELL)) * rock
			heights[i] = h
	heights = SandDunes.rounded(heights, corners, corners, 1, true)
	# (the last row and column are the first again: the square joins itself)
	for k in corners:
		heights[(corners - 1) * corners + k] = heights[k]
		heights[k * corners + corners - 1] = heights[k * corners]
	var t_heights := Time.get_ticks_msec() - began

	ground = SandGround.new()
	ground.name = "Sand"
	ground.half = Vector2(HALF, HALF)
	ground.cell = CELL
	ground.colour = SAND
	ground.ripples = 1
	ground.far_heights = heights
	ground.curved = true
	ground.solid = false
	# furrows, not footprints (0.5 m squares: 0.15 m made 25-35 ms frames every few frames in the browser, the perf pass)
	ground.dent_cell = 0.5
	ground.fill_seconds = Vector2(30.0, 6.0)
	ground.spray_colour = Color(0.9, 0.76, 0.56, 0.85)
	add_child(ground)
	_paint(corners)
	ground.build(heights)
	ground.focus = focus
	var mat := ground.material()
	mat.set_shader_parameter(&"dirt_colour", SALT)
	var t_ground := Time.get_ticks_msec() - began

	rocks = Rocks.new()
	rocks.name = "Rocks"
	add_child(rocks)
	rocks.lay(self)

	wind = SandWind.new()
	wind.name = "Wind"
	wind.direction = Vector2(1.0, 0.35)
	wind.weather = SandWind.Weather.BREEZE
	# a light breeze: a stronger one thickens the fog and washes the far dunes out
	wind.strength = 0.22
	wind.colour = HAZE
	add_child(wind)
	build_ms = Time.get_ticks_msec() - began
	print("DESERT built in %d ms (shares %d, big dunes %d, low %d, heights %d, ground %d), %d corners" % [build_ms,
			t_shares, t_big - t_shares, t_low - t_big, t_heights - t_low, t_ground - t_heights, corners * corners])


## The erg and the linear dunes, on a grid of `coarse` x `coarse` corners 2 CELLs apart.
func _big_dunes(origin: Vector2, coarse: int) -> PackedFloat32Array:
	dunes = SandDunes.new()
	dunes.seed = 20261220 & 0xffff
	dunes.wind = Vector2(1.0, 0.35)
	dunes.long_backs = true
	dunes.soft_below = CELL * 3.0
	dunes.floor_roll = 0.0
	dunes.sharp = 0.3
	# the great erg: big mixed dunes, and giant star dunes standing out of them (Claude's pick: up to 150 m)
	var erg := Vector2(SITES[1].x, SITES[1].y)
	dunes.field(Rect2(erg - Vector2(800.0, 800.0), Vector2(1600.0, 1600.0)), SandDunes.Field.MIXED, Vector2(18.0, 55.0), 0.45, 0.8)
	dunes.add_star(erg + Vector2(-180.0, 120.0), 760.0, 150.0, 4, 3)
	dunes.add_star(erg + Vector2(420.0, -380.0), 520.0, 100.0, 3, 7)
	dunes.add_star(erg + Vector2(-560.0, -470.0), 430.0, 80.0, 5, 11)
	dunes.wrap(Rect2(-HALF, -HALF, SIDE, SIDE))
	var big := dunes.bake(origin, CELL * 2.0, coarse, coarse, false)
	# the linear dunes: long ridges lying along the wind, wandering (a second field, its wind turned a quarter)
	var linear := SandDunes.new()
	linear.seed = (20261220 + 13) & 0xffff
	linear.wind = Vector2(-0.35, 1.0)
	linear.long_backs = true
	linear.soft_below = CELL * 3.0
	linear.floor_roll = 0.0
	linear.sharp = 0.6
	var lin := Vector2(SITES[2].x, SITES[2].y)
	linear.field(Rect2(lin - Vector2(750.0, 750.0), Vector2(1500.0, 1500.0)), SandDunes.Field.TRANSVERSE, Vector2(22.0, 45.0), 0.7, 0.7)
	linear.wrap(Rect2(-HALF, -HALF, SIDE, SIDE))
	var second := linear.bake(origin, CELL * 2.0, coarse, coarse, false)
	for i in big.size():
		big[i] = maxf(big[i], second[i])
	return big


## The plains' low crescents and linked crescents, 2-8 m, thin on the ground: only where there are plains.
func _low_dunes(origin: Vector2, corners: int) -> PackedFloat32Array:
	var little := SandDunes.new()
	little.seed = (20261220 + 7) & 0xffff
	little.wind = Vector2(1.0, 0.35)
	little.soft_below = CELL * 1.35
	little.floor_roll = 0.0
	for site in SITES:
		if int(site.z) != Biome.SHORT and int(site.z) != Biome.RED_ROCK:
			continue
		var at := Vector2(site.x, site.y)
		little.field(Rect2(at - Vector2(650.0, 650.0), Vector2(1300.0, 1300.0)), SandDunes.Field.BARCHANS, Vector2(2.5, 8.0), 0.8, 0.35)
	little.wrap(Rect2(-HALF, -HALF, SIDE, SIDE))
	return little.bake(origin, CELL, corners, corners, false)


## Sandstone massifs in the rock country (after Wadi Rum's): sheer sides, rounded tops, 70-180 m, set in the
## rock country's middle, clear of each other. Claude's pick.
func _lay_massifs() -> void:
	massifs.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = 5150
	var site := Vector2(SITES[3].x, SITES[3].y)
	var tries := 0
	while massifs.size() < 6 and tries < 400:
		tries += 1
		var at := site + Vector2(rng.randf_range(-620.0, 620.0), rng.randf_range(-620.0, 620.0))
		var radius := rng.randf_range(90.0, 190.0)
		var ok := true
		for m in massifs:
			if _apart(at, Vector2(m.x, m.y)).length() < radius + m.z + 160.0:
				ok = false
		if ok:
			massifs.append(Vector4(at.x, at.y, radius, rng.randf_range(70.0, 180.0)))


# How high the massifs stand at `at`: a steep-sided plateau with a lumpy domed top, its outline bent.
func _massif_height(at: Vector2) -> float:
	var best := 0.0
	for m in massifs:
		var d := _apart(at, Vector2(m.x, m.y))
		var far := d.length()
		if far > m.z * 1.4:
			continue
		var a := d.angle()
		var outline := m.z * (1.0 + 0.18 * sin(a * 3.0 + m.x) + 0.1 * sin(a * 7.0 + m.y))
		var r := far / outline
		# a cliff from 0.88 to 1.0 of the outline; domes on top
		var wall := 1.0 - smoothstep(0.86, 1.0, r)
		var top := 0.82 + 0.12 * sin(d.x * 0.05) * sin(d.y * 0.043) + 0.06 * (1.0 - r)
		best = maxf(best, m.w * wall * top)
	return best


## The sand's height at (x, z) in the world.
func height_at(x: float, z: float) -> float:
	if ground and ground.is_built():
		return ground.height_at(x, z)
	return 0.0


## How much of biome `b` (`Biome`) there is at (x, z) in the world, 0..1.
func share(b: int, x: float, z: float) -> float:
	var w := _weights(Vector2(x, z))
	return w[b]


## The biome there is most of at (x, z).
func biome_at(x: float, z: float) -> int:
	var w := _weights(Vector2(x, z))
	var best := 0
	for b in 4:
		if w[b] > w[best]:
			best = b
	return best


## Whether worms may come up at `p` (x, z): anywhere but on a sandstone massif.
func playable(p: Vector2) -> bool:
	for m in massifs:
		if _apart(p, Vector2(m.x, m.y)).length() < m.z * 1.5:
			return false
	return true


## The way from `b` to `a`, the short way round the repeating square.
static func _apart(a: Vector2, b: Vector2) -> Vector2:
	var d := a - b
	return Vector2(wrapf(d.x, -HALF, HALF), wrapf(d.y, -HALF, HALF))


## How the sand slopes at (x, z), smoothed over `span` metres: what a body as big as the worm feels.
func smooth_height(x: float, z: float, span: float) -> float:
	var sum := height_at(x, z) * 2.0
	sum += height_at(x + span, z) + height_at(x - span, z) + height_at(x, z + span) + height_at(x, z - span)
	return sum / 6.0


# The share of each biome at a point: soft nearest-site over the regions, borders bent by noise. Adds up to 1.
func _weights(at: Vector2) -> PackedFloat32Array:
	var bent := at + Vector2(_wave(at, 4), _wave(at, 5)) * WARP
	var far := PackedFloat32Array([INF, INF, INF, INF])
	var nearest := INF
	for site in SITES:
		var d := _apart(bent, Vector2(site.x, site.y)).length()
		var b := int(site.z)
		far[b] = minf(far[b], d)
		nearest = minf(nearest, d)
	var w := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
	var sum := 0.0
	for b in 4:
		w[b] = exp(-(far[b] - nearest) / BLEND)
		sum += w[b]
	for b in 4:
		w[b] /= sum
	return w


# `channels` values `of(at)` (an Array) worked out every fourth corner and filled in between (natively, by
# resizing a picture), for every corner: `channels` floats a corner.
func _coarse(corners: int, channels: int, of: Callable) -> PackedFloat32Array:
	var step := 4
	var coarse := (corners - 1) / step + 1
	var grid := PackedFloat32Array()
	grid.resize(coarse * coarse * channels)
	for row in coarse:
		for column in coarse:
			var v: Array = of.call(Vector2(-HALF + column * step * CELL, -HALF + row * step * CELL))
			for k in channels:
				grid[(row * coarse + column) * channels + k] = v[k]
	return _upsample(grid, coarse, channels, corners)


# A square grid `from` corners a side (`channels` floats each) filled in to `to` a side, bilinear.
func _upsample(grid: PackedFloat32Array, from: int, channels: int, to: int) -> PackedFloat32Array:
	var format: int = [Image.FORMAT_RF, Image.FORMAT_RGF, Image.FORMAT_RGBF, Image.FORMAT_RGBAF][channels - 1]
	var image := Image.create_from_data(from, from, false, format, grid.to_byte_array())
	image.resize(to, to, Image.INTERPOLATE_BILINEAR)
	return image.get_data().to_float32_array()


func _biome_shares(corners: int) -> PackedFloat32Array:
	return _coarse(corners, 4, func(at: Vector2) -> Array:
		var w := _weights(at)
		return [w[0], w[1], w[2], w[3]])


# Gentle swells: a few long waves. `which` picks a set.
func _wave(at: Vector2, which: int) -> float:
	if _waves.is_empty():
		var rng := RandomNumberGenerator.new()
		rng.seed = 9001
		for set in 6:
			for k in 4:
				# (whole waves to the side, so they repeat with the square: 700-2600 m long, shorter for later k)
				var length := rng.randf_range(700.0, 2600.0) / (1.0 + k * 0.8)
				var a := rng.randf() * TAU
				var n := Vector2(roundf(SIDE * cos(a) / length), roundf(SIDE * sin(a) / length))
				if n == Vector2.ZERO:
					n = Vector2(2.0, 1.0)
				_waves.append(Vector3(TAU * n.x / SIDE, TAU * n.y / SIDE, rng.randf() * TAU))
	var sum := 0.0
	for k in 4:
		var w := _waves[which * 4 + k]
		sum += sin(w.x * at.x + w.y * at.y + w.z) / (1.0 + k)
	return sum / 2.08


# Paints the kinds: salt on the pan (hard, cracked, no ripples), red sand in the rock country, sandstone on the
# massifs.
func _paint(corners: int) -> void:
	var salt := PackedByteArray()
	var red := PackedByteArray()
	var stone := PackedByteArray()
	salt.resize(corners * corners)
	red.resize(corners * corners)
	stone.resize(corners * corners)
	var origin := Vector2(-HALF, -HALF)
	for i in corners * corners:
		salt[i] = int(255.0 * smoothstep(0.3, 0.8, shares[i * 4 + Biome.SALT]))
		red[i] = int(255.0 * smoothstep(0.2, 0.6, shares[i * 4 + Biome.RED_ROCK]))
	for m in massifs:
		var reach := int(ceil(m.z * 1.5 / CELL))
		var c := Vector2i(int(round((m.x - origin.x) / CELL)), int(round((m.y - origin.y) / CELL)))
		for row in range(maxi(c.y - reach, 0), mini(c.y + reach, corners - 1) + 1):
			for column in range(maxi(c.x - reach, 0), mini(c.x + reach, corners - 1) + 1):
				var h := _massif_height(origin + Vector2(column, row) * CELL)
				if h > 3.0:
					stone[row * corners + column] = 255
	ground.paint_all(Sand.Kind.DIRT, salt)
	ground.paint_all(Sand.Kind.PACKED, salt)
	ground.paint_all(Sand.Kind.RED, red)
	ground.paint_all(Sand.Kind.SANDSTONE, stone)
	# (and the same on every repeat of the square)
	ground.paint_far()


# The sky, the haze and the sun, after real deserts: a pale dusty sky going milky at the horizon, a low warm sun
# (long shadows), the far country fading into tan haze.
func _air() -> void:
	environment = Environment.new()
	environment.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var paint := ProceduralSkyMaterial.new()
	paint.sky_top_color = Color(0.5, 0.6, 0.74)
	paint.sky_horizon_color = Color(0.88, 0.8, 0.68)
	paint.ground_horizon_color = Color(0.86, 0.77, 0.64)
	paint.ground_bottom_color = Color(0.7, 0.56, 0.42)
	paint.sun_angle_max = 10.0
	paint.sky_curve = 0.09
	sky.sky_material = paint
	environment.sky = sky
	# one colour of light from the sky, so the web's renderer can give it back to the sand (Sand.sky)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.66, 0.64, 0.7)
	environment.ambient_light_energy = 0.5
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.tonemap_exposure = 0.92
	environment.fog_enabled = true
	environment.fog_light_color = HAZE
	# depth fog: whole by FOG_END (in depth mode the density is how much of the haze there is at its end)
	environment.fog_mode = Environment.FOG_MODE_DEPTH
	environment.fog_density = 1.0
	environment.fog_depth_begin = 150.0
	environment.fog_depth_end = FOG_END
	environment.fog_depth_curve = 1.6
	environment.fog_sky_affect = 0.0
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)

	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	# low, late in the day: every dune has a lit side and a long shadow
	sun.rotation_degrees = Vector3(-15.0, -125.0, 0.0)
	sun.light_color = Color(1.0, 0.88, 0.72)
	sun.light_energy = 1.45
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 420.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	Sand.sun_gain = 1.0
	Sand.sky = Color.BLACK
	if RenderingServer.get_current_rendering_method() == "gl_compatibility":
		sun.light_energy *= WEB_SUN
		Sand.sun_gain = 1.0 / WEB_SUN
		Sand.sky = environment.ambient_light_color.srgb_to_linear() * environment.ambient_light_energy
	add_child(sun)
