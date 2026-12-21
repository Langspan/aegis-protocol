## Builds the view-only operational site mask (graded haul roads, compacted base/oil aprons,
## gravel shoulders, and dry drainage swales) and road/approach clearance checks for TerrainView.
class_name TerrainSiteMask
extends RefCounted


## Returns true if `cell` and its `pad`-cell crown clearance stay off roads, pads, and approaches.
static func is_clear_of_roads_and_approaches(map: MapData, cell: Vector2i, pad: int = 1) -> bool:
	for dy: int in range(-pad, pad + 1):
		for dx: int in range(-pad, pad + 1):
			var n := cell + Vector2i(dx, dy)
			if not map.in_bounds(n):
				continue
			if map.is_bridge(n) or map.surface_at(n) != MapData.Surface.NATURAL:
				return false
			if BridgeView.approach_dirt_weight(map, n) > 0.01:
				return false
	return true


## Builds the primary RGBA8 ground mask (r=oil/bridge dirt, g=rock, b=water depth, a=bank shadow).
static func build_base_mask(map: MapData) -> ImageTexture:
	var img := Image.create(map.width, map.height, false, Image.FORMAT_RGBA8)
	for y: int in map.height:
		for x: int in map.width:
			var c := Vector2i(x, y)
			var dirt := maxf(_well_dirt_weight(map, c), BridgeView.approach_dirt_weight(map, c))
			var rock := 1.0 if map.terrain_at(c) == MapData.Terrain.ROCK else 0.0
			var water_info := BridgeView.water_depth_and_bank(map, c)
			img.set_pixel(x, y, Color(dirt, rock, water_info.x, water_info.y))
	return ImageTexture.create_from_image(img)


static func _well_dirt_weight(map: MapData, cell: Vector2i) -> float:
	var min_d := 99.0
	for y: int in range(-2, 3):
		for x: int in range(-2, 3):
			if map.is_well(cell + Vector2i(x, y)):
				min_d = minf(min_d, sqrt(float(x * x + y * y)))
	if min_d > 2.4:
		return 0.0
	# WHY: smooth radial falloff avoids dark blocky squares around oil fields.
	return 1.0 - smoothstep(0.65, 2.35, min_d)


## Builds an RGBA8 per-cell operational mask for ground.gdshader:
## R = graded haul roads & wheel tracks, G = compacted base/oil aprons,
## B = crushed gravel shoulders, A = dry drainage swales breaking up sand repetition.
static func build_texture(map: MapData) -> ImageTexture:
	var haul_cells := _collect_haul_cells(map)
	var haul_dist := _distance_grid(map.width, map.height, haul_cells, 4)
	var img := Image.create(map.width, map.height, false, Image.FORMAT_RGBA8)
	var seed_f := float(absi(map.seed_used) % 997) * 0.137
	for y: int in map.height:
		for x: int in map.width:
			var c := Vector2i(x, y)
			if map.terrain_at(c) == MapData.Terrain.WATER:
				img.set_pixel(x, y, Color(0.0, 0.0, 0.0, 0.0))
				continue
			var hd := float(haul_dist[y * map.width + x])
			var road_w := 1.0 - smoothstep(0.35, 2.05, hd) if hd < 2.2 else 0.0
			if map.surface_at(c) == MapData.Surface.ASPHALT:
				road_w = maxf(road_w, 0.95)
			var apron_w := _apron_weight(map, c)
			var sh_road := (
				smoothstep(0.65, 1.55, hd) * (1.0 - smoothstep(1.95, 3.65, hd)) if hd < 3.8 else 0.0
			)
			var sh_apron := (
				smoothstep(0.08, 0.45, apron_w) * (1.0 - smoothstep(0.55, 0.92, apron_w))
			)
			var shoulder_w := clampf(
				maxf(sh_road, maxf(sh_apron * 0.85, BridgeView.approach_dirt_weight(map, c))),
				0.0,
				1.0
			)
			var drain_w := _drainage_swale(map, c, seed_f) * (1.0 - maxf(road_w, apron_w) * 0.7)
			img.set_pixel(x, y, Color(road_w, apron_w, shoulder_w, clampf(drain_w, 0.0, 1.0)))
	return ImageTexture.create_from_image(img)


