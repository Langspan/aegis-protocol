## Deterministic per-player fog of war and shroud grid.
## Plain integer data updated on a fixed cadence from unit/building sight ranges.
class_name SimFog
extends RefCounted

const UNSEEN := 0
const SEEN := 1
const VISIBLE := 2
const UPDATE_INTERVAL := 3
const JAMMED_RADAR_SIGHT := 4
## Explicit sight range in cells for every EntityDef in Rules.
const SIGHT_BY_DEF := {
	"construction_yard": 9,
	"power_plant": 6,
	"refinery": 6,
	"barracks": 6,
	"war_factory": 6,
	"radar": 12,
	"guard_turret": 8,
	"airfield": 7,
	"wall": 2,
	"bunker": 9,
	"point_defense": 8,
	"sam_site": 14,
	"helipad": 6,
	"tech_center": 6,
	"repair_depot": 6,
	"strategic_us": 8,
	"strategic_ru": 8,
	"oil_derrick": 6,
	"rifleman": 6,
	"rocket_soldier": 6,
	"aa_soldier": 7,
	"engineer": 5,
	"sniper": 10,
	"delta": 7,
	"spetsnaz": 7,
	"tanker": 5,
	"mcv": 6,
	"scout_car": 9,
	"ifv": 6,
	"abrams": 5,
	"t90m": 5,
	"pantsir": 8,
	"mshorad": 8,
	"rocket_artillery": 7,
	"howitzer": 7,
	"tos1": 7,
	"ew_truck": 8,
	"reaper": 9,
	"geran": 7,
	"attack_heli": 8,
	"transport_heli": 7,
	"f35": 8,
	"su34": 7,
	"b2": 10,
}

var width: int = 0
var height: int = 0
var grids: Array[PackedByteArray] = []
## Player id -> Dictionary[entity_id: int, Dictionary] of last-known enemy buildings in fog.
var known_buildings: Array[Dictionary] = []
var revision: int = 0


static func apply_sight_ranges(defs: Dictionary[String, EntityDef]) -> void:
	for id: String in defs:
		var def: EntityDef = defs[id]
		if SIGHT_BY_DEF.has(id):
			def.sight = int(SIGHT_BY_DEF[id])


func setup(map: MapData, player_count: int) -> void:
	width = map.width
	height = map.height
	grids.clear()
	known_buildings.clear()
	var total := width * height
	for i: int in player_count:
		var grid := PackedByteArray()
		grid.resize(total)
		grid.fill(UNSEEN)
		grids.append(grid)
		known_buildings.append({})
	revision = 1


func step(sim: Sim) -> void:
	if sim.tick % UPDATE_INTERVAL == 0:
		refresh(sim)


func state_at(player: int, cell: Vector2i) -> int:
	if player < 0 or player >= grids.size():
		return VISIBLE
	if cell.x < 0 or cell.y < 0 or cell.x >= width or cell.y >= height:
		return UNSEEN
	return grids[player][cell.y * width + cell.x]


func is_visible(player: int, cell: Vector2i) -> bool:
	return state_at(player, cell) == VISIBLE


func is_explored(player: int, cell: Vector2i) -> bool:
	return state_at(player, cell) >= SEEN


func is_building_pos_visible(player: int, cell: Vector2i, footprint: Vector2i) -> bool:
	if player < 0 or player >= grids.size():
		return true
	for y: int in footprint.y:
		for x: int in footprint.x:
			if is_visible(player, cell + Vector2i(x, y)):
				return true
	return false


func is_entity_visible(player: int, e: Entity, sim: Sim = null) -> bool:
	if e == null or e.dead:
		return false
	if player < 0 or player >= grids.size():
		return true
	if (
		e.owner >= 0
		and (e.owner == player or (sim != null and not sim.are_enemies(player, e.owner)))
	):
		return true
	if e.is_building():
		return is_building_pos_visible(player, e.cell, e.def.footprint)
	return is_visible(player, e.center_cell())


