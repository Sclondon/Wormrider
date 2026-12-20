class_name Rocks
extends Node3D
## The red rock country's sandstone: mesas, spires and outcrops (`models/rocks.glb`, built by `tools/build_rocks.py`)
## scattered where the desert is red rock, drawn as one MultiMesh per kind, each with a solid body to stand on.
## The square of desert repeats, so every rock is laid in it and on the eight squares round it as well.
##
## A worm can't go through rock (Claude's pick, 2026-12-20): it is turned aside along the rock's foot, as a worm in
## sand would be by stone it can't swim. `push` says how.

const MODEL := "res://models/rocks.glb"
## kind: [how many, smallest and largest size, its foot's radius at size 1 (metres), how tall at size 1]
const KINDS := {
	"rock_mesa": [5, Vector2(0.8, 1.2), 24.0, 26.0],
	"rock_spire": [12, Vector2(0.7, 1.3), 4.5, 17.0],
	"rock_outcrop": [22, Vector2(0.6, 1.4), 8.0, 6.5],
}

## Every rock in the middle square: Vector4(x, z, foot radius, top height in the world).
var placed: Array[Vector4] = []


func lay(desert: Desert) -> void:
	var scene: Node3D = (load(MODEL) as PackedScene).instantiate()
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261221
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
			if desert.share(Desert.Biome.RED_ROCK, at.x, at.y) < 0.75:
				continue
			var size := rng.randf_range(spec[1].x, spec[1].y)
			var foot: float = spec[2] * size
			if _crowded(at, foot):
				continue
			# sit it on the lowest sand under its foot, so it never floats on a slope
			var ground := INF
			for k in 8:
				var a := TAU * k / 8.0
				ground = minf(ground, desert.height_at(at.x + cos(a) * foot * 0.8, at.y + sin(a) * foot * 0.8))
			ground = minf(ground, desert.height_at(at.x, at.y)) - 0.3
			var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * size)
			mine.append(Transform3D(basis, Vector3(at.x, ground, at.y)))
			placed.append(Vector4(at.x, at.y, foot, ground + spec[3] * size))
		_draw(source.mesh, mine)
	scene.free()


func _crowded(at: Vector2, foot: float) -> bool:
	for p in placed:
		var d := at - Vector2(p.x, p.y)
		d.x = wrapf(d.x, -Desert.HALF, Desert.HALF)
		d.y = wrapf(d.y, -Desert.HALF, Desert.HALF)
		if d.length() < foot + p.z + 25.0:
			return true
	return false


func _draw(mesh: Mesh, mine: Array[Transform3D]) -> void:
	if mine.is_empty():
		return
	var many := MultiMesh.new()
	many.transform_format = MultiMesh.TRANSFORM_3D
	many.mesh = mesh
	many.instance_count = mine.size() * 9
	var shape := mesh.create_convex_shape()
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


## Where a body `radius` wide at `at` must go to be clear of every rock it is below the top of (the same point if it
## is clear), in the repeating square.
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

