## Draws the map: desert ground with oases (drawn by the ground shader), realistic
## desert rock ridges with sand-blended bases, sparse desert shrubs, and pumpjacks on wells.
class_name TerrainView
extends Node3D

const GROUND_SHADER := "res://scripts/gameplay/ground.gdshader"
const ROCK_SHADER := "res://scripts/gameplay/desert_rock.gdshader"
const TEXTURE_TILES := 16.0
## Ground slot -> texture sets to try, first found wins (desert first, older sets as fallback).
const SURFACES := {
	"base": ["sand", "grass"],
	"patch": ["cracked_ground", "dirt"],
	"gravel": ["gravel_desert", "concrete"],
	"rock": ["desert_rock", "rock"],
}
const TEMPERATE_SURFACES := {
	"base": ["temperate_grass", "grass"],
	"patch": ["dirt", "cracked_ground"],
	"gravel": ["gravel_desert", "concrete"],
	"rock": ["temperate_forest", "rock"],
}
const SAND := Color(0.86, 0.8, 0.72)
const TEMPERATE_OUTER := Color(0.24, 0.28, 0.21)
const ROCK_TINT := Color(0.72, 0.58, 0.44)
const DESERT_ROCK_PALETTE := Color(1.02, 0.92, 0.8)
const TEMPERATE_ROCK_PALETTE := Color(0.56, 0.58, 0.54)

var props: MapProps
var _map: MapData
var _biome: String = "desert"
var _pumps: Dictionary[int, PumpjackView] = {}


func build(map: MapData, biome: String = "desert") -> void:
	_map = map
	_biome = biome if biome == "temperate" else "desert"
	for child in get_children():
		# WHY: detach immediately so newly added nodes keep exact names on rebuild.
		remove_child(child)
		child.queue_free()
	_pumps.clear()
	_add_ground()
	var bridge_view := BridgeView.new()
	bridge_view.name = "Bridges"
	add_child(bridge_view)
	bridge_view.build(map, _biome)
	var landmarks_view := MapLandmarksView.new()
	landmarks_view.name = "Landmarks"
	add_child(landmarks_view)
	landmarks_view.build(map, _biome)
	var rock_cover_view := RockCoverView.new()
	rock_cover_view.name = "RockCoverEdges"
	add_child(rock_cover_view)
	rock_cover_view.build(map, _biome)
	_add_scatter()
	props = MapProps.new()
	props.name = "Props"
	add_child(props)
	props.build(map, _biome)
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
	var is_temp := _biome == "temperate"
	var mat := ShaderMaterial.new()
	mat.shader = load(GROUND_SHADER)
	mat.set_shader_parameter("mask", _mask_texture())
	mat.set_shader_parameter("tiles", TEXTURE_TILES)
	mat.set_shader_parameter("biome_temperate", 1.0 if is_temp else 0.0)
	for slot: String in SURFACES:
		var albedo := _texture(slot, "albedo")
		if albedo != null:
			mat.set_shader_parameter(slot + "_tex", albedo)
	for n_slot: String in ["base", "patch", "gravel"]:
		var normal := _texture(n_slot, "normal")
		if normal != null:
			mat.set_shader_parameter(n_slot + "_normal", normal)
	ground.material_override = mat
	add_child(ground)
	var outer := MeshInstance3D.new()
	var outer_plane := PlaneMesh.new()
	outer_plane.size = size * 4.0
	outer.mesh = outer_plane
	outer.position = ground.position - Vector3(0, 0.05, 0)
	var outer_mat := ModelLibrary.flat(TEMPERATE_OUTER if is_temp else SAND)
	outer_mat.roughness = 0.94
	outer_mat.albedo_texture = _texture("base", "albedo")
	outer_mat.uv1_scale = Vector3.ONE * TEXTURE_TILES * 4.0
	outer.material_override = outer_mat
	add_child(outer)


func _texture(slot: String, map: String) -> Texture2D:
	var table: Dictionary = TEMPERATE_SURFACES if _biome == "temperate" else SURFACES
	for surface: String in table[slot]:
		var path := ModelLibrary.texture_path(surface, map)
		if path != "" and ResourceLoader.exists(path):
			return load(path)
	return null


