## Deterministic front combat, battle resolution, casualties, and region capture for CampaignSim.
class_name CampaignFronts
extends RefCounted


## Auto-resolves a front push using integer strength, rail supply %, division roles, and seeded RNG.
static func push_front(sim: CampaignSim, cmd: CampaignCommand) -> Dictionary:
	var front := sim.find_front(cmd.front_id)
	if front.is_empty():
		return {"ok": false, "reason": "unknown_front"}
	if CampaignDiplomacy.ceasefire_turns_left(sim, cmd.front_id) > 0:
		return {"ok": false, "reason": "ceasefire_active"}
	var atk_team := sim.nation_team(cmd.nation)
	if atk_team < 0 or bool(front["pushed_this_turn"]):
		return {"ok": false, "reason": "already_pushed"}
	var atk_rid := str(front["a"]) if atk_team == 0 else str(front["b"])
	var def_rid := str(front["b"]) if atk_team == 0 else str(front["a"])
	var atk_str := sim.strength_in(atk_rid)
	if atk_str <= 0:
		return {"ok": false, "reason": "no_attacking_force"}
	var def_str := maxi(25, sim.strength_in(def_rid))
	var atk_roll := sim.rng.randi_range(92, 112)
	var def_roll := sim.rng.randi_range(92, 108)
	var atk_bonus := 108 if _has_kind(sim, atk_rid, "artillery") else 100
	var def_bonus := 108 if _has_kind(sim, def_rid, "air_defense") else 100
	var atk_pow := Fx.div(
		Fx.div(atk_str * sim.region_supply_pct(atk_rid) * atk_roll, 10000) * atk_bonus, 100
	)
	var def_pow := Fx.div(
		Fx.div(def_str * sim.region_supply_pct(def_rid) * def_roll, 10000) * def_bonus, 100
	)
	var delta := clampi(Fx.div((atk_pow - Fx.div(def_pow * 72, 100)) * 28, 100), -12, 34)
	var atk_loss := 10 if delta > 0 else 16
	var def_loss := 16 if delta > 0 else 8
	return apply_outcome(sim, front, atk_team, atk_rid, def_rid, delta, atk_loss, def_loss)


## Applies a completed real-time Aegis battle outcome to the target front.
static func resolve_battle(sim: CampaignSim, cmd: CampaignCommand) -> Dictionary:
	var front := sim.find_front(cmd.front_id)
	if front.is_empty():
		return {"ok": false, "reason": "unknown_front"}
	if CampaignDiplomacy.ceasefire_turns_left(sim, cmd.front_id) > 0:
		return {"ok": false, "reason": "ceasefire_active"}
	var atk_team := sim.nation_team(cmd.nation)
	if atk_team < 0:
		return {"ok": false, "reason": "unknown_nation"}
	var atk_rid := str(front["a"]) if atk_team == 0 else str(front["b"])
	var def_rid := str(front["b"]) if atk_team == 0 else str(front["a"])
	var delta := (
		clampi(22 + Fx.div(cmd.attacker_surv_pct * 28, 100), 22, 50)
		if cmd.attacker_won
		else -clampi(10 + Fx.div(cmd.defender_surv_pct * 16, 100), 10, 26)
	)
	var atk_loss := clampi(Fx.div((100 - cmd.attacker_surv_pct) * 24, 100), 4, 24)
	var def_loss := clampi(Fx.div((100 - cmd.defender_surv_pct) * 30, 100), 4, 30)
	sim.front_ceasefires.erase(cmd.front_id)
	var out := apply_outcome(sim, front, atk_team, atk_rid, def_rid, delta, atk_loss, def_loss)
	if cmd.superweapons_used > 0:
		CampaignDiplomacy.raise_escalation(
			sim,
			cmd.superweapons_used,
			"Superweapon deployed in battle (%dx)" % cmd.superweapons_used
		)
		out["escalation"] = sim.escalation
	return out


