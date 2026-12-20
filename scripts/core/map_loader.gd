## Loads deterministic hand-made skirmish maps from JSON files under res://maps/.
## All sim map data stays strictly integer-only (no floats or unseeded randomness).
class_name MapLoader
extends RefCounted

const MAPS_DIR := "res://maps"
const DEFAULT_OIL_BY_TIER := {
	"base": 95,
	"expansion": 168,
	"center": 235,
}


## Resolves a map id ("crossroads", "ridge_line") or explicit res:// path to a JSON file path.
static func path_for(map_id: String) -> String:
	if map_id.begins_with("res://") or map_id.ends_with(".json"):
		return map_id
	return "%s/%s.json" % [MAPS_DIR, map_id]


## Loads a hand-made map JSON file into a MapData instance.
static func load_file(path: String, map_seed: int = 0) -> MapData:
	assert(FileAccess.file_exists(path), "Map file not found: " + path)
	var raw := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(raw)
	assert(parsed is Dictionary, "Invalid map JSON: " + path)
	return from_dict(parsed as Dictionary, map_seed)


## Parses a hand-made map Dictionary into deterministic integer MapData.
static func from_dict(data: Dictionary, map_seed: int = 0) -> MapData:
	var map := MapData.new()
	map.map_id = str(data.get("id", "custom"))
	map.map_name = str(data.get("name", map.map_id))
	map.width = maxi(int(data.get("width", MapData.SIZE)), 16)
	map.height = maxi(int(data.get("height", MapData.SIZE)), 16)
	map.seed_used = map_seed
	var cell_count := map.width * map.height
	map.terrain.resize(cell_count)
	map.terrain.fill(MapData.Terrain.GROUND)
	map.heights.resize(cell_count)
	map.heights.fill(0)
	map.bridges.resize(cell_count)
	map.bridges.fill(0)
	map.surfaces.resize(cell_count)
	map.surfaces.fill(MapData.Surface.NATURAL)
	map.oil.resize(cell_count)
	map.oil.fill(0)
	map.oil_max.resize(cell_count)
	map.oil_max.fill(0)
	_apply_terrain_rows(map, data.get("terrain_rows", []))
	_apply_height_rows(map, data.get("height_rows", []))
	_apply_cell_lists(map, data)
	_apply_surface_rects(map, data.get("surface_rects", []))
	_apply_landmarks(map, data.get("landmarks", []))
	_apply_starts(map, data.get("starts", []))
	_apply_derricks(map, data.get("derricks", []))
	_apply_oil_fields(map, data.get("oil_fields", []))
	return map


## Returns true if every cell's terrain, height, bridge, surface, oil, starts, derricks and
## landmarks mirror cleanly.
static func is_mirrored(map: MapData) -> bool:
	if map.starts.size() != 2 or map.starts[1] != map.mirror(map.starts[0]):
		return false
	for d: Vector2i in map.derricks:
		var md := Vector2i(map.width - 2 - d.x, map.height - 2 - d.y)
		if not map.derricks.has(md):
			return false
	for y: int in map.height:
		for x: int in map.width:
			var c := Vector2i(x, y)
			var m := map.mirror(c)
			var ic := map.index(c)
			var im := map.index(m)
			if (
				map.terrain_at(c) != map.terrain_at(m)
				or map.height_at(c) != map.height_at(m)
				or map.is_bridge(c) != map.is_bridge(m)
				or map.surface_at(c) != map.surface_at(m)
				or map.oil[ic] != map.oil[im]
				or map.oil_max[ic] != map.oil_max[im]
			):
				return false
	return _landmarks_mirrored(map)


## Returns true if both starts, every oil well and every derrick are reachable on foot/tracks.
static func is_fair(map: MapData) -> bool:
	if map.starts.size() < 2 or not map.is_passable(map.starts[0]):
		return false
	var reached := {}
	var frontier: Array[Vector2i] = [map.starts[0]]
	reached[map.starts[0]] = true
	while not frontier.is_empty():
		var c: Vector2i = frontier.pop_back()
		for d: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var n := c + d
			if map.is_passable(n) and not reached.has(n):
				reached[n] = true
				frontier.append(n)
	if not reached.has(map.starts[1]):
		return false
	for i: int in map.oil_max.size():
		if map.oil_max[i] > 0:
			var wc := Vector2i(i % map.width, Fx.div(i, map.width))
			if not _touches(reached, wc):
				return false
	return _derricks_reachable(map, reached)


