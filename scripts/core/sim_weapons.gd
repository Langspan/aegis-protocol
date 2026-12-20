## Multi-weapon target picking, burst/aim stepping, splash and suppression helpers.
class_name SimWeapons
extends RefCounted

const REPATH_TICKS := 15
const SCAN_EVERY := 5
const BUILDING_PENALTY := 2500
const ROLE_PENALTY := 4500
const MAX_HALF_SIZE := 2500

static var _tick_enemies: Dictionary[int, Array] = {}
static var _tick_active := false


## Builds per-owner enemy lists once per sim tick so target scans avoid O(N) dictionary copies.
static func begin_tick(sim: Sim) -> void:
	_tick_enemies.clear()
	var alive: Array[Entity] = []
	for e: Entity in sim.entities.values():
		if not e.dead:
			alive.append(e)
	for p: PlayerState in sim.players:
		var list: Array[Entity] = []
		for e: Entity in alive:
			if sim.are_enemies(p.id, e.owner):
				list.append(e)
		_tick_enemies[p.id] = list
	_tick_active = true


## Releases the per-tick enemy cache after SimCombat finishes stepping.
static func end_tick() -> void:
	_tick_enemies.clear()
	_tick_active = false


static func _candidates_for(sim: Sim, owner_id: int) -> Array:
	if _tick_active and _tick_enemies.has(owner_id):
		return _tick_enemies[owner_id]
	return sim.entities.values()


static func fight(sim: Sim, e: Entity) -> void:
	if SimEw.is_jammed(e):
		return
	if e.def.is_heli() and (e.air_state != Entity.AirState.OUTBOUND or e.ammo <= 0):
		return
	var forced := _forced_target(sim, e)
	if forced == null and e.order != Entity.Order.IDLE and e.order != Entity.Order.ATTACK_MOVE:
		return
	var engaged_any := false
	var engaged_forced := false
	var facing_set := false
	for i: int in e.def.weapons.size():
		var w: WeaponDef = e.def.weapons[i]
		var ws: WeaponState = e.weapon_states[i]
		if w.uses_ammo and e.ammo <= 0:
			ws.target_id = -1
			ws.burst_left = 0
			continue
		var t := weapon_target(sim, e, i, w, ws, forced)
		if t == null:
			ws.target_id = -1
			ws.burst_left = 0
			continue
		engaged_any = true
		if forced != null and t.id == forced.id:
			engaged_forced = true
		if i == 0 or not facing_set:
			e.facing = t.pos - e.pos
			facing_set = true
		step_weapon(sim, e, i, w, ws, t)
	if not e.weapon_states.is_empty():
		e.cooldown = e.weapon_states[0].cooldown
	if forced != null:
		e.engaged = engaged_forced
		if not engaged_forced and not e.is_building() and not _too_close(e, forced):
			_chase(sim, e, forced)
		return
	if engaged_any:
		e.engaged = true
		return
	if not e.is_building():
		_pursue_or_advance(sim, e)


static func _forced_target(sim: Sim, e: Entity) -> Entity:
	if e.order != Entity.Order.ATTACK:
		return null
	var forced := sim.get_entity(e.target_id)
	if forced == null:
		e.order = Entity.Order.IDLE
		e.target_id = -1
	return forced


static func _pursue_or_advance(sim: Sim, e: Entity) -> void:
	var chase := _find_chase_target(sim, e)
	if chase != null:
		_chase(sim, e, chase)
	elif e.order == Entity.Order.ATTACK_MOVE and e.path.is_empty() and e.center_cell() != e.goal:
		e.path = SimMovement.plan(sim, e, e.goal)


static func _find_chase_target(sim: Sim, e: Entity) -> Entity:
	var scan := maxi(e.def.sight * Fx.ONE, e.def.max_weapon_range())
	var current := sim.get_entity(e.target_id)
	if (
		current != null
		and sim.are_enemies(e.owner, current.owner)
		and sim.fog.is_entity_known(e.owner, current, sim)
		and Fx.dist(e.pos, current.pos) <= scan + SimCombat.half_size(current)
		and any_weapon_hurts(e, current)
	):
		return current
	e.target_id = -1
	if (sim.tick + e.id) % SCAN_EVERY != 0:
		return null
	var best: Entity = null
	var best_score := 0
	var max_box := scan + MAX_HALF_SIZE
	var ex := e.pos.x
	var ey := e.pos.y
	for other: Entity in _candidates_for(sim, e.owner):
		if other.dead or absi(ex - other.pos.x) > max_box or absi(ey - other.pos.y) > max_box:
			continue
		if not _tick_active and not sim.are_enemies(e.owner, other.owner):
			continue
		var d := Fx.dist(e.pos, other.pos) - SimCombat.half_size(other)
		if d > scan or (other.def.stealth and d > max_stealth_reach(e, other)):
			continue
		if not sim.fog.is_entity_known(e.owner, other, sim) or not any_weapon_hurts(e, other):
			continue
		var score := d + (BUILDING_PENALTY if other.is_building() else 0)
		if best == null or score < best_score:
			best = other
			best_score = score
	if best != null:
		e.target_id = best.id
		e.repath_in = 0
	return best


