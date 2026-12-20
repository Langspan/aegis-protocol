## Rock outcrop cover: deterministic integer Bresenham check and damage reduction.
## Ground units standing next to a ROCK cell take reduced direct-fire damage when
## a ROCK cell lies on the integer line from shooter to target within 2 cells of
## the target. Rocks never block line of sight, pathing or targeting.
class_name SimCover
extends RefCounted

const INFANTRY_DAMAGE_PCT := 60
const VEHICLE_DAMAGE_PCT := 75
const COVER_LINE_RADIUS := 2
const AI_SEEK_RADIUS := 2

const NEIGHBORS_8: Array[Vector2i] = [
	Vector2i(-1, -1),
	Vector2i(0, -1),
	Vector2i(1, -1),
	Vector2i(-1, 0),
	Vector2i(1, 0),
	Vector2i(-1, 1),
	Vector2i(0, 1),
	Vector2i(1, 1),
]


## True when `target` is a ground unit eligible for rock cover (never buildings or aircraft).
static func can_take_cover(target: Entity) -> bool:
	if target == null or target.dead or target.is_building() or target.def.is_air():
		return false
	return (
		target.def.category == EntityDef.Category.INFANTRY
		or target.def.category == EntityDef.Category.VEHICLE
	)


## Damage percentage taken when covered (60 for infantry, 75 for vehicles, 100 otherwise).
static func cover_damage_percent(target: Entity) -> int:
	if not can_take_cover(target):
		return 100
	if target.def.category == EntityDef.Category.INFANTRY:
		return INFANTRY_DAMAGE_PCT
	return VEHICLE_DAMAGE_PCT


## True when a weapon shot is direct fire (eligible for rock cover reduction).
## Air-launched weapons, artillery/indirect (min_range > 0), bombs and splash ignore rock cover.
static func is_direct_fire(shooter: Entity, weapon: WeaponDef) -> bool:
	if shooter == null or weapon == null or shooter.def.is_air():
		return false
	if weapon.min_range > 0 or weapon.splash > 0 or weapon.warhead == EntityDef.Warhead.BOMB:
		return false
	return true


## True when `cell` is walkable ground orthogonally or diagonally adjacent to a ROCK cell.
static func is_adjacent_to_rock(map: MapData, cell: Vector2i) -> bool:
	if map == null or not map.is_passable(cell):
		return false
	for offset: Vector2i in NEIGHBORS_8:
		var n := cell + offset
		if map.in_bounds(n) and map.terrain_at(n) == MapData.Terrain.ROCK:
			return true
	return false


## True when `target` is a ground unit standing on walkable ground adjacent to a ROCK cell.
static func has_adjacent_rock_cover(map: MapData, target: Entity) -> bool:
	if not can_take_cover(target):
		return false
	return is_adjacent_to_rock(map, target.center_cell())


## Pure integer Bresenham line check from `shooter_cell` to `target_cell`.
## True when `target_cell` is adjacent to rock AND the line passes through a ROCK cell
## within `COVER_LINE_RADIUS` (2) cells of `target_cell`.
static func has_rock_cover_from(
	map: MapData, shooter_cell: Vector2i, target_cell: Vector2i
) -> bool:
	if shooter_cell == target_cell or not is_adjacent_to_rock(map, target_cell):
		return false
	var x := shooter_cell.x
	var y := shooter_cell.y
	var x1 := target_cell.x
	var y1 := target_cell.y
	var dx := absi(x1 - x)
	var dy := absi(y1 - y)
	var sx := 1 if x < x1 else -1
	var sy := 1 if y < y1 else -1
	var err := dx - dy
	while x != x1 or y != y1:
		var e2 := err * 2
		if e2 > -dy:
			err -= dy
			x += sx
		if e2 < dx:
			err += dx
			y += sy
		if x == x1 and y == y1:
			break
		if maxi(absi(x - x1), absi(y - y1)) <= COVER_LINE_RADIUS:
			var step_cell := Vector2i(x, y)
			if map.in_bounds(step_cell) and map.terrain_at(step_cell) == MapData.Terrain.ROCK:
				return true
	return false


