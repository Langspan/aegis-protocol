## Deterministic diplomatic command handlers and offer evaluators for CampaignSim.
## Handles improve relations, alliance offers, bilateral sanctions, allied reinforcements,
## front ceasefires, and hot-line de-escalation.
class_name CampaignDiplomacyActions
extends RefCounted


## Dispatches a diplomatic CampaignCommand and returns its deterministic result dictionary.
static func apply(sim: CampaignSim, cmd: CampaignCommand) -> Dictionary:
	var res := {"ok": false, "reason": "not_diplomacy_command"}
	match cmd.kind:
		CampaignCommand.Kind.IMPROVE_RELATIONS:
			res = improve_relations(sim, cmd)
		CampaignCommand.Kind.OFFER_ALLIANCE:
			res = offer_alliance(sim, cmd)
		CampaignCommand.Kind.SANCTION_NATION:
			res = sanction_nation(sim, cmd)
		CampaignCommand.Kind.REQUEST_REINFORCEMENTS:
			res = request_reinforcements(sim, cmd)
		CampaignCommand.Kind.OFFER_CEASEFIRE:
			res = offer_ceasefire(sim, cmd)
		CampaignCommand.Kind.DEESCALATE:
			res = deescalate(sim, cmd)
	return res


## Deterministic evaluation of an alliance offer from actor to a neutral target nation.
static func evaluate_alliance_offer(sim: CampaignSim, actor: String, target: String) -> Dictionary:
	var actor_team := sim.nation_team(actor)
	if actor_team < 0 or not sim.nations.has(target) or sim.nation_team(target) != -1:
		return {
			"accepted": false,
			"score": 0,
			"threshold": CampaignDiplomacy.ALLIANCE_THRESHOLD,
			"rel": 0,
		}
	var rel := CampaignDiplomacy.get_relation(sim, actor, target)
	var momentum := CampaignDiplomacy.coalition_front_momentum(sim, actor_team)
	var rival_lead := "russia" if actor_team == 0 else "usa"
	var cash_diff := sim.nation_treasury(actor) - sim.nation_treasury(rival_lead)
	var econ := clampi(Fx.div(cash_diff, 35), -10, 15)
	var rival_rel := CampaignDiplomacy.get_relation(sim, rival_lead, target)
	var rival_pull := maxi(0, Fx.div(rival_rel, 3))
	var score := rel + momentum + econ - rival_pull
	var accepted := (
		rel >= CampaignDiplomacy.ALLIANCE_MIN_REL and score >= CampaignDiplomacy.ALLIANCE_THRESHOLD
	)
	return {
		"accepted": accepted,
		"score": score,
		"threshold": CampaignDiplomacy.ALLIANCE_THRESHOLD,
		"rel": rel,
		"momentum": momentum,
		"econ": econ,
		"rival_pull": rival_pull,
	}


## Deterministic evaluation of a local ceasefire offer on front_id from actor.
static func evaluate_ceasefire_offer(
	sim: CampaignSim, actor: String, front_id: String
) -> Dictionary:
	var front := sim.find_front(front_id)
	var actor_team := sim.nation_team(actor)
	if front.is_empty() or actor_team < 0:
		return {"accepted": false, "score": 0, "threshold": CampaignDiplomacy.CEASEFIRE_THRESHOLD}
	var atk_rid := str(front["a"]) if actor_team == 0 else str(front["b"])
	var def_rid := str(front["b"]) if actor_team == 0 else str(front["a"])
	var prog := int(front["progress"])
	var front_pressure := (prog - 50) if actor_team == 0 else (50 - prog)
	var str_adv := Fx.div((sim.strength_in(atk_rid) - sim.strength_in(def_rid)) * 2, 5)
	var esc_pressure := maxi(0, sim.escalation - 2) * 18
	var atk_own := str((sim.regions_by_id[atk_rid] as Dictionary)["owner"])
	var def_own := str((sim.regions_by_id[def_rid] as Dictionary)["owner"])
	var rel_bonus := maxi(0, CampaignDiplomacy.get_relation(sim, atk_own, def_own) + 85)
	var score := front_pressure + str_adv + esc_pressure + rel_bonus
	return {
		"accepted": score >= CampaignDiplomacy.CEASEFIRE_THRESHOLD,
		"score": score,
		"threshold": CampaignDiplomacy.CEASEFIRE_THRESHOLD,
	}


