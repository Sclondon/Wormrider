class_name Desert
extends Node3D
## The open dune sea: GameCommon's sand (`godot/sand`: SandDunes for the dunes, SandGround for the sand that takes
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
const HAZE := Color(0.93, 0.8, 0.62)
## What the web's renderer keeps of the sun (GameCommon sand README, "The web's sun").
const WEB_SUN := 0.3

var ground: SandGround
var dunes: SandDunes
var wind: SandWind
var sun: DirectionalLight3D
var environment: Environment
var heights := PackedFloat32Array()


## Builds it all; `focus` is what the fine sand and its furrows follow (the rider).
func build(focus: Node3D) -> void:
	_air()
	dunes = SandDunes.new()
	dunes.seed = 20261220 & 0xffff
	dunes.wind = Vector2(1.0, 0.35)
	dunes.long_backs = true
	dunes.soft_below = CELL * 1.35
	dunes.floor_roll = 1.0
	dunes.floor_span = 60.0
	var square := Rect2(-HALF, -HALF, SIDE, SIDE)
	dunes.field(square, SandDunes.Field.MIXED, Vector2(3.0, 13.0), 0.5, 0.75)
	dunes.wrap(square)
	var corners := int(round(SIDE / CELL)) + 1
	heights = SandDunes.rounded(dunes.bake(Vector2(-HALF, -HALF), CELL, corners, corners), corners, corners, 2, true)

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
	ground.build(heights)
	ground.focus = focus

	wind = SandWind.new()
	wind.name = "Wind"
	wind.direction = Vector2(1.0, 0.35)
	wind.weather = SandWind.Weather.BREEZE
	wind.colour = HAZE
	add_child(wind)


## The sand's height at (x, z) in the world.
func height_at(x: float, z: float) -> float:
	if ground and ground.is_built():
		return ground.height_at(x, z)
	return dunes.height_at(x, z) if dunes else 0.0


## How the sand slopes at (x, z), smoothed over `span` metres: what a body as big as the worm feels.
func smooth_height(x: float, z: float, span: float) -> float:
	var sum := height_at(x, z) * 2.0
	sum += height_at(x + span, z) + height_at(x - span, z) + height_at(x, z + span) + height_at(x, z - span)
	return sum / 6.0


func _air() -> void:
	environment = Environment.new()
	environment.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var paint := ProceduralSkyMaterial.new()
	paint.sky_top_color = Color(0.32, 0.5, 0.78)
	paint.sky_horizon_color = Color(0.92, 0.8, 0.64)
	paint.ground_horizon_color = Color(0.92, 0.8, 0.64)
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
	environment.fog_enabled = true
	environment.fog_light_color = HAZE
	environment.fog_density = 0.0028
	environment.fog_sky_affect = 0.25
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)

	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-34.0, -130.0, 0.0)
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