static func _collect_haul_cells(map: MapData) -> Array[Vector2i]:
	var seen: Dictionary[Vector2i, bool] = {}
	for y: int in map.height:
		for x: int in map.width:
			var c := Vector2i(x, y)
			if map.surface_at(c) == MapData.Surface.ASPHALT or map.is_bridge(c):
				seen[c] = true
	if map.starts.size() >= 2:
		for step: Vector2i in MapPropAssets.bfs_path(map, map.starts[0], map.starts[1]):
			seen[step] = true
	var oil_spots := _oil_hubs(map)
	for start: Vector2i in map.starts:
		var nearest := _nearest_points(start, oil_spots, 2)
		for target: Vector2i in nearest:
			for step: Vector2i in MapPropAssets.bfs_path(map, start, target):
				seen[step] = true
	var out: Array[Vector2i] = []
	for cell: Vector2i in seen.keys():
		out.append(cell)
	return out


static func _oil_hubs(map: MapData) -> Array[Vector2i]:
	var hubs: Array[Vector2i] = []
	for d: Vector2i in map.derricks:
		hubs.append(d)
	for i: int in map.oil_max.size():
		if map.oil_max[i] > 0:
			var c := Vector2i(i % map.width, Fx.div(i, map.width))
			var too_close := false
			for existing: Vector2i in hubs:
				if (c - existing).length_squared() < 36:
					too_close = true
					break
			if not too_close:
				hubs.append(c)
	return hubs


static func _nearest_points(
	origin: Vector2i, points: Array[Vector2i], limit: int
) -> Array[Vector2i]:
	var scored: Array[Array] = []
	for pt: Vector2i in points:
		scored.append([(pt - origin).length_squared(), pt])
	scored.sort_custom(func(a: Array, b: Array) -> bool: return int(a[0]) < int(b[0]))
	var out: Array[Vector2i] = []
	for i: int in mini(limit, scored.size()):
		out.append(scored[i][1] as Vector2i)
	return out


static func _distance_grid(
	width: int, height: int, seeds: Array[Vector2i], max_r: int
) -> PackedFloat32Array:
	var grid := PackedFloat32Array()
	grid.resize(width * height)
	grid.fill(99.0)
	for s: Vector2i in seeds:
		for dy: int in range(-max_r, max_r + 1):
			var ny := s.y + dy
			if ny < 0 or ny >= height:
				continue
			var row := ny * width
			for dx: int in range(-max_r, max_r + 1):
				var nx := s.x + dx
				if nx < 0 or nx >= width:
					continue
				var d := sqrt(float(dx * dx + dy * dy))
				var idx := row + nx
				if d < grid[idx]:
					grid[idx] = d
	return grid


static func _apron_weight(map: MapData, cell: Vector2i) -> float:
	var best := 0.0
	if map.surface_at(cell) == MapData.Surface.CONCRETE:
		return 1.0
	for start: Vector2i in map.starts:
		var d := Vector2(cell - start).length()
		if d < 8.5:
			best = maxf(best, 1.0 - smoothstep(3.2, 8.2, d))
	for d_pos: Vector2i in map.derricks:
		var d := Vector2(cell - d_pos).length()
		if d < 4.8:
			best = maxf(best, (1.0 - smoothstep(1.5, 4.6, d)) * 0.85)
	return best


static func _drainage_swale(map: MapData, cell: Vector2i, seed_f: float) -> float:
	var u := float(cell.x) / maxf(float(map.width), 1.0)
	var v := float(cell.y) / maxf(float(map.height), 1.0)
	var wave_a := sin((u * 3.1 + v * 2.2) * TAU + seed_f + sin(v * 7.4 + seed_f) * 0.85)
	var wave_b := sin((u * 1.9 - v * 2.8) * TAU - seed_f * 0.6 + cos(u * 6.2) * 0.75)
	var channel_a := 1.0 - smoothstep(0.0, 0.24, absf(wave_a))
	var channel_b := 1.0 - smoothstep(0.0, 0.20, absf(wave_b))
	return clampf(maxf(channel_a * 0.85, channel_b * 0.65), 0.0, 1.0)