## Executes IMPROVE_RELATIONS: spends cash & influence to raise bilateral relations.
static func improve_relations(sim: CampaignSim, cmd: CampaignCommand) -> Dictionary:
	var actor := cmd.nation
	var target := cmd.target_nation
	if not sim.nations.has(actor) or not sim.nations.has(target) or actor == target:
		return {"ok": false, "reason": "invalid_target"}
	var used_key := CampaignDiplomacy.sanction_key(actor, target)
	if bool(sim.diplo_used_pairs.get(used_key, false)):
		return {"ok": false, "reason": "already_courted_this_turn"}
	var n_actor: Dictionary = sim.nations[actor]
	if (
		int(n_actor["treasury"]) < CampaignDiplomacy.IMPROVE_COST_CASH
		or int(n_actor.get("influence", 0)) < CampaignDiplomacy.IMPROVE_COST_INF
	):
		return {"ok": false, "reason": "insufficient_resources"}
	n_actor["treasury"] = int(n_actor["treasury"]) - CampaignDiplomacy.IMPROVE_COST_CASH
	n_actor["influence"] = int(n_actor["influence"]) - CampaignDiplomacy.IMPROVE_COST_INF
	sim.diplo_used_pairs[used_key] = true
	var new_rel := CampaignDiplomacy.adjust_relation(
		sim, actor, target, CampaignDiplomacy.IMPROVE_DELTA
	)
	var actor_team := sim.nation_team(actor)
	if actor_team >= 0 and sim.nation_team(target) == -1:
		for ally_id: String in CampaignWorldData.ALL_NATION_ORDER:
			if ally_id != actor and sim.nation_team(ally_id) == actor_team:
				CampaignDiplomacy.adjust_relation(
					sim, ally_id, target, CampaignDiplomacy.IMPROVE_COALITION_SPILL
				)
	var st_lbl := CampaignDiplomacy.relation_state_label(CampaignDiplomacy.relation_state(new_rel))
	CampaignDiplomacy.record_diplo_log(
		sim,
		(
			"%s improved relations with %s -> %+d (%s)."
			% [
				str(n_actor["name"]),
				str((sim.nations[target] as Dictionary)["name"]),
				new_rel,
				st_lbl
			]
		)
	)
	sim.events.append(
		{"type": "relations_improved", "actor": actor, "target": target, "relation": new_rel}
	)
	return {
		"ok": true,
		"target": target,
		"relation": new_rel,
		"state": CampaignDiplomacy.relation_state(new_rel),
	}


## Executes OFFER_ALLIANCE: courts a neutral nation into the actor's coalition.
static func offer_alliance(sim: CampaignSim, cmd: CampaignCommand) -> Dictionary:
	var actor := cmd.nation
	var target := cmd.target_nation
	var actor_team := sim.nation_team(actor)
	if actor_team < 0 or not sim.nations.has(target) or sim.nation_team(target) != -1:
		return {"ok": false, "reason": "invalid_target"}
	var n_actor: Dictionary = sim.nations[actor]
	if (
		int(n_actor["treasury"]) < CampaignDiplomacy.ALLIANCE_COST_CASH
		or int(n_actor.get("influence", 0)) < CampaignDiplomacy.ALLIANCE_COST_INF
	):
		return {"ok": false, "reason": "insufficient_resources"}
	var eval := evaluate_alliance_offer(sim, actor, target)
	n_actor["treasury"] = int(n_actor["treasury"]) - CampaignDiplomacy.ALLIANCE_COST_CASH
	n_actor["influence"] = int(n_actor["influence"]) - CampaignDiplomacy.ALLIANCE_COST_INF
	var a_name := str(n_actor["name"])
	var t_name := str((sim.nations[target] as Dictionary)["name"])
	if bool(eval["accepted"]):
		join_coalition(sim, target, actor_team, a_name)
		return {"ok": true, "accepted": true, "target": target, "team": actor_team}
	CampaignDiplomacy.adjust_relation(sim, actor, target, 5)
	CampaignDiplomacy.record_diplo_log(
		sim,
		(
			"%s declined %s alliance (score %d/%d; +5 goodwill)."
			% [t_name, a_name, int(eval["score"]), int(eval["threshold"])]
		)
	)
	sim.events.append(
		{"type": "alliance_declined", "actor": actor, "target": target, "score": int(eval["score"])}
	)
	return {"ok": true, "accepted": false, "target": target, "score": int(eval["score"])}


