## Mirror-fair building placement and broke-economy recovery for AiController.
class_name AiPlanner
extends RefCounted

const MAX_RING := 14


## Ensures power and harvesting come before defenses or tech when rebuilding.
static func next_economy_structure(sim: Sim, player_id: int, p: PlayerState) -> String:
	if int(p.owned.get("construction_yard", 0)) == 0:
		return ""
	if int(p.owned.get("power_plant", 0)) == 0:
		return "power_plant"
	if int(p.owned.get("refinery", 0)) == 0:
		return "refinery"
	if p.power_made - p.power_used < 20:
		return "power_plant"
	if count_harvesters(sim, player_id) == 0 and int(p.owned.get("war_factory", 0)) == 0:
		return "refinery"
	return ""


## True when the AI has no way to grow its army and should commit what it has.
static func is_stalled(sim: Sim, player_id: int, p: PlayerState) -> bool:
	if _known_oil_gone(sim, player_id):
		return true
	var harvesters := count_harvesters(sim, player_id)
	var refineries := int(p.owned.get("refinery", 0))
	return (harvesters == 0 or refineries == 0) and p.credits < 200


static func _known_oil_gone(sim: Sim, player_id: int) -> bool:
	var seen_wells := 0
	for i: int in sim.map.oil_max.size():
		if sim.map.oil_max[i] <= 0:
			continue
		var cell := Vector2i(i % sim.map.width, Fx.div(i, sim.map.width))
		if not sim.fog.is_explored(player_id, cell):
			continue
		seen_wells += 1
		if sim.map.oil[i] > 0:
			return false
	return seen_wells > 0


## Cancels stalled queues and, when out of tankers or refineries, refunds
## non-economy queues so the AI can restore income before training combat units.
static func rescue_economy(sim: Sim, player_id: int, p: PlayerState, cmds: Array[Command]) -> bool:
	_cancel_stalled(player_id, p, cmds)
	var harvesters := count_harvesters(sim, player_id)
	var refineries := int(p.owned.get("refinery", 0))
	if harvesters > 0 and refineries > 0:
		return false
	var need_cost := Rules.get_def("refinery" if refineries == 0 else "tanker").cost
	if p.credits >= need_cost * 2:
		return false
	var has_yard := int(p.owned.get("construction_yard", 0)) > 0
	var has_factory := int(p.owned.get("war_factory", 0)) > 0
	if refineries == 0 and not has_yard:
		return false
	if harvesters == 0 and not has_factory and not has_yard:
		return false
	for cat: int in [EntityDef.Category.INFANTRY, EntityDef.Category.AIRCRAFT]:
		for id: String in p.queue(cat):
			cmds.append(_cancel(player_id, id))
	var keep_struct: Array[String] = ["power_plant", "refinery"]
	for id: String in p.queue(EntityDef.Category.STRUCTURE):
		if not keep_struct.has(id):
			cmds.append(_cancel(player_id, id))
	if p.ready_structure != "" and not keep_struct.has(p.ready_structure):
		cmds.append(_cancel(player_id, p.ready_structure))
	var vq := p.queue(EntityDef.Category.VEHICLE)
	if refineries == 0:
		for id: String in vq:
			cmds.append(_cancel(player_id, id))
		return true
	if has_factory and (vq.is_empty() or str(vq[0]) != "tanker"):
		for id: String in vq:
			cmds.append(_cancel(player_id, id))
		var q_cmd := Command.make(Command.Type.QUEUE, player_id)
		q_cmd.def_id = "tanker"
		cmds.append(q_cmd)
	return true


