## Scatters grounded dark conifer copses across non-lane temperate ground for MapProps.
class_name TemperateForest
extends RefCounted


## Places 28 MultiMesh conifer copses on open, non-excluded map cells.
static func place(
	map: MapData,
	rng: RandomNumberGenerator,
	blocked: Dictionary,
	occupied: Dictionary,
	record_cb: Callable,
	commit_cb: Callable
) -> void:
	var raw_meshes := MapPropAssets.load_meshes("conifer")
	if raw_meshes.is_empty():
		return
	var meshes := MapPropAssets.apply_camera_fade(
		raw_meshes, CameraMotion.TREE_FADE_MIN, CameraMotion.TREE_FADE_MAX
	)
	var batches := MapPropAssets.empty_batches(meshes.size())
	var seeds_pool: Array[Vector2i] = []
	for y: int in range(6, map.height - 6, 3):
		for x: int in range(6, map.width - 6, 3):
			var c := Vector2i(x, y)
			if _is_open(map, blocked, occupied, c, 1):
				seeds_pool.append(c)
	MapPropAssets.shuffle_cells(seeds_pool, rng)
	var placed_groves := 0
	for center_c: Vector2i in seeds_pool:
		if placed_groves >= 28:
			break
		if not _is_open(map, blocked, occupied, center_c, 1):
			continue
		var grove_sz := rng.randi_range(3, 6)
		for k: int in grove_sz:
			var tc := center_c + Vector2i(rng.randi_range(-2, 2), rng.randi_range(-2, 2))
			if not _is_open(map, blocked, occupied, tc, 0):
				continue
			var v := rng.randi_range(0, meshes.size() - 1)
			var mesh := meshes[v]
			var aabb := mesh.get_aabb()
			var target_h := rng.randf_range(5.6, 8.8)
			var sc := target_h / maxf(aabb.size.y, 0.1)
			var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * sc)
			var jitter := Vector3(
				rng.randf_range(-0.65, 0.65),
				-aabb.position.y * sc - 0.08,
				rng.randf_range(-0.65, 0.65)
			)
			batches[v].append(Transform3D(basis, WorldSpace.cell_center(tc) + jitter))
			occupied[tc] = true
			record_cb.call("conifers", tc)
		placed_groves += 1
	commit_cb.call("Prop_Conifers", "conifers", meshes, batches, 220.0, true)


static func _is_open(
	map: MapData, blocked: Dictionary, occupied: Dictionary, cell: Vector2i, pad: int
) -> bool:
	if map.terrain_at(cell) != MapData.Terrain.GROUND or map.is_well(cell):
		return false
	if blocked.has(cell) or occupied.has(cell):
		return false
	# WHY: keep trunks and 3.5 m conifer crowns strictly clear of roads and bridge approaches.
	if not TerrainSiteMask.is_clear_of_roads_and_approaches(map, cell, maxi(pad, 1)):
		return false
	for dy: int in range(-pad, pad + 1):
		for dx: int in range(-pad, pad + 1):
			var n := cell + Vector2i(dx, dy)
			if not map.in_bounds(n) or blocked.has(n) or occupied.has(n):
				return false
			if map.terrain_at(n) != MapData.Terrain.GROUND or map.is_well(n):
				return false
	return true
