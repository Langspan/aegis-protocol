## Target picking, shooting and engineers.
class_name SimCombat
extends RefCounted

const REPATH_TICKS := 15
const SCAN_EVERY := 5
const BUILDING_PENALTY := 2500
const ENGINEER_REACH := 900
const DEMOLITION_FUSE_TICKS := 45
const BLACKOUT_TICKS := 60 * Rules.TICKS_PER_SECOND


static func can_infiltrate(target: Entity) -> bool:
	return target.is_building() and (target.def.id == "power_plant" or target.def.id == "refinery")


static func step(sim: Sim) -> void:
	for e: Entity in sim.entities.values():
		if not e.dead and e.demolition_ticks > 0:
			e.demolition_ticks -= 1
			if e.demolition_ticks == 0:
				sim.damage(e, e.hp)
	SimWeapons.begin_tick(sim)
	for e: Entity in sim.entities.values():
		if e.dead:
			continue
		e.engaged = false
		if e.suppression > 0:
			e.suppression = maxi(e.suppression - Entity.SUPPRESSION_DECAY, 0)
		SimWeapons.tick_cooldowns(e)
		if e.order == Entity.Order.CAPTURE:
			_specialist(sim, e)
		elif (
			e.def.has_weapon()
			and not e.def.is_jet()
			and not e.def.is_kamikaze
			and not e.def.is_super_bomber
		):
			SimWeapons.fight(sim, e)
	SimWeapons.end_tick()


static func _fight(sim: Sim, e: Entity) -> void:
	if e.def.is_heli() and (e.air_state != Entity.AirState.OUTBOUND or e.ammo <= 0):
		return
	var target := _current_target(sim, e)
	if target == null:
		if e.order == Entity.Order.ATTACK_MOVE and e.path.is_empty() and e.center_cell() != e.goal:
			e.path = SimMovement.plan(sim, e, e.goal)
		return
	if _too_close(e, target):
		return
	var reach := _reach(e, target)
	if Fx.dist_sq(e.pos, target.pos) <= reach * reach:
		e.engaged = true
		e.facing = target.pos - e.pos
		if e.cooldown <= 0:
			_fire(sim, e, target)
	elif not e.is_building():
		e.repath_in -= 1
		if e.repath_in <= 0:
			e.path = SimMovement.plan(sim, e, target.center_cell())
			e.repath_in = REPATH_TICKS


static func _current_target(sim: Sim, e: Entity) -> Entity:
	if e.order == Entity.Order.ATTACK:
		var forced := sim.get_entity(e.target_id)
		if forced == null:
			e.order = Entity.Order.IDLE
			e.target_id = -1
		return forced
	if e.order != Entity.Order.IDLE and e.order != Entity.Order.ATTACK_MOVE:
		return null
	var scan := maxi(e.def.sight * Fx.ONE, e.def.weapon_range)
	if e.is_building():
		scan = e.def.weapon_range
	var current := sim.get_entity(e.target_id)
	if (
		current != null
		and Fx.dist(e.pos, current.pos) <= scan + _half_size(current)
		and not _too_close(e, current)
	):
		return current
	e.target_id = -1
	if (sim.tick + e.id) % SCAN_EVERY != 0:
		return null
	var best: Entity = null
	var best_score := 0
	for other: Entity in sim.entities.values():
		if other.dead or not sim.are_enemies(e.owner, other.owner) or not e.def.can_hit(other.def):
			continue
		var d := Fx.dist(e.pos, other.pos) - _half_size(other)
		if d > scan or (other.def.stealth and d > _reach(e, other)) or _too_close(e, other):
			continue
		var score := d + (BUILDING_PENALTY if other.is_building() else 0)
		if best == null or score < best_score:
			best = other
			best_score = score
	if best != null:
		e.target_id = best.id
		e.repath_in = 0
	return best


static func _fire(sim: Sim, e: Entity, target: Entity) -> void:
	e.cooldown = e.def.reload_ticks
	var pct := Rules.damage_percent(e.def.warhead, target.def.armor)
	var amount := maxi(Fx.div(e.def.damage * pct * sim.tuning.damage_percent, 10000), 1)
	(
		sim
		. events
		. append(
			{
				"type": "shot",
				"from": e.id,
				"to": target.id,
				"from_pos": e.pos,
				"to_pos": target.pos,
				"warhead": e.def.warhead,
				"arc": e.def.min_range > 0,
				"splash": e.def.splash,
			}
		)
	)
	if e.def.splash > 0:
		_apply_splash(sim, e, target.pos)
	else:
		sim.damage(target, amount)
	if e.def.is_heli():
		SimHeli.on_fired(e)