static func _derricks_reachable(map: MapData, reached: Dictionary) -> bool:
	for d_cell: Vector2i in map.derricks:
		var reachable := false
		for dy: int in 2:
			for dx: int in 2:
				var c := d_cell + Vector2i(dx, dy)
				if not map.is_passable(c):
					return false
				if _touches(reached, c):
					reachable = true
		if not reachable:
			return false
	return true


static func _touches(reached: Dictionary, cell: Vector2i) -> bool:
	for d: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
		if reached.has(cell + d):
			return true
	return false


static func _apply_terrain_rows(map: MapData, rows_v: Variant) -> void:
	if not (rows_v is Array):
		return
	var rows: Array = rows_v as Array
	var max_y := mini(rows.size(), map.height)
	for y: int in max_y:
		var line := str(rows[y])
		var max_x := mini(line.length(), map.width)
		for x: int in max_x:
			var idx := y * map.width + x
			var ch := line.substr(x, 1)
			if ch == "#":
				map.terrain[idx] = MapData.Terrain.ROCK
				map.heights[idx] = 1
			elif ch == "^":
				map.terrain[idx] = MapData.Terrain.ROCK
				map.heights[idx] = 2
			elif ch == "~":
				map.terrain[idx] = MapData.Terrain.WATER
				map.heights[idx] = -1
			elif ch == "=":
				map.terrain[idx] = MapData.Terrain.GROUND
				map.heights[idx] = 0
				map.bridges[idx] = 1


static func _apply_height_rows(map: MapData, rows_v: Variant) -> void:
	if not (rows_v is Array):
		return
	var rows: Array = rows_v as Array
	var max_y := mini(rows.size(), map.height)
	for y: int in max_y:
		var line := str(rows[y])
		var max_x := mini(line.length(), map.width)
		for x: int in max_x:
			var ch := line.substr(x, 1)
			var idx := y * map.width + x
			if ch == "-":
				map.heights[idx] = -1
			elif ch >= "0" and ch <= "9":
				map.heights[idx] = int(ch)


static func _apply_cell_lists(map: MapData, data: Dictionary) -> void:
	for entry: Variant in _as_array(data.get("rock_cells", [])):
		var arr := _as_array(entry)
		if arr.size() >= 2:
			var c := Vector2i(int(arr[0]), int(arr[1]))
			if map.in_bounds(c):
				var idx := map.index(c)
				map.terrain[idx] = MapData.Terrain.ROCK
				map.heights[idx] = int(arr[2]) if arr.size() >= 3 else 1
	for entry: Variant in _as_array(data.get("water_cells", [])):
		var arr := _as_array(entry)
		if arr.size() >= 2:
			var c := Vector2i(int(arr[0]), int(arr[1]))
			if map.in_bounds(c):
				var idx := map.index(c)
				map.terrain[idx] = MapData.Terrain.WATER
				map.heights[idx] = -1
	for entry: Variant in _as_array(data.get("bridge_cells", [])):
		var arr := _as_array(entry)
		if arr.size() >= 2:
			var c := Vector2i(int(arr[0]), int(arr[1]))
			if map.in_bounds(c):
				var idx := map.index(c)
				map.terrain[idx] = MapData.Terrain.GROUND
				map.heights[idx] = 0
				map.bridges[idx] = 1
	for entry: Variant in _as_array(data.get("height_cells", [])):
		var arr := _as_array(entry)
		if arr.size() >= 3:
			var c := Vector2i(int(arr[0]), int(arr[1]))
			if map.in_bounds(c):
				map.heights[map.index(c)] = int(arr[2])


static func _apply_starts(map: MapData, starts_v: Variant) -> void:
	var raw := _as_array(starts_v)
	if raw.size() < 2:
		return
	var out: Array[Vector2i] = []
	for item: Variant in raw:
		var arr := _as_array(item)
		if arr.size() >= 2:
			out.append(Vector2i(int(arr[0]), int(arr[1])))
	if out.size() >= 2:
		map.starts = out


static func _apply_derricks(map: MapData, derricks_v: Variant) -> void:
	map.derricks.clear()
	for item: Variant in _as_array(derricks_v):
		var arr := _as_array(item)
		if arr.size() >= 2:
			map.derricks.append(Vector2i(int(arr[0]), int(arr[1])))


