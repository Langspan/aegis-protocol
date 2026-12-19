## The skirmish map: terrain, ore and start spots. Generated from a seed and
## mirrored (point symmetry) so both players get a fair map.
class_name MapData
extends RefCounted

enum Terrain { GROUND, ROCK, WATER }

const SIZE := 64
const START_CLEARANCE := 7
const ORE_PER_CELL_MIN := 6
const ORE_PER_CELL_MAX := 12

var width: int = SIZE
var height: int = SIZE
var seed_used: int = 0
var terrain := PackedByteArray()
var ore := PackedInt32Array()
var ore_max := PackedInt32Array()
var starts: Array[Vector2i] = [Vector2i(10, 53), Vector2i(53, 10)]


static func generate(map_seed: int) -> MapData:
	var attempt := 0
	while true:
		var map := MapData.new()
		map._build(map_seed + attempt)
		if map._is_fair():
			return map
		attempt += 1
	return null


func in_bounds(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < width and cell.y < height


func index(cell: Vector2i) -> int:
	return cell.y * width + cell.x


func terrain_at(cell: Vector2i) -> Terrain:
	if not in_bounds(cell):
		return Terrain.ROCK
	return terrain[index(cell)] as Terrain


func is_passable(cell: Vector2i) -> bool:
	return terrain_at(cell) == Terrain.GROUND


func ore_at(cell: Vector2i) -> int:
	return ore[index(cell)] if in_bounds(cell) else 0


func take_ore(cell: Vector2i) -> bool:
	if ore_at(cell) <= 0:
		return false
	ore[index(cell)] -= 1
	return true


func regrow_ore() -> void:
	for i in ore.size():
		if ore[i] < ore_max[i]:
			ore[i] += 1


func total_ore() -> int:
	var total := 0
	for amount in ore:
		total += amount
	return total


func mirror(cell: Vector2i) -> Vector2i:
	return Vector2i(width - 1 - cell.x, height - 1 - cell.y)


func _build(map_seed: int) -> void:
	seed_used = map_seed
	var rng := RandomNumberGenerator.new()
	rng.seed = map_seed
	terrain.resize(width * height)
	terrain.fill(Terrain.GROUND)
	ore.resize(width * height)
	ore.fill(0)
	ore_max.resize(width * height)
	ore_max.fill(0)
	_border()
	for i in 3:
		var pond := Vector2i(rng.randi_range(14, 28), rng.randi_range(14, 40))
		_blob(rng, pond, Terrain.WATER, rng.randi_range(6, 14))
	for i in 9:
		var rock := Vector2i(rng.randi_range(3, 60), rng.randi_range(3, 31))
		_blob(rng, rock, Terrain.ROCK, rng.randi_range(4, 12))
	_clear_around(starts[0], START_CLEARANCE)
	_clear_around(mirror(starts[0]), START_CLEARANCE)
	_ore_field(rng, starts[0] + Vector2i(9, -2), 2)
	_ore_field(rng, starts[0] + Vector2i(1, -10), 2)
	_ore_field(rng, Vector2i(31, 31), 2)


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


func _ore_field(rng: RandomNumberGenerator, center: Vector2i, radius: int) -> void:
	for y in range(-radius - 1, radius + 2):
		for x in range(-radius - 1, radius + 2):
			if x * x + y * y > radius * radius + 1:
				continue
			var amount := rng.randi_range(ORE_PER_CELL_MIN, ORE_PER_CELL_MAX)
			for c: Vector2i in [center + Vector2i(x, y), mirror(center + Vector2i(x, y))]:
				if in_bounds(c):
					terrain[index(c)] = Terrain.GROUND
					ore[index(c)] = amount
					ore_max[index(c)] = amount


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
	for i in ore.size():
		if ore[i] > 0 and not reached.has(Vector2i(i % width, Fx.div(i, width))):
			return false
	return true
