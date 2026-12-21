class_name Rocks
extends Node3D
## The red rock country's stone (`models/rocks.glb`, built by `tools/build_rocks.py`; second set, 2026-12-20, after
## the user's "The rock formations need to more otherworldly"): arches, leaning blades, mushroom hoodoos, needles,
## balanced stacks and great curved horns, scattered where the desert is red rock, drawn as one MultiMesh per kind,
## each with a solid body to stand on (the exact shape: a worm can go through an arch). The square of desert
## repeats, so every rock is laid in it and on the eight squares round it as well.
##
## A worm can't go through rock (Claude's pick, 2026-12-20): it is turned aside along the rock's foot, as a worm in
## sand would be by stone it can't swim. Each kind has posts where it stands in the sand (an arch's two feet, a
## blade's length); `push` keeps worms out of them, so a worm threads an arch between its feet.

const MODEL := "res://models/rocks.glb"
## Every rock is drawn this many times its model (for the 240 m worm, so it can still thread the arches).
const SCALE := 2.0
## kind: [how many, smallest and largest size, how far round it must be clear of other rocks (at size 1),
##        its posts at size 1 as Vector3(x, z in the model, radius), how tall at size 1]
## (The model's +Y up is Godot's; its Blender -Y is Godot's +Z: the posts are in Godot's terms.)
const KINDS := {
	"rock_arch": [4, Vector2(0.9, 1.15), 34.0, [Vector3(24.0, 0.0, 7.5), Vector3(-24.0, 0.0, 7.5)], 26.0],
	"rock_blade": [5, Vector2(0.8, 1.2), 18.0, [Vector3(0.0, -10.0, 4.0), Vector3(0.0, 0.0, 4.5), Vector3(0.0, 10.0, 4.0)], 60.0],
	"rock_hoodoo": [7, Vector2(0.8, 1.25), 12.0, [Vector3(0.0, 0.0, 9.0)], 36.0],
	"rock_needle": [8, Vector2(0.7, 1.3), 11.0, [Vector3(0.0, 0.0, 9.5)], 72.0],
	"rock_stack": [6, Vector2(0.8, 1.2), 14.0, [Vector3(0.0, 0.0, 11.0)], 36.0],
	"rock_horn": [3, Vector2(0.9, 1.2), 18.0, [Vector3(0.0, 0.0, 7.5)], 58.0],
}

## Every rock post in the middle square: Vector4(x, z, radius, top height in the world).
var placed: Array[Vector4] = []
# Where each rock stands and how far round it is kept clear: Vector3(x, z, clear radius).
var _spots: Array[Vector3] = []


func lay(desert: Desert) -> void:
	var scene: Node3D = (load(MODEL) as PackedScene).instantiate()
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261222
	for kind: String in KINDS:
		var spec: Array = KINDS[kind]
		var source := scene.find_child(kind, true, false) as MeshInstance3D
		if source == null:
			push_warning("rocks.glb has no " + kind)
			continue
		var mine: Array[Transform3D] = []
		var tries := 0
		while mine.size() < spec[0] and tries < 4000:
			tries += 1
			var at := Vector2(rng.randf_range(-Desert.HALF, Desert.HALF), rng.randf_range(-Desert.HALF, Desert.HALF))
			if desert.share(Desert.Biome.RED_ROCK, at.x, at.y) < 0.7:
				continue
			var size := rng.randf_range(spec[1].x, spec[1].y) * SCALE
			var clear: float = spec[2] * size
			if _crowded(at, clear):
				continue
			var yaw := rng.randf() * TAU
			var basis := Basis(Vector3.UP, yaw).scaled(Vector3.ONE * size)
			# sit it on the lowest sand under its posts, so it never floats on a slope
			var ground := desert.height_at(at.x, at.y)
			for post: Vector3 in spec[3]:
				var p := basis * Vector3(post.x, 0.0, post.y)
				for k in 6:
					var a := TAU * k / 6.0
					ground = minf(ground, desert.height_at(at.x + p.x + cos(a) * post.z * size * 0.8, at.y + p.z + sin(a) * post.z * size * 0.8))
			ground -= 0.3
			mine.append(Transform3D(basis, Vector3(at.x, ground, at.y)))
			_spots.append(Vector3(at.x, at.y, clear))
			for post: Vector3 in spec[3]:
				var p := basis * Vector3(post.x, 0.0, post.y)
				placed.append(Vector4(at.x + p.x, at.y + p.z, post.z * size, ground + spec[4] * size))
		_draw(source.mesh, mine)
	scene.free()


func _crowded(at: Vector2, clear: float) -> bool:
	for spot in _spots:
		var d := at - Vector2(spot.x, spot.y)
		d.x = wrapf(d.x, -Desert.HALF, Desert.HALF)
		d.y = wrapf(d.y, -Desert.HALF, Desert.HALF)
		# room between them for the big worm to weave through
		if d.length() < clear + spot.z + 20.0 * SCALE:
			return true
	return false


func _draw(mesh: Mesh, mine: Array[Transform3D]) -> void:
	if mine.is_empty():
		return
	var many := MultiMesh.new()
	many.transform_format = MultiMesh.TRANSFORM_3D
	many.mesh = mesh
	many.instance_count = mine.size() * 9
	# its exact shape (an arch must be open underneath), as solid ground that never moves
	var shape := mesh.create_trimesh_shape()
	var n := 0
	for dx in [-1, 0, 1]:
		for dz in [-1, 0, 1]:
			for t in mine:
				var moved := t.translated(Vector3(dx, 0, dz) * Desert.SIDE)
				many.set_instance_transform(n, moved)
				n += 1
				var body := StaticBody3D.new()
				var collider := CollisionShape3D.new()
				collider.shape = shape
				body.add_child(collider)
				body.transform = moved
				add_child(body)
	var drawn := MultiMeshInstance3D.new()
	drawn.multimesh = many
	add_child(drawn)


## Where a body `radius` wide at `at` must go to be clear of every rock post it is below the top of (the same point
## if it is clear), in the repeating square.
func push(at: Vector3, radius: float) -> Vector3:
	for p in placed:
		if at.y > p.w:
			continue
		var d := Vector2(at.x - p.x, at.z - p.y)
		d.x = wrapf(d.x, -Desert.HALF, Desert.HALF)
		d.y = wrapf(d.y, -Desert.HALF, Desert.HALF)
		var reach := p.z + radius
		var far := d.length()
		if far < reach:
			var out := (d / far if far > 0.01 else Vector2.RIGHT) * (reach - far)
			at.x += out.x
			at.z += out.y
	return at