## Transitions a neutral nation into target_team (0 = Blue, 1 = Red) and updates coalition ties.
static func join_coalition(
	sim: CampaignSim, target: String, target_team: int, sponsor_name: String = ""
) -> void:
	if not sim.nations.has(target) or target_team < 0 or target_team > 1:
		return
	var n_target: Dictionary = sim.nations[target]
	n_target["team"] = target_team
	if str(n_target.get("battle_faction", "")) == "":
		n_target["battle_faction"] = "usa" if target_team == 0 else "russia"
	for other: String in CampaignWorldData.ALL_NATION_ORDER:
		if other == target or not sim.nations.has(other):
			continue
		var ot := sim.nation_team(other)
		var pk := CampaignDiplomacy.pair_key(target, other)
		if ot == target_team:
			sim.relations[pk] = maxi(CampaignDiplomacy.get_relation(sim, target, other), 75)
			sim.nation_sanctions.erase(CampaignDiplomacy.sanction_key(other, target))
			sim.nation_sanctions.erase(CampaignDiplomacy.sanction_key(target, other))
		elif ot == 1 - target_team:
			sim.relations[pk] = mini(CampaignDiplomacy.get_relation(sim, target, other), -70)
	CampaignEconomy.recompute_all(sim)
	var team_lbl := "Blue" if target_team == 0 else "Red"
	var via := " via %s" % sponsor_name if sponsor_name != "" else ""
	CampaignDiplomacy.record_diplo_log(
		sim, "ALLIANCE: %s joined %s coalition%s!" % [str(n_target["name"]), team_lbl, via]
	)
	sim.events.append({"type": "alliance_formed", "target": target, "team": target_team})


## Executes SANCTION_NATION: imposes or lifts bilateral sanctions tied into CampaignEconomy.
static func sanction_nation(sim: CampaignSim, cmd: CampaignCommand) -> Dictionary:
	var actor := cmd.nation
	var target := cmd.target_nation
	if not sim.nations.has(actor) or not sim.nations.has(target) or actor == target:
		return {"ok": false, "reason": "invalid_target"}
	var actor_team := sim.nation_team(actor)
	if actor_team >= 0 and sim.nation_team(target) == actor_team:
		return {"ok": false, "reason": "cannot_sanction_ally"}
	var key := CampaignDiplomacy.sanction_key(actor, target)
	if bool(sim.nation_sanctions.get(key, false)) == cmd.sanctions_active:
		return {"ok": false, "reason": "unchanged"}
	var n_actor: Dictionary = sim.nations[actor]
	if cmd.sanctions_active:
		if int(n_actor.get("influence", 0)) < CampaignDiplomacy.SANCTION_COST_INF:
			return {"ok": false, "reason": "insufficient_influence"}
		n_actor["influence"] = int(n_actor["influence"]) - CampaignDiplomacy.SANCTION_COST_INF
		sim.nation_sanctions[key] = true
		CampaignDiplomacy.adjust_relation(sim, actor, target, CampaignDiplomacy.SANCTION_REL_DELTA)
	else:
		sim.nation_sanctions.erase(key)
		CampaignDiplomacy.adjust_relation(
			sim, actor, target, CampaignDiplomacy.LIFT_SANCTION_REL_DELTA
		)
	CampaignEconomy.recompute_all(sim)
	var verb := "imposed sanctions on" if cmd.sanctions_active else "lifted sanctions from"
	CampaignDiplomacy.record_diplo_log(
		sim,
		"%s %s %s." % [str(n_actor["name"]), verb, str((sim.nations[target] as Dictionary)["name"])]
	)
	var ev := {
		"type": "nation_sanctions_changed",
		"actor": actor,
		"target": target,
		"active": cmd.sanctions_active,
	}
	sim.events.append(ev)
	return {"ok": true, "target": target, "active": cmd.sanctions_active}


