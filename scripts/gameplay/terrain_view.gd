## Draws the map: textured ground, water, rocks and trees, and ore crystals.
class_name TerrainView
extends Node3D

const GROUND_SHADER := "res://scripts/gameplay/ground.gdshader"
const TEXTURE_TILES := 16.0

var _map: MapData
var _ore: MultiMeshInstance3D
var _ore_signature := -1


func build(map: MapData) -> void:
	_map = map
	for child in get_children():
		child.queue_free()
	_add_ground()
	_add_water()
	_add_scatter()
	_ore = MultiMeshInstance3D.new()
	_ore.multimesh = MultiMesh.new()
	_ore.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_ore.multimesh.mesh = _prop_mesh("ore", _fallback_crystal())
	_ore.name = "Ore"
	add_child(_ore)
	_ore_signature = -1
	refresh_ore()


func refresh_ore() -> void:
	var total := _map.total_ore()
	if total == _ore_signature:
		return
	_ore_signature = total
	var cells: Array[int] = []
	for i in _map.ore.size():
		if _map.ore[i] > 0:
			cells.append(i)
	_ore.multimesh.instance_count = cells.size()
	for n in cells.size():
		var i := cells[n]
		var cell := Vector2i(i % _map.width, Fx.div(i, _map.width))
		var amount := float(_map.ore[i]) / MapData.ORE_PER_CELL_MAX
		var s := 0.35 + 0.45 * amount
		var basis := Basis(Vector3.UP, float(i % 7)).scaled(Vector3.ONE * s)
		_ore.multimesh.set_instance_transform(n, Transform3D(basis, WorldSpace.cell_center(cell)))


func _add_ground() -> void:
	var size := Vector2(_map.width, _map.height) * WorldSpace.CELL_SIZE
	var plane := PlaneMesh.new()
	plane.size = size
	var ground := MeshInstance3D.new()
	ground.name = "Ground"
	ground.mesh = plane
	ground.position = Vector3(size.x / 2.0, 0.0, size.y / 2.0)
	var mat := ShaderMaterial.new()
	mat.shader = load(GROUND_SHADER)
	mat.set_shader_parameter("mask", _mask_texture())
	mat.set_shader_parameter("tiles", TEXTURE_TILES)
	for surface: String in ["grass", "dirt", "rock"]:
		var path := ModelLibrary.texture_path(surface, "albedo")
		if path != "" and ResourceLoader.exists(path):
			mat.set_shader_parameter(surface + "_tex", load(path))
	ground.material_override = mat
	add_child(ground)
	var outer := MeshInstance3D.new()
	var outer_plane := PlaneMesh.new()
	outer_plane.size = size * 4.0
	outer.mesh = outer_plane
	outer.position = ground.position - Vector3(0, 0.05, 0)
	outer.material_override = ModelLibrary.flat(Color(0.22, 0.3, 0.18))
	add_child(outer)


func _mask_texture() -> ImageTexture:
	var img := Image.create(_map.width, _map.height, false, Image.FORMAT_RGB8)
	for y in _map.height:
		for x in _map.width:
			var c := Vector2i(x, y)
			var dirt := 1.0 if _map.ore_max[_map.index(c)] > 0 else 0.0
			var rock := 1.0 if _map.terrain_at(c) == MapData.Terrain.ROCK else 0.0
			var water := 1.0 if _map.terrain_at(c) == MapData.Terrain.WATER else 0.0
			img.set_pixel(x, y, Color(dirt, rock, water))
	return ImageTexture.create_from_image(img)


func _add_water() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var any := false
	for y in _map.height:
		for x in _map.width:
			if _map.terrain_at(Vector2i(x, y)) != MapData.Terrain.WATER:
				continue
			any = true
			var o := Vector3(x, 0, y) * WorldSpace.CELL_SIZE + Vector3(0, 0.08, 0)
			var s := WorldSpace.CELL_SIZE
			for v: Vector3 in [
				Vector3.ZERO,
				Vector3(s, 0, 0),
				Vector3(s, 0, s),
				Vector3.ZERO,
				Vector3(s, 0, s),
				Vector3(0, 0, s),
			]:
				st.set_normal(Vector3.UP)
				st.add_vertex(o + v)
	if not any:
		return
	var water := MeshInstance3D.new()
	water.name = "Water"
	water.mesh = st.commit()
	var mat := ModelLibrary.flat(Color(0.1, 0.28, 0.38, 0.8))
	mat.roughness = 0.1
	mat.metallic = 0.3
	water.material_override = mat
	add_child(water)


func _add_scatter() -> void:
	var rocks: Array[Transform3D] = []
	var trees: Array[Transform3D] = []
	for y in _map.height:
		for x in _map.width:
			var c := Vector2i(x, y)
			if _map.terrain_at(c) != MapData.Terrain.ROCK:
				continue
			var h := hash(c)
			var basis := Basis(Vector3.UP, float(h % 628) / 100.0)
			var spot := WorldSpace.cell_center(c)
			if h % 3 == 0:
				trees.append(Transform3D(basis.scaled(Vector3.ONE * 0.45), spot))
			else:
				rocks.append(Transform3D(basis.scaled(Vector3(1.0, 1.4, 1.0)), spot))
	_add_multimesh("Rocks", _prop_mesh("rock", BoxMesh.new()), rocks)
	_add_multimesh("Trees", _prop_mesh("tree", BoxMesh.new()), trees)


func _add_multimesh(node_name: String, mesh: Mesh, transforms: Array[Transform3D]) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = transforms.size()
	for i in transforms.size():
		mm.set_instance_transform(i, transforms[i])
	var node := MultiMeshInstance3D.new()
	node.name = node_name
	node.multimesh = mm
	add_child(node)


func _prop_mesh(role: String, fallback: Mesh) -> Mesh:
	var entry: Dictionary = ModelLibrary.manifest().get(role, {})
	var path := str(entry.get("path", ""))
	if path == "" or not ResourceLoader.exists(path):
		return fallback
	var scene: PackedScene = load(path)
	var instance := scene.instantiate()
	var meshes := instance.find_children("*", "MeshInstance3D", true, false)
	var mesh: Mesh = fallback if meshes.is_empty() else (meshes[0] as MeshInstance3D).mesh
	instance.free()
	return mesh


func _fallback_crystal() -> Mesh:
	var prism := PrismMesh.new()
	prism.size = Vector3(0.8, 1.0, 0.8)
	prism.material = ModelLibrary.flat(Color(0.95, 0.75, 0.2))
	return prism