## Picks a valid building spot scored by building center so mirrored bases
## place refineries equally close to oil wells and defenses facing the center.
static func find_spot(
	sim: Sim, player_id: int, def: EntityDef, base: Vector2i, style: String = ""
) -> Vector2i:
	var p := sim.players[player_id]
	var resolved := style if style != "" else p.ai_personality
	if def.id == "refinery" and int(p.owned.get("refinery", 0)) >= 1:
		var exp_well := AiExpansion.best_explored_expansion_well(sim, player_id, base)
		if exp_well != Pathing.NO_CELL:
			var fwd := AiExpansion.find_forward_refinery_spot(sim, player_id, exp_well, base)
			if fwd != Pathing.NO_CELL:
				return fwd
	var anchor := base
	if Rules.is_defense(def):
		var undef := AiExpansion.undefended_expansion(sim, player_id, base, resolved)
		if undef != Pathing.NO_CELL:
			anchor = undef
	var center := Vector2i(Fx.div(sim.map.width, 2), Fx.div(sim.map.height, 2))
	var goal := _placement_goal(sim, player_id, def, anchor, center)
	var goal_mid := goal * 2 + Vector2i.ONE
	var map_mid := center * 2
	var half := Vector2i(Fx.div(def.footprint.x, 2), Fx.div(def.footprint.y, 2))
	var own := sim.buildings_of(player_id)
	var best := Pathing.NO_CELL
	var best_score := 0
	var best_tie := Vector2i.ZERO
	var mirror_tie := base.y < center.y
	var full_mid := Vector2i(sim.map.width * 2, sim.map.height * 2)
	for r: int in range(0, MAX_RING):
		for cell: Vector2i in Pathing.ring(anchor, r):
			var spot := cell - half
			if not (
				sim.pathing.can_place(def, spot, own, sim.fog, player_id)
				and has_lane(sim, def, spot)
			):
				continue
			var mid := spot * 2 + def.footprint
			var score := Fx.dist_sq(mid, goal_mid) * 16 + Fx.dist_sq(mid, map_mid)
			var tie := full_mid - mid if mirror_tie else mid
			var better_tie := (
				score == best_score
				and (tie.y < best_tie.y or (tie.y == best_tie.y and tie.x < best_tie.x))
			)
			if best == Pathing.NO_CELL or score < best_score or better_tie:
				best = spot
				best_score = score
				best_tie = tie
	return best


static func count_harvesters(sim: Sim, player_id: int) -> int:
	var total := 0
	for u: Entity in sim.units_of(player_id):
		if u.def.is_harvester:
			total += 1
	return total


static func count_vehicle(sim: Sim, player_id: int, p: PlayerState, def_id: String) -> int:
	var total := 0
	for u: Entity in sim.units_of(player_id):
		if u.def.id == def_id:
			total += 1
	for qid: String in p.queue(EntityDef.Category.VEHICLE):
		if qid == def_id:
			total += 1
	return total


## Sends dedicated scouts (and an early rifleman) to explore unseen sectors and expansions.
static func command_scouts(
	sim: Sim, player_id: int, base: Vector2i, cmds: Array[Command], style: String = ""
) -> void:
	if sim.tuning.ai_aggression <= 0:
		return
	var known_empty := sim.fog.known_for(player_id).is_empty()
	var p := sim.players[player_id]
	var resolved := style if style != "" else p.ai_personality
	var need_exp_scout := (
		(
			resolved == AiPersonality.BOOM
			or AiExpansion.wants_expansion(sim, player_id, p, base, resolved)
		)
		and AiExpansion.best_explored_expansion_well(sim, player_id, base) == Pathing.NO_CELL
	)
	var exp_spot := (
		AiExpansion.next_expansion_scout_cell(sim, player_id, base)
		if need_exp_scout
		else Pathing.NO_CELL
	)
	var can_attack := AiDifficulty.can_attack(sim)
	if not can_attack and not known_empty:
		_recall_early_scouts(sim, player_id, base, cmds)
		if exp_spot == Pathing.NO_CELL:
			return
	var scouts: Array[Entity] = []
	var fallback_rifle: Entity = null
	var active_rifle_scout := false
	var rifle_count := 0
	var scout_id := Rules.resolve_def_id(p.faction, "scout_car")
	var rifle_id := Rules.resolve_def_id(p.faction, "rifleman")
	for u: Entity in sim.units_of(player_id):
		if u.def.id == scout_id or (can_attack and u.def.is_drone() and not u.def.is_kamikaze):
			if u.order == Entity.Order.IDLE and not SimEw.is_jammed(u):
				scouts.append(u)
		elif (known_empty or exp_spot != Pathing.NO_CELL) and u.def.id == rifle_id:
			rifle_count += 1
			if u.order == Entity.Order.ATTACK_MOVE or u.order == Entity.Order.MOVE:
				active_rifle_scout = true
			elif fallback_rifle == null and u.order == Entity.Order.IDLE:
				fallback_rifle = u
	if (
		scouts.is_empty()
		and (known_empty or exp_spot != Pathing.NO_CELL)
		and not active_rifle_scout
		and rifle_count >= (2 if exp_spot != Pathing.NO_CELL else 3)
		and fallback_rifle != null
	):
		scouts.append(fallback_rifle)
	if not can_attack and scouts.size() > 1:
		scouts = scouts.slice(0, 1)
	for i: int in scouts.size():
		var u: Entity = scouts[i]
		var spot := Pathing.NO_CELL
		if i == 0 and exp_spot != Pathing.NO_CELL:
			spot = exp_spot
		else:
			spot = sim.fog.next_scout_cell(sim, player_id, base, not known_empty, i)
		if spot != Pathing.NO_CELL:
			var rush_scout := (
				not can_attack
				or ((known_empty or exp_spot != Pathing.NO_CELL) and u.def.id == scout_id)
			)
			var cmd_type := Command.Type.MOVE if rush_scout else Command.Type.ATTACK_MOVE
			cmds.append(Command.make(cmd_type, player_id, [u.id], spot))