## Executes REQUEST_REINFORCEMENTS: an allied nation deploys a division to a friendly front region.
static func request_reinforcements(sim: CampaignSim, cmd: CampaignCommand) -> Dictionary:
	var actor := cmd.nation
	var ally := cmd.target_nation
	var actor_team := sim.nation_team(actor)
	var valid_ally := (
		actor_team >= 0
		and sim.nations.has(ally)
		and actor != ally
		and sim.nation_team(ally) == actor_team
		and CampaignDiplomacy.pair_state(sim, actor, ally) == "allied"
		and int(sim.reinforce_cooldowns.get(ally, 0)) <= 0
	)
	if not valid_ally:
		return {"ok": false, "reason": "cannot_request_reinforcements"}
	var n_actor: Dictionary = sim.nations[actor]
	if (
		int(n_actor["treasury"]) < CampaignDiplomacy.REINFORCE_COST_CASH
		or int(n_actor.get("influence", 0)) < CampaignDiplomacy.REINFORCE_COST_INF
	):
		return {"ok": false, "reason": "insufficient_resources"}
	var target_rid := cmd.region_id
	if (
		target_rid == ""
		or not sim.regions_by_id.has(target_rid)
		or sim.region_team(target_rid) != actor_team
	):
		target_rid = best_reinforcement_region(sim, ally, actor_team)
	if target_rid == "":
		return {"ok": false, "reason": "no_friendly_region"}
	n_actor["treasury"] = int(n_actor["treasury"]) - CampaignDiplomacy.REINFORCE_COST_CASH
	n_actor["influence"] = int(n_actor["influence"]) - CampaignDiplomacy.REINFORCE_COST_INF
	sim.reinforce_cooldowns[ally] = CampaignDiplomacy.REINFORCE_COOLDOWN
	var kind := CampaignWorldData.reinforce_kind_for(ally)
	var spec := CampaignWorldData.template_spec(kind)
	sim.next_division_id += 1
	var div_id := sim.next_division_id
	var div_name := (
		"%s %dth Allied %s" % [ally.left(2).to_upper(), div_id % 90 + 1, str(spec["name"])]
	)
	var div_entry := {
		"id": div_id,
		"name": div_name,
		"owner": ally,
		"region": target_rid,
		"kind": kind,
		"strength": CampaignDiplomacy.REINFORCE_STRENGTH,
		"max_strength": 100,
		"moved": false,
	}
	sim.divisions.append(div_entry)
	sim.recompute_front_supply()
	var msg := (
		"REINFORCEMENTS: %s sent %s to %s!"
		% [
			str((sim.nations[ally] as Dictionary)["name"]),
			div_name,
			str((sim.regions_by_id[target_rid] as Dictionary)["name"]),
		]
	)
	CampaignDiplomacy.record_diplo_log(sim, msg)
	var ev := {
		"type": "reinforcements_arrived",
		"ally": ally,
		"division_id": div_id,
		"region_id": target_rid,
		"kind": kind,
	}
	sim.events.append(ev)
	return {"ok": true, "division_id": div_id, "region_id": target_rid, "ally": ally}


