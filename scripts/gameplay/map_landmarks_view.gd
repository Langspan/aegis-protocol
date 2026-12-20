## Renders themed hand-made map surfaces (runways, concrete aprons, markings) and
## placed landmark props (oil storage tanks, pipelines, piers, aircraft shelters, ATC towers,
## perimeter fences) with BuildingMaterials CC0 PBR and LOD0/LOD1 cross-fades.
## Pure view layer: reads MapData.surfaces and MapData.landmarks only; never alters sim pathing.
class_name MapLandmarksView
extends Node3D

const SURFACE_Y := 0.022
const MARKING_Y := 0.030
const LOD0_END := 48.0
const LOD1_BEGIN := 44.0
const LOD1_END := 280.0
const LOD_MARGIN := 4.0

static var _scene_cache: Dictionary[String, PackedScene] = {}
static var _mat_cache: Dictionary[String, Material] = {}


## Clears cached PackedScenes and surface materials (called from ModelLibrary.clear_cache).
static func clear_cache() -> void:
	_scene_cache.clear()
	_mat_cache.clear()


## Builds paved surface overlays, tactical markings, and landmark props for `map`.
func build(map: MapData, biome: String = "desert") -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	if map == null:
		return
	var is_temp := biome == "temperate"
	_build_surfaces(map, is_temp)
	if map.map_id == MapData.MAP_AIRBASE:
		_build_airbase_markings(map)
		_build_well_service_pads(map, is_temp)
	elif map.map_id == MapData.MAP_OIL_TERMINAL:
		_build_terminal_markings(map)
		_build_well_service_pads(map, is_temp)
	_build_landmarks(map)


func _build_surfaces(map: MapData, is_temp: bool) -> void:
	if map.surfaces.is_empty():
		return
	var holder := Node3D.new()
	holder.name = "Surfaces"
	add_child(holder)
	for surf_type: MapData.Surface in [MapData.Surface.CONCRETE, MapData.Surface.ASPHALT]:
		var rects := _extract_surface_rects(map, surf_type)
		if rects.is_empty():
			continue
		var mat := _surface_material(surf_type, is_temp)
		var y_h := SURFACE_Y + (0.004 if surf_type == MapData.Surface.ASPHALT else 0.0)
		var label := "Asphalt" if surf_type == MapData.Surface.ASPHALT else "Concrete"
		var mesh := _build_rects_mesh(
			rects, y_h, 0.10 if surf_type == MapData.Surface.ASPHALT else 0.16
		)
		var mi := MeshInstance3D.new()
		mi.name = label
		mi.mesh = mesh
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		holder.add_child(mi)


func _extract_surface_rects(map: MapData, target: MapData.Surface) -> Array[Rect2i]:
	var visited := PackedByteArray()
	visited.resize(map.width * map.height)
	visited.fill(0)
	var rects: Array[Rect2i] = []
	for y: int in map.height:
		for x: int in map.width:
			var idx := y * map.width + x
			if visited[idx] != 0 or map.surface_at(Vector2i(x, y)) != target:
				continue
			var w := 1
			while (
				x + w < map.width
				and visited[y * map.width + x + w] == 0
				and map.surface_at(Vector2i(x + w, y)) == target
			):
				w += 1
			var h := 1
			var can_grow := true
			while y + h < map.height and can_grow:
				for dx: int in w:
					var ci := (y + h) * map.width + x + dx
					if visited[ci] != 0 or map.surface_at(Vector2i(x + dx, y + h)) != target:
						can_grow = false
						break
				if can_grow:
					h += 1
			for dy: int in h:
				for dx: int in w:
					visited[(y + dy) * map.width + x + dx] = 1
			rects.append(Rect2i(x, y, w, h))
	return rects