static func _recall_early_scouts(
	sim: Sim, player_id: int, base: Vector2i, cmds: Array[Command]
) -> void:
	var fac := sim.players[player_id].faction
	var scout_id := Rules.resolve_def_id(fac, "scout_car")
	var rifle_id := Rules.resolve_def_id(fac, "rifleman")
	for u: Entity in sim.units_of(player_id):
		if u.def.id != scout_id and u.def.id != rifle_id:
			continue
		if Fx.dist_sq(u.center_cell(), base) <= 400:
			continue
		# WHY: early recon pulls back after spotting the enemy instead of solo-killing a new player.
		if u.order != Entity.Order.MOVE or Fx.dist_sq(u.goal, base) > 100:
			cmds.append(Command.make(Command.Type.MOVE, player_id, [u.id], base))


static func _cancel_stalled(player_id: int, p: PlayerState, cmds: Array[Command]) -> void:
	for cat: int in SimEconomy.QUEUES:
		for id: String in p.queue(cat):
			if not p.meets_requirements(Rules.get_def(id)):
				cmds.append(_cancel(player_id, id))


static func _placement_goal(
	sim: Sim, player_id: int, def: EntityDef, base: Vector2i, center: Vector2i
) -> Vector2i:
	if def.id == "refinery":
		var well := _refinery_well(sim, player_id, base)
		if well != Pathing.NO_CELL:
			return well
	if Rules.is_defense(def):
		var toward := center - base
		return base + Vector2i(signi(toward.x) * 5, signi(toward.y) * 5)
	return base


static func _refinery_well(sim: Sim, player_id: int, base: Vector2i) -> Vector2i:
	var busy := {}
	for b: Entity in sim.buildings_of(player_id):
		if b.def.id == "refinery":
			var near := SimHarvest.nearest_well(sim, b.center_cell())
			if near != Pathing.NO_CELL:
				busy[near] = int(busy.get(near, 0)) + 4
	return SimHarvest.nearest_well(sim, base, busy)


static func has_lane(sim: Sim, def: EntityDef, cell: Vector2i) -> bool:
	var area := Rect2i(cell, def.footprint).grow(1)
	for y: int in range(area.position.y, area.end.y):
		for x: int in range(area.position.x, area.end.x):
			var c := Vector2i(x, y)
			if sim.pathing.building_at.has(c) or sim.map.oil_at(c) > 0:
				return false
	if def.id == "refinery":
		var dock := Rect2i(cell, def.footprint).grow(2)
		for y: int in range(dock.position.y, dock.end.y):
			for x: int in range(dock.position.x, dock.end.x):
				if sim.map.oil_at(Vector2i(x, y)) > 0:
					return false
	return true


static func _cancel(player_id: int, def_id: String) -> Command:
	var cmd := Command.make(Command.Type.CANCEL, player_id)
	cmd.def_id = def_id
	return cmd
