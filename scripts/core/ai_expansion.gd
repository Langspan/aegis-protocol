## Fog-honest AI expansion logic: scouting expansion oil fields, placing forward
## refineries, deploying expansion MCVs, and fortifying/defending expansions.
class_name AiExpansion
extends RefCounted

const BASE_OIL_RADIUS := 16
const EXPANSION_MIN_DIST := 14
const REFINERY_COVER_RADIUS := 10
const EXPANSION_DEFENSE_RADIUS := 10
const FORWARD_SEARCH_MIN := 2
const FORWARD_SEARCH_MAX := 6


## Percent (0..100) of initial oil remaining in explored wells near `base`.
static func base_oil_percent(sim: Sim, player_id: int, base: Vector2i) -> int:
	var cur := 0
	var max_oil := 0
	var r2 := BASE_OIL_RADIUS * BASE_OIL_RADIUS
	for i: int in sim.map.oil_max.size():
		if sim.map.oil_max[i] <= 0:
			continue
		var c := Vector2i(i % sim.map.width, Fx.div(i, sim.map.width))
		if Fx.dist_sq(c, base) > r2:
			continue
		if not sim.fog.is_explored(player_id, c):
			continue
		cur += sim.map.oil[i]
		max_oil += sim.map.oil_max[i]
	if max_oil <= 0:
		return 100
	return Fx.div(cur * 100, max_oil)


## True when the AI wants to claim a fresh oil field beyond its main base.
static func wants_expansion(
	sim: Sim, player_id: int, p: PlayerState, base: Vector2i, style: String
) -> bool:
	var refineries := int(p.owned.get("refinery", 0))
	if refineries == 0 or int(p.owned.get("war_factory", 0)) == 0:
		return false
	var oil_pct := base_oil_percent(sim, player_id, base)
	if oil_pct <= 35 and refineries < 4:
		return true
	if refineries >= AiPersonality.desired_refineries(style):
		return false
	if style == AiPersonality.BOOM and refineries < 2:
		return true
	return oil_pct <= AiPersonality.expand_oil_threshold(style)


## Picks the best explored active oil well beyond the main base that lacks a friendly refinery.
static func best_explored_expansion_well(sim: Sim, player_id: int, base: Vector2i) -> Vector2i:
	var best := Pathing.NO_CELL
	var best_score := 0
	var min_d2 := EXPANSION_MIN_DIST * EXPANSION_MIN_DIST
	var cover_d2 := REFINERY_COVER_RADIUS * REFINERY_COVER_RADIUS
	var own_refs: Array[Vector2i] = []
	for b: Entity in sim.buildings_of(player_id):
		if b.def.id == "refinery":
			own_refs.append(b.center_cell())
	for i: int in sim.map.oil_max.size():
		if sim.map.oil[i] <= 0:
			continue
		var c := Vector2i(i % sim.map.width, Fx.div(i, sim.map.width))
		if not sim.fog.is_explored(player_id, c):
			continue
		var d2 := Fx.dist_sq(c, base)
		if d2 < min_d2:
			continue
		var covered := false
		for rc: Vector2i in own_refs:
			if Fx.dist_sq(c, rc) <= cover_d2:
				covered = true
				break
		if covered:
			continue
		var danger := _known_danger_near(sim, player_id, c)
		var score := d2 - sim.map.oil[i] * 3 + danger
		if best == Pathing.NO_CELL or score < best_score:
			best = c
			best_score = score
	return best


## Returns an unseen flank expansion sector to scout (symmetric, reads only map size & own base).
static func next_expansion_scout_cell(sim: Sim, player_id: int, base: Vector2i) -> Vector2i:
	var mid_x := Fx.div(sim.map.width, 2)
	var mid_y := Fx.div(sim.map.height, 2)
	var dx := 1 if base.x < mid_x else -1
	var dy := -1 if base.y >= mid_y else 1
	var candidates: Array[Vector2i] = [
		base + Vector2i(dx * 22, dy * 5),
		base + Vector2i(dx * 3, dy * 25),
		Vector2i(mid_x, mid_y),
	]
	for raw: Vector2i in candidates:
		var clamped := raw.clamp(Vector2i(4, 4), Vector2i(sim.map.width - 5, sim.map.height - 5))
		if sim.fog.state_at(player_id, clamped) == SimFog.UNSEEN:
			var spot := sim.pathing.nearest_walkable(clamped)
			return clamped if spot == Pathing.NO_CELL else spot
	return Pathing.NO_CELL