func _build_rects_mesh(rects: Array[Rect2i], y_pos: float, uv_per_m: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cs := WorldSpace.CELL_SIZE
	for r: Rect2i in rects:
		var x0 := float(r.position.x) * cs
		var x1 := float(r.end.x) * cs
		var z0 := float(r.position.y) * cs
		var z1 := float(r.end.y) * cs
		var u0 := x0 * uv_per_m
		var u1 := x1 * uv_per_m
		var v0 := z0 * uv_per_m
		var v1 := z1 * uv_per_m
		st.set_normal(Vector3.UP)
		st.set_uv(Vector2(u0, v0))
		st.add_vertex(Vector3(x0, y_pos, z0))
		st.set_normal(Vector3.UP)
		st.set_uv(Vector2(u1, v0))
		st.add_vertex(Vector3(x1, y_pos, z0))
		st.set_normal(Vector3.UP)
		st.set_uv(Vector2(u1, v1))
		st.add_vertex(Vector3(x1, y_pos, z1))
		st.set_normal(Vector3.UP)
		st.set_uv(Vector2(u0, v0))
		st.add_vertex(Vector3(x0, y_pos, z0))
		st.set_normal(Vector3.UP)
		st.set_uv(Vector2(u1, v1))
		st.add_vertex(Vector3(x1, y_pos, z1))
		st.set_normal(Vector3.UP)
		st.set_uv(Vector2(u0, v1))
		st.add_vertex(Vector3(x0, y_pos, z1))
	st.generate_tangents()
	return st.commit()


func _build_airbase_markings(map: MapData) -> void:
	var cs := WorldSpace.CELL_SIZE
	var rw_min_x := map.width
	var rw_max_x := -1
	var rw_min_y := map.height
	var rw_max_y := -1
	for y: int in map.height:
		for x: int in map.width:
			if map.surface_at(Vector2i(x, y)) == MapData.Surface.ASPHALT:
				rw_min_x = mini(rw_min_x, x)
				rw_max_x = maxi(rw_max_x, x)
				rw_min_y = mini(rw_min_y, y)
				rw_max_y = maxi(rw_max_y, y)
	if rw_max_x <= rw_min_x:
		return
	var x0 := float(rw_min_x) * cs
	var x1 := float(rw_max_x + 1) * cs
	var z0 := float(rw_min_y) * cs
	var z1 := float(rw_max_y + 1) * cs
	var zc := (z0 + z1) * 0.5
	var white_st := SurfaceTool.new()
	white_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var yellow_st := SurfaceTool.new()
	yellow_st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# WHY: runway markings immediately communicate an abandoned airfield at 80 m, 40 m, and 6 m.
	_add_quad(white_st, x0 + 1.0, x1 - 1.0, z0 + 0.55, z0 + 0.90, MARKING_Y)
	_add_quad(white_st, x0 + 1.0, x1 - 1.0, z1 - 0.90, z1 - 0.55, MARKING_Y)

	var dash_x := x0 + 12.0
	while dash_x < x1 - 14.0:
		_add_quad(white_st, dash_x, dash_x + 3.4, zc - 0.22, zc + 0.22, MARKING_Y)
		dash_x += 6.8

	for end_x: float in [x0 + 2.2, x1 - 6.8]:
		for k: int in 6:
			var kz := lerpf(z0 + 1.8, z1 - 1.8, float(k) / 5.0)
			_add_quad(white_st, end_x, end_x + 4.6, kz - 0.36, kz + 0.36, MARKING_Y)

	for aim_x: float in [x0 + 14.0, x1 - 21.0]:
		_add_quad(white_st, aim_x, aim_x + 7.0, zc - 4.2, zc - 2.6, MARKING_Y)
		_add_quad(white_st, aim_x, aim_x + 7.0, zc + 2.6, zc + 4.2, MARKING_Y)

	for tx_cell: int in [30, 44, 51, 65]:
		var tx := (float(tx_cell) + 0.5) * cs
		_add_quad(yellow_st, tx - 0.16, tx + 0.16, z0 - 8.0, z0 + 0.4, MARKING_Y)
		_add_quad(yellow_st, tx - 0.16, tx + 0.16, z1 - 0.4, z1 + 8.0, MARKING_Y)
		# WHY: runway hold-short bars separate taxiways from the active runway strip.
		_add_quad(yellow_st, tx - 2.2, tx + 2.2, z0 - 0.85, z0 - 0.55, MARKING_Y)
		_add_quad(yellow_st, tx - 2.2, tx + 2.2, z1 + 0.55, z1 + 0.85, MARKING_Y)
	_add_quad(yellow_st, 28.0 * cs, 68.0 * cs, z0 - 8.2, z0 - 7.8, MARKING_Y)
	_add_quad(yellow_st, 28.0 * cs, 68.0 * cs, z1 + 7.8, z1 + 8.2, MARKING_Y)
	# WHY: hangar lead-in centerlines tie the apron taxiway directly into each aircraft shelter.
	for sx: int in [36, 47, 58]:
		var hx := (float(sx) + 0.5) * cs
		_add_quad(yellow_st, hx - 0.14, hx + 0.14, 37.5 * cs, z0 - 7.8, MARKING_Y)
	for sx: int in [37, 48, 59]:
		var hx := (float(sx) + 0.5) * cs
		_add_quad(yellow_st, hx - 0.14, hx + 0.14, z1 + 7.8, 57.5 * cs, MARKING_Y)

	_commit_marking("RunwayMarkingsWhite", white_st, Color(0.84, 0.82, 0.76))
	_commit_marking("TaxiwayMarkingsYellow", yellow_st, Color(0.82, 0.64, 0.18))


func _build_well_service_pads(map: MapData, is_temp: bool) -> void:
	var pad_st := SurfaceTool.new()
	pad_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var trim_st := SurfaceTool.new()
	trim_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var count := 0
	var cs := WorldSpace.CELL_SIZE
	for i: int in map.oil_max.size():
		if map.oil_max[i] <= 0:
			continue
		var c := Vector2i(i % map.width, Fx.div(i, map.width))
		if not _near_paved_surface(map, c):
			continue
		var cx := (float(c.x) + 0.5) * cs
		var cz := (float(c.y) + 0.5) * cs
		_add_quad(pad_st, cx - 1.35, cx + 1.35, cz - 1.35, cz + 1.35, SURFACE_Y + 0.006)
		_add_quad(trim_st, cx - 1.42, cx + 1.42, cz - 1.42, cz - 1.24, MARKING_Y)
		_add_quad(trim_st, cx - 1.42, cx + 1.42, cz + 1.24, cz + 1.42, MARKING_Y)
		count += 1
	if count == 0:
		return
	var pad_mi := MeshInstance3D.new()
	pad_mi.name = "WellServicePads"
	pad_mi.mesh = pad_st.commit()
	pad_mi.material_override = _surface_material(MapData.Surface.CONCRETE, is_temp)
	pad_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(pad_mi)
	_commit_marking("WellPadHazardTrim", trim_st, Color(0.76, 0.58, 0.16))


func _near_paved_surface(map: MapData, cell: Vector2i) -> bool:
	for dy: int in range(-2, 3):
		for dx: int in range(-2, 3):
			if map.surface_at(cell + Vector2i(dx, dy)) != MapData.Surface.NATURAL:
				return true
	return false


func _build_terminal_markings(map: MapData) -> void:
	var cs := WorldSpace.CELL_SIZE
	var yellow_st := SurfaceTool.new()
	yellow_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mid_x := float(map.width) * cs * 0.5
	var mid_z := float(map.height) * cs * 0.5
	var dash_x := 27.0 * cs
	while dash_x < 68.0 * cs:
		if absf(dash_x + 1.1 - mid_x) > 5.2:
			_add_quad(yellow_st, dash_x, dash_x + 2.2, mid_z - 0.14, mid_z + 0.14, MARKING_Y)
		dash_x += 4.6
	var dash_z := 29.0 * cs
	while dash_z < 66.0 * cs:
		if absf(dash_z + 1.1 - mid_z) > 5.2:
			_add_quad(yellow_st, mid_x - 0.14, mid_x + 0.14, dash_z, dash_z + 2.2, MARKING_Y)
		dash_z += 4.6
	_commit_marking("TerminalLaneMarkings", yellow_st, Color(0.82, 0.64, 0.18))


func _add_quad(st: SurfaceTool, x0: float, x1: float, z0: float, z1: float, y: float) -> void:
	st.set_normal(Vector3.UP)
	st.add_vertex(Vector3(x0, y, z0))
	st.set_normal(Vector3.UP)
	st.add_vertex(Vector3(x1, y, z0))
	st.set_normal(Vector3.UP)
	st.add_vertex(Vector3(x1, y, z1))
	st.set_normal(Vector3.UP)
	st.add_vertex(Vector3(x0, y, z0))
	st.set_normal(Vector3.UP)
	st.add_vertex(Vector3(x1, y, z1))
	st.set_normal(Vector3.UP)
	st.add_vertex(Vector3(x0, y, z1))


func _commit_marking(node_name: String, st: SurfaceTool, col: Color) -> void:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = st.commit()
	var key := "mark:" + col.to_html()
	if not _mat_cache.has(key):
		var mat := StandardMaterial3D.new()
		mat.albedo_color = col
		mat.roughness = 0.84
		_mat_cache[key] = mat
	mi.material_override = _mat_cache[key]
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _build_landmarks(map: MapData) -> void:
	if map.landmarks.is_empty():
		return
	var holder := Node3D.new()
	holder.name = "Landmarks"
	add_child(holder)
	var manifest := ModelLibrary.manifest()
	for i: int in map.landmarks.size():
		var lm: Dictionary = map.landmarks[i]
		var kind := str(lm.get("kind", ""))
		var entry: Dictionary = manifest.get(kind, {})
		if entry.is_empty():
			continue
		var node := _spawn_landmark(kind, entry, "LM_%s_%d" % [kind, i])
		if node == null:
			continue
		var cell: Vector2i = lm["cell"]
		var rot_deg: int = int(lm.get("rot_deg", 0))
		var scale_f := float(int(lm.get("scale_milli", Fx.ONE))) / float(Fx.ONE)
		node.position = WorldSpace.cell_center(cell)
		node.rotation.y = deg_to_rad(float(rot_deg))
		node.scale = Vector3.ONE * scale_f
		holder.add_child(node)


func _spawn_landmark(role: String, entry: Dictionary, node_name: String) -> Node3D:
	var hq_path := str(entry.get("path", ""))
	var hq := _instantiate_glb(hq_path)
	if hq == null:
		return null
	var wrapper := Node3D.new()
	wrapper.name = node_name
	var uses_pbr := BuildingMaterials.uses_building_pbr(entry)
	var lod1_path := str(entry.get("lod1", ""))
	if uses_pbr:
		hq.name = "LOD0"
		BuildingMaterials.apply_to(hq, role, -1)
		_apply_vis_range(hq, 0.0, LOD0_END, 0.0, LOD_MARGIN)
		wrapper.add_child(hq)
		var lod1 := _instantiate_glb(lod1_path)
		if lod1 != null:
			lod1.name = "LOD1"
			BuildingMaterials.apply_to(lod1, role, -1)
			_apply_vis_range(lod1, LOD1_BEGIN, LOD1_END, LOD_MARGIN, 20.0)
			wrapper.add_child(lod1)
	else:
		hq.name = "Model"
		_apply_vis_range(hq, 0.0, LOD1_END, 0.0, 18.0)
		wrapper.add_child(hq)
	return wrapper


func _surface_material(surf_type: MapData.Surface, is_temp: bool) -> StandardMaterial3D:
	var key := "surf:%d:%s" % [int(surf_type), "t" if is_temp else "d"]
	if _mat_cache.has(key):
		return _mat_cache[key] as StandardMaterial3D
	var mat := StandardMaterial3D.new()
	var tex_key := (
		"runway_asphalt" if surf_type == MapData.Surface.ASPHALT else "weathered_concrete"
	)
	if surf_type == MapData.Surface.ASPHALT:
		mat.albedo_color = Color(0.42, 0.43, 0.44) if is_temp else Color(0.48, 0.46, 0.43)
		mat.roughness = 0.88
	else:
		mat.albedo_color = Color(0.68, 0.68, 0.64) if is_temp else Color(0.76, 0.72, 0.64)
		mat.roughness = 0.92
	var alb := ModelLibrary.texture_path(tex_key, "albedo")
	if alb != "" and ResourceLoader.exists(alb):
		mat.albedo_texture = load(alb) as Texture2D
	var norm := ModelLibrary.texture_path(tex_key, "normal")
	if norm != "" and ResourceLoader.exists(norm):
		mat.normal_enabled = true
		mat.normal_texture = load(norm) as Texture2D
		mat.normal_scale = 0.85
	var rgh := ModelLibrary.texture_path(tex_key, "roughness")
	if rgh != "" and ResourceLoader.exists(rgh):
		mat.roughness_texture = load(rgh) as Texture2D
	_mat_cache[key] = mat
	return mat


static func _instantiate_glb(path: String) -> Node3D:
	if path == "" or not ResourceLoader.exists(path):
		return null
	if not _scene_cache.has(path):
		_scene_cache[path] = load(path) as PackedScene
	var packed: PackedScene = _scene_cache[path]
	return packed.instantiate() as Node3D if packed != null else null


static func _apply_vis_range(
	root: Node3D, begin_d: float, end_d: float, begin_m: float, end_m: float
) -> void:
	for child: Node in root.find_children("*", "GeometryInstance3D", true, false):
		var gi := child as GeometryInstance3D
		if gi == null:
			continue
		gi.visibility_range_begin = begin_d
		gi.visibility_range_end = end_d
		gi.visibility_range_begin_margin = begin_m
		gi.visibility_range_end_margin = end_m
		gi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
