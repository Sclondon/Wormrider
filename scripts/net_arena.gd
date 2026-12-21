class_name NetArena
extends Node
## The online arena (see CLAUDE.md, "Decision: the online arena"): everyone who plays shares one desert, eats and
## grows, and comes up small again somewhere else when a bigger worm swallows them.
##
## Who decides what:
## - Each game moves its own worm and streams where its head is (about ten times a second); other players' worms
##   are puppets (Worm.puppet) laid along heads interpolated from those snapshots, a little behind real time.
## - The room's host (the game in longest) also runs the AI worms that fill the room (WormBot heads on ordinary
##   worms) and streams them with its own, as Waddle Waltz does for its penguins.
## - The server judges every swallow and owns every worm's size: the game asks (`claim`), and only when the server
##   says who ate what (`ate`) does any game play it (Main.swallowed), on every screen at once. First claim wins, so
##   two worms can never swallow each other. Shared things (harvesters, people, other prey) are fixed slots in the
##   world, eaten for a while by the same judge, walking by the room's shared clock.
## - Offline (no server, or it drops), this node is the room: it runs the AI worms and judges claims itself at once,
##   by the same rules, so the game always plays and the game's code has one path.
##
## Positions on the wire are the world's own metres, wrapped into the repeating square (`_to_wire`); a remote worm is
## drawn at the copy of it nearest this game's worm (`_keep_near`). Those two places are the only ones that know
## the world repeats (period 0: it doesn't).

const SERVER := "https://scareathon-v3-production.up.railway.app"
## Snapshots sent a second (phones first: ~19 bytes a worm).
const SEND_RATE := 10.0
## How far behind the newest snapshot remote worms are drawn, seconds.
const DELAY := 0.15
const STATE_BYTES := 19
const F_AIR := 1
const F_DIVE := 2
const F_BOOST := 4
## The room's numbers, the same as the server's (server/wormrider/arena.js); offline this node judges with them.
const FILL_TO := 9
const START_SIZE := 3.0
const MAX_SIZE := 14.0
const BITE := 1.2
const WORM_GAIN := 0.5
const GAINS := {
	&"harvester": 1.5, &"person": 0.12, &"skimmer": 0.15, &"delver": 0.3, &"skiff": 0.6, &"tripod": 1.0, &"crawler": 2.0,
	&"colossus": 6.0,
}
const BACK := {&"harvester": 25.0}
const THING_BACK := 40.0
const SAFE := 3.0
## Being swallowed: the screen goes dark, and after this long the worm comes up somewhere else.
const FADE_OUT := 0.7
const COME_BACK := 1.8
const FADE_IN := 0.9
## A worm comes up at least this far from every other worm's head if it can.
const CLEAR := 300.0
## AI worms come back this long after being swallowed.
const BOT_BACK := 4.0

var main: Node
var net: NetLink
## This game's worm's id in the room (1 offline).
var me := 1
var online := false
## The room's clock, seconds (shared online: harvesters and people walk by it).
var clock := 0.0
## Ids in the room -> worms here: this game's own, its AI worms, and puppets.
var worms := {}
var sizes := {}
var alive := {}
## id -> the WormBot driving it, for the AI worms this game runs.
var bots := {}
## id -> {samples, offset, last_ms, last_t, settle}, for puppets.
var puppets := {}
## Every swallow this game has been told of, as [eater id, kind, slot or prey id (a String), eater's new size].
var eaten: Array = []

var period := 0.0
var _send := 0.0
var _safe_until := {}          # offline: id -> clock
var _things := {}              # offline: "kind:slot" -> clock it comes back
var _pending := {}             # claims sent and not answered: key -> clock to forget it
var _back := {}                # id -> clock it comes back (this game's swallowed worms)
var _dying := -1.0             # clock this game's worm was swallowed, or -1
var _fade: ColorRect
var _rng := RandomNumberGenerator.new()


## Starts as its own room with AI worms, and joins the shared one unless `server` is "".
func start(server: String) -> void:
	_rng.randomize()
	period = _world_period()
	var layer := CanvasLayer.new()
	layer.layer = 100
	add_child(layer)
	_fade = ColorRect.new()
	_fade.color = Color(0.0, 0.0, 0.0, 0.0)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(_fade)
	_go_offline()
	if server == "":
		return
	net = NetLink.new()
	net.name = "Link"
	add_child(net)
	net.message.connect(_on_message)
	net.states.connect(_on_states)
	net.failed.connect(_on_failed)
	net.open(server, {"t": "join", "name": "WORM", "period": period})


