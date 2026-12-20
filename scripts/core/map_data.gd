## The skirmish map: terrain, oil and start spots. Generated from a seed and
## mirrored (point symmetry) so both players get a fair map.
class_name MapData
extends RefCounted

enum Terrain { GROUND, ROCK, WATER }
enum Surface { NATURAL, ASPHALT, CONCRETE }

## WHY: 96 cells (192 m) gives classic-RTS breathing room: bases about 3 screens apart with
## expansions and open ground between them (Game Bible, "Readability, scale and camera").
const SIZE := 96
const START_CLEARANCE := 9
## Oil fields relative to each start: two safe base fields, then two expansions toward the middle.
const BASE_FIELDS: Array[Vector2i] = [Vector2i(9, -2), Vector2i(1, -10)]
const EXPANSION_FIELDS: Array[Vector2i] = [Vector2i(22, -5), Vector2i(3, -25)]
const BASE_OIL_MIN := 85
const BASE_OIL_MAX := 105
const EXPANSION_OIL_MIN := 145
const EXPANSION_OIL_MAX := 190
const CENTER_OIL_MIN := 210
const CENTER_OIL_MAX := 260
const OIL_PER_WELL_MIN := BASE_OIL_MIN
const OIL_PER_WELL_MAX := BASE_OIL_MAX
const MAP_RANDOM := "random"
const MAP_CROSSROADS := "crossroads"
const MAP_RIDGE_LINE := "ridge_line"
const MAP_OIL_TERMINAL := "oil_terminal"
const MAP_AIRBASE := "airbase"
const MENU_MAPS: Array[Array] = [
	[MAP_RANDOM, "Random"],
	[MAP_CROSSROADS, "Crossroads"],
	[MAP_RIDGE_LINE, "Ridge Line"],
	[MAP_OIL_TERMINAL, "Oil Terminal"],
	[MAP_AIRBASE, "Airbase"],
]
const WELL_LAYOUT: Array[Vector2i] = [
	Vector2i(0, 0), Vector2i(3, 0), Vector2i(-2, 2), Vector2i(1, 3), Vector2i(-1, -3)
]

var map_id: String = MAP_RANDOM
var map_name: String = "Random"
var width: int = SIZE
var height: int = SIZE
var seed_used: int = 0
var terrain := PackedByteArray()
var heights := PackedInt32Array()
var bridges := PackedByteArray()
var surfaces := PackedByteArray()
var oil := PackedInt32Array()
var oil_max := PackedInt32Array()
var starts: Array[Vector2i] = [Vector2i(12, SIZE - 13), Vector2i(SIZE - 13, 12)]
## Top-left 2x2 cells of mirrored neutral oil derricks on the map.
var derricks: Array[Vector2i] = []
## Integer-only themed map landmarks (kind, cell, rot_deg, footprint, scale_milli).
## Pure view hints: never alter sim pathing (only ROCK/WATER terrain blocks movement).
var landmarks: Array[Dictionary] = []
var landmark_mask := PackedByteArray()
var _base_fields: Dictionary[int, Array] = {}
var _expansion_fields: Dictionary[int, Array] = {}
var _center_field := Vector2i(-1, -1)


static func generate(map_seed: int) -> MapData:
	var attempt := 0
	while true:
		var map := MapData.new()
		map._build(map_seed + attempt)
		if map._is_fair():
			return map
		attempt += 1
	return null


## Loads a hand-made map by id ("crossroads", "ridge_line") or generates a seeded "random" map.
static func load_map(id: String, map_seed: int = 0) -> MapData:
	if id == "" or id == MAP_RANDOM:
		return generate(map_seed)
	return MapLoader.load_file(MapLoader.path_for(id), map_seed)


