class_name Desert
extends Node3D
## The desert: four kinds of country blended into one another (see `Biome`), on GameCommon's sand (`godot/sand`: SandDunes for the dunes, SandGround for the sand that takes
## the worm's furrow and throws its spray, SandWind for the breeze), one square of dunes repeating for ever, and the
## sky and sun over it.
##
## The square repeats (`SandGround.far_heights`, `SandDunes.wrap`): ride off one side and the same dunes go on.
## Main moves the worm, the camera and everything with them back a whole square (`SIDE`) when the head goes past an
## edge, so nothing drifts far from the origin.

## Half the square's side, metres, and its grid.
const HALF := 384.0
const CELL := 2.0
const SIDE := HALF * 2.0
const SAND := Color(0.76, 0.57, 0.38)
## The haze far off: a dusty tan a little darker than the sand in sun, so far dunes stay shapes against it
## (the user, 2026-12-20: "The distnant dunes are way too bright you can see anything").
## Where the haze is whole: nothing past it is seen. Things are put down beyond it.
const FOG_END := 1050.0
const HAZE := Color(0.72, 0.62, 0.52)
## What the web's renderer keeps of the sun (GameCommon sand README, "The web's sun").
const WEB_SUN := 0.3

var ground: SandGround
var dunes: SandDunes
var wind: SandWind
var sun: DirectionalLight3D
var environment: Environment
var heights := PackedFloat32Array()


## The four kinds of country (the user, 2026-12-20: "There should be different \"biomes\" a dune sea, short sandy, salt
## flats, red sand stone rock outcroppings").
enum Biome { DUNE_SEA, SHORT, SALT, RED_ROCK }
## Where each is most itself, in the square: a 2 x 2 checker over the repeating square, so each holds a 384 m patch
## (about 20 s of riding) and every edge has a neighbour of another kind. The start (0, 40) is in the dune sea.
const CENTRES: Array[Vector2] = [Vector2(0.0, 0.0), Vector2(HALF, 0.0), Vector2(0.0, HALF), Vector2(HALF, HALF)]
## How wide the change from one to the next is: about 4x this, metres.
const BLEND := 36.0
## How far the borders wander from straight lines, metres.
const WARP := 70.0
## Salt, drawn as the sand shader draws hard dried ground (its DIRT kind: cracked in a net, no ripples, no prints).
const SALT := Color(0.9, 0.88, 0.84)

## How much of each biome there is at each corner of the grid (row by row), 0..1, adding up to 1.
var shares: Array[PackedFloat32Array] = []
var rocks: Rocks
## The harvesters and kites (Main sets it), for worms to keep out of the harvesters' legs.
var props: Props
## The worms' wake, spray and churned sand (Wake sets it).
var wake: Wake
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


## Builds it all; `focus` is what the fine sand and its furrows follow (the rider).
func build(focus: Node3D) -> void:
	_air()
	var square := Rect2(-HALF, -HALF, SIDE, SIDE)
	var corners := int(round(SIDE / CELL)) + 1
	var origin := Vector2(-HALF, -HALF)
	# the tall dunes
	dunes = SandDunes.new()
	dunes.seed = 20261220 & 0xffff
	dunes.wind = Vector2(1.0, 0.35)
	dunes.long_backs = true
	dunes.soft_below = CELL * 1.35
	dunes.floor_roll = 0.0
	dunes.field(square, SandDunes.Field.MIXED, Vector2(3.0, 13.0), 0.5, 0.75)
	dunes.wrap(square)
	var tall := dunes.bake(origin, CELL, corners, corners, false)
	# the short ones (low ridges and small crescents, close together)
	var little := SandDunes.new()
	little.seed = (20261220 + 7) & 0xffff
	little.wind = Vector2(1.0, 0.35)
	little.soft_below = CELL * 1.35
	little.floor_roll = 0.0
	little.field(square, SandDunes.Field.BARCHANOID, Vector2(0.8, 2.6), 0.3, 1.0)
	little.wrap(square)
	var low := little.bake(origin, CELL, corners, corners, false)
	shares = _biome_shares(corners)
	heights.resize(corners * corners)
	for row in corners:
		for column in corners:
			var i := row * corners + column
			var at := origin + Vector2(column, row) * CELL
			var roll := _wave(at, 0) * 1.2 + _wave(at, 1) * 0.5
			heights[i] = roll * (1.0 - 0.9 * shares[Biome.SALT][i]) + tall[i] * shares[Biome.DUNE_SEA][i] \
					+ (low[i] + _wave(at, 2) * 0.8) * shares[Biome.SHORT][i] \
					+ (low[i] * 0.45 + _wave(at, 3) * 1.6) * shares[Biome.RED_ROCK][i]
	heights = SandDunes.rounded(heights, corners, corners, 2, true)

	ground = SandGround.new()
	ground.name = "Sand"
	ground.half = Vector2(HALF, HALF)
	ground.cell = CELL
	ground.colour = SAND
	ground.ripples = 1
	ground.curved = true
	ground.solid = false
	ground.dent_cell = 0.15          # furrows, not footprints: the patch round the rider is 77 m on a phone
	ground.fill_seconds = Vector2(30.0, 6.0)
	ground.spray_colour = Color(0.9, 0.76, 0.56, 0.85)
	ground.far_heights = heights
	ground.splits = SandDunes.splits(heights, corners, corners)
	add_child(ground)
	_paint(corners)
	ground.build(heights)
	ground.focus = focus
	var salt := ground.material()
	salt.set_shader_parameter(&"dirt_colour", SALT)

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


