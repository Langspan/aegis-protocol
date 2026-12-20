## Renders modular concrete-and-asphalt road bridges over MapData bridge spans.
## Pure view layer: reads MapData.is_bridge(), loads Blender LOD0/LOD1 bridge modules
## shaded with BuildingMaterials CC0 PBR (Poly Haven asphalt + ambientCG concrete),
## and provides smooth deck elevation lookup for ground units crossing spans.
class_name BridgeView
extends Node3D

const DECK_TOP_Y := 1.12
const DECK_MODULE_LEN := 4.0
const REF_WIDTH := 10.0
const CURB_MARGIN := 1.75
const RAMP_LEN := 4.2
const APPROACH_LEN := 5.2
const LOD0_END := 48.0
const LOD1_BEGIN := 44.0
const LOD1_END := 280.0
const LOD_MARGIN := 4.0

static var _scene_cache: Dictionary[String, PackedScene] = {}
static var _approach_mat: StandardMaterial3D
static var _wing_mat: StandardMaterial3D
static var _span_cache_id: int = -1
static var _span_cache: Array[Dictionary] = []


## Clears cached packed scenes and span metadata (called in tests).
static func clear_cache() -> void:
	_scene_cache.clear()
	_approach_mat = null
	_wing_mat = null
	_span_cache_id = -1
	_span_cache.clear()
	TrailRibbon.clear_cache()
	BuildingRuinFx.clear_cache()


## Returns true if bridge cell `cell` spans over water (used by TerrainView water mask).
static func is_over_water_cell(map: MapData, cell: Vector2i) -> bool:
	if map == null or not map.is_bridge(cell):
		return false
	for dir: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
		var step := cell + dir
		var hops := 0
		while hops < 8 and map.is_bridge(step):
			step += dir
			hops += 1
		if map.terrain_at(step) == MapData.Terrain.WATER:
			return true
	return false


## Worn gravel/earth weight radiating from bridge bank abutments into surrounding terrain.
static func approach_dirt_weight(map: MapData, cell: Vector2i) -> float:
	if map == null or map.bridges.is_empty() or map.terrain_at(cell) == MapData.Terrain.WATER:
		return 0.0
	var min_d := 99.0
	for dy: int in range(-4, 5):
		for dx: int in range(-4, 5):
			var n := cell + Vector2i(dx, dy)
			if map.is_bridge(n) and not is_over_water_cell(map, n):
				min_d = minf(min_d, sqrt(float(dx * dx + dy * dy)))
	return 1.0 - smoothstep(1.2, 4.4, min_d) if min_d <= 4.4 else 0.0


## Returns Vector2(water_depth_channel, bank_contact_shadow) for ground.gdshader shoreline cues.
static func water_depth_and_bank(map: MapData, cell: Vector2i) -> Vector2:
	var is_w := map.terrain_at(cell) == MapData.Terrain.WATER or is_over_water_cell(map, cell)
	var land_adj := 0
	var water_adj := 0
	for d: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
		var n := cell + d
		if map.terrain_at(n) == MapData.Terrain.WATER or is_over_water_cell(map, n):
			water_adj += 1
		else:
			land_adj += 1
	if is_w:
		# WHY: shallow edge cells (0.58) vs deep channel (1.0) give unmistakable depth cues.
		return Vector2(0.58 if land_adj > 0 else 1.0, 0.55 if land_adj > 0 else 0.0)
	if water_adj > 0 and not map.is_bridge(cell):
		return Vector2(0.18, 0.72)
	return Vector2(0.0, 0.0)


## Pure-view deck surface elevation at `world_pos` so ground units climb ramps smoothly.
static func deck_y_at(map: MapData, world_pos: Vector3) -> float:
	if map == null or map.bridges.is_empty():
		return 0.0
	var spans := _cached_spans_for(map)
	if spans.is_empty():
		return 0.0
	var best := 0.0
	for sp: Dictionary in spans:
		var center: Vector3 = sp["center"]
		var ns_span: bool = sp["ns_span"]
		var half_w: float = float(sp["width"]) * 0.5 + 0.55
		var deck_half: float = float(sp["deck_len"]) * 0.5
		var dx := world_pos.x - center.x
		var dz := world_pos.z - center.z
		var across := absf(dx) if ns_span else absf(dz)
		if across > half_w:
			continue
		var along := absf(dz) if ns_span else absf(dx)
		if along <= deck_half:
			best = maxf(best, DECK_TOP_Y)
		elif along < deck_half + RAMP_LEN:
			var t := 1.0 - (along - deck_half) / RAMP_LEN
			best = maxf(best, DECK_TOP_Y * t)
	return best


## Scans `map` for contiguous bridge spans and instantiates modular LOD0/LOD1 bridges.
func build(map: MapData, _biome: String = "desert") -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	if map == null or map.bridges.is_empty():
		return
	var spans := _cached_spans_for(map)
	if spans.is_empty():
		return
	for i: int in spans.size():
		_add_span("Bridge_%d" % i, spans[i])