## Moves front progress, applies casualties, handles capture at 100% / 0%, and emits events.
static func apply_outcome(
	sim: CampaignSim,
	front: Dictionary,
	atk_team: int,
	atk_rid: String,
	def_rid: String,
	delta: int,
	atk_loss: int,
	def_loss: int
) -> Dictionary:
	var next_prog := clampi(int(front["progress"]) + (delta if atk_team == 0 else -delta), 0, 100)
	front["progress"] = next_prog
	front["pushed_this_turn"] = true
	_apply_casualties(sim, atk_rid, atk_loss)
	_apply_casualties(sim, def_rid, def_loss)
	var ra: Dictionary = sim.regions_by_id[atk_rid]
	var rb: Dictionary = sim.regions_by_id[def_rid]
	var ca := ra["center_mdeg"] as Vector2i
	var cb := rb["center_mdeg"] as Vector2i
	var mid_mdeg := Vector2i(Fx.div(ca.x + cb.x, 2), Fx.div(ca.y + cb.y, 2))
	var captured := (atk_team == 0 and next_prog >= 100) or (atk_team == 1 and next_prog <= 0)
	if captured:
		var was_capital := str(rb.get("supply_hub", "")) == "capital"
		var new_owner := str(ra["owner"])
		rb["owner"] = new_owner
		rb["cut_penalty"] = 0
		CampaignProduction.clear_queue_on_capture(sim, def_rid)
		_retreat_or_disband_defenders(sim, def_rid, 1 - atk_team)
		_advance_one_division(sim, atk_rid, def_rid)
		sim.refresh_derived()
		sim.record_log("BREAKTHROUGH: %s captured %s!" % [str(ra["name"]), str(rb["name"])])
		var ev := {
			"type": "region_captured",
			"region_id": def_rid,
			"new_owner": new_owner,
			"mid_mdeg": mid_mdeg,
			"delta": delta,
		}
		sim.events.append(ev)
		if was_capital:
			CampaignDiplomacy.raise_escalation(sim, 1, "Capital captured (%s)" % str(rb["name"]))
	else:
		var a_sup := sim.region_supply_pct(atk_rid)
		var d_sup := sim.region_supply_pct(def_rid)
		sim.record_log(
			(
				"Front %s vs %s (SUP %d%%/%d%%): push %+d -> %d%%"
				% [str(ra["name"]), str(rb["name"]), a_sup, d_sup, delta, next_prog]
			)
		)
		var ev := {
			"type": "front_pushed",
			"front_id": str(front["id"]),
			"delta": delta,
			"progress": next_prog,
			"mid_mdeg": mid_mdeg,
		}
		sim.events.append(ev)
	sim.recompute_front_supply()
	return {
		"ok": true,
		"delta": delta,
		"progress": next_prog,
		"captured": captured,
		"mid_mdeg": mid_mdeg,
	}


static func _has_kind(sim: CampaignSim, region_id: String, kind: String) -> bool:
	for d: Dictionary in sim.divisions:
		if str(d["region"]) == region_id and str(d["kind"]) == kind:
			return true
	return false


static func _apply_casualties(sim: CampaignSim, region_id: String, loss: int) -> void:
	for d: Dictionary in sim.divisions:
		if str(d["region"]) == region_id:
			d["strength"] = maxi(15, int(d["strength"]) - loss)
			return


static func _retreat_or_disband_defenders(
	sim: CampaignSim, region_id: String, defender_team: int
) -> void:
	var fallback := _adjacent_friendly_region(sim, region_id, defender_team)
	var kept: Array[Dictionary] = []
	for d: Dictionary in sim.divisions:
		if str(d["region"]) != region_id or sim.nation_team(str(d["owner"])) != defender_team:
			kept.append(d)
			continue
		var rem := int(d["strength"]) - 25
		if fallback != "" and rem >= 15:
			d["region"] = fallback
			d["strength"] = rem
			d["moved"] = true
			kept.append(d)
	sim.divisions = kept


static func _advance_one_division(sim: CampaignSim, from_rid: String, to_rid: String) -> void:
	for d: Dictionary in sim.divisions:
		if str(d["region"]) == from_rid:
			d["region"] = to_rid
			d["moved"] = true
			return


static func _adjacent_friendly_region(sim: CampaignSim, region_id: String, team: int) -> String:
	for pair: Array in sim.region_links:
		var a := str(pair[0])
		var b := str(pair[1])
		if a == region_id and sim.region_team(b) == team:
			return b
		if b == region_id and sim.region_team(a) == team:
			return a
	return ""