## The sand's height at (x, z) in the world.
func height_at(x: float, z: float) -> float:
	if ground and ground.is_built():
		return ground.height_at(x, z)
	return dunes.height_at(x, z) if dunes else 0.0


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


## How the sand slopes at (x, z), smoothed over `span` metres: what a body as big as the worm feels.
func smooth_height(x: float, z: float, span: float) -> float:
	var sum := height_at(x, z) * 2.0
	sum += height_at(x + span, z) + height_at(x - span, z) + height_at(x, z + span) + height_at(x, z - span)
	return sum / 6.0


# The share of each biome at a point: a soft nearest-centre map over the repeating square, its borders bent by
# noise that repeats with the square (so the square still joins itself with no seam). Weights add up to 1.
func _weights(at: Vector2) -> PackedFloat32Array:
	var bent := at + Vector2(_wave(at, 4), _wave(at, 5)) * WARP
	var far := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
	var nearest := INF
	for b in 4:
		var d := bent - CENTRES[b]
		d.x = wrapf(d.x, -HALF, HALF)
		d.y = wrapf(d.y, -HALF, HALF)
		far[b] = d.length()
		nearest = minf(nearest, far[b])
	var w := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
	var sum := 0.0
	for b in 4:
		w[b] = exp(-(far[b] - nearest) / BLEND)
		sum += w[b]
	for b in 4:
		w[b] /= sum
	return w


func _biome_shares(corners: int) -> Array[PackedFloat32Array]:
	var out: Array[PackedFloat32Array] = []
	for b in 4:
		var one := PackedFloat32Array()
		one.resize(corners * corners)
		out.append(one)
	for row in corners:
		for column in corners:
			var w := _weights(Vector2(-HALF + column * CELL, -HALF + row * CELL))
			for b in 4:
				out[b][row * corners + column] = w[b]
	return out


# Gentle rolls that repeat with the square: a few waves whose lengths divide its side. `which` picks a set.
func _wave(at: Vector2, which: int) -> float:
	if _waves.is_empty():
		var rng := RandomNumberGenerator.new()
		rng.seed = 9001
		for set in 6:
			for k in 4:
				var n := Vector2(rng.randi_range(-3, 3), rng.randi_range(1, 3)) * (1 + set % 2 + k)
				if rng.randf() < 0.5:
					n = Vector2(n.y, n.x)
				_waves.append(Vector3(TAU * n.x / SIDE, TAU * n.y / SIDE, rng.randf() * TAU))
	var sum := 0.0
	for k in 4:
		var w := _waves[which * 4 + k]
		sum += sin(w.x * at.x + w.y * at.y + w.z) / (1.0 + k)
	return sum / 2.08


# Paints the kinds: salt on the flats (hard, cracked, no ripples), red sand where the rocks are; and the same on
# every repeat of the square.
func _paint(corners: int) -> void:
	var salt := PackedByteArray()
	var red := PackedByteArray()
	salt.resize(corners * corners)
	red.resize(corners * corners)
	for i in corners * corners:
		salt[i] = int(255.0 * smoothstep(0.25, 0.8, shares[Biome.SALT][i]))
		red[i] = int(255.0 * smoothstep(0.2, 0.6, shares[Biome.RED_ROCK][i]))
	ground.paint_all(Sand.Kind.DIRT, salt)
	ground.paint_all(Sand.Kind.PACKED, salt)
	ground.paint_all(Sand.Kind.RED, red)
	ground.paint_far()

func _air() -> void:
	environment = Environment.new()
	environment.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var paint := ProceduralSkyMaterial.new()
	paint.sky_top_color = Color(0.32, 0.5, 0.78)
	paint.sky_horizon_color = Color(0.8, 0.72, 0.62)
	paint.ground_horizon_color = Color(0.8, 0.72, 0.62)
	paint.ground_bottom_color = Color(0.7, 0.55, 0.4)
	paint.sun_angle_max = 8.0
	paint.sky_curve = 0.12
	sky.sky_material = paint
	environment.sky = sky
	# one colour of light from the sky, so the web's renderer can give it back to the sand (Sand.sky)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.62, 0.62, 0.7)
	environment.ambient_light_energy = 0.55
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.tonemap_exposure = 0.9
	environment.fog_enabled = true
	environment.fog_light_color = HAZE
	environment.fog_density = 0.0009
	# depth fog: whole by FOG_END, so nothing is seen appear or end (the far plane, the edge of the drawn ground,
	# things put down past it)
	environment.fog_mode = Environment.FOG_MODE_DEPTH
	environment.fog_depth_begin = 120.0
	environment.fog_depth_end = FOG_END
	environment.fog_depth_curve = 0.6
	environment.fog_sky_affect = 0.0
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)

	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	# low enough that every dune has a lit side and a shaded side
	sun.rotation_degrees = Vector3(-24.0, -130.0, 0.0)
	sun.light_color = Color(1.0, 0.93, 0.8)
	sun.light_energy = 1.35
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 140.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	Sand.sun_gain = 1.0
	Sand.sky = Color.BLACK
	if RenderingServer.get_current_rendering_method() == "gl_compatibility":
		sun.light_energy *= WEB_SUN
		Sand.sun_gain = 1.0 / WEB_SUN
		Sand.sky = environment.ambient_light_color.srgb_to_linear() * environment.ambient_light_energy
	add_child(sun)
