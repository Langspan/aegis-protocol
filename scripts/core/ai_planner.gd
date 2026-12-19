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
	if sim.map.total_oil() == 0:
		return true
	var harvesters := count_harvesters(sim, player_id)
	var refineries := int(p.owned.get("refinery", 0))
	return (harvesters == 0 or refineries == 0) and p.credits < 200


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
static func find_spot(sim: Sim, player_id: int, def: EntityDef, base: Vector2i) -> Vector2i:
	var center := Vector2i(Fx.div(sim.map.width, 2), Fx.div(sim.map.height, 2))
	var goal := _placement_goal(sim, player_id, def, base, center)
	var goal_mid := goal * 2 + Vector2i.ONE
	var map_mid := center * 2
	var half := Vector2i(Fx.div(def.footprint.x, 2), Fx.div(def.footprint.y, 2))
	var own := sim.buildings_of(player_id)
	var best := Pathing.NO_CELL
	var best_score := 0
	for r: int in range(0, MAX_RING):
		for cell: Vector2i in Pathing.ring(base, r):
			var spot := cell - half
			if not (sim.pathing.can_place(def, spot, own) and _has_lane(sim, def, spot)):
				continue
			var mid := spot * 2 + def.footprint
			var score := Fx.dist_sq(mid, goal_mid) * 16 + Fx.dist_sq(mid, map_mid)
			if best == Pathing.NO_CELL or score < best_score:
				best = spot
				best_score = score
	return best


static func count_harvesters(sim: Sim, player_id: int) -> int:
	var total := 0
	for u: Entity in sim.units_of(player_id):
		if u.def.is_harvester:
			total += 1
	return total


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


static func _has_lane(sim: Sim, def: EntityDef, cell: Vector2i) -> bool:
	var area := Rect2i(cell, def.footprint).grow(1)
	for y: int in range(area.position.y, area.end.y):
		for x: int in range(area.position.x, area.end.x):
			var c := Vector2i(x, y)
			if sim.pathing.building_at.has(c) or sim.map.oil_at(c) > 0:
				return false
	return true


static func _cancel(player_id: int, def_id: String) -> Command:
	var cmd := Command.make(Command.Type.CANCEL, player_id)
	cmd.def_id = def_id
	return cmd
