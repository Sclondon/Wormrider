class_name WildWorms
extends Node3D
## Wild worms roaming the desert round the player (the user, 2026-12-20: "Lets add other worms as well"; how they
## behave is Claude's pick). A few at a time, smaller than the ridden one and in other skins (the same model, its
## picture swapped: no shader of their own). They wander, ride the surface, dive, breach now and then and plough
## furrows like the player's. They don't hunt and nothing scores.
##
## - Kept near: each is put down 260-400 m off, ahead of the player and to one side, and taken away and put down
##   again when it falls more than 650 m behind.
## - Cheap far off: posed every other frame past 200 m, every third past 400 m.
## - Not through one another (Claude's pick): a wild worm steers away from the player's worm and from the others when
##   it comes within 120 m of any of their segments, and if its head still comes within 6 m of their skin it is
##   pushed out. The player's worm is never pushed: it is the one being steered by a person.

const COUNT := 3
## How near another worm's body a wild one turns away, metres.
const KEEP := 240.0
## How much room their head is kept from another worm's skin at the last, metres.
const ROOM := 12.0
## Their skins (Worm.SKINS): dusk, pale, plain.
const SKINS := [1, 2, 0]
## Their sizes, as shares of the player's worm when each is put down: some smaller (food), some bigger.
const SIZES := [0.6, 1.4, 0.85]
## How long a swallowed one is gone before another is put down.
const BACK_AFTER := 10.0

var desert: Desert
var player: Worm
var worms: Array[Worm] = []

var _wander: Array[float] = []
var _gone: Array[float] = []
var _clock := 0.0
var _rng := RandomNumberGenerator.new()


func start() -> void:
	_rng.seed = 2026
	for k in COUNT:
		var worm := Worm.new()
		worm.name = "Wild%d" % k
		worm.desert = desert
		worm.size = clampf(player.size * SIZES[k % SIZES.size()], 1.0, Worm.MAX_SIZE)
		add_child(worm)
		worm.dress(SKINS[k % SKINS.size()])
		worms.append(worm)
		_wander.append(_rng.randf() * 100.0)
		_gone.append(0.0)
		_place(worm, k)


# Down somewhere off ahead and to one side of the player, heading across its way.
func _place(worm: Worm, k: int) -> void:
	var ahead := player.heading + (1.0 if k % 2 == 0 else -1.0) * _rng.randf_range(0.5, 1.4)
	var far := _rng.randf_range(520.0, 800.0)
	var at := Vector2(player.head.x, player.head.z) + Vector2(-sin(ahead), -cos(ahead)) * far
	worm.set_size(player.size * SIZES[k % SIZES.size()], true)
	worm.settle(at, ahead + _rng.randf_range(-1.2, 1.2))
	# down under the sand at first, so it is never seen appear: it surfaces when its dive ends
	worm.submerge()
	_wander[k] = 30.5 - fmod(_clock, 40.0)
	worm.speed = worm.cruise() * _rng.randf_range(0.6, 0.85)


func _process(delta: float) -> void:
	if player == null:
		return
	_clock += delta
	for k in worms.size():
		var worm := worms[k]
		if worm.eaten:
			_gone[k] += delta
			if _gone[k] > BACK_AFTER:
				_gone[k] = 0.0
				_place(worm, k)
			continue
		var to_player := Vector2(worm.head.x - player.head.x, worm.head.z - player.head.z)
		var far := to_player.length()
		if far > Desert.FOG_END + 300.0:
			_place(worm, k)
			continue
		worm.pose_every = 1 if far < 400.0 else (2 if far < 800.0 else 3)
		# wander: a slow, changing weave
		var t := _clock + _wander[k]
		var steer := sin(t * 0.21) * 0.6 + sin(t * 0.57 + 1.3) * 0.3
		# keep away from the player's worm and the others
		var away := _away(worm, player)
		for other in worms:
			if other != worm:
				away += _away(worm, other)
		if away.length() > 0.01:
			var f := Vector2(worm.forward().x, worm.forward().z)
			var side := f.x * away.y - f.y * away.x          # >0: what to keep from is on its right... steer left
			steer = clampf(-signf(side) * 1.0, -1.0, 1.0) if absf(side) > 0.001 else 1.0
		worm.brain.steer = steer
		worm.brain.boost = false
		# dive for a while now and then; breach now and then
		worm.brain.dive = fmod(t, 40.0) > 30.0
		if not worm.brain.dive and fmod(t, 23.0) < delta and worm.breach_ready >= 1.0:
			worm.brain.breach = true
		_push_out(worm, player)


# Which way, and how much, `worm` should keep from `other`'s body: from the nearest segment within KEEP.
func _away(worm: Worm, other: Worm) -> Vector2:
	var nearest := INF
	var from := Vector2.ZERO
	var head := Vector2(worm.head.x, worm.head.z)
	for c in other.centres:
		var d := head - Vector2(c.x, c.z)
		var l := d.length()
		if l < nearest:
			nearest = l
			from = d
	if nearest > KEEP or nearest < 0.001:
		return Vector2.ZERO
	return from / nearest * (KEEP - nearest)


# The last word: its head never goes inside the other's body.
func _push_out(worm: Worm, other: Worm) -> void:
	var reach := Worm.RADIUS * (worm.size + other.size) + ROOM
	for c in other.centres:
		var d := Vector2(worm.head.x - c.x, worm.head.z - c.z)
		var l := d.length()
		if l < reach and absf(worm.head.y - c.y) < reach:
			var out := (d / l if l > 0.01 else Vector2.RIGHT) * (reach - l)
			worm.head.x += out.x
			worm.head.z += out.y


## Moves them with the world when it shifts back a square.
func shift(by: Vector3) -> void:
	for worm in worms:
		worm.shift(by)


## How close any wild worm's body has come to the player's (skin to skin, metres): for tests.
func nearest_to_player() -> float:
	var best := INF
	for worm in worms:
		if worm.eaten:
			continue
		for a in worm.centres:
			for b in player.centres:
				best = minf(best, a.distance_to(b) - Worm.RADIUS * (worm.size + player.size))
	return best