static func _chase(sim: Sim, e: Entity, target: Entity) -> void:
	e.repath_in -= 1
	if e.repath_in <= 0:
		e.path = SimMovement.plan(sim, e, target.center_cell())
		e.repath_in = REPATH_TICKS


static func _too_close(e: Entity, target: Entity) -> bool:
	if e.def.min_range <= 0:
		return false
	var limit := e.def.min_range + SimCombat.half_size(target)
	return Fx.dist_sq(e.pos, target.pos) < limit * limit


## Adds suppression to infantry and emits a "suppressed" event on crossing the pinned threshold.
static func apply_suppression(sim: Sim, target: Entity, amount: int) -> void:
	if amount <= 0 or target.dead or target.def.category != EntityDef.Category.INFANTRY:
		return
	var was_pinned := target.is_suppressed()
	target.suppression = mini(target.suppression + amount, Entity.SUPPRESSION_MAX)
	if not was_pinned and target.is_suppressed():
		(
			sim
			. events
			. append(
				{
					"type": "suppressed",
					"id": target.id,
					"pos": target.pos,
					"player": target.owner,
				}
			)
		)


static func tick_cooldowns(e: Entity) -> void:
	if e.weapon_states.size() != e.def.weapons.size():
		e.init_weapons()
	if e.weapon_states.is_empty():
		if e.cooldown > 0:
			e.cooldown -= 1
		return
	# WHY: tests occasionally reset e.cooldown = 0 to fire immediately.
	if e.cooldown < e.weapon_states[0].cooldown:
		e.weapon_states[0].cooldown = e.cooldown
	for ws: WeaponState in e.weapon_states:
		if ws.cooldown > 0:
			ws.cooldown -= 1
	e.cooldown = e.weapon_states[0].cooldown


static func weapon_target(
	sim: Sim, e: Entity, idx: int, w: WeaponDef, ws: WeaponState, forced: Entity
) -> Entity:
	if forced != null:
		var can_dmg := idx == 0 or RulesWeapons.damage_for_weapon(w, forced.def) > 0
		if can_dmg and can_engage_w(e, w, forced):
			return forced
	var cur := sim.get_entity(ws.target_id)
	var valid_cur := (
		cur != null
		and sim.are_enemies(e.owner, cur.owner)
		and sim.fog.is_entity_known(e.owner, cur, sim)
		and can_engage_w(e, w, cur)
		and _weapon_damage(w, cur, 100) > 0
	)
	var rescan := (sim.tick + e.id) % SCAN_EVERY == 0
	if valid_cur and (not rescan or not is_role_mismatch(w, cur.def)):
		return cur
	if not rescan:
		return cur if valid_cur else null
	var best: Entity = null
	var best_score := 0
	var max_box := w.weapon_range + MAX_HALF_SIZE
	var ex := e.pos.x
	var ey := e.pos.y
	for other: Entity in _candidates_for(sim, e.owner):
		if other.dead or absi(ex - other.pos.x) > max_box or absi(ey - other.pos.y) > max_box:
			continue
		if not _tick_active and not sim.are_enemies(e.owner, other.owner):
			continue
		if not can_engage_w(e, w, other):
			continue
		if not sim.fog.is_entity_known(e.owner, other, sim) or _weapon_damage(w, other, 100) <= 0:
			continue
		var score := target_score(e, w, other)
		if best == null or score < best_score:
			best = other
			best_score = score
	return best


static func step_weapon(
	sim: Sim, e: Entity, idx: int, w: WeaponDef, ws: WeaponState, target: Entity
) -> void:
	if ws.target_id != target.id:
		ws.target_id = target.id
		ws.burst_left = 0
		ws.aim_left = _effective_aim(e, w)
	if ws.burst_left > 0:
		if ws.cooldown <= 0:
			_fire_weapon(sim, e, idx, w, target)
			ws.burst_left -= 1
			ws.cooldown = maxi(w.burst_ticks, 1) if ws.burst_left > 0 else _effective_reload(e, w)
		return
	if ws.aim_left > 0:
		ws.aim_left -= 1
		return
	if ws.cooldown <= 0:
		_fire_weapon(sim, e, idx, w, target)
		ws.burst_left = maxi(w.burst, 1) - 1
		ws.cooldown = maxi(w.burst_ticks, 1) if ws.burst_left > 0 else _effective_reload(e, w)


