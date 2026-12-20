## Deterministic transport helicopter hot-drop mission state, defensive flares,
## vehicle smoke screens, and occasional AI hot-drop insertion. Integer-only sim.
class_name SimTransport
extends RefCounted

enum Phase { NONE, APPROACH, HOVER_DROP, LIFTOFF_RETURN }

const APPROACH_RADIUS := 750
const HOVER_DROP_TICKS := 24
const DEPLOY_TICK := 12
const FLARE_COOLDOWN_TICKS := 105
const MAX_ACTIVE_FLARE_SALVOS := 3
const FLARE_SALVO_WINDOW_TICKS := 48
const THREAT_SCAN_RANGE := 14 * Fx.ONE
const ENGAGE_SCAN_RANGE := 18 * Fx.ONE
const AI_MIN_TICK := 2400
const AI_MIN_CREDITS := 2200


## Issues a deterministic hot-drop mission: fly to LZ, hover-drop squad, return to base.
static func order_drop(sim: Sim, heli: Entity, target_cell: Vector2i) -> bool:
	if heli == null or heli.dead or not heli.def.is_heli() or heli.def.carry_capacity <= 0:
		return false
	var lz := sim.pathing.nearest_walkable(target_cell)
	if lz == Pathing.NO_CELL:
		sim.events.append({"type": "cant_unload", "player": heli.owner})
		return false
	var home := _home_cell(sim, heli)
	sim.transport_drops[heli.id] = {
		"phase": Phase.APPROACH,
		"lz": lz,
		"home": home,
		"ticks": 0,
		"deployed": 0,
	}
	heli.air_state = Entity.AirState.OUTBOUND
	SimOrders.move(sim, heli, lz, Entity.Order.MOVE)
	sim.events.append({"type": "hotdrop_approach", "id": heli.id, "pos": Fx.cell_center(lz)})
	return true


## Cancels an active hot-drop mission if the player overrides orders manually.
static func cancel_drop(sim: Sim, entity_id: int) -> void:
	sim.transport_drops.erase(entity_id)


## Current hot-drop Phase enum value for `entity_id` (read by HeliAnimator and StatusOverlay).
static func drop_phase(sim: Sim, entity_id: int) -> int:
	if sim == null or not sim.transport_drops.has(entity_id):
		return Phase.NONE
	var mission: Dictionary = sim.transport_drops[entity_id]
	return int(mission.get("phase", Phase.NONE))


## Distance in milli-cells from a helicopter to its active LZ, or -1 if not on a drop mission.
static func lz_distance(sim: Sim, heli: Entity) -> int:
	if sim == null or heli == null or not sim.transport_drops.has(heli.id):
		return -1
	var mission: Dictionary = sim.transport_drops[heli.id]
	var lz: Vector2i = mission["lz"]
	return Fx.dist(heli.pos, Fx.cell_center(lz))


## Deterministic lockstep hash contribution for transport missions and countermeasure state.
static func state_hash(sim: Sim) -> int:
	var parts: Array = []
	var drop_ids: Array = sim.transport_drops.keys()
	drop_ids.sort()
	for id_val: Variant in drop_ids:
		var id := int(id_val)
		var m: Dictionary = sim.transport_drops[id]
		var lz: Vector2i = m["lz"]
		var hm: Vector2i = m["home"]
		parts.append_array(
			[id, int(m["phase"]), lz.x, lz.y, hm.x, hm.y, int(m["ticks"]), int(m["deployed"])]
		)
	var cd_ids: Array = sim.countermeasure_ticks.keys()
	cd_ids.sort()
	for id_val: Variant in cd_ids:
		var id := int(id_val)
		parts.append_array([id, int(sim.countermeasure_ticks[id])])
	return hash(parts)


