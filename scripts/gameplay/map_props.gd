## Deterministic view-only battlefield props and ground cover generated from map.seed_used.
## Populates MultiMesh grass/scrub, boulders, tactical fortifications, parked civilian cars,
## lamp posts, and central ruined buildings while staying strictly off bases, oil, and paths.
class_name MapProps
extends Node3D

const BASE_EXCLUSION_RADIUS := 11
const WELL_EXCLUSION_RADIUS := 3
const CORRIDOR_PADDING := 2
const RUIN_OFFSETS: Array[Vector2i] = [
	Vector2i(3, 1),
	Vector2i(-3, -1),
	Vector2i(1, 3),
	Vector2i(-1, -3),
	Vector2i(3, -2),
	Vector2i(-3, 2),
	Vector2i(2, -3),
	Vector2i(-2, 3),
]

## Category -> total placed instance count (read by tests and perf checks).
var counts: Dictionary[String, int] = {}
## Category -> Array[Vector2i] of cells where tall/tactical props were placed.
var placed_cells: Dictionary[String, Array] = {}
var multimeshes: Array[MultiMeshInstance3D] = []
var _map: MapData
var _rng := RandomNumberGenerator.new()
var _blocked: Dictionary[Vector2i, bool] = {}
var _occupied: Dictionary[Vector2i, bool] = {}
var _ruin_centers: Array[Vector2i] = []


func build(map: MapData) -> void:
	_map = map
	for child in get_children():
		remove_child(child)
		child.queue_free()
	counts.clear()
	placed_cells.clear()
	multimeshes.clear()
	_blocked.clear()
	_occupied.clear()
	_ruin_centers.clear()
	_rng.seed = absi(map.seed_used * 2654435761 ^ 0x51A7F00D)
	_build_exclusion_mask()
	_place_ruined_buildings()
	_place_urban_and_fortifications()
	_place_scatter_boulders()
	_place_ground_cover()


func total_instances() -> int:
	var total := 0
	for c: int in counts.values():
		total += c
	return total


## Computes cells where tall/tactical props must never spawn: bases, oil, derricks, main paths.
func _build_exclusion_mask() -> void:
	for start: Vector2i in _map.starts:
		MapPropAssets.mark_disc(_map, _blocked, start, BASE_EXCLUSION_RADIUS)
	for y in _map.height:
		for x in _map.width:
			var c := Vector2i(x, y)
			if _map.is_well(c):
				MapPropAssets.mark_disc(_map, _blocked, c, WELL_EXCLUSION_RADIUS)
	var derricks: Variant = _map.get("derricks")
	if derricks is Array:
		for d_val: Variant in derricks as Array:
			if d_val is Vector2i:
				MapPropAssets.mark_disc(
					_map, _blocked, d_val as Vector2i, WELL_EXCLUSION_RADIUS + 2
				)
	var center := Vector2i(Fx.div(_map.width, 2), Fx.div(_map.height, 2))
	var pairs := [
		[_map.starts[0], _map.starts[1]],
		[_map.starts[0], center],
		[_map.starts[1], center],
	]
	for pair: Array in pairs:
		for cell: Vector2i in MapPropAssets.bfs_path(
			_map, pair[0] as Vector2i, pair[1] as Vector2i
		):
			MapPropAssets.mark_disc(_map, _blocked, cell, CORRIDOR_PADDING)


