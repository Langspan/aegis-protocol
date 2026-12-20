## Deterministic AI turn planner for non-player campaign nations.
## Uses sanctions, rail interdiction, rail upgrades, factory queues, redeployment, and front pushes.
class_name CampaignAi
extends RefCounted

const SUPPLY_UPGRADE_THRESHOLD := 80
const QUEUE_CASH_BUFFER := 120
const PUSH_MIN_SUPPLY := 60
const PUSH_STRENGTH_MARGIN := 15
const SANCTION_MIN_TURN := 2


## Runs deterministic AI turns for every non-player nation in canonical order.
static func run_ai_turns(sim: CampaignSim) -> void:
	CampaignDiplomacyAi.run_ai_diplomacy(sim)
	_plan_coalition_sanctions(sim)
	for nid: String in CampaignWorldData.NATION_ORDER:
		if nid == sim.player_nation:
			continue
		if not sim.nations.has(nid):
			continue
		_run_nation(sim, nid)


static func _run_nation(sim: CampaignSim, nid: String) -> void:
	var team := sim.nation_team(nid)
	_plan_rail_interdiction(sim, nid, team)
	_plan_rail_upgrades(sim, nid)
	_plan_redeployments(sim, nid, team)
	_plan_factory_production(sim, nid)
	_plan_front_pushes(sim, nid, team)


static func _plan_coalition_sanctions(sim: CampaignSim) -> void:
	if sim.turn < SANCTION_MIN_TURN or not sim.nations.has("russia"):
		return
	var usa_inc := (
		int((sim.nations["usa"] as Dictionary)["income"]) if sim.nations.has("usa") else 0
	)
	var ru_inc := int((sim.nations["russia"] as Dictionary)["income"])
	var want_sanctions := sim.is_team_sanctioned(1) or usa_inc > ru_inc
	if want_sanctions != sim.is_team_sanctioned(0):
		sim.apply_internal(CampaignCommand.set_sanctions("russia", 0, want_sanctions))


static func _plan_rail_interdiction(sim: CampaignSim, nid: String, team: int) -> void:
	var nation: Dictionary = sim.nations[nid]
	if bool(nation.get("strike_used", false)):
		return
	var enemy_team := 1 - team
	var active_regs := _active_front_regions(sim)
	var best_lid := ""
	var best_score := -1
	for pair: Array in sim.region_links:
		var a := str(pair[0])
		var b := str(pair[1])
		if sim.region_team(a) != enemy_team or sim.region_team(b) != enemy_team:
			continue
		var lid := CampaignLogistics.link_id(a, b)
		if not CampaignLogistics.can_interdict(sim, nid, lid):
			continue
		var ra: Dictionary = sim.regions_by_id[a]
		var rb: Dictionary = sim.regions_by_id[b]
		if CampaignDiplomacyAi.should_hold_escalation(sim):
			if (
				str(ra.get("supply_hub", "")) == "capital"
				or str(rb.get("supply_hub", "")) == "capital"
			):
				continue
		var score := sim.strength_in(a) + sim.strength_in(b)
		if active_regs.has(a) or active_regs.has(b):
			score += 120
		if str(ra.get("supply_hub", "")) != "" or str(rb.get("supply_hub", "")) != "":
			score += 80
		if score > best_score:
			best_score = score
			best_lid = lid
	if best_lid != "":
		sim.apply_internal(CampaignCommand.interdict_rail(nid, best_lid))


static func _plan_rail_upgrades(sim: CampaignSim, nid: String) -> void:
	var best_rid := ""
	var best_score := 1_000_000
	var active_regs := _active_front_regions(sim)
	for r: Dictionary in sim.regions:
		if str(r["owner"]) != nid or not bool(r.get("supplied", true)):
			continue
		var rid := str(r["id"])
		var sup := sim.region_supply_pct(rid)
		if sup >= SUPPLY_UPGRADE_THRESHOLD:
			continue
		var on_front := active_regs.has(rid)
		var score := sup - (30 if on_front else 0)
		if score < best_score:
			best_score = score
			best_rid = rid
	if best_rid != "" and sim.nation_treasury(nid) >= CampaignSim.RAIL_UPGRADE_COST:
		sim.apply_internal(CampaignCommand.upgrade_rail(nid, best_rid))


