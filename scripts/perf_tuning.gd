class_name PerfTuning
extends Node
## What the game turns down to keep its frame rate in a browser and on phones (the performance pass of 2026-12-20,
## after the user's "The framerate is quite bad"), and a frame log for developers that only prints to the console.
## Nothing here draws on screen.
##
## - The 3D is drawn at no more than PHONE_3D_PIXELS (phones and tablets) or WEB_3D_PIXELS (a desktop browser) and
##   stretched to the window, as Waddle Waltz and October Valley do: a phone's screen is three times dense, so a
##   390 x 844 view is 1170 x 2532 pixels (3 million) and the sand's program ran on every one of them.
## - Far worms lay their bones less often (every 2nd frame past 300 m, every 3rd past 700 m), and not at all while
##   they are past the haze, where they cannot be seen.
## - The camera draws nothing past the haze (its far plane had been 4.3 km, past the whole arena).
## - The sand's furrows in 0.5 m squares (see _ready). Phones: the sun's shadows in one map to 300 m.
## - `Sand.quality` is GameCommon's own: 1 in a browser or on a phone, and its `auto_quality` steps it down to 0 when
##   frames stay under 38 a second for five seconds.
##
## Flags (the page's address on the web, `?perf=1&off=worms`, or `-- --perf=1` natively):
##   perf=1          a line to the console every 5 s: frame rate, frame times, script and physics time, draws
##   px3d=<pixels>   the most pixels the 3D may be drawn at; scale3d=<0..1> sets the scale outright
##   shadows=0|1     the sun's shadows off or on; phone_shadows=1 the phones' shadows anywhere
##   dent=<m>        the sand's dent squares; near=<m>, far=<m> where far worms' bones are laid less often
##   off=a,b         turns parts off to see what they cost (as tests/perf.gd): sense, wake, storms, people, prey,
##                   props, wind, spray, rocks, ground, arena, worms (the AI worms), player

## The most 3D pixels on a phone (about 0.55 of an iPhone's 1170 x 2532) and in a desktop browser (1920 x 1080).
const PHONE_3D_PIXELS := 900000.0
const WEB_3D_PIXELS := 2100000.0
## Far worms: lay the bones every 2nd frame past `near` m, every 3rd past `far` m; not at all past the haze.
var near := 300.0
var far := 700.0
## The sand's dents, metres a square (see _ready).
const DENT_CELL := 0.5
## A worm's length at size 1 (its tail may still be in view when its head is past the haze).
const GAP_ALL := Worm.GAP * Worm.BONES

var main: Node
var flags := {}

var _log := false
var _since := 0.0
var _frames := PackedFloat32Array()
var _process_ms := 0.0
var _physics_ms := 0.0
var _samples := 0


func _ready() -> void:
	flags = read_flags()
	_log = flags.get("perf", "0") != "0"
	get_viewport().size_changed.connect(fit_3d)
	fit_3d()
	# nothing past the haze is seen (the fog is whole there): draw nothing past it
	if main.camera:
		main.camera.far = minf(main.camera.far, Desert.FOG_END + 100.0)
	near = float(flags.get("near", near))
	far = float(flags.get("far", far))
	# the furrows pressed into the sand in squares of 0.5 m, not 0.15: a worm's furrow is metres wide, and the finer
	# squares only kept people's boot prints, a pixel from the worm's camera. Each press and each square leaving the
	# patch round the head was a loop over 11 times as many squares: in a browser, a frame of 25-35 ms every few
	# frames (p95 27.6 ms -> 14.6 ms at 1600 x 900). The patch kept is 256 m across instead of 77.
	var dent := float(flags.get("dent", DENT_CELL))
	if main.desert.ground and not is_equal_approx(main.desert.ground.dent_cell, dent):
		main.desert.ground.dent_cell = dent
		main.desert.ground.refit()
	# phones: the sun's shadow map drawn once, not in two splits, and to 300 m, not 420 (the web's renderer draws
	# everything the shadowed sun lights a second time; this keeps the casters' share of that small)
	if on_phone() or flags.has("phone_shadows"):
		main.desert.sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
		main.desert.sun.directional_shadow_max_distance = 300.0
	if flags.has("shadows") and main.desert and main.desert.sun:
		main.desert.sun.shadow_enabled = flags["shadows"] != "0"
	if flags.has("off"):
		turn_off.call_deferred(String(flags["off"]).split(","))


