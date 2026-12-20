## Grid pathfinding over terrain and buildings, plus placement checks.
class_name Pathing
extends RefCounted

const NO_CELL := Vector2i(-1, -1)
const SEARCH_RADIUS := 8
## Refineries may be placed as forward expansions within this many cells of an oil well.
const FORWARD_REFINERY_RADIUS := 6

var map: MapData
var astar := AStarGrid2D.new()
## Cell -> building entity id.
var building_at: Dictionary[Vector2i, int] = {}


func setup(map_data: MapData) -> void:
	map = map_data
	astar.region = Rect2i(0, 0, map.width, map.height)
	astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	astar.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	astar.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	astar.update()
	for y in map.height:
		for x in map.width:
			var c := Vector2i(x, y)
			astar.set_point_solid(c, not map.is_passable(c))


func is_walkable(cell: Vector2i) -> bool:
	return map.in_bounds(cell) and not astar.is_point_solid(cell)


func add_building(entity: Entity) -> void:
	for c in entity.footprint_cells():
		building_at[c] = entity.id
		if not entity.def.is_repair_depot:
			astar.set_point_solid(c, true)


func remove_building(entity: Entity) -> void:
	for c in entity.footprint_cells():
		building_at.erase(c)
		astar.set_point_solid(c, not map.is_passable(c))


## Cell path from start to goal (or as close as it can get).
func find_path(start: Vector2i, goal: Vector2i) -> Array[Vector2i]:
	var from := nearest_walkable(start)
	var to := nearest_walkable(goal)
	if from == NO_CELL or to == NO_CELL:
		return []
	var out: Array[Vector2i] = []
	out.assign(astar.get_id_path(from, to, true))
	return out


## The walkable cell closest to `cell`, searching outward ring by ring.
func nearest_walkable(cell: Vector2i, exclude: Dictionary = {}) -> Vector2i:
	for r in SEARCH_RADIUS + 1:
		for c in ring(cell, r):
			if is_walkable(c) and not exclude.has(c):
				return c
	return NO_CELL


static func ring(center: Vector2i, r: int) -> Array[Vector2i]:
	if r == 0:
		return [center]
	var out: Array[Vector2i] = []
	for x in range(-r, r + 1):
		out.append(center + Vector2i(x, -r))
		out.append(center + Vector2i(x, r))
	for y in range(-r + 1, r):
		out.append(center + Vector2i(-r, y))
		out.append(center + Vector2i(r, y))
	return out


## Can `def` be placed with its top-left at `cell`, near the player's buildings
## (or, for a forward Refinery, beside an explored oil well)?
func can_place(
	def: EntityDef,
	cell: Vector2i,
	own_buildings: Array[Entity],
	fog: SimFog = null,
	player_id: int = -1
) -> bool:
	for y in def.footprint.y:
		for x in def.footprint.x:
			var c := cell + Vector2i(x, y)
			if not is_walkable(c) or building_at.has(c) or map.oil_at(c) > 0:
				return false
	var has_base := false
	for b in own_buildings:
		if b.def.income_amount > 0:
			continue
		has_base = true
		var near := Rect2i(b.cell, b.def.footprint).grow(Rules.BUILD_RADIUS)
		if near.intersects(Rect2i(cell, def.footprint)):
			return true
	if def.id == "refinery" and has_base:
		return _near_explored_well(def, cell, fog, player_id)
	return false


## True when an active oil well within FORWARD_REFINERY_RADIUS is explored by `player_id`.
func _near_explored_well(def: EntityDef, cell: Vector2i, fog: SimFog, player_id: int) -> bool:
	var box := Rect2i(cell, def.footprint).grow(FORWARD_REFINERY_RADIUS)
	var min_x := maxi(box.position.x, 0)
	var max_x := mini(box.end.x - 1, map.width - 1)
	var min_y := maxi(box.position.y, 0)
	var max_y := mini(box.end.y - 1, map.height - 1)
	for y: int in range(min_y, max_y + 1):
		for x: int in range(min_x, max_x + 1):
			var c := Vector2i(x, y)
			if map.oil_at(c) > 0:
				if fog == null or player_id < 0 or fog.is_explored(player_id, c):
					return true
	return false
