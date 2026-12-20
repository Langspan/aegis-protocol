## Geran-2 one-way kamikaze attack drones: launched in fives, fly directly to
## ground targets and detonate with high-explosive splash damage on impact.
class_name SimGeran
extends RefCounted

const SWARM_OFFSETS: Array[Vector2i] = [
	Vector2i(0, 0),
	Vector2i(-550, 450),
	Vector2i(550, 450),
	Vector2i(-1050, 900),
	Vector2i(1050, 900),
	Vector2i(0, 1150),
]


static func swarm_offset(index: int) -> Vector2i:
	return SWARM_OFFSETS[index % SWARM_OFFSETS.size()]


static func step(sim: Sim) -> void:
	for e: Entity in sim.entities.values():
		if e.dead or not e.def.is_kamikaze or SimEw.is_jammed(e):
			continue
		var target := _target(sim, e)
		if target == null:
			continue
		var reach := e.def.weapon_range + SimCombat.half_size(target)
		if Fx.dist_sq(e.pos, target.pos) <= reach * reach:
			_detonate(sim, e)
			continue
		e.engaged = true
		var moved := Fx.step_toward(e.pos, target.pos, e.def.speed)
		if moved != e.pos:
			e.facing = moved - e.pos
		e.pos = moved
		if Fx.dist_sq(e.pos, target.pos) <= reach * reach:
			_detonate(sim, e)


static func _target(sim: Sim, e: Entity) -> Entity:
	if e.order == Entity.Order.ATTACK:
		var forced := sim.get_entity(e.target_id)
		if forced == null or forced.def.is_air() or not sim.are_enemies(e.owner, forced.owner):
			e.order = Entity.Order.IDLE
			e.target_id = -1
			return null
		return forced
	if e.order != Entity.Order.IDLE and e.order != Entity.Order.ATTACK_MOVE:
		return null
	var scan := e.def.sight * Fx.ONE
	var current := sim.get_entity(e.target_id)
	if (
		current != null
		and not current.def.is_air()
		and sim.are_enemies(e.owner, current.owner)
		and sim.fog.is_entity_known(e.owner, current, sim)
		and Fx.dist(e.pos, current.pos) <= scan + SimCombat.half_size(current)
	):
		return current
	e.target_id = -1
	var best: Entity = null
	var best_dist := 0
	for other: Entity in sim.entities.values():
		if (
			other.dead
			or other.def.is_air()
			or not sim.are_enemies(e.owner, other.owner)
			or not sim.fog.is_entity_known(e.owner, other, sim)
		):
			continue
		var d := Fx.dist(e.pos, other.pos) - SimCombat.half_size(other)
		if d > scan:
			continue
		if best == null or d < best_dist:
			best = other
			best_dist = d
	if best != null:
		e.target_id = best.id
	return best


static func _detonate(sim: Sim, e: Entity) -> void:
	var at := e.pos
	var w: WeaponDef = e.def.weapons[0] if not e.def.weapons.is_empty() else null
	var pct := sim.tuning.damage_percent
	for other: Entity in sim.entities.values():
		if other.dead or other.def.is_air() or not sim.are_enemies(e.owner, other.owner):
			continue
		var reach := e.def.splash + SimCombat.half_size(other)
		if Fx.dist_sq(other.pos, at) > reach * reach:
			continue
		if w != null:
			var dmg := RulesWeapons.damage_for_weapon(w, other.def, pct)
			if dmg > 0:
				sim.damage(other, dmg)
			SimWeapons.apply_suppression(sim, other, w.suppression)
	e.hp = 0
	e.dead = true
	sim.events.append({"type": "geran_impact", "id": e.id, "player": e.owner, "pos": at})