static func _plan_redeployments(sim: CampaignSim, nid: String, team: int) -> void:
	var active_regs := _active_front_regions(sim)
	var needy := _most_needed_front_region(sim, nid, team)
	if needy == "":
		return
	for d: Dictionary in sim.divisions:
		if str(d["owner"]) != nid or bool(d["moved"]):
			continue
		var cur_reg := str(d["region"])
		if active_regs.has(cur_reg) or cur_reg == needy:
			continue
		if sim.can_redeploy_to(int(d["id"]), needy):
			sim.apply_internal(CampaignCommand.redeploy(nid, int(d["id"]), needy))
			return


static func _plan_factory_production(sim: CampaignSim, nid: String) -> void:
	var best_rid := ""
	var best_len := 1_000_000
	for r: Dictionary in sim.regions:
		if str(r["owner"]) != nid or not bool(r.get("supplied", true)):
			continue
		var facs := int(r.get("factories", 0))
		if facs <= 0:
			continue
		var q_len := (r["production_queue"] as Array).size()
		if q_len >= facs + 1:
			continue
		if q_len < best_len:
			best_len = q_len
			best_rid = str(r["id"])
	if best_rid == "":
		return
	var tmpl_idx := (
		(sim.turn + sim.divisions.size() + CampaignWorldData.NATION_ORDER.find(nid))
		% CampaignWorldData.DIVISION_TEMPLATES.size()
	)
	var tmpl := CampaignWorldData.DIVISION_TEMPLATES[tmpl_idx]
	var cost := int(CampaignWorldData.template_spec(tmpl)["cost"])
	if sim.nation_treasury(nid) < cost + QUEUE_CASH_BUFFER:
		return
	sim.apply_internal(CampaignCommand.queue_production(nid, best_rid, tmpl))


static func _plan_front_pushes(sim: CampaignSim, nid: String, team: int) -> void:
	var best_front_id := ""
	var weakest_enemy_score := 1_000_000_000
	for f: Dictionary in sim.fronts:
		if bool(f["pushed_this_turn"]):
			continue
		if CampaignDiplomacy.ceasefire_turns_left(sim, str(f["id"])) > 0:
			continue
		var atk_rid := str(f["a"]) if team == 0 else str(f["b"])
		var def_rid := str(f["b"]) if team == 0 else str(f["a"])
		var atk_reg: Dictionary = sim.regions_by_id[atk_rid]
		var def_reg: Dictionary = sim.regions_by_id[def_rid]
		if str(atk_reg["owner"]) != nid:
			continue
		if (
			CampaignDiplomacyAi.should_hold_escalation(sim)
			and str(def_reg.get("supply_hub", "")) == "capital"
		):
			continue
		var atk_str := sim.strength_in(atk_rid)
		var def_str := sim.strength_in(def_rid)
		var atk_sup := sim.region_supply_pct(atk_rid)
		var def_sup := sim.region_supply_pct(def_rid)
		if atk_str <= 0 or atk_sup < PUSH_MIN_SUPPLY:
			continue
		if atk_str + PUSH_STRENGTH_MARGIN < def_str:
			continue
		var enemy_score := def_str * def_sup
		if enemy_score < weakest_enemy_score:
			weakest_enemy_score = enemy_score
			best_front_id = str(f["id"])
	if best_front_id != "":
		sim.apply_internal(CampaignCommand.push_front(nid, best_front_id))


static func _active_front_regions(sim: CampaignSim) -> Dictionary:
	var regs: Dictionary = {}
	for f: Dictionary in sim.fronts:
		regs[str(f["a"])] = true
		regs[str(f["b"])] = true
	return regs


static func _most_needed_front_region(sim: CampaignSim, nid: String, team: int) -> String:
	var best_rid := ""
	var best_deficit := 1_000_000
	for f: Dictionary in sim.fronts:
		var my_rid := str(f["a"]) if team == 0 else str(f["b"])
		var en_rid := str(f["b"]) if team == 0 else str(f["a"])
		var my_reg: Dictionary = sim.regions_by_id[my_rid]
		if str(my_reg["owner"]) != nid:
			continue
		var diff := sim.strength_in(my_rid) - sim.strength_in(en_rid)
		if diff < best_deficit:
			best_deficit = diff
			best_rid = my_rid
	if best_rid != "":
		return best_rid
	for f: Dictionary in sim.fronts:
		var ally_rid := str(f["a"]) if team == 0 else str(f["b"])
		var en_rid := str(f["b"]) if team == 0 else str(f["a"])
		if sim.region_team(ally_rid) != team:
			continue
		var diff := sim.strength_in(ally_rid) - sim.strength_in(en_rid)
		if diff < best_deficit:
			best_deficit = diff
			best_rid = ally_rid
	return best_rid