## The server url from the command line (`-- --server=<url>`, "" or "off" to play alone), else the live one.
static func server_from_args() -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--server="):
			var s := a.trim_prefix("--server=")
			return "" if s == "off" else s
	return SERVER


## The game asks to swallow something: `target` is a Worm for &"worm", the slot for &"harvester", [group, index]
## for people and other prey. Only this game's own worm and its AI worms may ask; the verdict comes back through
## Main.swallowed on every screen.
func claim(eater: Node, kind: StringName, target: Variant) -> void:
	var by := _id_of(eater)
	if by == 0 or not (by == me or bots.has(by)) or not alive.get(by, false):
		return
	var v := _key_of(kind, target)
	if v == "":
		return
	var key := "%d>%s:%s" % [by, kind, v]
	if _pending.get(key, -1.0) > clock:
		return
	_pending[key] = clock + 0.6
	if online:
		net.send_text({"t": "claim", "by": by, "k": String(kind), "v": int(v) if kind == &"worm" else v})
	else:
		_judge(by, kind, v)


## Main moved the world a whole square (the head wrapped): everything this node placed goes with it.
func shift(by: Vector3) -> void:
	for id in worms:
		if id == me:
			continue
		worms[id].shift(by)
	for p in puppets.values():
		for s in p.samples:
			s.at += by


func _process(delta: float) -> void:
	if main == null:
		return
	clock += delta
	for who in [main.get(&"props"), main.get(&"people"), main.get(&"prey")]:
		if who and who.has_method(&"set_time"):
			who.set_time(clock)
	for id in bots:
		if bots[id] and alive.get(id, false):
			bots[id].think(delta)
	_puppets_step()
	_keep_near()
	_deaths()
	for key in _pending.keys():
		if _pending[key] <= clock:
			_pending.erase(key)
	_send -= delta
	if online and net and net.is_in() and _send <= 0.0:
		_send = 1.0 / SEND_RATE
		var data := PackedByteArray([NetLink.K_STATE])
		for id in [me] + bots.keys():
			if alive.get(id, false) and worms.has(id):
				data.append_array(_state(id, worms[id]))
		if data.size() > 1:
			net.send_states(data)


# --- the room --------------------------------------------------------------------------------------------------

func _go_offline() -> void:
	online = false
	for id in puppets.keys():
		_drop(id)
	puppets.clear()
	for id in bots.keys():
		_drop(id)
	bots.clear()
	worms.clear()
	me = 1
	_adopt_player(START_SIZE)
	for id in range(2, FILL_TO + 1):
		_add_bot(id, START_SIZE)


func _adopt_player(size: float) -> void:
	var worm: Node = main.worm
	worm.set_meta(&"net_id", me)
	worms[me] = worm
	sizes[me] = size
	alive[me] = true
	_safe_until[me] = clock + SAFE
	if worm.has_method(&"set_size"):
		worm.set_size(size, true)


func _add_bot(id: int, size: float, at := Vector2.INF, yaw := INF) -> void:
	if at == Vector2.INF:
		at = _clear_spot()
	if yaw == INF:
		yaw = _rng.randf() * TAU
	var worm: Node = main.spawn_worm(size, at, yaw, id % 3)
	worm.set_meta(&"net_id", id)
	worms[id] = worm
	sizes[id] = size
	alive[id] = true
	_safe_until[id] = clock + SAFE
	bots[id] = _new_bot(worm)


func _new_bot(worm: Node) -> Object:
	if main.has_method(&"make_bot"):
		return main.make_bot(worm)
	for c in ProjectSettings.get_global_class_list():
		if c["class"] == &"WormBot":
			return load(c["path"]).new(worm)
	return null


func _add_puppet(e: Dictionary) -> void:
	var id := int(e.get("id", 0))
	if id == 0 or id == me or worms.has(id):
		return
	var size := float(e.get("size", START_SIZE))
	var worm: Node = main.spawn_worm(size, Vector2.ZERO, 0.0, id % 3)
	worm.set_meta(&"net_id", id)
	worm.set_meta(&"net_bot", bool(e.get("bot", false)))
	worm.puppet = true
	worm.visible = false
	worms[id] = worm
	sizes[id] = size
	alive[id] = bool(e.get("alive", true))
	puppets[id] = {"samples": [], "offset": INF, "last_ms": -1, "last_t": 0.0, "settle": true}


func _drop(id: int) -> void:
	if id == me or not worms.has(id):
		return
	main.drop_worm(worms[id])
	worms.erase(id)
	bots.erase(id)
	puppets.erase(id)