func _place_ruined_buildings() -> void:
	var raw := MapPropAssets.load_meshes("ruined_building")
	if raw.is_empty():
		return
	var meshes := MapPropAssets.weather_concrete(raw)
	var batches := MapPropAssets.empty_batches(meshes.size())
	var center := Vector2i(Fx.div(_map.width, 2), Fx.div(_map.height, 2))
	var candidates: Array[Vector2i] = []
	for y in range(14, _map.height - 14):
		for x in range(14, _map.width - 14):
			var c := Vector2i(x, y)
			var d_sq := (c - center).length_squared()
			if d_sq >= 49 and d_sq <= 340:
				if _is_open_prop_cell(c, 2) and _is_open_prop_cell(_map.mirror(c), 2):
					candidates.append(c)
	MapPropAssets.shuffle_cells(candidates, _rng)
	var placed := 0
	for c: Vector2i in candidates:
		if placed >= 2:
			break
		var m := _map.mirror(c)
		if (c - m).length_squared() < 64 or _too_close_to_ruins(c, 9):
			continue
		var v := placed % meshes.size()
		var yaw := float(_rng.randi_range(0, 3)) * (PI * 0.5) + _rng.randf_range(-0.12, 0.12)
		var sc := MapPropAssets.fit_scale(meshes[v], 4.2, "xz")
		for idx: int in 2:
			var scell := c if idx == 0 else m
			_append_prop(batches, v, meshes[v], scell, sc, yaw if idx == 0 else yaw + PI, -0.05)
			MapPropAssets.mark_disc(_map, _occupied, scell, 2)
			_record_cell("ruins", scell)
			_ruin_centers.append(scell)
		placed += 1
	_commit_batches("Prop_Ruins", "ruins", meshes, batches, 240.0, true)


func _place_urban_and_fortifications() -> void:
	var edges := _collect_shoulder_cells()
	MapPropAssets.shuffle_cells(edges, _rng)
	var specs := [
		["cars", "civilian_car", 8, 2.55, "z", 175.0, true, 1],
		["lamp_posts", "lamp_post", 10, 3.3, "y", 140.0, true, 1],
		["fences", "fence", 10, 3.6, "x", 150.0, true, 1],
		["sandbags", "sandbags", 10, 2.2, "xz", 135.0, true, 1],
		["hedgehogs", "at_hedgehog", 14, 1.1, "xz", 130.0, true, 0],
		["razor_wire", "razor_wire", 10, 2.6, "x", 120.0, false, 1],
	]
	for sp: Array in specs:
		_scatter_role(sp, edges)


func _scatter_role(sp: Array, candidates: Array[Vector2i]) -> void:
	var category := str(sp[0])
	var role := str(sp[1])
	var target_count := int(sp[2])
	var target_size := float(sp[3])
	var axis := str(sp[4])
	var vis_end := float(sp[5])
	var cast_shadows := bool(sp[6])
	var pad_radius := int(sp[7])
	var meshes := MapPropAssets.load_meshes(role)
	if meshes.is_empty():
		return
	var batches := MapPropAssets.empty_batches(meshes.size())
	var placed := 0
	var offsets := RUIN_OFFSETS.duplicate()
	for rc: Vector2i in _ruin_centers:
		if placed >= target_count:
			break
		MapPropAssets.shuffle_cells(offsets, _rng)
		for off: Vector2i in offsets:
			var c := rc + off
			if not _is_shoulder_free(c, pad_radius):
				continue
			var v := placed % meshes.size()
			var sc := (
				MapPropAssets.fit_scale(meshes[v], target_size, axis) * _rng.randf_range(0.92, 1.08)
			)
			_append_prop(batches, v, meshes[v], c, sc, _rng.randf() * TAU, -0.03)
			MapPropAssets.mark_disc(_map, _occupied, c, pad_radius)
			_record_cell(category, c)
			placed += 1
			break
	for c: Vector2i in candidates:
		if placed >= target_count:
			break
		if not _is_shoulder_free(c, pad_radius):
			continue
		if (
			(category == "cars" or category == "fences")
			and _has_neighbor_terrain(c, MapData.Terrain.WATER)
		):
			continue
		var v := placed % meshes.size()
		var sc := MapPropAssets.fit_scale(meshes[v], target_size, axis) * _rng.randf_range(0.9, 1.1)
		var yaw := _shoulder_yaw(c) + _rng.randf_range(-0.35, 0.35)
		_append_prop(batches, v, meshes[v], c, sc, yaw, -0.03)
		MapPropAssets.mark_disc(_map, _occupied, c, pad_radius)
		_record_cell(category, c)
		placed += 1
	_commit_batches(
		"Prop_" + category.capitalize(), category, meshes, batches, vis_end, cast_shadows
	)