## Returns an expansion refinery/yard center that needs static defenses, or NO_CELL.
static func undefended_expansion(
	sim: Sim, player_id: int, base: Vector2i, style: String
) -> Vector2i:
	var min_d2 := EXPANSION_MIN_DIST * EXPANSION_MIN_DIST
	var def_r2 := EXPANSION_DEFENSE_RADIUS * EXPANSION_DEFENSE_RADIUS
	var needed := AiPersonality.expansion_defenses(style)
	var buildings := sim.buildings_of(player_id)
	for b: Entity in buildings:
		if b.def.id != "refinery" and b.def.id != "construction_yard":
			continue
		var bc := b.center_cell()
		if Fx.dist_sq(bc, base) < min_d2:
			continue
		var defenses := 0
		for other: Entity in buildings:
			if other.def.has_weapon() and Fx.dist_sq(other.center_cell(), bc) <= def_r2:
				defenses += 1
		if defenses < needed:
			return bc
	return Pathing.NO_CELL


## Evaluates expansion, early superweapon (Tech) and helipad priorities for the AI.
static func next_priority_structure(
	sim: Sim, player_id: int, p: PlayerState, base: Vector2i, style: String
) -> String:
	var exp_bld := next_structure(sim, player_id, p, base, style)
	if exp_bld != "":
		return exp_bld
	if AiPersonality.fast_air(style):
		var early_super := AiStrikes.next_structure(sim, player_id, p, style)
		if early_super != "":
			return early_super
	return AiHelis.next_structure(p, style)


## Expansion structure priority: defend existing expansion, or build a forward refinery.
static func next_structure(
	sim: Sim, player_id: int, p: PlayerState, base: Vector2i, style: String
) -> String:
	var undef := undefended_expansion(sim, player_id, base, style)
	if undef != Pathing.NO_CELL and int(p.owned.get("barracks", 0)) > 0:
		if style == AiPersonality.TURTLE and p.meets_requirements(Rules.get_def("bunker")):
			return "bunker"
		if p.meets_requirements(Rules.get_def("guard_turret")):
			return "guard_turret"
	if wants_expansion(sim, player_id, p, base, style):
		var well := best_explored_expansion_well(sim, player_id, base)
		if well != Pathing.NO_CELL and p.meets_requirements(Rules.get_def("refinery")):
			var spot := find_forward_refinery_spot(sim, player_id, well, base)
			if spot != Pathing.NO_CELL:
				return "refinery"
	return ""


## True when the AI should build a second MCV to establish a fortified expansion yard.
static func wants_expansion_mcv(
	sim: Sim, player_id: int, p: PlayerState, base: Vector2i, style: String
) -> bool:
	if int(p.owned.get("war_factory", 0)) == 0 or int(p.owned.get("construction_yard", 0)) >= 2:
		return false
	if AiPlanner.count_vehicle(sim, player_id, p, "mcv") > 0:
		return false
	if not p.meets_requirements(Rules.get_def("mcv")):
		return false
	var well := best_explored_expansion_well(sim, player_id, base)
	if well == Pathing.NO_CELL:
		return false
	if style == AiPersonality.BOOM and int(p.owned.get("refinery", 0)) >= 2 and p.credits >= 1800:
		return true
	return base_oil_percent(sim, player_id, base) <= 35 and p.credits >= 2000


## Drives any extra MCV to an explored expansion well and deploys a second Construction Yard.
static func command_mcv(
	sim: Sim, player_id: int, p: PlayerState, base: Vector2i, cmds: Array[Command]
) -> void:
	if int(p.owned.get("construction_yard", 0)) == 0:
		return
	for u: Entity in sim.units_of(player_id):
		if u.def.deploys_to == "":
			continue
		var well := best_explored_expansion_well(sim, player_id, base)
		if well == Pathing.NO_CELL:
			well = _any_far_explored_well(sim, player_id, base)
		if well == Pathing.NO_CELL:
			continue
		var spot := _find_mcv_deploy_spot(sim, well)
		if spot == Pathing.NO_CELL:
			continue
		if Fx.dist_sq(u.center_cell(), spot) <= 2:
			cmds.append(Command.make(Command.Type.DEPLOY, player_id, [u.id]))
		elif u.order == Entity.Order.IDLE:
			cmds.append(Command.make(Command.Type.MOVE, player_id, [u.id], spot))