## Flags from the page's address (web) or the command line after `--`.
static func read_flags() -> Dictionary:
	var out := {}
	var parts := PackedStringArray()
	if OS.has_feature("web"):
		var search = JavaScriptBridge.eval("window.location.search", true)
		if search is String:
			parts = String(search).trim_prefix("?").split("&", false)
	for a in OS.get_cmdline_user_args():
		parts.append(a.trim_prefix("--"))
	for p in parts:
		var kv := p.split("=", true, 1)
		out[kv[0].uri_decode()] = kv[1].uri_decode() if kv.size() > 1 else "1"
	return out


## Whether this is a phone or tablet (in a browser or not).
## (An iPad's Safari says it is a Mac: a "Mac" with a touch screen is an iPad.)
static func on_phone() -> bool:
	if OS.has_feature("mobile") or OS.has_feature("web_android") or OS.has_feature("web_ios"):
		return true
	if not OS.has_feature("web"):
		return false
	return JavaScriptBridge.eval("/Macintosh/.test(navigator.userAgent) && navigator.maxTouchPoints > 1", true) == true


## The 3D drawn at no more than its share of pixels, stretched to the window (the 2D is not affected).
func fit_3d() -> void:
	var size := DisplayServer.window_get_size()
	var px := maxf(float(size.x * size.y), 1.0)
	var most := 0.0
	if on_phone():
		most = PHONE_3D_PIXELS
	elif OS.has_feature("web"):
		most = WEB_3D_PIXELS
	if flags.has("px3d"):
		most = float(flags["px3d"])
	var scale := clampf(sqrt(most / px), 0.3, 1.0) if most > 0.0 else 1.0
	if flags.has("scale3d"):
		scale = clampf(float(flags["scale3d"]), 0.1, 1.0)
	get_viewport().scaling_3d_scale = scale
	if _log:
		print("PERF 3d scale %.2f of %dx%d (%.2f M pixels drawn)" % [scale, size.x, size.y, px * scale * scale / 1e6])


func turn_off(parts: PackedStringArray) -> void:
	for part in parts:
		var node: Node = null
		match part:
			"wind":
				node = main.desert.wind
			"rocks":
				node = main.desert.rocks
			"spray":
				node = main.wake.spray if main.wake and main.wake.get(&"spray") else null
			"ground":
				node = main.desert.ground
			"worms":
				for w in main.spawned:
					w.process_mode = Node.PROCESS_MODE_DISABLED
					w.visible = false
				continue
			"player":
				main.worm.process_mode = Node.PROCESS_MODE_DISABLED
				continue
			"shadows":
				main.desert.sun.shadow_enabled = false
				continue
			_:
				node = main.get(part)
		if node:
			node.process_mode = Node.PROCESS_MODE_DISABLED
			if node is Node3D:
				node.visible = false
			if node is WormSense:
				node._filter.visible = false
				node._rings.visible = false
		if _log:
			print("PERF off: %s" % part)


func _process(delta: float) -> void:
	_far_worms()
	if not _log:
		return
	_frames.append(delta * 1000.0)
	_process_ms += Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
	_physics_ms += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
	_samples += 1
	_since += delta
	if _since < 5.0:
		return
	var sorted := _frames.duplicate()
	sorted.sort()
	var mean := 0.0
	for f in _frames:
		mean += f
	mean /= maxf(_frames.size(), 1.0)
	print("PERF fps=%.1f mean=%.1fms worst1%%=%.1fms process=%.1fms physics=%.1fms draws=%d prims=%dk objects=%d scale3d=%.2f" % [
			1000.0 / mean, mean, sorted[int(sorted.size() * 0.99)], _process_ms / _samples, _physics_ms / _samples,
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME) / 1000,
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME),
			get_viewport().scaling_3d_scale])
	_frames.clear()
	_process_ms = 0.0
	_physics_ms = 0.0
	_samples = 0
	_since = 0.0


# Far worms lay their bones less often; past the haze not at all (and are not drawn).
func _far_worms() -> void:
	if main == null or main.worm == null:
		return
	var eye: Vector3 = main.worm.head
	for w: Worm in main.spawned:
		if not is_instance_valid(w) or w.process_mode == Node.PROCESS_MODE_DISABLED:
			continue
		var off := Vector2(w.head.x - eye.x, w.head.z - eye.z).length()
		# (past the haze the camera's far plane culls it; its bones wait until it comes back)
		var hidden := off > Desert.FOG_END + GAP_ALL * w.size
		w.pose_every = 1 if off < near else (2 if off < far else (3 if not hidden else 1000000))