func _mask_texture() -> ImageTexture:
	var img := Image.create(_map.width, _map.height, false, Image.FORMAT_RGBA8)
	for y in _map.height:
		for x in _map.width:
			var c := Vector2i(x, y)
			var dirt := maxf(_well_dirt_weight(c), BridgeView.approach_dirt_weight(_map, c))
			var rock := 1.0 if _map.terrain_at(c) == MapData.Terrain.ROCK else 0.0
			var water_info := BridgeView.water_depth_and_bank(_map, c)
			img.set_pixel(x, y, Color(dirt, rock, water_info.x, water_info.y))
	return ImageTexture.create_from_image(img)


func _well_dirt_weight(cell: Vector2i) -> float:
	var min_d := 99.0
	for y in range(-2, 3):
		for x in range(-2, 3):
			if _map.is_well(cell + Vector2i(x, y)):
				min_d = minf(min_d, sqrt(float(x * x + y * y)))
	if min_d > 2.4:
		return 0.0
	# WHY: smooth radial falloff avoids dark blocky squares around oil fields.
	return 1.0 - smoothstep(0.65, 2.35, min_d)


func _rock_neighbors(cell: Vector2i) -> int:
	var count := 0
	for offset: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		if _map.terrain_at(cell + offset) == MapData.Terrain.ROCK:
			count += 1
	return count


func _add_scatter() -> void:
	var is_temp := _biome == "temperate"
	var rock_meshes := _prop_meshes("rock", BoxMesh.new())
	var shrub_meshes := _prop_meshes("conifer" if is_temp else "tree", BoxMesh.new())
	var rock_batches: Array[Array] = []
	var rock_colors: Array[Array] = []
	for i in rock_meshes.size():
		rock_batches.append([])
		rock_colors.append([])
	var shrub_batches: Array[Array] = []
	for i in shrub_meshes.size():
		shrub_batches.append([])
	for y in _map.height:
		for x in _map.width:
			var c := Vector2i(x, y)
			var t := _map.terrain_at(c)
			var spot := WorldSpace.cell_center(c)
			var h := _cell_hash(x, y, 17)
			if t == MapData.Terrain.WATER:
				if h % (3 if is_temp else 4) == 0:
					_add_shore_shrub(shrub_batches, shrub_meshes, c, spot, h)
				continue
			if t != MapData.Terrain.ROCK or MapLoader.is_landmark_cell(_map, c):
				continue
			var neighbors := _rock_neighbors(c)
			var elev := maxi(_map.height_at(c), 1)
			var variant := h % rock_meshes.size()
			var mesh: Mesh = rock_meshes[variant]
			rock_batches[variant].append(_rock_xform(mesh, spot, h, neighbors, 1.0, elev))
			rock_colors[variant].append(_rock_color(h))
			# WHY: place talus boulders only inside multi-rock clusters so edge hulls stay clear.
			var h2 := _cell_hash(x, y, 91)
			if neighbors >= 3 and h2 % 10 < 5:
				var sub_var := h2 % rock_meshes.size()
				var angle := _hash_unit(h2, 3) * TAU
				var dist := 0.35 + _hash_unit(h2, 7) * 0.32
				var sub_spot := spot + Vector3(cos(angle) * dist, 0.0, sin(angle) * dist)
				rock_batches[sub_var].append(
					_rock_xform(rock_meshes[sub_var], sub_spot, h2, neighbors, 0.52, elev)
				)
				rock_colors[sub_var].append(_rock_color(h2))
			if is_temp and neighbors >= 2 and h2 % 3 == 0:
				var cf_angle := _hash_unit(h2, 13) * TAU
				var cf_spot := spot + Vector3(cos(cf_angle) * 0.42, 0.0, sin(cf_angle) * 0.42)
				_add_conifer(shrub_batches, shrub_meshes, cf_spot, h2)
			elif neighbors <= 2 and h2 % (4 if is_temp else 5) == 0:
				var sh_angle := _hash_unit(h2, 11) * TAU
				var sh_spot := spot + Vector3(cos(sh_angle) * 0.45, 0.0, sin(sh_angle) * 0.45)
				if is_temp:
					_add_conifer(shrub_batches, shrub_meshes, sh_spot, h2)
				else:
					_add_shrub(shrub_batches, shrub_meshes, sh_spot, h2)
	for i in rock_meshes.size():
		var xforms: Array[Transform3D] = []
		xforms.assign(rock_batches[i])
		var cols: Array[Color] = []
		cols.assign(rock_colors[i])
		if xforms.is_empty():
			continue
		var mm := _add_multimesh("Rocks_%d" % i, rock_meshes[i], xforms, cols)
		mm.material_override = _desert_rock_material(rock_meshes[i])
		mm.visibility_range_end = 260.0
		mm.visibility_range_end_margin = 18.0
		mm.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	for i in shrub_meshes.size():
		var xforms: Array[Transform3D] = []
		xforms.assign(shrub_batches[i])
		if xforms.is_empty():
			continue
		var sm := _add_multimesh(
			("Conifers_%d" if is_temp else "Shrubs_%d") % i, shrub_meshes[i], xforms, []
		)
		sm.cast_shadow = (
			GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			if is_temp
			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		)
		sm.visibility_range_end = 240.0 if is_temp else 110.0
		sm.visibility_range_end_margin = 18.0 if is_temp else 14.0
		sm.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF


func _rock_xform(
	mesh: Mesh, spot: Vector3, h: int, neighbors: int, size_mul: float, elev: int = 1
) -> Transform3D:
	var aabb := mesh.get_aabb()
	var horiz := maxf(maxf(aabb.size.x, aabb.size.z), 0.1)
	# WHY: keep edge rocks tight to impassable ROCK cell bounds so adjacent tanks never clip.
	var cell_fill := 1.32 if neighbors >= 4 else 1.08
	var base_scale := (WorldSpace.CELL_SIZE * cell_fill) / horiz
	var ridge_boost := 1.0 + float(neighbors) * 0.11 + maxf(float(elev - 1), 0.0) * 0.42
	var sx := base_scale * size_mul * lerpf(0.84, 1.14, _hash_unit(h, 1))
	var sy := base_scale * size_mul * ridge_boost * lerpf(0.75, 1.34, _hash_unit(h, 2))
	var sz := base_scale * size_mul * lerpf(0.84, 1.14, _hash_unit(h, 3))
	var yaw := _hash_unit(h, 4) * TAU
	var pitch := lerpf(-0.18, 0.18, _hash_unit(h, 5))
	var roll := lerpf(-0.18, 0.18, _hash_unit(h, 6))
	var basis := Basis.from_euler(Vector3(pitch, yaw, roll)).scaled(Vector3(sx, sy, sz))
	var jit := 0.28 if neighbors >= 4 else 0.14
	var jx := lerpf(-jit, jit, _hash_unit(h, 7))
	var jz := lerpf(-jit, jit, _hash_unit(h, 8))
	var sink := 0.28 * size_mul + absf(pitch) * 0.5 + absf(roll) * 0.5
	var y_off := -aabb.position.y * sy - sink
	return Transform3D(basis, spot + Vector3(jx, y_off, jz))


func _add_shore_shrub(
	batches: Array[Array], meshes: Array[Mesh], cell: Vector2i, spot: Vector3, h: int
) -> void:
	for offset: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		if (
			_map.terrain_at(cell + offset) == MapData.Terrain.GROUND
			and not _map.is_bridge(cell + offset)
		):
			var edge := (
				Vector3(float(offset.x), 0.0, float(offset.y)) * (WorldSpace.CELL_SIZE * 0.55)
			)
			if _biome == "temperate":
				_add_conifer(batches, meshes, spot + edge, h)
			else:
				_add_shrub(batches, meshes, spot + edge, h)
			return


func _add_conifer(batches: Array[Array], meshes: Array[Mesh], spot: Vector3, h: int) -> void:
	var variant := h % meshes.size()
	var mesh: Mesh = meshes[variant]
	var aabb := mesh.get_aabb()
	var height := maxf(aabb.size.y, 0.1)
	# WHY: conifer canopies stay ~3.0-3.8 m wide so a 4.4 m Black Hawk reads slightly longer.
	var target_h := lerpf(5.8, 8.6, _hash_unit(h, 2))
	var s := target_h / height
	var yaw := _hash_unit(h, 4) * TAU
	var basis := Basis(Vector3.UP, yaw).scaled(Vector3.ONE * s)
	var y_off := -aabb.position.y * s - 0.08
	batches[variant].append(Transform3D(basis, spot + Vector3(0.0, y_off, 0.0)))