## True if `player` currently sees `e` or remembers `e` as a last-known enemy building.
func is_entity_known(player: int, e: Entity, sim: Sim = null) -> bool:
	if is_entity_visible(player, e, sim):
		return true
	if (
		e != null
		and not e.dead
		and e.is_building()
		and player >= 0
		and player < known_buildings.size()
	):
		return known_buildings[player].has(e.id)
	return false


func known_for(player: int) -> Dictionary:
	if player < 0 or player >= known_buildings.size():
		return {}
	return known_buildings[player]


## Sight radius in cells for `e`, accounting for building size and Krasukha EW jamming.
func effective_sight(sim: Sim, player: int, e: Entity) -> int:
	if e.def.is_drone() and SimEw.is_jammed(e):
		return 0
	var r := e.def.sight
	if e.def.gives_radar and SimEw.is_blinded_for(sim, player, e.pos):
		r = mini(r, JAMMED_RADAR_SIGHT)
	if e.is_building():
		r += Fx.div(maxi(e.def.footprint.x, e.def.footprint.y), 2)
	return r


func reveal_entity(sim: Sim, e: Entity) -> void:
	if width <= 0 or e == null or e.dead or e.owner < 0:
		return
	for pid: int in grids.size():
		if not sim.are_enemies(pid, e.owner):
			var r := effective_sight(sim, pid, e)
			if r > 0:
				_stamp(grids[pid], e.center_cell(), r)
				_sync_known(sim, pid)
	revision += 1


func reveal_area(player: int, center: Vector2i, radius: int, sim: Sim = null) -> void:
	if player < 0 or player >= grids.size() or radius <= 0:
		return
	_stamp(grids[player], center, radius)
	if sim != null:
		_sync_known(sim, player)
	revision += 1


func reveal_all(player: int, sim: Sim = null) -> void:
	if player < 0 or player >= grids.size():
		return
	grids[player].fill(VISIBLE)
	if sim != null:
		_sync_known(sim, player)
	revision += 1


func refresh(sim: Sim) -> void:
	if width <= 0:
		return
	for pid: int in grids.size():
		var grid: PackedByteArray = grids[pid]
		for i: int in grid.size():
			if grid[i] == VISIBLE:
				grid[i] = SEEN
	for e: Entity in sim.entities.values():
		if e.dead or e.owner < 0:
			continue
		var center := e.center_cell()
		for pid: int in grids.size():
			if sim.are_enemies(pid, e.owner):
				continue
			var r := effective_sight(sim, pid, e)
			if r > 0:
				_stamp(grids[pid], center, r)
	for pid: int in grids.size():
		_sync_known(sim, pid)
	revision += 1


## Picks the next unexplored (or stale) map sector for scouting without reading enemy state.
func next_scout_cell(
	sim: Sim, player: int, base: Vector2i, prefer_stale: bool = false, offset: int = 0
) -> Vector2i:
	var waypoints := _scout_waypoints(sim, base)
	var unseen_hits: Array[Vector2i] = []
	for wp: Vector2i in waypoints:
		if state_at(player, wp) == UNSEEN:
			unseen_hits.append(wp)
	if not unseen_hits.is_empty():
		var pick := unseen_hits[offset % unseen_hits.size()]
		var spot := sim.pathing.nearest_walkable(pick)
		return pick if spot == Pathing.NO_CELL else spot
	var grid_unseen := _unseen_grid_cell(sim, player, offset)
	if grid_unseen != Pathing.NO_CELL:
		return grid_unseen
	if not prefer_stale:
		return Pathing.NO_CELL
	var stale: Array[Vector2i] = []
	for wp: Vector2i in waypoints:
		if state_at(player, wp) != VISIBLE:
			stale.append(wp)
	if stale.is_empty():
		return Pathing.NO_CELL
	var idx := (Fx.div(sim.tick, 90) + offset) % stale.size()
	var target := stale[idx]
	var walkable := sim.pathing.nearest_walkable(target)
	return target if walkable == Pathing.NO_CELL else walkable