func _place_scatter_boulders() -> void:
	var meshes := MapPropAssets.load_meshes("rock")
	if meshes.is_empty():
		return
	var batches := MapPropAssets.empty_batches(meshes.size())
	var cols := MapPropAssets.empty_batches(meshes.size())
	var shoulders := _collect_shoulder_cells()
	MapPropAssets.shuffle_cells(shoulders, _rng)
	for i in mini(shoulders.size(), 55):
		var c := shoulders[i]
		if not _is_open_prop_cell(c, 0):
			continue
		var v := i % meshes.size()
		var mesh: Mesh = meshes[v]
		var aabb := mesh.get_aabb()
		var s := _rng.randf_range(0.55, 1.15) / maxf(maxf(aabb.size.x, aabb.size.z), 0.1)
		var euler := Vector3(
			_rng.randf_range(-0.18, 0.18), _rng.randf() * TAU, _rng.randf_range(-0.18, 0.18)
		)
		var basis := Basis.from_euler(euler).scaled(Vector3(s, s * _rng.randf_range(0.65, 1.05), s))
		var off := Vector3(
			_rng.randf_range(-0.5, 0.5), -aabb.position.y * s - 0.12, _rng.randf_range(-0.5, 0.5)
		)
		batches[v].append(Transform3D(basis, WorldSpace.cell_center(c) + off))
		var val := _rng.randf_range(0.84, 1.08)
		cols[v].append(Color(val * 1.02, val * 0.96, val * 0.88))
		_record_cell("boulders", c)
	for i in meshes.size():
		var xf: Array[Transform3D] = []
		xf.assign(batches[i])
		var ca: Array[Color] = []
		ca.assign(cols[i])
		if not xf.is_empty():
			_add_mm("Prop_Boulders_%d" % i, "boulders", meshes[i], xf, ca, 150.0, true)


func _place_ground_cover() -> void:
	var grass_all := MapPropAssets.load_meshes("grass_clumps")
	var grass_meshes: Array[Mesh] = []
	for i in mini(grass_all.size(), 4):
		grass_meshes.append(grass_all[i])
	var scrub_meshes := MapPropAssets.load_meshes("tree")
	var grass_b := MapPropAssets.empty_batches(grass_meshes.size())
	var scrub_b := MapPropAssets.empty_batches(scrub_meshes.size())
	for y in range(2, _map.height - 2):
		for x in range(2, _map.width - 2):
			var c := Vector2i(x, y)
			if _map.terrain_at(c) != MapData.Terrain.GROUND or _map.is_well(c):
				continue
			if _near_start_pad(c, 5) or _near_any_well(c, 2):
				continue
			var nw := _has_neighbor_terrain(c, MapData.Terrain.WATER)
			var nr := _has_neighbor_terrain(c, MapData.Terrain.ROCK)
			var near_edge := nr or _too_close_to_ruins(c, 4)
			var g_p := 0.72 if nw else (0.34 if near_edge else 0.055)
			if not grass_meshes.is_empty() and _rng.randf() < g_p:
				for k in 2 if nw else 1:
					var gv := _rng.randi_range(0, grass_meshes.size() - 1)
					var th := _rng.randf_range(0.42, 0.72) if nw else _rng.randf_range(0.30, 0.52)
					_append_cover(grass_b, gv, grass_meshes[gv], c, th, 0.78, -0.02)
			var s_p := 0.30 if nw else (0.14 if nr else 0.018)
			if not scrub_meshes.is_empty() and not _occupied.has(c) and _rng.randf() < s_p:
				var sv := _rng.randi_range(0, scrub_meshes.size() - 1)
				_append_cover(
					scrub_b, sv, scrub_meshes[sv], c, _rng.randf_range(0.48, 0.92), 0.62, -0.04
				)
	# WHY: grass clumps skip shadows and cull at 56 m to keep desert frame time fast.
	_commit_batches("Cover_Grass", "grass", grass_meshes, grass_b, 56.0, false)
	_commit_batches("Cover_Scrub", "scrub", scrub_meshes, scrub_b, 92.0, true)


func _append_cover(
	batches: Array[Array],
	idx: int,
	mesh: Mesh,
	cell: Vector2i,
	target_h: float,
	jit: float,
	sink: float
) -> void:
	var aabb := mesh.get_aabb()
	var sc := target_h / maxf(aabb.size.y, 0.08)
	var basis := Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * sc)
	var off := Vector3(
		_rng.randf_range(-jit, jit), -aabb.position.y * sc + sink, _rng.randf_range(-jit, jit)
	)
	batches[idx].append(Transform3D(basis, WorldSpace.cell_center(cell) + off))