func _add_shrub(batches: Array[Array], meshes: Array[Mesh], spot: Vector3, h: int) -> void:
	var variant := h % meshes.size()
	var mesh: Mesh = meshes[variant]
	var aabb := mesh.get_aabb()
	var height := maxf(aabb.size.y, 0.1)
	var target_h := lerpf(0.65, 1.15, _hash_unit(h, 2))
	var s := target_h / height
	var yaw := _hash_unit(h, 4) * TAU
	var basis := Basis(Vector3.UP, yaw).scaled(Vector3.ONE * s)
	var y_off := -aabb.position.y * s - 0.04
	batches[variant].append(Transform3D(basis, spot + Vector3(0.0, y_off, 0.0)))


func _rock_color(h: int) -> Color:
	var value := lerpf(0.84, 1.12, _hash_unit(h, 9))
	var warm := lerpf(-0.04, 0.05, _hash_unit(h, 10))
	return Color(value + warm, value, value - warm * 0.8)


func _desert_rock_material(mesh: Mesh) -> Material:
	var orig := (
		mesh.surface_get_material(0) as StandardMaterial3D if mesh.get_surface_count() > 0 else null
	)
	if orig == null or orig.albedo_texture == null:
		return ModelLibrary.flat(ROCK_TINT)
	var mat := ShaderMaterial.new()
	mat.shader = load(ROCK_SHADER)
	mat.set_shader_parameter("albedo_tex", orig.albedo_texture)
	if orig.normal_texture != null:
		mat.set_shader_parameter("normal_tex", orig.normal_texture)
	if orig.roughness_texture != null:
		mat.set_shader_parameter("arm_tex", orig.roughness_texture)
	var sand := _texture("base", "albedo")
	if sand != null:
		mat.set_shader_parameter("sand_tex", sand)
	var sand_norm := _texture("base", "normal")
	if sand_norm != null:
		mat.set_shader_parameter("sand_normal", sand_norm)
	mat.set_shader_parameter(
		"desert_tint", TEMPERATE_ROCK_PALETTE if _biome == "temperate" else DESERT_ROCK_PALETTE
	)
	mat.set_shader_parameter(
		"map_world_size", Vector2(_map.width, _map.height) * WorldSpace.CELL_SIZE
	)
	mat.set_shader_parameter("ground_tiles", TEXTURE_TILES)
	return mat


func _add_multimesh(
	node_name: String, mesh: Mesh, transforms: Array[Transform3D], colors: Array[Color]
) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = not colors.is_empty()
	mm.mesh = mesh
	mm.instance_count = transforms.size()
	for i in transforms.size():
		mm.set_instance_transform(i, transforms[i])
		if i < colors.size():
			mm.set_instance_color(i, colors[i])
	var node := MultiMeshInstance3D.new()
	node.name = node_name
	node.multimesh = mm
	add_child(node)
	return node


func _prop_meshes(role: String, fallback: Mesh) -> Array[Mesh]:
	var entry: Dictionary = ModelLibrary.manifest().get(role, {})
	var paths: Array[String] = []
	var variants: Variant = entry.get("variants", [])
	if variants is Array and not (variants as Array).is_empty():
		for v: Variant in variants as Array:
			paths.append(str(v))
	else:
		var single := str(entry.get("path", ""))
		if single != "":
			paths.append(single)
	var out: Array[Mesh] = []
	for path in paths:
		if path == "" or not ResourceLoader.exists(path):
			continue
		var scene: PackedScene = load(path)
		if scene == null:
			continue
		var instance := scene.instantiate()
		for child in instance.find_children("*", "MeshInstance3D", true, false):
			var mi := child as MeshInstance3D
			if mi != null and mi.mesh != null:
				out.append(mi.mesh)
		instance.free()
	if out.is_empty():
		out.append(fallback)
	return out


func _cell_hash(x: int, y: int, salt: int) -> int:
	var v: int = (x * 73856093) ^ (y * 19349663) ^ (salt * 83492791)
	v = ((v >> 16) ^ v) * 0x45d9f3b
	v = (v >> 16) ^ v
	return absi(v)


func _hash_unit(h: int, shift: int) -> float:
	var mixed := absi((h ^ (shift * 2654435761)) * 2246822519)
	return float(mixed % 10000) / 10000.0
