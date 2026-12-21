class_name Rider
## RETIRED (2026-12-20, the user: "Rather than having a rider you should just be the worm itself"). Kept, unused.
extends Node3D
## The rider: GameCommon's boy (character-controller's model and looks) standing on the worm's back, playing the
## riding clip keyed in Blender (models/rider.glb, tools/build_rider.py), with two ropes from his fists to the plates
## ahead of him. Main sets his place each frame from `Worm.rider_frame()`.
##
## Turned out with `CharacterLook` and cel-shaded with `Toon`, as the boy is everywhere else; nothing poses him in
## code (no CharacterRig): the clip does all of it. The ropes are the one thing placed live: each is stretched from
## a fist to its hook point on the worm.

const MODEL := "res://models/rider.glb"
## Claude's pick of a turn-out (placeholder): sand-pale shirt, dark trousers and braces, the plain bowl cut, the
## mannequin face, no cap.
const LOOK := {
	"face": "mannequin", "hair": "bowl", "outfit": "trousers", "cap": false,
	"colours": {"shirt": Color(0.86, 0.8, 0.68), "overalls": Color(0.3, 0.24, 0.2), "braces": Color(0.45, 0.28, 0.16),
		"boots": Color(0.22, 0.16, 0.12), "hair": Color(0.16, 0.11, 0.08)},
}
## Where each rope goes into the worm, in the rider's own frame (-Z ahead), metres.
const HOOKS := [Vector3(-0.2, -0.12, -1.35), Vector3(0.2, -0.12, -1.35)]   # left fist, right fist (turned, his left is -X)
## How big he is, as a factor of the boy.
const SIZE := 1.3

## The worm he rides: he takes his place on it each frame, after it has moved.
var worm: Worm

var _model: Node3D
var _skeleton: Skeleton3D
var _hands: Array[int] = []
var _ropes: Array[MeshInstance3D] = []


func _ready() -> void:
	process_priority = 1
	_model = (load(MODEL) as PackedScene).instantiate()
	_model.name = "Model"
	# the model faces +Z; the worm goes -Z
	_model.rotation.y = PI
	# a grown rider: the boy at 1.3 times his size (CharacterLook's grown people run 1.3 to 1.45)
	_model.scale = Vector3.ONE * SIZE
	add_child(_model)
	_skeleton = _model.find_children("*", "Skeleton3D", true, false)[0]
	_dress()
	for side in ["l", "r"]:
		_hands.append(_skeleton.find_bone("finger1b_" + side))
	var rope: MeshInstance3D = _model.find_child("rider_rope", true, false)
	if rope:
		rope.get_parent().remove_child(rope)
		rope.visible = true
		for k in 2:
			var copy: MeshInstance3D = rope if k == 0 else rope.duplicate()
			copy.transform = Transform3D()
			add_child(copy)
			_ropes.append(copy)
	var players := _model.find_children("*", "AnimationPlayer", true, false)
	if players.size() > 0:
		var player: AnimationPlayer = players[0]
		var names := player.get_animation_list()
		if not names.is_empty():
			player.get_animation(names[0]).loop_mode = Animation.LOOP_LINEAR
			player.play(names[0])


func _process(_delta: float) -> void:
	if worm:
		global_transform = worm.rider_frame()
	for k in _ropes.size():
		if k >= _hands.size() or _hands[k] < 0:
			continue
		# (the middle finger's middle joint: curled, it is inside the fist)
		var from := _skeleton.global_transform * _skeleton.get_bone_global_pose(_hands[k]).origin
		var to := global_transform * ((HOOKS[k] as Vector3) * SIZE)
		var rope := _ropes[k]
		var length := from.distance_to(to)
		if length < 0.01:
			continue
		rope.global_transform = Transform3D(Basis.looking_at(to - from, global_transform.basis.y), from)
		rope.scale = Vector3(1.0, 1.0, length)


## Shows one object of each slot as the look says and lays the boy's cel shading over it (CharacterRig.restyle's
## rules, for a model with no rig).
func _dress() -> void:
	var look := CharacterLook.dressed(LOOK)
	var parts: Dictionary = look.get("parts", {})
	var capped: bool = look.get("cap", true)
	var long_hair: bool = look.get("hair", "mullet") == "long"
	for part: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
		var called := String(part.name)
		var option := called.find("__")
		if option >= 0:
			var slot := called.substr(0, option).get_slice("_", called.substr(0, option).get_slice_count("_") - 1)
			part.visible = parts.get(slot, "base") == called.substr(option + 2)
		elif called.ends_with("_boots"):
			part.visible = parts.get("feet", "base") == "base"
		elif called.ends_with("_cap"):
			part.visible = capped
		elif called.ends_with("_crown"):
			part.visible = not capped
		elif called.ends_with("_forelock"):
			part.visible = capped
		elif called.ends_with("_hair_long"):
			part.visible = long_hair
		elif called.ends_with("_hair"):
			part.visible = not long_hair
	Toon.apply(_model, look.get("colours", {}))