## Advances active hot-drop missions each sim tick.
static func step(sim: Sim) -> void:
	var drop_ids: Array = sim.transport_drops.keys()
	drop_ids.sort()
	for id_val: Variant in drop_ids:
		var id := int(id_val)
		var heli := sim.get_entity(id)
		if heli == null or heli.dead:
			sim.transport_drops.erase(id)
			continue
		var m: Dictionary = sim.transport_drops[id]
		var phase := int(m["phase"])
		var lz: Vector2i = m["lz"]
		var home: Vector2i = m["home"]
		match phase:
			Phase.APPROACH:
				var lz_pos := Fx.cell_center(lz)
				if Fx.dist_sq(heli.pos, lz_pos) <= APPROACH_RADIUS * APPROACH_RADIUS:
					m["phase"] = Phase.HOVER_DROP
					m["ticks"] = 0
					SimOrders.stop(heli)
					sim.events.append({"type": "hotdrop_hover", "id": heli.id, "pos": heli.pos})
				elif heli.order == Entity.Order.IDLE:
					SimOrders.move(sim, heli, lz, Entity.Order.MOVE)
			Phase.HOVER_DROP:
				var ticks := int(m["ticks"]) + 1
				m["ticks"] = ticks
				if ticks >= DEPLOY_TICK and int(m["deployed"]) == 0:
					m["deployed"] = 1
					_deploy_passengers(sim, heli)
				if ticks >= HOVER_DROP_TICKS:
					m["phase"] = Phase.LIFTOFF_RETURN
					m["ticks"] = 0
					sim.events.append({"type": "hotdrop_liftoff", "id": heli.id, "pos": heli.pos})
					SimOrders.move(sim, heli, home, Entity.Order.MOVE)
			Phase.LIFTOFF_RETURN:
				var home_pos := Fx.cell_center(home)
				if Fx.dist_sq(heli.pos, home_pos) <= APPROACH_RADIUS * APPROACH_RADIUS:
					SimOrders.stop(heli)
					sim.transport_drops.erase(id)
				elif heli.order == Entity.Order.IDLE:
					SimOrders.move(sim, heli, home, Entity.Order.MOVE)


## Triggers defensive aircraft flares on missile threats or vehicle smoke screens on combat damage.
static func on_damaged(sim: Sim, target: Entity) -> void:
	if target == null or target.dead:
		return
	if target.def.is_heli() or target.def.is_jet():
		var shot_warhead := _last_shot_warhead_for(sim, target.id)
		# WHY: pop flares only for missile threats (or direct untyped test damage with no shot event).
		if shot_warhead == -1 or shot_warhead == EntityDef.Warhead.MISSILE:
			_trigger_flares(sim, target)
	elif (
		target.def.category == EntityDef.Category.VEHICLE
		and target.def.max_hp >= 240
		and target.hp * 100 <= target.def.max_hp * 65
	):
		var key := -target.id
		if not sim.countermeasure_ticks.has(key):
			sim.countermeasure_ticks[key] = sim.tick
			sim.events.append({"type": "smoke_screen", "id": target.id, "pos": target.pos})


## Occasional late-game AI use of transport helicopters for flank infantry hot drops.
static func ai_step(sim: Sim, player_id: int, base_cell: Vector2i, cmds: Array[Command]) -> void:
	if sim.tuning.ai_aggression <= 0 or sim.tick < AI_MIN_TICK:
		return
	var p := sim.players[player_id]
	var transports: Array[Entity] = []
	for u: Entity in sim.units_of(player_id):
		if u.def.id == "transport_heli":
			transports.append(u)
	if transports.is_empty():
		var queued := SimEconomy.queued_for(p.queue(EntityDef.Category.AIRCRAFT), "helipad")
		if (
			int(p.owned.get("helipad", 0)) > 0
			and int(p.owned.get("attack_heli", 0)) >= 1
			and queued == 0
			and p.credits >= AI_MIN_CREDITS
			and _idle_infantry(sim, player_id) != null
		):
			var q_cmd := Command.make(Command.Type.QUEUE, player_id)
			q_cmd.def_id = "transport_heli"
			cmds.append(q_cmd)
		return
	for heli: Entity in transports:
		if drop_phase(sim, heli.id) != Phase.NONE:
			continue
		if not heli.passengers.is_empty():
			var lz := _pick_ai_lz(sim, player_id, base_cell)
			if lz != Pathing.NO_CELL:
				cmds.append(Command.make(Command.Type.HOT_DROP, player_id, [heli.id], lz))
		elif heli.order == Entity.Order.IDLE:
			var sq := _idle_infantry(sim, player_id)
			if sq != null:
				var b_cmd := Command.make(Command.Type.BOARD, player_id, [sq.id])
				b_cmd.target_id = heli.id
				cmds.append(b_cmd)