static func _apply_splash(sim: Sim, e: Entity, at: Vector2i) -> void:
	for other: Entity in sim.entities.values():
		if other.dead or not sim.are_enemies(e.owner, other.owner) or not e.def.can_hit(other.def):
			continue
		var reach := e.def.splash + _half_size(other)
		if Fx.dist_sq(other.pos, at) <= reach * reach:
			var pct := Rules.damage_percent(e.def.warhead, other.def.armor)
			var dmg := maxi(Fx.div(e.def.damage * pct * sim.tuning.damage_percent, 10000), 1)
			sim.damage(other, dmg)


static func _specialist(sim: Sim, e: Entity) -> void:
	var b := sim.get_entity(e.target_id)
	if b == null:
		e.order = Entity.Order.IDLE
		return
	if Fx.dist(e.pos, b.pos) > _half_size(b) + ENGINEER_REACH:
		e.repath_in -= 1
		if e.repath_in <= 0:
			e.path = SimMovement.plan(sim, e, b.center_cell())
			e.repath_in = REPATH_TICKS
		return
	if e.def.is_demolition:
		_demolish(sim, e, b)
	elif e.def.is_infiltrator:
		_infiltrate(sim, e, b)
	else:
		_engineer(sim, e, b)


static func _engineer(sim: Sim, e: Entity, b: Entity) -> void:
	if b.owner == e.owner:
		b.hp = b.def.max_hp
		sim.events.append({"type": "repaired", "id": b.id, "player": e.owner})
	else:
		sim.events.append({"type": "captured", "id": b.id, "player": e.owner, "from": b.owner})
		b.owner = e.owner
		b.rally = Pathing.NO_CELL
	e.dead = true


static func _demolish(sim: Sim, e: Entity, b: Entity) -> void:
	if sim.are_enemies(e.owner, b.owner) and b.demolition_ticks == 0:
		b.demolition_ticks = DEMOLITION_FUSE_TICKS
		var ev := {
			"type": "c4_planted",
			"id": b.id,
			"player": e.owner,
			"from": b.owner,
			"pos": b.pos,
		}
		sim.events.append(ev)
	e.order = Entity.Order.IDLE
	e.target_id = -1
	e.path.clear()


static func _infiltrate(sim: Sim, e: Entity, b: Entity) -> void:
	if not sim.are_enemies(e.owner, b.owner) or not can_infiltrate(b):
		e.order = Entity.Order.IDLE
		e.target_id = -1
		e.path.clear()
		return
	var victim := sim.players[b.owner]
	if b.def.id == "power_plant":
		victim.blackout_ticks = BLACKOUT_TICKS
		var ev := {
			"type": "infiltrated",
			"kind": "power",
			"id": b.id,
			"player": e.owner,
			"from": b.owner,
		}
		sim.events.append(ev)
	elif b.def.id == "refinery":
		var stolen := Fx.div(victim.credits, 2)
		victim.credits -= stolen
		sim.players[e.owner].credits += stolen
		var ev := {
			"type": "infiltrated",
			"kind": "credits",
			"id": b.id,
			"player": e.owner,
			"from": b.owner,
			"amount": stolen,
		}
		sim.events.append(ev)
	e.dead = true


## How close `e` must be to fire at `target`. Stealth halves it.
static func _reach(e: Entity, target: Entity) -> int:
	var weapon := e.def.weapon_range
	if target.def.stealth:
		weapon = Fx.div(weapon, 2)
	return weapon + _half_size(target)


static func _too_close(e: Entity, target: Entity) -> bool:
	if e.def.min_range <= 0:
		return false
	var limit := e.def.min_range + _half_size(target)
	return Fx.dist_sq(e.pos, target.pos) < limit * limit


static func half_size(e: Entity) -> int:
	return _half_size(e)


static func _half_size(e: Entity) -> int:
	if not e.is_building():
		return 0
	return Fx.div(maxi(e.def.footprint.x, e.def.footprint.y) * Fx.ONE, 2)