func _on_message(m: Dictionary) -> void:
	match m.get("t"):
		"welcome":
			_go_online(m)
		"ent":
			_add_puppet(m)
		"gone":
			_drop(int(m.get("id", 0)))
			sizes.erase(int(m.get("id", 0)))
		"bots":
			_take_bots(m.get("ids", []))
		"ate":
			_ate(int(m.get("a", 0)), StringName(str(m.get("k", ""))), str(m.get("v", "")), float(m.get("s", START_SIZE)))
		"alive":
			var id := int(m.get("id", 0))
			_came_back(id, float(m.get("size", START_SIZE)))


func _go_online(m: Dictionary) -> void:
	for id in bots.keys():
		_drop(id)
	bots.clear()
	online = true
	worms.erase(me)
	me = int(m.get("you", 1))
	_adopt_player(float(m.get("start", START_SIZE)))
	clock = float(m.get("clock", 0.0)) / 1000.0
	for e in m.get("ents", []):
		_add_puppet(e)
	# shared things already eaten when we came in
	for g in m.get("gone", []):
		var kind := StringName(str(g[0]))
		var target: Variant = _target_of(kind, str(g[1]))
		var left := float(g[2]) / 1000.0
		if kind == &"harvester":
			var props: Object = main.get(&"props")
			if props and props.has_method(&"set_gone"):
				props.set_gone(target, left)
		else:
			var who: Object = main.get(&"people" if kind == &"person" else &"prey")
			if who and who.has_method(&"set_gone") and target is Array:
				who.set_gone(target[0], target[1], left)


## The server names the AI worms this game runs (this game is the host now): ones we drew as puppets carry on from
## where they are.
func _take_bots(ids: Array) -> void:
	var keep := {}
	for raw in ids:
		var id := int(raw)
		keep[id] = true
		if bots.has(id):
			continue
		if puppets.has(id):
			var worm: Node = worms[id]
			puppets.erase(id)
			worm.puppet = false
			if not worm.visible and alive.get(id, false):
				worm.settle(_clear_spot(), _rng.randf() * TAU)
				worm.visible = true
			bots[id] = _new_bot(worm)
		else:
			_add_bot(id, sizes.get(id, START_SIZE))
		if not alive.get(id, false):
			_back[id] = clock + BOT_BACK
	for id in bots.keys():
		if not keep.has(id):
			_drop(id)


func _on_failed() -> void:
	# lost the room (or never got in): our own room again
	if net:
		net.queue_free()
		net = null
	var size: float = sizes.get(me, START_SIZE)
	var safe: float = _safe_until.get(me, 0.0)
	_go_offline()
	_safe_until[me] = safe
	if alive.get(me, false):
		sizes[me] = size
		if main.worm.has_method(&"set_size"):
			main.worm.set_size(size, true)


# --- swallows ---------------------------------------------------------------------------------------------------

func _id_of(worm: Variant) -> int:
	if worm is Node and is_instance_valid(worm):
		return int(worm.get_meta(&"net_id", 0))
	return 0


func _key_of(kind: StringName, target: Variant) -> String:
	if kind == &"worm":
		var id := _id_of(target)
		return str(id) if id > 0 else ""
	if target is Array and target.size() == 2:
		return "%d.%d" % [int(target[0]), int(target[1])]
	if target is int or target is float:
		return str(int(target))
	return ""


func _target_of(kind: StringName, v: String) -> Variant:
	if kind == &"worm":
		return worms.get(int(v))
	if v.contains("."):
		return [int(v.get_slice(".", 0)), int(v.get_slice(".", 1))]
	return int(v)


## Offline: this node is the judge, with the server's rules.
func _judge(by: int, kind: StringName, v: String) -> void:
	if not alive.get(by, false) or clock < _safe_until.get(by, 0.0):
		return
	var size: float = sizes.get(by, START_SIZE)
	var gain := 0.0
	if kind == &"worm":
		var prey := int(v)
		if prey == by or not alive.get(prey, false) or clock < _safe_until.get(prey, 0.0):
			return
		if size < sizes.get(prey, START_SIZE) * BITE:
			return
		gain = WORM_GAIN * pow(sizes.get(prey, START_SIZE), 2.0)
	else:
		if not GAINS.has(kind):
			return                # not food (the server's rule too)
		var key := "%s:%s" % [kind, v]
		if _things.get(key, -1.0) > clock:
			return
		_things[key] = clock + BACK.get(kind, THING_BACK)
		gain = GAINS[kind]
	_ate(by, kind, v, snappedf(minf(MAX_SIZE, sqrt(size * size + gain)), 0.001))


