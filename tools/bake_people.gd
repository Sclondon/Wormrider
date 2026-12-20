extends RefCounted
## The desert people for tools/bake_motion.gd: GameCommon's boy dressed in the desert suit (models/suited.glb,
## tools/build_suited.py) on a Figure, his own walk and run (CharacterRig's) baked to res://anims/suited.res, which
## BakedMotion plays for every one of them (scripts/people.gd).
##   godot --headless --path . --audio-driver Dummy --fixed-fps 60 -s res://tools/bake_motion.gd -- \
##       res://tools/bake_people.gd suited


static func make(_what: String) -> Node3D:
	# (People's own Figure, for its rig: plain CharacterRig lacks the `always_on_fours` the baker reads)
	var body := People.Walker.new()
	body.model = load("res://models/suited.glb")
	body.cel_shaded = false
	body.dusty = false
	body.walk_speed = People.WALK
	body.run_speed = People.RUN
	return body
