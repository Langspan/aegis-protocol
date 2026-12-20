## Strike jets: they park at an airfield, fly out to bomb a target, make a
## pass for each bomb, then fly home and rearm one bomb at a time.
class_name SimAir
extends RefCounted

const REARM_TICKS := 60
const PASS_TICKS := 14


static func step(sim: Sim) -> void:
	for e: Entity in sim.entities.values():
		if e.dead or not e.def.is_jet():
			continue
		var home := _home(sim, e)
		match e.air_state:
			Entity.AirState.DOCKED:
				_docked(e, home)
			Entity.AirState.OUTBOUND:
				_outbound(sim, e)
			Entity.AirState.PASS:
				_fly(sim, e, e.pos + _ahead(e))
				e.work_ticks -= 1
				if e.work_ticks <= 0:
					var target := sim.get_entity(e.target_id)
					var again := e.ammo > 0 and target != null
					e.air_state = Entity.AirState.OUTBOUND if again else Entity.AirState.RETURNING
			Entity.AirState.RETURNING:
				if home == null:
					continue
				var spot := dock_pos(home, e.dock)
				_fly(sim, e, spot)
				if e.pos == spot:
					e.air_state = Entity.AirState.DOCKED
					e.order = Entity.Order.IDLE
					e.target_id = -1
					e.work_ticks = 0


## Sends a jet after `target`. Returns false if it has no bombs or can't hit it.
static func launch(sim: Sim, e: Entity, target: Entity) -> bool:
	if e.ammo <= 0 or not e.def.can_hit(target.def) or not sim.are_enemies(e.owner, target.owner):
		return false
	e.order = Entity.Order.ATTACK
	e.target_id = target.id
	e.air_state = Entity.AirState.OUTBOUND
	sim.events.append({"type": "launch", "id": e.id})
	return true


static func recall(e: Entity) -> void:
	if e.air_state != Entity.AirState.DOCKED:
		e.air_state = Entity.AirState.RETURNING


## Gives a new jet a home airfield and a free parking spot. False if none is free.
static func park(sim: Sim, e: Entity) -> bool:
	for b in sim.buildings_of(e.owner):
		if b.def.id != e.def.produced_by or b.def.docks <= 0:
			continue
		var used := {}
		for u in sim.units_of(e.owner):
			if u != e and u.home_id == b.id:
				used[u.dock] = true
		for d in b.def.docks:
			if not used.has(d):
				e.home_id = b.id
				e.dock = d
				return true
	e.home_id = -1
	return false


## Spare parking spots for a player, minus jets still being built.
static func free_docks(sim: Sim, player: int, queued: int) -> int:
	var total := 0
	for b in sim.buildings_of(player):
		if b.def.id == "airfield":
			total += b.def.docks
	for u in sim.units_of(player):
		total -= 1 if u.def.is_jet() else 0
	return total - queued


static func dock_pos(home: Entity, dock: int) -> Vector2i:
	var size := home.def.footprint
	var across := Fx.div((dock * 2 + 1) * size.x * Fx.ONE, home.def.docks * 2)
	return Vector2i(home.cell.x * Fx.ONE + across, (home.cell.y + size.y - 1) * Fx.ONE)


static func _home(sim: Sim, e: Entity) -> Entity:
	var home := sim.get_entity(e.home_id)
	if home == null or home.owner != e.owner:
		park(sim, e)
		home = sim.get_entity(e.home_id)
		if home == null and e.air_state == Entity.AirState.DOCKED:
			e.air_state = Entity.AirState.RETURNING
	return home


static func _docked(e: Entity, home: Entity) -> void:
	if home == null:
		return
	e.pos = dock_pos(home, e.dock)
	e.facing = Vector2i(0, 1)
	if e.ammo >= e.def.max_ammo:
		return
	e.work_ticks += 1
	if e.work_ticks >= REARM_TICKS:
		e.work_ticks = 0
		e.ammo += 1


static func _outbound(sim: Sim, e: Entity) -> void:
	var target := sim.get_entity(e.target_id)
	if target == null:
		e.air_state = Entity.AirState.RETURNING
		return
	_fly(sim, e, target.pos)
	if Fx.dist(e.pos, target.pos) > e.def.weapon_range:
		return
	_drop_bomb(sim, e, target.pos)
	e.air_state = Entity.AirState.PASS
	e.work_ticks = PASS_TICKS


static func _drop_bomb(sim: Sim, e: Entity, at: Vector2i) -> void:
	e.ammo -= 1
	sim.events.append({"type": "bomb", "from": e.id, "pos": at})
	var pct := sim.tuning.damage_percent
	var bomb: WeaponDef = e.def.weapons[0] if not e.def.weapons.is_empty() else null
	for other: Entity in sim.entities.values():
		if other.dead or other.def.is_air() or not sim.are_enemies(e.owner, other.owner):
			continue
		var reach := e.def.splash + SimCombat.half_size(other)
		if Fx.dist_sq(other.pos, at) > reach * reach:
			continue
		if bomb != null:
			var rank_i := clampi(other.vet_rank, 0, SimVeterancy.MAX_RANK)
			var raw := RulesWeapons.damage_for_weapon(
				bomb, other.def, pct, SimVeterancy.ARMOR_BONUS[rank_i]
			)
			var dmg := SimVeterancy.scale_damage(raw, e, other)
			if dmg > 0:
				sim.damage(other, dmg, e)
			SimWeapons.apply_suppression(sim, other, bomb.suppression)
		else:
			var armor_pct := Rules.damage_percent(e.def.warhead, other.def.armor)
			var raw := maxi(Fx.div(e.def.damage * armor_pct * pct, 10000), 1)
			sim.damage(other, SimVeterancy.scale_damage(raw, e, other), e)


static func _fly(sim: Sim, e: Entity, dest: Vector2i) -> void:
	var edge := Vector2i(sim.map.width, sim.map.height) * Fx.ONE - Vector2i.ONE
	var moved := Fx.step_toward(e.pos, dest.clamp(Vector2i.ZERO, edge), e.def.speed)
	if moved != e.pos:
		e.facing = moved - e.pos
	e.pos = moved


static func _ahead(e: Entity) -> Vector2i:
	var length := maxi(Fx.isqrt(e.facing.x * e.facing.x + e.facing.y * e.facing.y), 1)
	var speed := e.def.speed
	return Vector2i(Fx.div(e.facing.x * speed, length), Fx.div(e.facing.y * speed, length))
