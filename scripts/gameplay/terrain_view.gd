## Draws the map: desert ground with oases (drawn by the ground shader), rocks,
## a few trees by the water, and pumpjacks on the wells.
class_name TerrainView
extends Node3D

const GROUND_SHADER := "res://scripts/gameplay/ground.gdshader"
const TEXTURE_TILES := 16.0
## Ground slot -> texture sets to try, first found wins (desert first, older sets as fallback).
const SURFACES := {
	"base": ["sand", "grass"], "patch": ["cracked_ground", "dirt"], "rock": ["desert_rock", "rock"]
}
const SAND := Color(0.82, 0.7, 0.52)
const ROCK_TINT := Color(0.62, 0.5, 0.38)

var _map: MapData
var _pumps: Dictionary[int, PumpjackView] = {}


func build(map: MapData) -> void:
	_map = map
	for child in get_children():
		child.queue_free()
	_pumps.clear()
	_add_ground()
	_add_scatter()
	for i in _map.oil_max.size():
		if _map.oil_max[i] > 0:
			var pump := PumpjackView.new()
			pump.position = WorldSpace.cell_center(Vector2i(i % _map.width, Fx.div(i, _map.width)))
			pump.rotation.y = float(i % 4) * PI / 2.0
			add_child(pump)
			_pumps[i] = pump
	refresh_wells()


func refresh_wells() -> void:
	for i in _pumps:
		_pumps[i].running = _map.oil[i] > 0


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
	for slot: String in SURFACES:
		var albedo := _texture(slot, "albedo")
		if albedo != null:
			mat.set_shader_parameter(slot + "_tex", albedo)
	var normal := _texture("base", "normal")
	if normal != null:
		mat.set_shader_parameter("base_normal", normal)
	ground.material_override = mat
	add_child(ground)
	var outer := MeshInstance3D.new()
	var outer_plane := PlaneMesh.new()
	outer_plane.size = size * 4.0
	outer.mesh = outer_plane
	outer.position = ground.position - Vector3(0, 0.05, 0)
	var sand := ModelLibrary.flat(SAND)
	sand.albedo_texture = _texture("base", "albedo")
	sand.uv1_scale = Vector3.ONE * TEXTURE_TILES * 4.0
	outer.material_override = sand
	add_child(outer)


func _texture(slot: String, map: String) -> Texture2D:
	for surface: String in SURFACES[slot]:
		var path := ModelLibrary.texture_path(surface, map)
		if path != "" and ResourceLoader.exists(path):
			return load(path)
	return null


func _mask_texture() -> ImageTexture:
	var img := Image.create(_map.width, _map.height, false, Image.FORMAT_RGB8)
	for y in _map.height:
		for x in _map.width:
			var c := Vector2i(x, y)
			var dirt := 1.0 if _near_well(c) else 0.0
			var rock := 1.0 if _map.terrain_at(c) == MapData.Terrain.ROCK else 0.0
			var water := 1.0 if _map.terrain_at(c) == MapData.Terrain.WATER else 0.0
			img.set_pixel(x, y, Color(dirt, rock, water))
	return ImageTexture.create_from_image(img)


func _near_well(cell: Vector2i) -> bool:
	for y in range(-2, 3):
		for x in range(-2, 3):
			if _map.is_well(cell + Vector2i(x, y)):
				return true
	return false


func _near_water(cell: Vector2i) -> bool:
	for offset: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		if _map.terrain_at(cell + offset) == MapData.Terrain.WATER:
			return true
	return false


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
			if h % 3 == 0 and _near_water(c):
				trees.append(Transform3D(basis.scaled(Vector3.ONE * 0.45), spot))
			else:
				rocks.append(Transform3D(basis.scaled(Vector3(1.0, 1.4, 1.0)), spot))
	_add_multimesh("Rocks", _prop_mesh("rock", BoxMesh.new()), rocks)
	(get_node("Rocks") as MultiMeshInstance3D).material_override = ModelLibrary.flat(ROCK_TINT)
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
