extends Node3D
## Wormrider (placeholder name): be a giant sand worm crossing a desert of four kinds of country. Builds the desert,
## the worm, the wild worms, the chase camera and the gestures, and turns the player's input into the worm's steering.
##
## Keys: A/D or the arrows steer, W/Up/Shift boost, S/Down dive (on and off), Space breach. A pad: left stick, right
## trigger boost, B dive, A breach. Touch (and the mouse, button held): gestures, see
## Gestures; nothing is drawn on screen.

var desert: Desert
var worm: Worm
## What the fine sand follows: the worm's head (Rider, models/rider.glb and tools/build_rider.py are retired, kept).
var focus: Node3D
var camera: ChaseCamera
## The touch and mouse gestures (nothing drawn: the user, 2026-12-20, "with no ui"). The old on-screen buttons,
## Hud and PadButton, are retired, kept unused.
var gestures: Gestures
var wild: WildWorms
var props: Props
## Set by tests: the worm steers itself (a slow weave, a breach now and then) and nothing is read from the player.
var autopilot := false

var _clock := 0.0


func _ready() -> void:
	_actions()
	desert = Desert.new()
	desert.name = "Desert"
	add_child(desert)

	worm = Worm.new()
	worm.name = "Worm"
	worm.desert = desert
	# four times the model (the user, 2026-12-20: "the worms too small", then "the rider is still way too big relative
	# to the worm, or the worm is too small"): about 240 m long, 12 m in radius
	worm.size = 4.0
	add_child(worm)

	# no rider (the user, 2026-12-20: "Rather than having a rider you should just be the worm itself"); the fine sand
	# and its furrows follow the head
	focus = Node3D.new()
	focus.name = "Focus"
	add_child(focus)
	desert.build(focus)
	worm.settle(Vector2(0.0, 40.0), 0.0)
	focus.global_position = worm.head

	wild = WildWorms.new()
	wild.name = "Wild"
	wild.desert = desert
	wild.player = worm
	add_child(wild)
	wild.start()

	props = Props.new()
	props.name = "Props"
	props.desert = desert
	props.player = worm
	add_child(props)
	props.start()
	desert.props = props

	# the suited desert people (scripts/people.gd, the art agent's): they read desert, worm and wild from here
	add_child(People.new())

	camera = ChaseCamera.new()
	camera.name = "Camera"
	camera.worm = worm
	camera.desert = desert
	camera.far = Desert.FOG_END + 100.0
	add_child(camera)
	camera.current = true
	camera.snap()
	props.camera = camera

	gestures = Gestures.new()
	gestures.name = "Gestures"
	add_child(gestures)
	gestures.flicked_up.connect(func() -> void:
		if not autopilot:
			worm.breach())
	gestures.flicked_down.connect(func() -> void:
		if not autopilot:
			worm.diving = not worm.diving)


func _process(delta: float) -> void:
	_clock += delta
	if autopilot:
		worm.steer = sin(_clock * 0.35) * 0.7
		worm.boost = fmod(_clock, 12.0) > 8.0
		if fmod(_clock, 9.0) < delta:
			worm.breach()
	else:
		var keys := Input.get_axis(&"steer_left", &"steer_right")
		worm.steer = keys if absf(keys) > absf(gestures.steer) else gestures.steer
		worm.boost = Input.is_action_pressed(&"boost") or gestures.boost
		if Input.is_action_just_pressed(&"dive"):
			worm.diving = not worm.diving
		if Input.is_action_just_pressed(&"breach"):
			worm.breach()
	focus.global_position = worm.head
	_wrap()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and gestures:
		gestures.release_all()


## The dunes repeat: when the head goes past an edge of the square, everything goes back a whole square.
func _wrap() -> void:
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
	wild.shift(by)
	props.shift(by)
	camera.global_position += by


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