static func can_engage_w(e: Entity, w: WeaponDef, target: Entity) -> bool:
	if target.def.is_super_bomber and e.def.id != "point_defense" and e.def.id != "sam_site":
		return false
	if not w.can_hit(target.def) or too_close_w(e, w, target):
		return false
	var reach := reach_w(w, target)
	return Fx.dist_sq(e.pos, target.pos) <= reach * reach


static func any_weapon_hurts(e: Entity, target: Entity) -> bool:
	if target.def.is_super_bomber and e.def.id != "point_defense" and e.def.id != "sam_site":
		return false
	for w: WeaponDef in e.def.weapons:
		if w.uses_ammo and e.ammo <= 0:
			continue
		if (
			w.can_hit(target.def)
			and not too_close_w(e, w, target)
			and RulesWeapons.damage_for_weapon(w, target.def) > 0
		):
			return true
	return false


static func is_role_mismatch(w: WeaponDef, target: EntityDef) -> bool:
	var anti_armor := (
		w.warhead == EntityDef.Warhead.ARMOR_PIERCING or w.warhead == EntityDef.Warhead.MISSILE
	)
	if anti_armor and target.armor == EntityDef.Armor.NONE:
		return true
	if w.warhead == EntityDef.Warhead.BULLET and target.armor != EntityDef.Armor.NONE:
		return true
	return false


static func target_score(e: Entity, w: WeaponDef, other: Entity) -> int:
	var score := Fx.dist(e.pos, other.pos) - SimCombat.half_size(other)
	if other.is_building():
		score += BUILDING_PENALTY
	if is_role_mismatch(w, other.def):
		score += ROLE_PENALTY
	return score


## How close `e` must be for `w` to fire at `target`. Stealth halves it.
static func reach_w(w: WeaponDef, target: Entity) -> int:
	var rng := w.weapon_range
	if target.def.stealth:
		rng = Fx.div(rng, 2)
	return rng + SimCombat.half_size(target)


static func max_stealth_reach(e: Entity, target: Entity) -> int:
	var best := 0
	for w: WeaponDef in e.def.weapons:
		if w.can_hit(target.def):
			best = maxi(best, reach_w(w, target))
	return best


static func too_close_w(e: Entity, w: WeaponDef, target: Entity) -> bool:
	if w.min_range <= 0:
		return false
	var limit := w.min_range + SimCombat.half_size(target)
	return Fx.dist_sq(e.pos, target.pos) < limit * limit


static func _fire_weapon(sim: Sim, e: Entity, idx: int, w: WeaponDef, target: Entity) -> void:
	var raw := _weapon_damage(w, target, sim.tuning.damage_percent)
	var amount := SimVeterancy.scale_damage(raw, e, target)
	var cover_pct := SimCover.damage_percent(sim, e, w, target)
	if w.splash <= 0:
		amount = SimCover.apply_cover(amount, cover_pct)
	var faction := sim.players[e.owner].faction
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
				"warhead": w.warhead,
				"weapon": w.name_for(faction),
				"weapon_idx": idx,
				"arc": w.min_range > 0,
				"splash": w.splash,
				"cover_pct": cover_pct,
				"damage": amount,
			}
		)
	)
	if w.splash > 0:
		_apply_splash(sim, e, w, target.pos)
	else:
		if amount > 0:
			sim.damage(target, amount, e)
		apply_suppression(sim, target, w.suppression)
	if e.def.is_heli() and w.uses_ammo:
		SimHeli.on_fired(e)


static func _apply_splash(sim: Sim, e: Entity, w: WeaponDef, at: Vector2i) -> void:
	for other: Entity in sim.entities.values():
		if other.dead or not sim.are_enemies(e.owner, other.owner) or not w.can_hit(other.def):
			continue
		var reach := w.splash + SimCombat.half_size(other)
		if Fx.dist_sq(other.pos, at) <= reach * reach:
			var raw := _weapon_damage(w, other, sim.tuning.damage_percent)
			var dmg := SimVeterancy.scale_damage(raw, e, other)
			if dmg > 0:
				sim.damage(other, dmg, e)
			apply_suppression(sim, other, w.suppression)


static func _weapon_damage(w: WeaponDef, target: Entity, tuning_pct: int) -> int:
	var bonus := SimVeterancy.ARMOR_BONUS[clampi(target.vet_rank, 0, SimVeterancy.MAX_RANK)]
	return RulesWeapons.damage_for_weapon(w, target.def, tuning_pct, bonus)


static func _effective_reload(e: Entity, w: WeaponDef) -> int:
	var base := w.reload_ticks * 2 if e.is_suppressed() else w.reload_ticks
	return SimVeterancy.effective_reload(e, base)


static func _effective_aim(e: Entity, w: WeaponDef) -> int:
	return w.aim_ticks * 2 + 4 if e.is_suppressed() else w.aim_ticks