## Deterministic hash of all players' visibility grids and remembered enemy buildings.
func state_hash() -> int:
	var parts: Array = [width, height]
	for pid: int in grids.size():
		parts.append(hash(grids[pid]))
		var known: Dictionary = known_buildings[pid]
		var ids: Array = known.keys()
		ids.sort()
		parts.append(ids.size())
		for id_val: Variant in ids:
			var bid := int(id_val)
			var entry: Dictionary = known[bid]
			var c: Vector2i = entry["cell"]
			parts.append_array([bid, str(entry["def"]), int(entry["owner"]), c.x, c.y])
	return hash(parts)


func _stamp(grid: PackedByteArray, center: Vector2i, radius: int) -> void:
	var r2 := radius * radius
	var min_y := maxi(center.y - radius, 0)
	var max_y := mini(center.y + radius, height - 1)
	var min_x := maxi(center.x - radius, 0)
	var max_x := mini(center.x + radius, width - 1)
	for y: int in range(min_y, max_y + 1):
		var dy := y - center.y
		var dy2 := dy * dy
		var row := y * width
		for x: int in range(min_x, max_x + 1):
			var dx := x - center.x
			if dx * dx + dy2 <= r2:
				grid[row + x] = VISIBLE


func _sync_known(sim: Sim, pid: int) -> void:
	var known: Dictionary = known_buildings[pid]
	for e: Entity in sim.entities.values():
		if e.dead or not e.is_building() or e.owner < 0 or not sim.are_enemies(pid, e.owner):
			continue
		if is_building_pos_visible(pid, e.cell, e.def.footprint):
			known[e.id] = {
				"id": e.id,
				"def": e.def.id,
				"owner": e.owner,
				"cell": e.cell,
				"pos": e.pos,
			}
	for id_val: Variant in known.keys():
		var bid := int(id_val)
		var entry: Dictionary = known[bid]
		var def := Rules.get_def(str(entry["def"]))
		var fp := def.footprint if def != null else Vector2i.ONE
		if is_building_pos_visible(pid, entry["cell"], fp):
			var live := sim.get_entity(bid)
			if live == null or live.owner < 0 or not sim.are_enemies(pid, live.owner):
				known.erase(bid)


func _scout_waypoints(sim: Sim, base: Vector2i) -> Array[Vector2i]:
	var mid_x := Fx.div(width, 2)
	var mid_y := Fx.div(height, 2)
	var opp := sim.map.mirror(base)
	var dx := signi(mid_x - opp.x)
	var dy := signi(mid_y - opp.y)
	var center := Vector2i(
		mid_x - (1 if base.x < mid_x else 0), mid_y - (1 if base.y < mid_y else 0)
	)
	var raw: Array[Vector2i] = [
		center,
		opp,
		Vector2i(base.x, height - 1 - base.y),
		Vector2i(width - 1 - base.x, base.y),
		opp + Vector2i(0, dy * 8),
		opp + Vector2i(dx * 8, 0),
		Vector2i(center.x, 12 if base.y >= mid_y else height - 13),
		Vector2i(12 if base.x >= mid_x else width - 13, center.y),
		Vector2i(center.x, height - 13 if base.y >= mid_y else 12),
		Vector2i(width - 13 if base.x >= mid_x else 12, center.y),
	]
	var out: Array[Vector2i] = []
	for wp: Vector2i in raw:
		out.append(wp.clamp(Vector2i(3, 3), Vector2i(width - 4, height - 4)))
	return out


func _unseen_grid_cell(sim: Sim, player: int, offset: int) -> Vector2i:
	var candidates: Array[Vector2i] = []
	for y: int in range(6, height - 5, 8):
		for x: int in range(6, width - 5, 8):
			var c := Vector2i(x, y)
			if state_at(player, c) == UNSEEN:
				candidates.append(c)
	if candidates.is_empty():
		return Pathing.NO_CELL
	var pick := candidates[offset % candidates.size()]
	var spot := sim.pathing.nearest_walkable(pick)
	return pick if spot == Pathing.NO_CELL else spot
