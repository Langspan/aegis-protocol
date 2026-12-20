## Deterministic AI diplomacy planner: courts neutrals, forms alliances, requests allied
## reinforcements, and actively de-escalates when approaching Level 5 (Nuclear Threshold).
class_name CampaignDiplomacyAi
extends RefCounted

const AI_COURT_CASH_BUFFER := 160
const AI_ALLY_CASH_BUFFER := 110
const AI_REINFORCE_CASH_BUFFER := 150
const AI_DEESCALATE_THRESHOLD := 4


## Runs deterministic diplomatic actions for AI nations each turn.
static func run_ai_diplomacy(sim: CampaignSim) -> void:
	if sim.winner_team != -1:
		return
	_plan_nuclear_deescalation(sim)
	for nid: String in CampaignWorldData.NATION_ORDER:
		if nid == sim.player_nation or not sim.nations.has(nid):
			continue
		_plan_neutral_courting(sim, nid)
		_plan_allied_reinforcements(sim, nid)


## True when an AI nation should avoid an escalating strike or capital push near Level 5.
static func should_hold_escalation(sim: CampaignSim) -> bool:
	return sim.escalation >= AI_DEESCALATE_THRESHOLD or sim.deescalated_this_turn


static func _plan_nuclear_deescalation(sim: CampaignSim) -> void:
	if sim.escalation < AI_DEESCALATE_THRESHOLD:
		return
	var leaders: Array[String] = ["russia", "china", "usa", "poland"]
	for nid: String in leaders:
		if nid == sim.player_nation or not sim.nations.has(nid):
			continue
		if sim.deescalated_this_turn:
			break
		var n: Dictionary = sim.nations[nid]
		if int(n.get("influence", 0)) >= CampaignDiplomacy.DEESCALATE_COST_INF:
			var res := sim.apply_internal(CampaignCommand.deescalate(nid))
			if bool(res.get("ok", false)):
				return
	if sim.escalation >= AI_DEESCALATE_THRESHOLD:
		_try_emergency_ceasefire(sim)


static func _try_emergency_ceasefire(sim: CampaignSim) -> void:
	for nid: String in ["russia", "china", "iran"]:
		if nid == sim.player_nation or not sim.nations.has(nid):
			continue
		var n: Dictionary = sim.nations[nid]
		if int(n.get("influence", 0)) < CampaignDiplomacy.CEASEFIRE_COST_INF:
			continue
		var best_fid := ""
		var best_prog := -1
		for f: Dictionary in sim.fronts:
			var fid := str(f["id"])
			if CampaignDiplomacy.ceasefire_turns_left(sim, fid) > 0:
				continue
			var def_reg: Dictionary = sim.regions_by_id[str(f["b"])]
			if str(def_reg["owner"]) != nid:
				continue
			if int(f["progress"]) > best_prog:
				best_prog = int(f["progress"])
				best_fid = fid
		if best_fid != "":
			sim.apply_internal(CampaignCommand.offer_ceasefire(nid, best_fid))
			return


static func _plan_neutral_courting(sim: CampaignSim, nid: String) -> void:
	if nid != "russia" and nid != "china" and nid != "poland":
		return
	var n: Dictionary = sim.nations[nid]
	var cash := int(n["treasury"])
	var inf := int(n.get("influence", 0))
	var best_target := ""
	var best_score := -1000
	for neutral_id: String in CampaignWorldData.NEUTRAL_NATION_ORDER:
		if not sim.nations.has(neutral_id) or sim.nation_team(neutral_id) != -1:
			continue
		var eval := CampaignDiplomacyActions.evaluate_alliance_offer(sim, nid, neutral_id)
		if (
			bool(eval["accepted"])
			and cash >= CampaignDiplomacy.ALLIANCE_COST_CASH + AI_ALLY_CASH_BUFFER
			and inf >= CampaignDiplomacy.ALLIANCE_COST_INF
		):
			sim.apply_internal(CampaignCommand.offer_alliance(nid, neutral_id))
			return
		var key := CampaignDiplomacy.sanction_key(nid, neutral_id)
		if bool(sim.diplo_used_pairs.get(key, false)):
			continue
		var score := int(eval["score"])
		if score > best_score:
			best_score = score
			best_target = neutral_id
	if (
		best_target != ""
		and cash >= CampaignDiplomacy.IMPROVE_COST_CASH + AI_COURT_CASH_BUFFER
		and inf >= CampaignDiplomacy.IMPROVE_COST_INF + 10
	):
		sim.apply_internal(CampaignCommand.improve_relations(nid, best_target))


static func _plan_allied_reinforcements(sim: CampaignSim, nid: String) -> void:
	if nid != "russia" and nid != "china":
		return
	var n: Dictionary = sim.nations[nid]
	var team := sim.nation_team(nid)
	if (
		int(n["treasury"]) < CampaignDiplomacy.REINFORCE_COST_CASH + AI_REINFORCE_CASH_BUFFER
		or int(n.get("influence", 0)) < CampaignDiplomacy.REINFORCE_COST_INF
	):
		return
	for ally_id: String in CampaignWorldData.NEUTRAL_NATION_ORDER:
		if not sim.nations.has(ally_id) or sim.nation_team(ally_id) != team:
			continue
		if int(sim.reinforce_cooldowns.get(ally_id, 0)) > 0:
			continue
		var reg := CampaignDiplomacyActions.best_reinforcement_region(sim, ally_id, team)
		if reg != "":
			sim.apply_internal(CampaignCommand.request_reinforcements(nid, ally_id, reg))
			return
