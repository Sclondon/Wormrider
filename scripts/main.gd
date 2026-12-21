extends Node3D
## Wormrider (placeholder name): be a giant sand worm crossing a desert of four kinds of country. Builds the desert,
## the worm, the arena (or the wild worms), the chase camera and the gestures, turns the player's input into the
## worm's Brain, and sees to eating: what fits the open mouth and is within reach is claimed (through the arena when
## there is one, else at once), and comes back through `swallowed`.
##
## Keys: A/D or the arrows steer, W/Up/Shift boost, S/Down dive (on and off), Space breach. A pad: left stick, right
## trigger boost, B dive, A breach. Touch (and the mouse, button held): gestures, see
## Gestures; nothing is drawn on screen.
##
## Hooks for the other parts (agreed with the net and art agents, 2026-12-20):
## - `spawn_worm(size, at, yaw, skin)` / `drop_worm(worm)`: worms the arena makes (bots, other players' puppets).
##   They are eaters and edible like the player's; `_wrap` leaves them to `arena.shift`.
## - `input_enabled`: false while the player's worm is swallowed (the arena fades and puts it back).
## - Eating: every node in the group `edible` has `size` (m across, what must fit the throat; a Worm's is its
##   girth()), `food`, `kind`, `slot` (a Worm is its own target), `uid`, `seize()`, `release()`, `swallowed(by)`;
##   optional `can_take(by)` and `reach()`. Claimed with `arena.claim(eater, kind, slot)`; the verdict comes back as
##   `swallowed(eater, kind, slot, new_size)` on every screen.

## Where the player's worm starts, and how big (the arena's START_SIZE: the server's number).
const START_SIZE := 3.0
## A claim not answered within this is let go (the thing's own scripts take it back).
const CLAIM_WAIT := 1.0

var desert: Desert
var worm: Worm
## What the fine sand follows: the worm's head (Rider, models/rider.glb and tools/build_rider.py are retired, kept).
var focus: Node3D
var camera: ChaseCamera
## The touch and mouse gestures (nothing drawn: the user, 2026-12-20, "with no ui"). The old on-screen buttons,
## Hud and PadButton, are retired, kept unused.
var gestures: Gestures
## The wild worms, only when there is no arena (the arena's bots are the wild worms, online and offline).
var wild: WildWorms
var props: Props
## The art agent's people and prey (scripts/people.gd, scripts/prey.gd), when there.
var people: Node
var prey: Node
## The online arena (scripts/net_arena.gd, the net agent's): the room, offline or on the server.
var arena: Node
## Worm sense, the wake and the liquefied sand, the storms.
var sense: WormSense
var wake: Wake
var storms: Storms
## Read from the player only while true (the arena turns it off while the player's worm is swallowed).
var input_enabled := true
## Set by tests: the worm steers itself (a slow weave, a breach now and then) and nothing is read from the player.
var autopilot := false
## Set by tests before the game is added: no arena (the old wild worms instead).
var no_arena := false
## The world (read by the net layer): it repeats every `world_period` metres both ways (the user, 2026-12-20: "The
## map should still loop"); worms may come up anywhere in the square (`play_area`) where `is_playable` says so
## (not on a sandstone massif).
var world_period := Desert.PERIOD
var play_area := Rect2(-Desert.HALF, -Desert.HALF, Desert.SIDE, Desert.SIDE)
## Worms the arena made (bots and puppets).
var spawned: Array[Worm] = []

var _clock := 0.0
## Claims out: uid -> [node, seconds left].
var _claims := {}
## Small things on their way down a throat: [node, eater, seconds].
var _gulps: Array = []