## Somebody swallowed something (the judge has spoken): play it, grow the eater, and see to the swallowed.
func _ate(a: int, kind: StringName, v: String, new_size: float) -> void:
	eaten.append([a, kind, v, new_size])
	sizes[a] = new_size
	var target: Variant = _target_of(kind, v)
	if kind == &"worm":
		alive[int(v)] = false
	var eater: Node = worms.get(a)
	if eater and main.has_method(&"swallowed"):
		main.swallowed(eater, kind, target, new_size)
	elif eater and eater.has_method(&"set_size"):
		eater.set_size(new_size)
	if kind != &"worm":
		return
	var prey := int(v)
	if prey == me:
		_dying = clock
		main.set(&"input_enabled", false)
	elif bots.has(prey):
		_back[prey] = clock + BOT_BACK


func _came_back(id: int, size: float) -> void:
	alive[id] = true
	sizes[id] = size
	_safe_until[id] = clock + SAFE
	var worm: Node = worms.get(id)
	if worm and worm.has_method(&"set_size"):
		worm.set_size(size, true)
	if puppets.has(id):
		puppets[id].samples.clear()
		puppets[id].settle = true


## Swallowed worms: this game's own fades out, comes up small somewhere else, and fades in; AI worms come back.
func _deaths() -> void:
	if _dying >= 0.0:
		var t := clock - _dying
		_fade.color.a = clampf(t / FADE_OUT, 0.0, 1.0) if t < COME_BACK else clampf(1.0 - (t - COME_BACK) / FADE_IN, 0.0, 1.0)
		if t >= COME_BACK and not alive.get(me, false):
			_resurface(me)
			var camera: Object = main.get(&"camera")
			if camera and camera.has_method(&"snap"):
				camera.snap()
			main.set(&"input_enabled", true)
		if t >= COME_BACK + FADE_IN:
			_dying = -1.0
			_fade.color.a = 0.0
	for id in _back.keys():
		if _back[id] <= clock:
			_back.erase(id)
			if bots.has(id) and not alive.get(id, false):
				_resurface(id)


func _resurface(id: int) -> void:
	var worm: Node = worms.get(id)
	if worm == null:
		return
	if worm.has_method(&"set_size"):
		worm.set_size(START_SIZE, true)
	var at := _clear_spot()
	if id == me:
		at = Vector2(_to_wire(Vector3(at.x, 0.0, at.y)).x, _to_wire(Vector3(at.x, 0.0, at.y)).z)
	worm.settle(at, _rng.randf() * TAU)
	worm.visible = true
	if online:
		alive[id] = false              # until the server says so
		net.send_text({"t": "spawn", "id": id})
	else:
		_came_back(id, START_SIZE)


## A place clear of every other worm's head: inside `Main.play_area` if the world has edges (a Rect2 over x, z that
## Main keeps clear of the storm wall; `Main.is_playable(p)`, if it has one, turns down any point too near the wall),
## else near this game's worm's copy of the repeating world.
func _clear_spot() -> Vector2:
	var best := Vector2.ZERO
	var best_d := -1.0
	var mine: Vector3 = main.worm.head
	var span := period if period > 0.0 else 2000.0
	var area: Variant = main.get(&"play_area")
	if area is Rect2 and area.has_area():
		best = area.get_center()
	for _try in 24:
		var p := Vector2(mine.x, mine.z) + Vector2(_rng.randf_range(-0.5, 0.5), _rng.randf_range(-0.5, 0.5)) * span
		if area is Rect2 and area.has_area():
			p = area.position + Vector2(_rng.randf(), _rng.randf()) * area.size
			if main.has_method(&"is_playable") and not main.is_playable(p):
				continue          # (a round arena: outside the wall's circle, or too near it)
		var nearest := INF
		for id in worms:
			if alive.get(id, false):
				var h: Vector3 = worms[id].head
				nearest = minf(nearest, _apart(Vector3(p.x, 0.0, p.y), h))
		if nearest > best_d:
			best_d = nearest
			best = p
		if nearest > CLEAR:
			break
	return best


# --- snapshots --------------------------------------------------------------------------------------------------