## Finds a valid forward Refinery placement spot beside `well`, keeping tanker lanes clear.
static func find_forward_refinery_spot(
	sim: Sim, player_id: int, well: Vector2i, base: Vector2i
) -> Vector2i:
	var def := Rules.get_def("refinery")
	var own := sim.buildings_of(player_id)
	var half := Vector2i(Fx.div(def.footprint.x, 2), Fx.div(def.footprint.y, 2))
	var center := Vector2i(Fx.div(sim.map.width, 2), Fx.div(sim.map.height, 2))
	var mirror_tie := base.y < center.y
	var full_mid := Vector2i(sim.map.width * 2, sim.map.height * 2)
	var well_mid := well * 2 + Vector2i.ONE
	var base_mid := base * 2 + Vector2i.ONE
	var best := Pathing.NO_CELL
	var best_score := 0
	var best_tie := Vector2i.ZERO
	for r: int in range(FORWARD_SEARCH_MIN, FORWARD_SEARCH_MAX + 1):
		for cell: Vector2i in Pathing.ring(well, r):
			var spot := cell - half
			if not (
				sim.pathing.can_place(def, spot, own, sim.fog, player_id)
				and AiPlanner.has_lane(sim, def, spot)
			):
				continue
			var mid := spot * 2 + def.footprint
			var score := Fx.dist_sq(mid, well_mid) * 16 + Fx.dist_sq(mid, base_mid)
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


## Returns all friendly economic/command anchor cells (yards + refineries) for defense checks.
static func defense_anchors(sim: Sim, player_id: int, fallback: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for b: Entity in sim.buildings_of(player_id):
		if b.def.id == "construction_yard" or b.def.id == "refinery":
			out.append(b.center_cell())
	if out.is_empty():
		out.append(fallback)
	return out


static func _known_danger_near(sim: Sim, player_id: int, cell: Vector2i) -> int:
	var penalty := 0
	for entry: Dictionary in sim.fog.known_for(player_id).values():
		var bc: Vector2i = entry["cell"]
		if Fx.dist_sq(bc, cell) <= 100:
			penalty += 2500
	for e: Entity in sim.entities.values():
		if (
			e.dead
			or e.is_building()
			or not e.def.has_weapon()
			or not sim.are_enemies(player_id, e.owner)
			or not sim.fog.is_entity_visible(player_id, e, sim)
		):
			continue
		if Fx.dist_sq(e.center_cell(), cell) <= 64:
			penalty += 1500
	return penalty


static func _any_far_explored_well(sim: Sim, player_id: int, base: Vector2i) -> Vector2i:
	var best := Pathing.NO_CELL
	var best_d2 := 0
	var min_d2 := EXPANSION_MIN_DIST * EXPANSION_MIN_DIST
	for i: int in sim.map.oil_max.size():
		if sim.map.oil[i] <= 0:
			continue
		var c := Vector2i(i % sim.map.width, Fx.div(i, sim.map.width))
		if not sim.fog.is_explored(player_id, c):
			continue
		var d2 := Fx.dist_sq(c, base)
		if d2 < min_d2:
			continue
		if best == Pathing.NO_CELL or d2 < best_d2:
			best = c
			best_d2 = d2
	return best


static func _find_mcv_deploy_spot(sim: Sim, well: Vector2i) -> Vector2i:
	var yard := Rules.get_def("construction_yard")
	var half := Vector2i(Fx.div(yard.footprint.x, 2), Fx.div(yard.footprint.y, 2))
	for r: int in range(4, 8):
		for center: Vector2i in Pathing.ring(well, r):
			var top_left := center - half
			if _can_deploy_yard(sim, top_left, yard.footprint):
				return center
	return Pathing.NO_CELL


static func _can_deploy_yard(sim: Sim, top_left: Vector2i, fp: Vector2i) -> bool:
	for y: int in fp.y:
		for x: int in fp.x:
			var c := top_left + Vector2i(x, y)
			if (
				not sim.pathing.is_walkable(c)
				or sim.pathing.building_at.has(c)
				or sim.map.oil_at(c) > 0
			):
				return false
	return true