func _ready() -> void:
	_actions()
	desert = Desert.new()
	desert.name = "Desert"
	add_child(desert)

	worm = Worm.new()
	worm.name = "Worm"
	worm.desert = desert
	# the player's worm starts at the server's start size and grows with what it eats (the user, 2026-12-20: "The
	# more you eat the bigger your worm gets")
	worm.size = START_SIZE
	add_child(worm)

	# no rider (the user, 2026-12-20: "Rather than having a rider you should just be the worm itself"); the fine sand
	# and its furrows follow the head
	focus = Node3D.new()
	focus.name = "Focus"
	add_child(focus)
	desert.build(focus)
	worm.settle(Vector2(0.0, 40.0), 0.0)
	focus.global_position = worm.head

	props = Props.new()
	props.name = "Props"
	props.desert = desert
	props.player = worm
	add_child(props)
	props.start()
	desert.props = props

	# the suited desert people and the prey (the art agent's): they read desert, worm and wild from here
	people = People.new()
	add_child(people)
	if ResourceLoader.exists("res://scripts/prey.gd"):
		prey = load("res://scripts/prey.gd").new()
		prey.name = "Prey"
		add_child(prey)

	camera = ChaseCamera.new()
	camera.name = "Camera"
	camera.worm = worm
	camera.desert = desert
	camera.far = Desert.FOG_END + 100.0
	camera.near = 0.5
	add_child(camera)
	camera.current = true
	camera.snap()
	props.camera = camera

	wake = Wake.new()
	wake.name = "Wake"
	wake.desert = desert
	add_child(wake)
	storms = Storms.new()
	storms.name = "Storms"
	storms.desert = desert
	storms.player = worm
	add_child(storms)
	# (the storm wall round a bounded world, storms.make_edge(Desert.EDGE), is retired: the world repeats)
	sense = WormSense.new()
	sense.name = "Sense"
	sense.desert = desert
	sense.player = worm
	sense.camera = camera
	add_child(sense)
	# what is turned down on phones and in browsers, and the console frame log (`?perf=1`): PerfTuning
	var tuning := PerfTuning.new()
	tuning.name = "PerfTuning"
	tuning.main = self
	add_child(tuning)

	gestures = Gestures.new()
	gestures.name = "Gestures"
	add_child(gestures)
	gestures.flicked_up.connect(func() -> void:
		if not autopilot and input_enabled:
			worm.brain.breach = true)
	gestures.flicked_down.connect(func() -> void:
		if not autopilot and input_enabled:
			worm.brain.dive = not worm.brain.dive)

	if not no_arena and ResourceLoader.exists("res://scripts/net_arena.gd"):
		arena = load("res://scripts/net_arena.gd").new()
		arena.name = "Arena"
		arena.main = self
		add_child(arena)
		arena.start("" if autopilot else arena.server_from_args())
	else:
		wild = WildWorms.new()
		wild.name = "Wild"
		wild.desert = desert
		wild.player = worm
		add_child(wild)
		wild.start()


func _process(delta: float) -> void:
	_clock += delta
	var brain := worm.brain
	if autopilot:
		brain.steer = sin(_clock * 0.35) * 0.7
		brain.boost = fmod(_clock, 12.0) > 8.0
		if fmod(_clock, 9.0) < delta:
			brain.breach = true
	elif not input_enabled:
		brain.steer = 0.0
		brain.boost = false
		brain.breach = false
	else:
		var keys := Input.get_axis(&"steer_left", &"steer_right")
		brain.steer = keys if absf(keys) > absf(gestures.steer) else gestures.steer
		brain.boost = Input.is_action_pressed(&"boost") or gestures.boost
		if Input.is_action_just_pressed(&"dive"):
			brain.dive = not brain.dive
		if Input.is_action_just_pressed(&"breach"):
			brain.breach = true
	focus.global_position = worm.head
	_wrap()
	_eat(delta)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and gestures:
		gestures.release_all()


# --- worms the arena makes -------------------------------------------------------------------------------------

## A worm for the arena (an AI worm, or another player's puppet): `size` in the game's units (the player's starts at
## START_SIZE), laid straight at `at` facing `yaw`, in skin 0 (plain), 1 (dusk) or 2 (pale). It eats and is eaten.
func spawn_worm(size: float, at: Vector2, yaw: float, skin: int = 0) -> Worm:
	var w := Worm.new()
	w.name = "Spawned%d" % w.get_instance_id()
	w.desert = desert
	w.size = clampf(size, 1.0, Worm.MAX_SIZE)
	add_child(w)
	w.dress(skin)
	w.settle(at, yaw)
	w.submerge()
	spawned.append(w)
	return w


func drop_worm(w: Node) -> void:
	spawned.erase(w)
	if is_instance_valid(w):
		w.queue_free()


## An AI worm's mind (the arena asks): wanders, hunts what it can eat, keeps from what can eat it.
func make_bot(w: Node) -> Object:
	return WormBot.new(w)


## Whether worms may come up at `p` (x, z): inside the storm wall, clear of it.
func is_playable(p: Vector2) -> bool:
	return desert.playable(p)


# --- eating ----------------------------------------------------------------------------------------------------