## Effective damage multiplier percent (60, 75 or 100) for one shot from `shooter` to `target`.
static func damage_percent(sim: Sim, shooter: Entity, weapon: WeaponDef, target: Entity) -> int:
	if sim == null or sim.map == null:
		return 100
	if not can_take_cover(target) or not is_direct_fire(shooter, weapon):
		return 100
	if has_rock_cover_from(sim.map, shooter.center_cell(), target.center_cell()):
		return cover_damage_percent(target)
	return 100


## Scales `amount` by `cover_pct` using nearest-integer rounding (min 1 if `amount > 0`).
static func apply_cover(amount: int, cover_pct: int) -> int:
	if amount <= 0 or cover_pct >= 100:
		return amount
	# WHY: nearest-integer rounding preserves 60% cover on low-damage rifle bullets (3-4 dmg).
	return maxi(Fx.div(amount * cover_pct + 50, 100), 1)


## Read-only helper: true while `target` has rock cover against any live enemy currently
## targeting it with a direct-fire weapon. Used by view/HUD overlays without adding sim state.
static func is_in_cover_vs_attackers(sim: Sim, target: Entity) -> bool:
	if sim == null or sim.map == null or not has_adjacent_rock_cover(sim.map, target):
		return false
	var target_cell := target.center_cell()
	for other: Entity in sim.entities.values():
		if other.dead or not sim.are_enemies(target.owner, other.owner) or other.def.is_air():
			continue
		if not _is_direct_targeting(other, target.id):
			continue
		if has_rock_cover_from(sim.map, other.center_cell(), target_cell):
			return true
	return false


## Finds a walkable rock-cover cell within `AI_SEEK_RADIUS` cells of `unit` that puts a ROCK
## cell between `threat_cell` and the unit. Returns Pathing.NO_CELL if already covered or none.
static func find_nearby_cover_cell(sim: Sim, unit: Entity, threat_cell: Vector2i) -> Vector2i:
	if sim == null or sim.map == null or unit == null or unit.dead:
		return Pathing.NO_CELL
	if unit.def.category != EntityDef.Category.INFANTRY:
		return Pathing.NO_CELL
	var origin := unit.center_cell()
	if is_adjacent_to_rock(sim.map, origin):
		return Pathing.NO_CELL
	var best := Pathing.NO_CELL
	var best_d2 := 999999
	for dy: int in range(-AI_SEEK_RADIUS, AI_SEEK_RADIUS + 1):
		for dx: int in range(-AI_SEEK_RADIUS, AI_SEEK_RADIUS + 1):
			if dx == 0 and dy == 0:
				continue
			var c := origin + Vector2i(dx, dy)
			if not sim.pathing.is_walkable(c):
				continue
			if not has_rock_cover_from(sim.map, threat_cell, c):
				continue
			var d2 := dx * dx + dy * dy
			if d2 < best_d2:
				best_d2 = d2
				best = c
	return best


## Issues MOVE commands nudging idle unengaged infantry into a rock-cover cell within 2 cells.
static func nudge_idle_infantry(
	sim: Sim, player_id: int, idle: Array[int], base: Vector2i, cmds: Array[Command]
) -> void:
	var enemy_side := sim.map.mirror(base)
	for id: int in idle:
		var u := sim.get_entity(id)
		if u == null or u.engaged or u.def.category != EntityDef.Category.INFANTRY:
			continue
		var cover_cell := find_nearby_cover_cell(sim, u, enemy_side)
		if cover_cell != Pathing.NO_CELL:
			cmds.append(Command.make(Command.Type.MOVE, player_id, [u.id], cover_cell))


static func _is_direct_targeting(shooter: Entity, target_id: int) -> bool:
	var limit := mini(shooter.def.weapons.size(), shooter.weapon_states.size())
	for i: int in limit:
		if shooter.weapon_states[i].target_id == target_id:
			if is_direct_fire(shooter, shooter.def.weapons[i]):
				return true
	if shooter.order == Entity.Order.ATTACK and shooter.target_id == target_id:
		for w: WeaponDef in shooter.def.weapons:
			if is_direct_fire(shooter, w):
				return true
	return false
