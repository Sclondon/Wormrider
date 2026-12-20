extends SceneTree
## Finds meshes drawn inside out (the user, 2026-11-06, of the crawl pipes across the halls: "The swere pipe renders
## inside out. You seem to do that a lot so make sure to always check for that"). Godot's front faces wind clockwise
## as seen; a triangle whose winding puts its front against its own normals is inside out. Each mesh is sampled and
## named when more than SHARE of its triangles are. Looks at every .glb under the folders given, and at every mesh
## of a solo round (made in code: pipes, ivy, rooms), headless:
##
##     godot --headless --audio-driver Dummy --path . -s res://tools/winding_check.gd [-- --dirs=models]
##
## Prints INSIDE OUT lines, then WINDING OK or WINDING BAD (n).
## (Meshes meant to be seen from inside, or two-sided cards, will show up too: read the list, don't just count it.)

const SHARE := 0.5
const SAMPLE := 3000

var main: Node
var bad := 0
var seen := {}


func _initialize() -> void:
	_run()


func _arg(name: String, fallback: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a == "--" + name:
			return "yes"
		if a.begins_with("--%s=" % name):
			return a.get_slice("=", 1)
	return fallback


func _run() -> void:
	for dir in _arg("dirs", "models").split(","):
		_scan_dir("res://" + dir)
	print("WINDING OK" if bad == 0 else "WINDING BAD (%d)" % bad)
	quit(0 if bad == 0 else 1)


func _scan_dir(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	for sub in dir.get_directories():
		if not sub.begins_with("."):
			_scan_dir(path + "/" + sub)
	for file in dir.get_files():
		if file.ends_with(".glb"):
			var scene := load(path + "/" + file) as PackedScene
			if scene:
				var made := scene.instantiate()
				_scan_node(made, path + "/" + file)
				made.free()


func _scan_node(node: Node, where: String) -> void:
	for found in node.find_children("*", "MeshInstance3D", true, false) + node.find_children("*", "MultiMeshInstance3D", true, false):
		var mesh: Mesh = null
		if found is MeshInstance3D:
			mesh = (found as MeshInstance3D).mesh
		elif (found as MultiMeshInstance3D).multimesh:
			mesh = (found as MultiMeshInstance3D).multimesh.mesh
		if mesh == null or seen.has(mesh):
			continue
		seen[mesh] = true
		var override: Material = (found as GeometryInstance3D).material_override
		_check(mesh, "%s: %s" % [where, node.get_path_to(found) if node.is_ancestor_of(found) else found.name], override)


## Whether `material` draws both sides (then inside out only lights it wrong; one-sided, it is seen through).
static func _two_sided(material: Material) -> bool:
	if material is BaseMaterial3D:
		return (material as BaseMaterial3D).cull_mode == BaseMaterial3D.CULL_DISABLED
	if material is ShaderMaterial and (material as ShaderMaterial).shader:
		return (material as ShaderMaterial).shader.code.contains("cull_disabled")
	return false


func _check(mesh: Mesh, name: String, override: Material = null) -> void:
	# (Godot's own shapes, spheres and planes, are wound right)
	if not mesh is ArrayMesh:
		return
	for s in mesh.get_surface_count():
		if mesh.surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
			continue
		var arrays := mesh.surface_get_arrays(s)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		if arrays[Mesh.ARRAY_NORMAL] == null:
			continue
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var order: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		var count := (order.size() if not order.is_empty() else points.size()) / 3
		if count == 0:
			continue
		var step := maxi(1, count / SAMPLE)
		var wrong := 0
		var looked := 0
		for t in range(0, count, step):
			var i0 := order[t * 3] if not order.is_empty() else t * 3
			var i1 := order[t * 3 + 1] if not order.is_empty() else t * 3 + 1
			var i2 := order[t * 3 + 2] if not order.is_empty() else t * 3 + 2
			var face := (points[i2] - points[i0]).cross(points[i1] - points[i0])
			if face.length_squared() < 1e-14:
				continue
			looked += 1
			# (clockwise front: its front is (c - a) x (b - a); against the normals, it is inside out)
			if face.dot(normals[i0] + normals[i1] + normals[i2]) < 0.0:
				wrong += 1
		if looked > 0 and float(wrong) / looked > SHARE:
			bad += 1
			var material: Material = override if override else mesh.surface_get_material(s)
			print("INSIDE OUT %s surface %d: %d of %d triangles%s" % [name, s, wrong, looked, " (two-sided: lit wrong)" if _two_sided(material) else " (ONE-SIDED: seen through)"])