## The judge has said `eater` swallowed (`kind`, `slot`) and is now `new_size`: on every screen.
func swallowed(eater: Node, kind: StringName, slot: Variant, new_size: float) -> void:
	var thing := _find(kind, slot)
	if eater is Worm:
		(eater as Worm).set_size(new_size)
		(eater as Worm).ate.emit(kind)
	if thing == null:
		# not drawn near this player (the world is 4 km across): mark it gone all the same, so it is not seen
		# (or claimed) here until it comes back
		_mark_gone(kind, slot)
		return
	if thing is Node3D and _claims.has(thing.uid):
		_claims.erase(thing.uid)
	if thing is Worm or thing is Props.Hull:
		# a worm vanishes down the throat (Worm.swallowed); a harvester plays its own set piece
		thing.swallowed(eater)
		if eater == worm and thing is Worm:
			camera.shake(Worm.RADIUS * (thing as Worm).size * 0.25)
	else:
		# a small thing: drawn into the mouth over a moment, then swallowed (hidden, back later)
		if thing.has_method(&"seize"):
			thing.seize()
		_gulps.append([thing, eater, 0.0])
	if desert.ground and eater is Worm:
		var e := eater as Worm
		var at := e.head + e.forward() * Worm.RADIUS * e.size
		at.y = desert.height_at(at.x, at.z)
		desert.ground.spray.kick(at, Vector3.UP * (6.0 + e.size * 2.0), 8, 1.2, desert.ground.spray_colour, 0.5 * e.size)


## How long eaten things stay gone (the server's numbers): harvesters 25 s, people and prey 40 s.
const HARVESTER_BACK := 25.0
const THING_BACK := 40.0


func _mark_gone(kind: StringName, slot: Variant) -> void:
	if kind == &"worm":
		return
	if kind == &"harvester":
		props.set_gone(int(slot), HARVESTER_BACK)
		return
	if not (slot is Array) or (slot as Array).size() < 2:
		return
	var who: Node = people if kind == &"person" else prey
	if who and who.has_method(&"set_gone"):
		who.set_gone(int(slot[0]), int(slot[1]), THING_BACK)


func _find(kind: StringName, slot: Variant) -> Node:
	if slot is Node:
		return slot if is_instance_valid(slot) else null
	for n in get_tree().get_nodes_in_group(&"edible"):
		if n is Worm:
			continue
		if n.get(&"kind") == kind and n.get(&"slot") == slot:
			return n
	return null


# Each eater (the player's worm, and the arena's own AI worms; never another player's puppet) against everything
# edible: what fits its throat and is in reach is claimed; the player's mouth opens for what is just ahead.
func _eat(delta: float) -> void:
	for uid in _claims.keys():
		_claims[uid][1] -= delta
		if _claims[uid][1] <= 0.0:
			var n: Node = _claims[uid][0]
			if is_instance_valid(n) and n.has_method(&"release"):
				n.release()
			_claims.erase(uid)
	_gulping(delta)
	var eaters: Array[Worm] = []
	if input_enabled and not worm.eaten:
		eaters.append(worm)
	if arena:
		for w in spawned:
			if not w.puppet and not w.eaten and arena.bots.has(int(w.get_meta(&"net_id", 0))):
				eaters.append(w)
	if eaters.is_empty():
		return
	var things := get_tree().get_nodes_in_group(&"edible")
	for eater in eaters:
		var mouth := eater.head + eater.forward() * Worm.RADIUS * eater.size
		var r := Worm.RADIUS * eater.size
		for thing in things:
			if thing == eater or not (thing is Node3D) or not thing.is_visible_in_tree():
				continue
			if thing is Worm and (thing.eaten or thing.centres.is_empty()):
				continue
			var uid: String = thing.uid
			if _claims.has(uid):
				continue
			var wide: float = thing.girth() if thing is Worm else float(thing.size)
			if wide > eater.throat():
				continue
			var near := _distance(mouth, thing, r)
			# the player's mouth opens for something it could eat just ahead
			if eater == worm and near < r * 4.0 and (thing.global_position - eater.head).dot(eater.forward()) > 0.0:
				worm.bite = 0.4
			if near > 0.0:
				continue
			if thing.has_method(&"can_take") and not thing.can_take(eater):
				continue
			_claim(eater, thing)