func _state(id: int, worm: Node) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(STATE_BYTES)
	var at := _to_wire(worm.head)
	var flags := (F_AIR if worm.airborne else 0) | (F_DIVE if worm.diving else 0)
	out.encode_u8(0, id)
	out.encode_u8(1, flags)
	out.encode_float(2, at.x)
	out.encode_float(6, at.y)
	out.encode_float(10, at.z)
	out.encode_u16(14, int(wrapf(worm.heading, 0.0, TAU) / TAU * 65535.0) & 0xFFFF)
	out.encode_u8(16, int(clampf(worm.gape, 0.0, 1.0) * 255.0))
	out.encode_u16(17, Time.get_ticks_msec() & 0xFFFF)
	return out


func _on_states(data: PackedByteArray) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	var at := 1
	while at + STATE_BYTES <= data.size():
		var id := data.decode_u8(at)
		var p: Variant = puppets.get(id)
		if p != null and alive.get(id, false):
			var ms := data.decode_u16(at + 17)
			var t: float = ms / 1000.0 if p.last_ms < 0 else p.last_t + float((ms - p.last_ms + 65536) % 65536) / 1000.0
			p.last_ms = ms
			p.last_t = t
			p.offset = minf(p.offset + 0.002, now - t) if p.offset != INF else now - t
			var wire := Vector3(data.decode_float(at + 2), data.decode_float(at + 6), data.decode_float(at + 10))
			var near: Vector3 = p.samples[-1].at if not p.samples.is_empty() else main.worm.head
			var s := {"t": t, "at": _from_wire(wire, near), "heading": data.decode_u16(at + 14) / 65535.0 * TAU,
					"flags": data.decode_u8(at + 1), "gape": data.decode_u8(at + 16) / 255.0}
			if not p.samples.is_empty() and s.at.distance_to(p.samples[-1].at) > 200.0:
				p.samples.clear()
				p.settle = true
			p.samples.append(s)
			while p.samples.size() > 12:
				p.samples.pop_front()
		at += STATE_BYTES


## Each puppet's head, a little behind its newest snapshot, between the two around that time.
func _puppets_step() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	for id in puppets:
		var p: Dictionary = puppets[id]
		var worm: Node = worms[id]
		if p.samples.is_empty():
			continue
		var t: float = now - p.offset - DELAY
		var a: Dictionary = p.samples[0]
		var b: Dictionary = a
		for s in p.samples:
			if s.t <= t:
				a = s
				b = s
			else:
				b = s
				break
		var k := 0.0 if is_equal_approx(a.t, b.t) else clampf((t - a.t) / (b.t - a.t), 0.0, 1.0)
		var head: Vector3 = a.at.lerp(b.at, k)
		var heading := lerp_angle(a.heading, b.heading, k)
		if p.settle:
			p.settle = false
			worm.settle(Vector2(head.x, head.z), heading)
			worm.visible = true
		worm.head = head
		worm.heading = heading
		worm.airborne = (a.flags & F_AIR) != 0
		worm.diving = (a.flags & F_DIVE) != 0
		worm.gape = lerpf(a.gape, b.gape, k)


# --- the repeating world: the only place that knows of it -------------------------------------------------------

func _world_period() -> float:
	if &"world_period" in main:
		return float(main.world_period)
	var desert: Object = main.get(&"desert")
	if desert and desert.get_script():
		return float(desert.get_script().get_script_constant_map().get(&"SIDE", 0.0))
	return 768.0          # Desert.SIDE (not named, so this script doesn't depend on the world's scripts compiling)


func _to_wire(p: Vector3) -> Vector3:
	if period <= 0.0:
		return p
	return Vector3(wrapf(p.x, -period * 0.5, period * 0.5), p.y, wrapf(p.z, -period * 0.5, period * 0.5))


func _from_wire(w: Vector3, near: Vector3) -> Vector3:
	if period <= 0.0:
		return w
	return Vector3(w.x + roundf((near.x - w.x) / period) * period, w.y, w.z + roundf((near.z - w.z) / period) * period)


func _apart(a: Vector3, b: Vector3) -> float:
	var d := a - b
	if period > 0.0:
		d.x -= roundf(d.x / period) * period
		d.z -= roundf(d.z / period) * period
	return Vector2(d.x, d.z).length()


## Every worm here is drawn at its copy nearest this game's worm.
func _keep_near() -> void:
	if period <= 0.0:
		return
	var mine: Vector3 = main.worm.head
	for id in worms:
		if id == me:
			continue
		var worm: Node = worms[id]
		var h: Vector3 = worm.head
		var by := Vector3(roundf((mine.x - h.x) / period) * period, 0.0, roundf((mine.z - h.z) / period) * period)
		if by != Vector3.ZERO:
			worm.shift(by)
			if puppets.has(id):
				for s in puppets[id].samples:
					s.at += by