func _collect_shoulder_cells() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for y in range(3, _map.height - 3):
		for x in range(3, _map.width - 3):
			var c := Vector2i(x, y)
			if not _is_open_prop_cell(c, 0):
				continue
			if (
				_has_neighbor_terrain(c, MapData.Terrain.ROCK)
				or _has_neighbor_terrain(c, MapData.Terrain.WATER)
			):
				out.append(c)
	return out


func _is_shoulder_free(cell: Vector2i, pad: int) -> bool:
	if _map.terrain_at(cell) != MapData.Terrain.GROUND or _map.is_well(cell):
		return false
	if _blocked.has(cell) or _occupied.has(cell):
		return false
	for dy in range(-pad, pad + 1):
		for dx in range(-pad, pad + 1):
			var n := cell + Vector2i(dx, dy)
			if _occupied.has(n):
				return false
	return true


func _is_open_prop_cell(cell: Vector2i, pad: int) -> bool:
	if _map.terrain_at(cell) != MapData.Terrain.GROUND or _map.is_well(cell):
		return false
	if _blocked.has(cell) or _occupied.has(cell):
		return false
	for dy in range(-pad, pad + 1):
		for dx in range(-pad, pad + 1):
			var n := cell + Vector2i(dx, dy)
			if not _map.in_bounds(n) or _blocked.has(n) or _occupied.has(n):
				return false
			if _map.terrain_at(n) != MapData.Terrain.GROUND or _map.is_well(n):
				return false
	return true


func _shoulder_yaw(cell: Vector2i) -> float:
	for dir: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		if _map.terrain_at(cell + dir) != MapData.Terrain.GROUND:
			return atan2(float(dir.x), float(dir.y))
	return _rng.randf() * TAU


func _has_neighbor_terrain(cell: Vector2i, terrain: MapData.Terrain) -> bool:
	for dir: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		if _map.terrain_at(cell + dir) == terrain:
			return true
	return false


func _near_start_pad(cell: Vector2i, radius: int) -> bool:
	var r_sq := radius * radius
	for start: Vector2i in _map.starts:
		if (cell - start).length_squared() <= r_sq:
			return true
	return false


func _near_any_well(cell: Vector2i, radius: int) -> bool:
	for dy in range(-radius, radius + 1):
		for dx in range(-radius, radius + 1):
			if _map.is_well(cell + Vector2i(dx, dy)):
				return true
	return false


func _too_close_to_ruins(cell: Vector2i, dist: int) -> bool:
	var d_sq := dist * dist
	for rc: Vector2i in _ruin_centers:
		if (cell - rc).length_squared() <= d_sq:
			return true
	return false


func _record_cell(category: String, cell: Vector2i) -> void:
	if not placed_cells.has(category):
		placed_cells[category] = []
	(placed_cells[category] as Array).append(cell)


func _append_prop(
	batches: Array[Array], v: int, mesh: Mesh, cell: Vector2i, sc: float, yaw: float, sink: float
) -> void:
	var aabb := mesh.get_aabb()
	var basis := Basis(Vector3.UP, yaw).scaled(Vector3.ONE * sc)
	var spot := WorldSpace.cell_center(cell) + Vector3(0.0, -aabb.position.y * sc + sink, 0.0)
	batches[v].append(Transform3D(basis, spot))


func _commit_batches(
	prefix: String, cat: String, meshes: Array[Mesh], batches: Array[Array], vis: float, shad: bool
) -> void:
	for i in meshes.size():
		var xf: Array[Transform3D] = []
		xf.assign(batches[i])
		if not xf.is_empty():
			_add_mm("%s_%d" % [prefix, i], cat, meshes[i], xf, [], vis, shad)


func _add_mm(
	nm: String,
	cat: String,
	mesh: Mesh,
	xf: Array[Transform3D],
	cols: Array[Color],
	vis: float,
	shad: bool
) -> void:
	var node := MapPropAssets.make_multimesh(nm, mesh, xf, cols, vis, shad)
	add_child(node)
	multimeshes.append(node)
	counts[cat] = counts.get(cat, 0) + xf.size()