static func _apply_oil_fields(map: MapData, fields_v: Variant) -> void:
	for item: Variant in _as_array(fields_v):
		if not (item is Dictionary):
			continue
		var field: Dictionary = item as Dictionary
		var tier := str(field.get("tier", "base"))
		var owner_id := int(field.get("owner", -1))
		var center := _parse_vec2i(field.get("center", [0, 0]))
		var default_oil := int(DEFAULT_OIL_BY_TIER.get(tier, 95))
		var oil_per_well := int(field.get("oil_per_well", default_oil))
		map._record_field_center(tier, owner_id, center)
		var wells := _as_array(field.get("wells", []))
		if wells.is_empty():
			for offset: Vector2i in MapData.WELL_LAYOUT:
				_set_well(map, center + offset, oil_per_well)
		else:
			for w_v: Variant in wells:
				var w_arr := _as_array(w_v)
				if w_arr.size() >= 2:
					var cell := Vector2i(int(w_arr[0]), int(w_arr[1]))
					var amt := int(w_arr[2]) if w_arr.size() >= 3 else oil_per_well
					_set_well(map, cell, amt)


static func _set_well(map: MapData, cell: Vector2i, amount: int) -> void:
	if not map.in_bounds(cell) or amount <= 0:
		return
	var idx := map.index(cell)
	map.terrain[idx] = MapData.Terrain.GROUND
	map.bridges[idx] = 0
	map.heights[idx] = 0
	map.oil[idx] = amount
	map.oil_max[idx] = amount


static func _as_array(val: Variant) -> Array:
	return val as Array if val is Array else []


static func _parse_vec2i(val: Variant) -> Vector2i:
	var arr := _as_array(val)
	if arr.size() >= 2:
		return Vector2i(int(arr[0]), int(arr[1]))
	return Vector2i.ZERO


static func _apply_surface_rects(map: MapData, rects_v: Variant) -> void:
	for item: Variant in _as_array(rects_v):
		if not (item is Dictionary):
			continue
		var d := item as Dictionary
		var kind := str(d.get("surface", "asphalt"))
		var surf := MapData.Surface.CONCRETE if kind == "concrete" else MapData.Surface.ASPHALT
		var x0 := int(d.get("x", 0))
		var y0 := int(d.get("y", 0))
		var w := int(d.get("w", 0))
		var h := int(d.get("h", 0))
		for dy: int in h:
			for dx: int in w:
				var c := Vector2i(x0 + dx, y0 + dy)
				if map.in_bounds(c):
					map.surfaces[map.index(c)] = surf


## True when `cell` lies under a map landmark footprint (so TerrainView skips raw boulders there).
static func is_landmark_cell(map: MapData, cell: Vector2i) -> bool:
	if map == null or not map.in_bounds(cell) or map.landmark_mask.is_empty():
		return false
	return map.landmark_mask[map.index(cell)] > 0


static func _apply_landmarks(map: MapData, list_v: Variant) -> void:
	map.landmarks.clear()
	for item: Variant in _as_array(list_v):
		if not (item is Dictionary):
			continue
		var d := item as Dictionary
		var kind := str(d.get("kind", ""))
		if kind == "":
			continue
		var cell := _parse_vec2i(d.get("cell", [0, 0]))
		var fp := _parse_vec2i(d.get("footprint", [1, 1]))
		var rot_deg := posmod(int(d.get("rot_deg", 0)), 360)
		var scale_milli := maxi(int(d.get("scale_milli", Fx.ONE)), 100)
		(
			map
			. landmarks
			. append(
				{
					"kind": kind,
					"cell": cell,
					"footprint": Vector2i(maxi(fp.x, 1), maxi(fp.y, 1)),
					"rot_deg": rot_deg,
					"scale_milli": scale_milli,
				}
			)
		)
	map._rebuild_landmark_mask()


static func _landmarks_mirrored(map: MapData) -> bool:
	for lm: Dictionary in map.landmarks:
		var kind := str(lm["kind"])
		var m_cell := map.mirror(lm["cell"] as Vector2i)
		var fp: Vector2i = lm["footprint"]
		var scale_milli: int = int(lm["scale_milli"])
		var found := false
		for other: Dictionary in map.landmarks:
			if (
				str(other["kind"]) == kind
				and (other["cell"] as Vector2i) == m_cell
				and (other["footprint"] as Vector2i) == fp
				and int(other["scale_milli"]) == scale_milli
			):
				found = true
				break
		if not found:
			return false
	return true
