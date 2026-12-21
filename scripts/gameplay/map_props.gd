## Deterministic view-only battlefield props and ground cover generated from map.seed_used.
## Populates MultiMesh grass/scrub, boulders, tactical fortifications, military field supplies,
## lamp posts, and central ruined buildings while staying strictly off bases, oil, and paths.
class_name MapProps
extends Node3D

const BASE_EXCLUSION_RADIUS := 13
const WELL_EXCLUSION_RADIUS := 4
const CORRIDOR_PADDING := 3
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
var _biome: String = "desert"
var _rng := RandomNumberGenerator.new()
var _blocked: Dictionary[Vector2i, bool] = {}
var _occupied: Dictionary[Vector2i, bool] = {}
var _ruin_centers: Array[Vector2i] = []


func build(map: MapData, biome: String = "desert") -> void:
	_map = map
	_biome = biome if biome == "temperate" else "desert"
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
	if _biome == "temperate":
		TemperateForest.place(_map, _rng, _blocked, _occupied, _record_cell, _commit_batches)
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
			elif _map.is_bridge(c) or MapLoader.is_landmark_cell(_map, c):
				MapPropAssets.mark_disc(_map, _blocked, c, 2)
			elif _map.surface_at(c) != MapData.Surface.NATURAL:
				MapPropAssets.mark_disc(_map, _blocked, c, 1)
			elif BridgeView.approach_dirt_weight(_map, c) > 0.01:
				_blocked[c] = true
	for d_val: Vector2i in _map.derricks:
		MapPropAssets.mark_disc(_map, _blocked, d_val, WELL_EXCLUSION_RADIUS + 2)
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
		["supply_drums", "fuel_drums", 7, 0.95, "y", 115.0, true, 1],
		["supply_crates", "ammo_crates", 7, 1.35, "x", 115.0, true, 1],
		["barriers", "concrete_barrier", 6, 2.75, "x", 115.0, true, 1],
		["lamp_posts", "lamp_post", 6, 3.1, "y", 110.0, false, 1],
		["fences", "fence", 6, 3.4, "x", 115.0, false, 1],
		["sandbags", "sandbags", 6, 2.1, "xz", 115.0, false, 1],
		["hedgehogs", "at_hedgehog", 8, 1.05, "xz", 110.0, false, 0],
		["razor_wire", "razor_wire", 6, 2.5, "x", 105.0, false, 1],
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
	if category == "supply_drums":
		meshes = MapPropAssets.weather_military_drums(meshes)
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
			var yaw := _rng.randf() * TAU
			_append_prop(batches, v, meshes[v], c, sc, yaw, -0.03)
			if category == "supply_drums" or category == "supply_crates":
				MapPropAssets.append_supply_cluster(
					batches, v, meshes[v], c, sc, yaw, category, _rng
				)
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
			(category == "barriers" or category == "fences")
			and MapPropAssets.has_neighbor_terrain(_map, c, MapData.Terrain.WATER)
		):
			continue
		var v := placed % meshes.size()
		var sc := MapPropAssets.fit_scale(meshes[v], target_size, axis) * _rng.randf_range(0.9, 1.1)
		var yaw := MapPropAssets.shoulder_yaw(_map, c, _rng) + _rng.randf_range(-0.35, 0.35)
		_append_prop(batches, v, meshes[v], c, sc, yaw, -0.03)
		if category == "supply_drums" or category == "supply_crates":
			MapPropAssets.append_supply_cluster(batches, v, meshes[v], c, sc, yaw, category, _rng)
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
	for i in mini(shoulders.size(), 44 if _biome == "desert" else 34):
		var c := shoulders[i]
		if not _is_open_prop_cell(c, 0):
			continue
		var v := i % meshes.size()
		var mesh: Mesh = meshes[v]
		var aabb := mesh.get_aabb()
		var s := _rng.randf_range(0.50, 1.08) / maxf(maxf(aabb.size.x, aabb.size.z), 0.1)
		var euler := Vector3(
			_rng.randf_range(-0.18, 0.18), _rng.randf() * TAU, _rng.randf_range(-0.18, 0.18)
		)
		var basis := Basis.from_euler(euler).scaled(Vector3(s, s * _rng.randf_range(0.65, 1.0), s))
		var off := Vector3(
			_rng.randf_range(-0.5, 0.5), -aabb.position.y * s - 0.12, _rng.randf_range(-0.5, 0.5)
		)
		batches[v].append(Transform3D(basis, WorldSpace.cell_center(c) + off))
		var val := _rng.randf_range(0.88, 1.00)
		cols[v].append(Color(val * 0.99, val * 0.95, val * 0.90))
		if _biome == "desert" and i % 2 == 0:
			MapPropAssets.append_companion_boulder(batches, cols, v, mesh, c, s, val, _rng)
		_record_cell("boulders", c)
	for i in meshes.size():
		var xf: Array[Transform3D] = []
		xf.assign(batches[i])
		var ca: Array[Color] = []
		ca.assign(cols[i])
		if not xf.is_empty():
			var bn := MapPropAssets.make_multimesh(
				"Prop_Boulders_%d" % i, meshes[i], xf, ca, 120.0, false
			)
			add_child(bn)
			multimeshes.append(bn)
			counts["boulders"] = counts.get("boulders", 0) + xf.size()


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
			if _map.surface_at(c) != MapData.Surface.NATURAL or MapLoader.is_landmark_cell(_map, c):
				continue
			if _near_start_pad(c, 12) or _near_any_well(c, 4):
				continue
			var nw := MapPropAssets.has_neighbor_terrain(_map, c, MapData.Terrain.WATER)
			var nr := MapPropAssets.has_neighbor_terrain(_map, c, MapData.Terrain.ROCK)
			var near_edge := nr or _too_close_to_ruins(c, 4)
			var g_p := 0.34 if nw else (0.14 if near_edge else 0.014)
			if not grass_meshes.is_empty() and _rng.randf() < g_p:
				var gv := _rng.randi_range(0, grass_meshes.size() - 1)
				var th := _rng.randf_range(0.36, 0.58) if nw else _rng.randf_range(0.24, 0.42)
				_append_cover(grass_b, gv, grass_meshes[gv], c, th, 0.78, -0.02)
			var s_p := 0.14 if nw else (0.06 if nr else 0.005)
			if not scrub_meshes.is_empty() and not _occupied.has(c) and _rng.randf() < s_p:
				var sv := _rng.randi_range(0, scrub_meshes.size() - 1)
				_append_cover(
					scrub_b, sv, scrub_meshes[sv], c, _rng.randf_range(0.42, 0.78), 0.62, -0.04
				)
	# WHY: grass and scrub skip shadows and cull cleanly to keep the desert calm and fast.
	_commit_batches("Cover_Grass", "grass", grass_meshes, grass_b, 52.0, false)
	_commit_batches("Cover_Scrub", "scrub", scrub_meshes, scrub_b, 80.0, false)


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
				MapPropAssets.has_neighbor_terrain(_map, c, MapData.Terrain.ROCK)
				or MapPropAssets.has_neighbor_terrain(_map, c, MapData.Terrain.WATER)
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
	for rc: Vector2i in _ruin_centers:
		if (cell - rc).length_squared() <= dist * dist:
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
			var node := MapPropAssets.make_multimesh(
				"%s_%d" % [prefix, i], meshes[i], xf, [], vis, shad
			)
			add_child(node)
			multimeshes.append(node)
			counts[cat] = counts.get(cat, 0) + xf.size()