func in_bounds(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < width and cell.y < height


func index(cell: Vector2i) -> int:
	return cell.y * width + cell.x


func terrain_at(cell: Vector2i) -> Terrain:
	if not in_bounds(cell):
		return Terrain.ROCK
	return terrain[index(cell)] as Terrain


## Integer elevation at `cell` (0 = flat ground, >0 = rock ridge, <0 = water basin).
func height_at(cell: Vector2i) -> int:
	if not in_bounds(cell) or heights.is_empty():
		return 0
	return heights[index(cell)]


## True when `cell` is a passable bridge deck crossing a river chokepoint.
func is_bridge(cell: Vector2i) -> bool:
	if not in_bounds(cell) or bridges.is_empty():
		return false
	return bridges[index(cell)] > 0


## Visual surface type at `cell` (NATURAL, ASPHALT runway/road, or CONCRETE apron).
func surface_at(cell: Vector2i) -> Surface:
	if not in_bounds(cell) or surfaces.is_empty():
		return Surface.NATURAL
	return surfaces[index(cell)] as Surface


func _rebuild_landmark_mask() -> void:
	landmark_mask.resize(width * height)
	landmark_mask.fill(0)
	for lm: Dictionary in landmarks:
		var center: Vector2i = lm.get("cell", Vector2i(-1, -1))
		var fp: Vector2i = lm.get("footprint", Vector2i.ONE)
		var rx := Fx.div(maxi(fp.x, 1), 2)
		var ry := Fx.div(maxi(fp.y, 1), 2)
		for dy: int in range(-ry, ry + 1):
			for dx: int in range(-rx, rx + 1):
				var c := center + Vector2i(dx, dy)
				if in_bounds(c):
					landmark_mask[index(c)] = 1


## Wells hold a pumpjack, so nothing drives through them.
func is_passable(cell: Vector2i) -> bool:
	return terrain_at(cell) == Terrain.GROUND and oil_max[index(cell)] == 0


func is_well(cell: Vector2i) -> bool:
	return in_bounds(cell) and oil_max[index(cell)] > 0


func oil_at(cell: Vector2i) -> int:
	return oil[index(cell)] if in_bounds(cell) else 0


func take_oil(cell: Vector2i) -> bool:
	if oil_at(cell) <= 0:
		return false
	oil[index(cell)] -= 1
	return true


func seep_oil() -> void:
	for i in oil.size():
		if oil[i] < oil_max[i]:
			oil[i] += 1


func total_oil() -> int:
	var total := 0
	for amount in oil:
		total += amount
	return total


func mirror(cell: Vector2i) -> Vector2i:
	return Vector2i(width - 1 - cell.x, height - 1 - cell.y)


## Centers of the two safe base oil fields belonging to `player_index` (0 or 1).
func base_field_centers(player_index: int) -> Array[Vector2i]:
	if _base_fields.has(player_index):
		var custom: Array[Vector2i] = []
		custom.assign(_base_fields[player_index])
		return custom
	var out: Array[Vector2i] = []
	for offset: Vector2i in BASE_FIELDS:
		var c := starts[0] + offset
		out.append(c if player_index == 0 else mirror(c))
	return out


## Centers of the mid-map expansion oil fields on `player_index`'s side.
func expansion_field_centers(player_index: int) -> Array[Vector2i]:
	if _expansion_fields.has(player_index):
		var custom: Array[Vector2i] = []
		custom.assign(_expansion_fields[player_index])
		return custom
	var out: Array[Vector2i] = []
	for offset: Vector2i in EXPANSION_FIELDS:
		var c := starts[0] + offset
		out.append(c if player_index == 0 else mirror(c))
	return out


## Center cell of the rich contested central oil field.
func center_field_cell() -> Vector2i:
	if _center_field.x >= 0:
		return _center_field
	return Vector2i(Fx.div(width, 2) - 1, Fx.div(height, 2) - 1)


## Total remaining oil loads within `radius` cells of `center`.
func oil_near(center: Vector2i, radius: int) -> int:
	var total := 0
	var r2 := radius * radius
	var min_y := maxi(center.y - radius, 0)
	var max_y := mini(center.y + radius, height - 1)
	var min_x := maxi(center.x - radius, 0)
	var max_x := mini(center.x + radius, width - 1)
	for y: int in range(min_y, max_y + 1):
		for x: int in range(min_x, max_x + 1):
			var dx := x - center.x
			var dy := y - center.y
			if dx * dx + dy * dy <= r2:
				total += oil[y * width + x]
	return total


## Total initial oil capacity within `radius` cells of `center`.
func oil_max_near(center: Vector2i, radius: int) -> int:
	var total := 0
	var r2 := radius * radius
	var min_y := maxi(center.y - radius, 0)
	var max_y := mini(center.y + radius, height - 1)
	var min_x := maxi(center.x - radius, 0)
	var max_x := mini(center.x + radius, width - 1)
	for y: int in range(min_y, max_y + 1):
		for x: int in range(min_x, max_x + 1):
			var dx := x - center.x
			var dy := y - center.y
			if dx * dx + dy * dy <= r2:
				total += oil_max[y * width + x]
	return total


func _build(map_seed: int) -> void:
	map_id = MAP_RANDOM
	map_name = "Random"
	seed_used = map_seed
	var rng := RandomNumberGenerator.new()
	rng.seed = map_seed
	terrain.resize(width * height)
	terrain.fill(Terrain.GROUND)
	heights.resize(width * height)
	heights.fill(0)
	bridges.resize(width * height)
	bridges.fill(0)
	surfaces.resize(width * height)
	surfaces.fill(Surface.NATURAL)
	landmarks.clear()
	landmark_mask.resize(width * height)
	landmark_mask.fill(0)
	oil.resize(width * height)
	oil.fill(0)
	oil_max.resize(width * height)
	oil_max.fill(0)
	_border()
	for i in 5:
		var pond := Vector2i(rng.randi_range(20, 42), rng.randi_range(20, 60))
		_blob(rng, pond, Terrain.WATER, rng.randi_range(6, 16))
	for i in 16:
		var rock := Vector2i(rng.randi_range(3, width - 4), rng.randi_range(3, Fx.div(height, 2)))
		_blob(rng, rock, Terrain.ROCK, rng.randi_range(4, 14))
	_clear_around(starts[0], START_CLEARANCE)
	_clear_around(mirror(starts[0]), START_CLEARANCE)
	for offset: Vector2i in BASE_FIELDS:
		_oil_field(rng, starts[0] + offset, 2, BASE_OIL_MIN, BASE_OIL_MAX)
	for offset: Vector2i in EXPANSION_FIELDS:
		_oil_field(rng, starts[0] + offset, 2, EXPANSION_OIL_MIN, EXPANSION_OIL_MAX)
	_oil_field(rng, center_field_cell(), 2, CENTER_OIL_MIN, CENTER_OIL_MAX)
	_place_derricks(rng)
	_sync_default_heights()


func _sync_default_heights() -> void:
	for i: int in terrain.size():
		var t := terrain[i] as Terrain
		heights[i] = 1 if t == Terrain.ROCK else (-1 if t == Terrain.WATER else 0)


func _record_field_center(tier: String, owner_id: int, center: Vector2i) -> void:
	if tier == "base" and owner_id >= 0:
		if not _base_fields.has(owner_id):
			_base_fields[owner_id] = []
		_base_fields[owner_id].append(center)
	elif tier == "expansion" and owner_id >= 0:
		if not _expansion_fields.has(owner_id):
			_expansion_fields[owner_id] = []
		_expansion_fields[owner_id].append(center)
	elif tier == "center":
		_center_field = center


func _border() -> void:
	for i in width:
		for cell: Vector2i in [Vector2i(i, 0), Vector2i(i, height - 1)]:
			terrain[index(cell)] = Terrain.ROCK
	for i in height:
		for cell: Vector2i in [Vector2i(0, i), Vector2i(width - 1, i)]:
			terrain[index(cell)] = Terrain.ROCK


func _set_mirrored(cell: Vector2i, value: Terrain) -> void:
	for c: Vector2i in [cell, mirror(cell)]:
		if in_bounds(c):
			terrain[index(c)] = value


func _blob(rng: RandomNumberGenerator, start: Vector2i, value: Terrain, steps: int) -> void:
	var cell := start
	for i in steps:
		_set_mirrored(cell, value)
		_set_mirrored(cell + Vector2i(1, 0), value)
		cell += [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN][rng.randi_range(0, 3)]
		cell = cell.clamp(Vector2i(1, 1), Vector2i(width - 2, height - 2))


func _clear_around(center: Vector2i, radius: int) -> void:
	for y in range(-radius, radius + 1):
		for x in range(-radius, radius + 1):
			var c := center + Vector2i(x, y)
			if in_bounds(c) and x * x + y * y <= radius * radius:
				terrain[index(c)] = Terrain.GROUND


func _oil_field(
	rng: RandomNumberGenerator,
	center: Vector2i,
	radius: int,
	min_oil: int = BASE_OIL_MIN,
	max_oil: int = BASE_OIL_MAX
) -> void:
	_clear_around(center, radius + 2)
	_clear_around(mirror(center), radius + 2)
	for offset in WELL_LAYOUT:
		var amount := rng.randi_range(min_oil, max_oil)
		for c: Vector2i in [center + offset, mirror(center + offset)]:
			if in_bounds(c):
				oil[index(c)] = amount
				oil_max[index(c)] = amount


func _place_derricks(rng: RandomNumberGenerator) -> void:
	var d0 := Vector2i(rng.randi_range(22, 32), rng.randi_range(22, 32))
	var d1 := Vector2i(width - 2 - d0.x, height - 2 - d0.y)
	derricks = [d0, d1]
	for top_left: Vector2i in derricks:
		_clear_around(top_left + Vector2i(1, 1), 3)


func _is_fair() -> bool:
	var reached := {}
	var frontier: Array[Vector2i] = [starts[0]]
	reached[starts[0]] = true
	while not frontier.is_empty():
		var c: Vector2i = frontier.pop_back()
		for d: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var n := c + d
			if is_passable(n) and not reached.has(n):
				reached[n] = true
				frontier.append(n)
	if not reached.has(starts[1]):
		return false
	for i in oil.size():
		if oil[i] > 0 and not _touches(reached, Vector2i(i % width, Fx.div(i, width))):
			return false
	for d_cell: Vector2i in derricks:
		var reachable := false
		for dy in 2:
			for dx in 2:
				var c := d_cell + Vector2i(dx, dy)
				if not is_passable(c):
					return false
				if _touches(reached, c):
					reachable = true
		if not reachable:
			return false
	return true


func _touches(reached: Dictionary, cell: Vector2i) -> bool:
	for d: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
		if reached.has(cell + d):
			return true
	return false