static func _cached_spans_for(map: MapData) -> Array[Dictionary]:
	var mid := map.get_instance_id()
	if mid == _span_cache_id:
		return _span_cache
	_span_cache_id = mid
	_span_cache = _compute_span_descriptors(map)
	return _span_cache


static func _compute_span_descriptors(map: MapData) -> Array[Dictionary]:
	var visited := {}
	var out: Array[Dictionary] = []
	var cs := WorldSpace.CELL_SIZE
	for y: int in map.height:
		for x: int in map.width:
			var start := Vector2i(x, y)
			if not map.is_bridge(start) or visited.has(start):
				continue
			var min_c := start
			var max_c := start
			var stack: Array[Vector2i] = [start]
			visited[start] = true
			while not stack.is_empty():
				var c: Vector2i = stack.pop_back()
				min_c = Vector2i(mini(min_c.x, c.x), mini(min_c.y, c.y))
				max_c = Vector2i(maxi(max_c.x, c.x), maxi(max_c.y, c.y))
				for d: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
					var n := c + d
					if map.is_bridge(n) and not visited.has(n):
						visited[n] = true
						stack.append(n)
			var rect := Rect2i(min_c, max_c - min_c + Vector2i.ONE)
			var ns_span := _is_north_south(map, rect)
			var span_w := float(rect.size.x if ns_span else rect.size.y) * cs
			var span_l := float(rect.size.y if ns_span else rect.size.x) * cs
			var deck_len := maxf(span_l - 4.0, DECK_MODULE_LEN)
			var center := Vector3(
				(float(rect.position.x) + float(rect.size.x) * 0.5) * cs,
				0.0,
				(float(rect.position.y) + float(rect.size.y) * 0.5) * cs
			)
			(
				out
				. append(
					{
						"rect": rect,
						"ns_span": ns_span,
						"width": span_w,
						"length": span_l,
						"deck_len": deck_len,
						"center": center,
					}
				)
			)
	return out


static func _is_north_south(map: MapData, rect: Rect2i) -> bool:
	var water_ew := 0
	var water_ns := 0
	for y: int in range(rect.position.y, rect.end.y):
		if map.terrain_at(Vector2i(rect.position.x - 1, y)) == MapData.Terrain.WATER:
			water_ew += 1
		if map.terrain_at(Vector2i(rect.end.x, y)) == MapData.Terrain.WATER:
			water_ew += 1
	for x: int in range(rect.position.x, rect.end.x):
		if map.terrain_at(Vector2i(x, rect.position.y - 1)) == MapData.Terrain.WATER:
			water_ns += 1
		if map.terrain_at(Vector2i(x, rect.end.y)) == MapData.Terrain.WATER:
			water_ns += 1
	return water_ew >= water_ns


func _add_span(node_name: String, sp: Dictionary) -> void:
	var holder := Node3D.new()
	holder.name = node_name
	holder.position = sp["center"] as Vector3
	var ns_span: bool = sp["ns_span"]
	if not ns_span:
		holder.rotation.y = PI * 0.5
	# WHY: widen visual deck by CURB_MARGIN so guardrails sit outside the 5-cell carriageway.
	var width_scale := (float(sp["width"]) + CURB_MARGIN) / REF_WIDTH
	var deck_len: float = float(sp["deck_len"])
	var n_decks := maxi(roundi(deck_len / DECK_MODULE_LEN), 1)
	var seg_len := deck_len / float(n_decks)
	var seg_z_scale := seg_len / DECK_MODULE_LEN

	for i: int in n_decks:
		var z_pos := -deck_len * 0.5 + (float(i) + 0.5) * seg_len
		var deck := _spawn_module("bridge_deck", "Deck_%d" % i)
		deck.position = Vector3(0.0, 0.0, z_pos)
		deck.scale = Vector3(width_scale, 1.0, seg_z_scale)
		holder.add_child(deck)

	var n_piers := maxi(n_decks, 2)
	for p: int in n_piers:
		var frac := (float(p) + 0.5) / float(n_piers)
		var pz := lerpf(-deck_len * 0.5, deck_len * 0.5, frac)
		var pier := _spawn_module("bridge_pier", "Pier_%d" % p)
		pier.position = Vector3(0.0, 0.0, pz)
		pier.scale = Vector3(width_scale, 1.0, 1.0)
		holder.add_child(pier)

	var half_deck := deck_len * 0.5
	var south_ab := _spawn_module("bridge_abutment", "Abutment_South")
	south_ab.position = Vector3(0.0, 0.0, half_deck)
	south_ab.scale = Vector3(width_scale, 1.0, 1.0)
	holder.add_child(south_ab)

	var north_ab := _spawn_module("bridge_abutment", "Abutment_North")
	north_ab.position = Vector3(0.0, 0.0, -half_deck)
	north_ab.rotation.y = PI
	north_ab.scale = Vector3(width_scale, 1.0, 1.0)
	holder.add_child(north_ab)

	var road_w := float(sp["width"])
	_add_approach(holder, "Approach_South", road_w, half_deck + RAMP_LEN, 1.0)
	_add_approach(holder, "Approach_North", road_w, -(half_deck + RAMP_LEN), -1.0)

	add_child(holder)


