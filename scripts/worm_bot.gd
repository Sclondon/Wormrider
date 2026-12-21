class_name WormBot
extends RefCounted
## An AI worm's mind (Claude's pick, 2026-12-20): it fills the worm's Brain the way a player's fingers would, so an
## AI worm moves by exactly the rules the player's does. The arena makes one for each AI worm (`main.make_bot`) and
## calls `think(delta)` every frame.
##
## - Hunts: the nearest thing within SEEK m that fits its throat (a smaller worm, a person, prey, a harvester once big
##   enough), steering for it, boosting when close; breaches under a harvester (that is how one is taken).
## - Flees: any worm within FLEE m big enough to swallow it (1.2 times its size) turns it away, boosting.
## - Otherwise wanders on a slow weave, and dives for a while now and then.
## It looks round twice a second, not every frame.

const SEEK := 320.0
const FLEE := 220.0
const LOOK_EVERY := 0.5

var worm: Worm
var _clock := 0.0
var _look := 0.0
var _seed := 0.0
var _goal: Node3D
var _threat: Node3D


func _init(w: Node) -> void:
	worm = w as Worm
	_seed = randf() * 100.0


func think(delta: float) -> void:
	if worm == null or not is_instance_valid(worm) or worm.eaten:
		return
	_clock += delta
	_look -= delta
	if _look <= 0.0:
		_look = LOOK_EVERY
		_look_round()
	var brain := worm.brain
	var t := _clock + _seed
	var steer := sin(t * 0.21) * 0.6 + sin(t * 0.57 + 1.3) * 0.3
	brain.boost = false
	if is_instance_valid(_threat) and _threat.is_visible_in_tree():
		steer = _steer_to(worm.head * 2.0 - _threat.global_position)
		brain.boost = true
	elif is_instance_valid(_goal) and _goal.is_visible_in_tree():
		var at := _goal.global_position
		if _goal is Worm:
			at = (_goal as Worm).head
		steer = _steer_to(at)
		var far := Vector2(at.x - worm.head.x, at.z - worm.head.z).length()
		brain.boost = far < 120.0
		if _goal is Props.Hull and far < Props.SWALLOW_REACH * 1.6 and worm.breach_ready >= 1.0:
			brain.breach = true
	brain.steer = clampf(steer, -1.0, 1.0)
	# dive 10 s in every 40 when not chasing or running
	brain.dive = _goal == null and _threat == null and fmod(t, 40.0) > 30.0


# Which way to steer to head for `at`: -1 left .. 1 right.
func _steer_to(at: Vector3) -> float:
	var to := Vector2(at.x - worm.head.x, at.z - worm.head.z)
	if to.length() < 0.01:
		return 0.0
	var f := Vector2(worm.forward().x, worm.forward().z)
	var turn := f.angle_to(to.normalized())
	# (heading goes down with steer: a positive angle in x, z is a turn to the right)
	return clampf(turn * 2.0, -1.0, 1.0)


func _look_round() -> void:
	_goal = null
	_threat = null
	var tree := worm.get_tree()
	if tree == null:
		return
	var me := Vector2(worm.head.x, worm.head.z)
	var best := SEEK
	for thing in tree.get_nodes_in_group(&"edible"):
		if thing == worm or not (thing is Node3D) or not thing.is_visible_in_tree():
			continue
		var at: Vector3 = (thing as Worm).head if thing is Worm else (thing as Node3D).global_position
		var far := me.distance_to(Vector2(at.x, at.z))
		if thing is Worm:
			var other := thing as Worm
			if other.eaten:
				continue
			if other.size >= worm.size * 1.2 and far < FLEE:
				_threat = other
			if other.girth() > worm.throat():
				continue
		elif float(thing.size) > worm.throat():
			continue
		if far < best:
			best = far
			_goal = thing
	if _threat:
		_goal = null