# How far `thing` is outside the reach of a mouth at `mouth` (r: the eater's radius); 0 or less: in reach.
func _distance(mouth: Vector3, thing: Node3D, r: float) -> float:
	if thing is Worm:
		var best := INF
		var other := thing as Worm
		for k in range(0, other.centres.size(), 2):
			best = minf(best, mouth.distance_to(other.centres[k]))
		return best - (r * 1.3 + Worm.RADIUS * other.size)
	var reach: float = thing.reach() if thing.has_method(&"reach") else r * 1.6 + float(thing.size) * 0.5
	var d := thing.global_position - mouth
	if absf(d.y) > r * 2.5 + float(thing.size) and not thing.has_method(&"reach"):
		return absf(d.y)
	return Vector2(d.x, d.z).length() - reach


func _claim(eater: Worm, thing: Node) -> void:
	var slot: Variant = thing if thing is Worm else thing.get(&"slot")
	_claims[thing.uid] = [thing, CLAIM_WAIT]
	if not (thing is Worm) and thing.has_method(&"seize"):
		thing.seize()
	if arena:
		arena.claim(eater, thing.kind, slot)
	else:
		# no arena: judged here, by the server's rules
		var gain: float = thing.food
		swallowed(eater, thing.kind, slot, minf(Worm.MAX_SIZE, sqrt(eater.size * eater.size + gain)))


func _gulping(delta: float) -> void:
	for k in range(_gulps.size() - 1, -1, -1):
		var g: Array = _gulps[k]
		var thing: Node3D = g[0]
		var eater: Worm = g[1]
		g[2] += delta
		if not is_instance_valid(thing) or not is_instance_valid(eater):
			_gulps.remove_at(k)
			continue
		var mouth := eater.head + eater.forward() * Worm.RADIUS * eater.size * 0.6
		thing.global_position = thing.global_position.lerp(mouth, 1.0 - exp(-8.0 * delta))
		eater.bite = maxf(eater.bite, 0.3)
		if g[2] >= 0.35:
			_tell_swallowed(thing, eater)
			_gulps.remove_at(k)


# swallowed(by) or swallowed(): edible things may take the eater or not.
func _tell_swallowed(thing: Node, eater: Node) -> void:
	if thing.get_method_argument_count(&"swallowed") >= 1:
		thing.swallowed(eater)
	else:
		thing.swallowed()


# --- the repeating world ---------------------------------------------------------------------------------------

## The world repeats: when the head goes past an edge of the square, everything goes back a whole square (the
## arena moves its worms in `arena.shift`).
func _wrap() -> void:
	if Desert.PERIOD <= 0.0:
		return
	var by := Vector3.ZERO
	if worm.head.x > Desert.HALF:
		by.x = -Desert.SIDE
	elif worm.head.x < -Desert.HALF:
		by.x = Desert.SIDE
	if worm.head.z > Desert.HALF:
		by.z = -Desert.SIDE
	elif worm.head.z < -Desert.HALF:
		by.z = Desert.SIDE
	if by == Vector3.ZERO:
		return
	worm.shift(by)
	if wild:
		wild.shift(by)
	props.shift(by)
	desert.shift(by)
	wake.shift(by)
	sense.shift(by)
	storms.shift(by)
	if people and people.has_method(&"shift"):
		people.shift(by)
	if prey and prey.has_method(&"shift"):
		prey.shift(by)
	camera.global_position += by
	if arena:
		arena.shift(by)


func _actions() -> void:
	var keys := {
		&"steer_left": [KEY_A, KEY_LEFT], &"steer_right": [KEY_D, KEY_RIGHT],
		&"boost": [KEY_W, KEY_UP, KEY_SHIFT], &"dive": [KEY_S, KEY_DOWN], &"breach": [KEY_SPACE],
	}
	var pad_buttons := {&"dive": JOY_BUTTON_B, &"breach": JOY_BUTTON_A}
	for action: StringName in keys:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action, 0.25)
		for key: Key in keys[action]:
			var press := InputEventKey.new()
			press.physical_keycode = key
			InputMap.action_add_event(action, press)
		if pad_buttons.has(action):
			var button := InputEventJoypadButton.new()
			button.button_index = pad_buttons[action]
			InputMap.action_add_event(action, button)
	for spec in [[&"steer_left", -1.0], [&"steer_right", 1.0]]:
		var stick := InputEventJoypadMotion.new()
		stick.axis = JOY_AXIS_LEFT_X
		stick.axis_value = spec[1]
		InputMap.action_add_event(spec[0], stick)
	var trigger := InputEventJoypadMotion.new()
	trigger.axis = JOY_AXIS_TRIGGER_RIGHT
	trigger.axis_value = 1.0
	InputMap.action_add_event(&"boost", trigger)