func _add_approach(
	holder: Node3D, node_name: String, road_w: float, start_z: float, dir_z: float
) -> void:
	var root := Node3D.new()
	root.name = node_name
	var apron := MeshInstance3D.new()
	apron.name = "RoadApron"
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hw0 := road_w * 0.50
	var hw_m := road_w * 0.55
	var hw1 := road_w * 0.64
	var z0 := start_z - dir_z * 0.55
	var zm := start_z + dir_z * (APPROACH_LEN * 0.45)
	var z1 := start_z + dir_z * APPROACH_LEN
	var verts: Array[Vector3] = [
		Vector3(-hw0, 0.032, z0),
		Vector3(hw0, 0.032, z0),
		Vector3(hw_m, 0.022, zm),
		Vector3(-hw_m, 0.022, zm),
		Vector3(hw1, 0.012, z1),
		Vector3(-hw1, 0.012, z1),
	]
	var uvs: Array[Vector2] = [
		Vector2(0.0, 0.0),
		Vector2(road_w * 0.25, 0.0),
		Vector2(road_w * 0.28, 0.65),
		Vector2(0.0, 0.65),
		Vector2(road_w * 0.32, 1.4),
		Vector2(0.0, 1.4),
	]
	var cols: Array[Color] = [
		Color(1.0, 1.0, 1.0, 0.96),
		Color(1.0, 1.0, 1.0, 0.96),
		Color(1.0, 1.0, 1.0, 0.72),
		Color(1.0, 1.0, 1.0, 0.72),
		Color(1.0, 1.0, 1.0, 0.0),
		Color(1.0, 1.0, 1.0, 0.0),
	]
	var order: Array[int] = [0, 1, 2, 0, 2, 3, 3, 2, 4, 3, 4, 5]
	if dir_z <= 0.0:
		order = [0, 2, 1, 0, 3, 2, 3, 4, 2, 3, 5, 4]
	for idx: int in order:
		st.set_normal(Vector3.UP)
		st.set_color(cols[idx])
		st.set_uv(uvs[idx])
		st.add_vertex(verts[idx])
	st.generate_tangents()
	apron.mesh = st.commit()
	apron.material_override = _get_approach_mat()
	apron.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(apron)

	# WHY: angled concrete wing walls anchor each abutment into the riverbank without blocking pathing.
	for side: float in [-1.0, 1.0]:
		var wing := MeshInstance3D.new()
		wing.name = "WingWall_%s" % ("R" if side > 0.0 else "L")
		var wm := BoxMesh.new()
		wm.size = Vector3(0.45, 0.72, 2.6)
		wing.mesh = wm
		wing.position = Vector3(side * (hw0 + 0.62), 0.24, start_z - dir_z * 0.2)
		wing.rotation.y = side * dir_z * 0.34
		wing.rotation.x = -dir_z * 0.16
		wing.material_override = _get_wing_mat()
		root.add_child(wing)
	holder.add_child(root)


static func _get_approach_mat() -> StandardMaterial3D:
	if _approach_mat != null:
		return _approach_mat
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.50, 0.48, 0.44)
	mat.roughness = 0.94
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var alb := ModelLibrary.texture_path("gravel_desert", "albedo")
	if alb != "" and ResourceLoader.exists(alb):
		mat.albedo_texture = load(alb) as Texture2D
	var norm := ModelLibrary.texture_path("gravel_desert", "normal")
	if norm != "" and ResourceLoader.exists(norm):
		mat.normal_enabled = true
		mat.normal_texture = load(norm) as Texture2D
		mat.normal_scale = 0.85
	_approach_mat = mat
	return _approach_mat


static func _get_wing_mat() -> StandardMaterial3D:
	if _wing_mat != null:
		return _wing_mat
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.56, 0.54, 0.50)
	mat.roughness = 0.92
	var alb := ModelLibrary.texture_path("weathered_concrete", "albedo")
	if alb != "" and ResourceLoader.exists(alb):
		mat.albedo_texture = load(alb) as Texture2D
	_wing_mat = mat
	return _wing_mat


func _spawn_module(role: String, node_name: String) -> Node3D:
	var wrapper := Node3D.new()
	wrapper.name = node_name
	var entry: Dictionary = ModelLibrary.manifest().get(role, {})
	var hq_path := str(entry.get("path", ""))
	var lod1_path := str(entry.get("lod1", ""))
	var hq := _instantiate_glb(hq_path)
	if hq == null:
		return wrapper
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
	return wrapper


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