## Executes OFFER_CEASEFIRE: negotiates a 2-turn truce on one front and steps escalation down.
static func offer_ceasefire(sim: CampaignSim, cmd: CampaignCommand) -> Dictionary:
	var actor := cmd.nation
	var fid := cmd.front_id
	var front := sim.find_front(fid)
	if front.is_empty() or sim.nation_team(actor) < 0:
		return {"ok": false, "reason": "unknown_front"}
	if CampaignDiplomacy.ceasefire_turns_left(sim, fid) > 0:
		return {"ok": false, "reason": "ceasefire_already_active"}
	var n_actor: Dictionary = sim.nations[actor]
	if int(n_actor.get("influence", 0)) < CampaignDiplomacy.CEASEFIRE_COST_INF:
		return {"ok": false, "reason": "insufficient_influence"}
	var eval := evaluate_ceasefire_offer(sim, actor, fid)
	n_actor["influence"] = int(n_actor["influence"]) - CampaignDiplomacy.CEASEFIRE_COST_INF
	var ra: Dictionary = sim.regions_by_id[str(front["a"])]
	var rb: Dictionary = sim.regions_by_id[str(front["b"])]
	if bool(eval["accepted"]):
		sim.front_ceasefires[fid] = CampaignDiplomacy.CEASEFIRE_TURNS
		front["ceasefire_turns"] = CampaignDiplomacy.CEASEFIRE_TURNS
		CampaignDiplomacy.adjust_relation(
			sim, str(ra["owner"]), str(rb["owner"]), CampaignDiplomacy.CEASEFIRE_REL_DELTA
		)
		CampaignDiplomacy.record_diplo_log(
			sim,
			(
				"CEASEFIRE: %d-turn truce on %s vs %s!"
				% [CampaignDiplomacy.CEASEFIRE_TURNS, str(ra["name"]), str(rb["name"])]
			)
		)
		if sim.escalation > 1:
			CampaignDiplomacy.lower_escalation(
				sim, 1, "Ceasefire on %s front" % str(ra["short_name"])
			)
		sim.events.append(
			{
				"type": "ceasefire_agreed",
				"front_id": fid,
				"turns": CampaignDiplomacy.CEASEFIRE_TURNS
			}
		)
		return {
			"ok": true,
			"accepted": true,
			"front_id": fid,
			"turns": CampaignDiplomacy.CEASEFIRE_TURNS,
		}
	CampaignDiplomacy.record_diplo_log(
		sim,
		(
			"Ceasefire rejected on %s vs %s (score %d/%d)."
			% [str(ra["name"]), str(rb["name"]), int(eval["score"]), int(eval["threshold"])]
		)
	)
	sim.events.append({"type": "ceasefire_rejected", "front_id": fid})
	return {"ok": true, "accepted": false, "front_id": fid, "score": int(eval["score"])}


## Executes DEESCALATE: spends diplomatic influence on the crisis hot-line to lower escalation.
static func deescalate(sim: CampaignSim, cmd: CampaignCommand) -> Dictionary:
	var actor := cmd.nation
	if sim.nation_team(actor) < 0 or sim.deescalated_this_turn or sim.escalation <= 0:
		return {"ok": false, "reason": "cannot_deescalate"}
	var n_actor: Dictionary = sim.nations[actor]
	if int(n_actor.get("influence", 0)) < CampaignDiplomacy.DEESCALATE_COST_INF:
		return {"ok": false, "reason": "insufficient_influence"}
	n_actor["influence"] = int(n_actor["influence"]) - CampaignDiplomacy.DEESCALATE_COST_INF
	sim.deescalated_this_turn = true
	CampaignDiplomacy.adjust_relation(sim, "usa", "russia", CampaignDiplomacy.DEESCALATE_REL_DELTA)
	var next_lvl := CampaignDiplomacy.lower_escalation(
		sim, 1, "%s diplomatic hot-line" % str(n_actor["name"])
	)
	return {"ok": true, "escalation": next_lvl}


## Picks the best friendly front-line region for ally_nation to reinforce.
static func best_reinforcement_region(sim: CampaignSim, ally_nation: String, team: int) -> String:
	var pref := CampaignWorldData.reinforce_region_for(ally_nation, team)
	if pref != "" and sim.regions_by_id.has(pref) and sim.region_team(pref) == team:
		return pref
	for f: Dictionary in sim.fronts:
		var rid := str(f["a"]) if team == 0 else str(f["b"])
		if sim.region_team(rid) == team:
			return rid
	for r: Dictionary in sim.regions:
		var rid := str(r["id"])
		if sim.region_team(rid) == team:
			return rid
	return ""