static func _deploy_passengers(sim: Sim, heli: Entity) -> void:
	var carried: Array[Entity] = heli.passengers.duplicate()
	if carried.is_empty():
		return
	SimSupport.unload(sim, heli)
	sim.events.append({"type": "hotdrop_deploy", "id": heli.id, "pos": heli.pos})
	var threat := _enemy_near(sim, heli.owner, heli.pos, ENGAGE_SCAN_RANGE)
	for sq: Entity in carried:
		if sq == null or sq.dead or sim.get_entity(sq.id) == null:
			continue
		if threat != null:
			sq.facing = threat.pos - sq.pos
			SimOrders.move(sim, sq, threat.center_cell(), Entity.Order.ATTACK_MOVE)


static func _trigger_flares(sim: Sim, aircraft: Entity) -> void:
	var last_tick := int(sim.countermeasure_ticks.get(aircraft.id, -FLARE_COOLDOWN_TICKS))
	if sim.tick - last_tick < FLARE_COOLDOWN_TICKS:
		return
	if _active_flare_salvos(sim) >= MAX_ACTIVE_FLARE_SALVOS:
		return
	sim.countermeasure_ticks[aircraft.id] = sim.tick
	(
		sim
		. events
		. append(
			{
				"type": "flares",
				"id": aircraft.id,
				"pos": aircraft.pos,
				"facing": aircraft.facing,
			}
		)
	)


static func _active_flare_salvos(sim: Sim) -> int:
	var active := 0
	for key_val: Variant in sim.countermeasure_ticks.keys():
		var key := int(key_val)
		if key <= 0:
			continue
		var fired_tick := int(sim.countermeasure_ticks[key])
		if sim.tick - fired_tick < FLARE_SALVO_WINDOW_TICKS:
			active += 1
	return active


static func _last_shot_warhead_for(sim: Sim, target_id: int) -> int:
	for i: int in range(sim.events.size() - 1, -1, -1):
		var ev: Dictionary = sim.events[i]
		if str(ev.get("type", "")) == "shot" and int(ev.get("to", -1)) == target_id:
			return int(ev.get("warhead", -1))
	return -1


static func _home_cell(sim: Sim, heli: Entity) -> Vector2i:
	for b: Entity in sim.buildings_of(heli.owner):
		if b.def.id == "helipad":
			return b.center_cell()
	if heli.owner >= 0 and heli.owner < sim.players.size():
		return sim.players[heli.owner].start_cell
	return heli.center_cell()


static func _enemy_near(sim: Sim, owner_id: int, origin: Vector2i, max_range: int) -> Entity:
	var best: Entity = null
	var best_d2 := max_range * max_range
	for e: Entity in sim.entities.values():
		if e.dead or not sim.are_enemies(owner_id, e.owner):
			continue
		var d2 := Fx.dist_sq(origin, e.pos)
		if d2 <= best_d2:
			best_d2 = d2
			best = e
	return best


static func _idle_infantry(sim: Sim, player_id: int) -> Entity:
	for u: Entity in sim.units_of(player_id):
		if u.def.category == EntityDef.Category.INFANTRY and u.order == Entity.Order.IDLE:
			return u
	return null


static func _pick_ai_lz(sim: Sim, player_id: int, base_cell: Vector2i) -> Vector2i:
	var best: Entity = null
	var best_d := 0
	for e: Entity in sim.entities.values():
		if (
			e.dead
			or not sim.are_enemies(player_id, e.owner)
			or not sim.fog.is_entity_known(player_id, e, sim)
		):
			continue
		var d := Fx.dist(Fx.cell_center(base_cell), e.pos)
		if best == null or d < best_d:
			best = e
			best_d = d
	if best != null:
		var toward := base_cell - best.center_cell()
		var off := Vector2i(clampi(toward.x, -4, 4), clampi(toward.y, -4, 4))
		return sim.pathing.nearest_walkable(best.center_cell() + off)
	return sim.fog.next_scout_cell(sim, player_id, base_cell, true, 1)
