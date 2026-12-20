## Renders military concrete road bridges over MapData bridge spans.
## Pure view layer: reads MapData.is_bridge() and builds grouped deck/curb/abutment meshes.
class_name BridgeView
extends Node3D

const DECK_HEIGHT := 0.24
const CURB_WIDTH := 0.34
const CURB_HEIGHT := 0.42
const RAIL_HEIGHT := 0.72
const PIER_DEPTH := 1.0


## Scans `map` for contiguous bridge cell clusters and creates a bridge structure per span.
func build(map: MapData, biome: String = "desert") -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	if map == null or map.bridges.is_empty():
		return
	var spans := _find_spans(map)
	if spans.is_empty():
		return
	var is_temp := biome == "temperate"
	var deck_mat := _road_material(is_temp)
	var curb_mat := _curb_material(is_temp)
	var stripe_mat := ModelLibrary.flat(Color(0.86, 0.76, 0.38))
	stripe_mat.roughness = 0.85
	var rail_mat := ModelLibrary.flat(Color(0.28, 0.30, 0.32))
	rail_mat.roughness = 0.55
	rail_mat.metallic = 0.45
	for i: int in spans.size():
		_add_span("Bridge_%d" % i, map, spans[i], deck_mat, curb_mat, stripe_mat, rail_mat)


func _find_spans(map: MapData) -> Array[Rect2i]:
	var visited := {}
	var spans: Array[Rect2i] = []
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
			spans.append(Rect2i(min_c, max_c - min_c + Vector2i.ONE))
	return spans


func _add_span(
	node_name: String,
	map: MapData,
	rect: Rect2i,
	deck_mat: Material,
	curb_mat: Material,
	stripe_mat: Material,
	rail_mat: Material
) -> void:
	var holder := Node3D.new()
	holder.name = node_name
	var cs := WorldSpace.CELL_SIZE
	var span_w := float(rect.size.x) * cs
	var span_l := float(rect.size.y) * cs
	var center := Vector3(
		(float(rect.position.x) + float(rect.size.x) * 0.5) * cs,
		0.0,
		(float(rect.position.y) + float(rect.size.y) * 0.5) * cs
	)
	holder.position = center
	var ns_span := _is_north_south(map, rect)
	var deck_size := Vector3(
		span_w + (0.3 if ns_span else 0.6), DECK_HEIGHT, span_l + (0.6 if ns_span else 0.3)
	)
	_add_box(holder, "Deck", deck_size, Vector3(0.0, DECK_HEIGHT * 0.5 - 0.04, 0.0), deck_mat)
	_add_curbs_and_rails(holder, span_w, span_l, ns_span, curb_mat, rail_mat)
	_add_lane_dashes(holder, span_w, span_l, ns_span, stripe_mat)
	_add_abutments(holder, span_w, span_l, ns_span, curb_mat)
	add_child(holder)


func _is_north_south(map: MapData, rect: Rect2i) -> bool:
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


func _add_curbs_and_rails(
	holder: Node3D,
	span_w: float,
	span_l: float,
	ns_span: bool,
	curb_mat: Material,
	rail_mat: Material
) -> void:
	for side: float in [-1.0, 1.0]:
		if ns_span:
			var x_off := side * (span_w * 0.5 + 0.04)
			_add_box(
				holder,
				"Curb",
				Vector3(CURB_WIDTH, CURB_HEIGHT, span_l + 0.5),
				Vector3(x_off, CURB_HEIGHT * 0.5, 0.0),
				curb_mat
			)
			_add_box(
				holder,
				"Rail",
				Vector3(0.10, 0.12, span_l + 0.2),
				Vector3(x_off, RAIL_HEIGHT, 0.0),
				rail_mat
			)
		else:
			var z_off := side * (span_l * 0.5 + 0.04)
			_add_box(
				holder,
				"Curb",
				Vector3(span_w + 0.5, CURB_HEIGHT, CURB_WIDTH),
				Vector3(0.0, CURB_HEIGHT * 0.5, z_off),
				curb_mat
			)
			_add_box(
				holder,
				"Rail",
				Vector3(span_w + 0.2, 0.12, 0.10),
				Vector3(0.0, RAIL_HEIGHT, z_off),
				rail_mat
			)


func _add_lane_dashes(
	holder: Node3D, span_w: float, span_l: float, ns_span: bool, stripe_mat: Material
) -> void:
	var length := span_l if ns_span else span_w
	var count := maxi(int(length / 2.6), 2)
	var step := length / float(count)
	for i: int in count:
		var t := -length * 0.5 + (float(i) + 0.5) * step
		var sz := Vector3(0.22, 0.03, 1.2) if ns_span else Vector3(1.2, 0.03, 0.22)
		var pos := (
			Vector3(0.0, DECK_HEIGHT - 0.02, t) if ns_span else Vector3(t, DECK_HEIGHT - 0.02, 0.0)
		)
		var mi := _add_box(holder, "Dash_%d" % i, sz, pos, stripe_mat)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _add_abutments(
	holder: Node3D, span_w: float, span_l: float, ns_span: bool, curb_mat: Material
) -> void:
	for end_s: float in [-1.0, 1.0]:
		if ns_span:
			var z_pos := end_s * (span_l * 0.5 + 0.22)
			_add_box(
				holder,
				"Abutment",
				Vector3(span_w + 0.9, 0.26, 0.72),
				Vector3(0.0, 0.10, z_pos),
				curb_mat
			)
		else:
			var x_pos := end_s * (span_w * 0.5 + 0.22)
			_add_box(
				holder,
				"Abutment",
				Vector3(0.72, 0.26, span_l + 0.9),
				Vector3(x_pos, 0.10, 0.0),
				curb_mat
			)


func _add_box(
	parent: Node3D, node_name: String, size: Vector3, pos: Vector3, mat: Material
) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var box := BoxMesh.new()
	box.size = size
	mi.mesh = box
	mi.position = pos
	mi.material_override = mat
	parent.add_child(mi)
	return mi


func _road_material(is_temp: bool) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.46, 0.45, 0.43) if is_temp else Color(0.64, 0.58, 0.49)
	mat.roughness = 0.92
	var tex_path := ModelLibrary.texture_path("concrete", "albedo")
	if tex_path != "" and ResourceLoader.exists(tex_path):
		mat.albedo_texture = load(tex_path)
		mat.uv1_scale = Vector3(2.5, 2.5, 2.5)
	return mat


func _curb_material(is_temp: bool) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.56, 0.55, 0.52) if is_temp else Color(0.74, 0.67, 0.57)
	mat.roughness = 0.94
	return mat
