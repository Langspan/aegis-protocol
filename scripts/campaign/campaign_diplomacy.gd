## Deterministic diplomacy state, pair relations (-100..100), sanctions/ceasefire queries,
## escalation ladder (0..5), serialization helpers, and end-of-turn drift for CampaignSim.
class_name CampaignDiplomacy
extends RefCounted

const REL_MIN := -100
const REL_MAX := 100
const STATE_ALLIED_MIN := 60
const STATE_FRIENDLY_MIN := 25
const STATE_NEUTRAL_MIN := -24
const STATE_HOSTILE_MIN := -59

const ESC_MIN := 0
const ESC_MAX := 5
const ESC_START := 2
const ESCALATION_LABELS: Array[String] = [
	"Pressure",
	"Proxy Conflict",
	"Limited War",
	"Regional War",
	"Total War",
	"Nuclear Threshold",
]
const ESCALATION_TRIGGERS_TEXT := (
	"Raises: +1 Superweapon in battle · +1 Capital captured"
	+ " · +1 Homeland strike · Lv 5 = Mutual Loss"
)

const IMPROVE_COST_CASH := 100
const IMPROVE_COST_INF := 15
const IMPROVE_DELTA := 25
const IMPROVE_COALITION_SPILL := 15
const ALLIANCE_COST_CASH := 150
const ALLIANCE_COST_INF := 25
const ALLIANCE_THRESHOLD := 60
const ALLIANCE_MIN_REL := 35
const SANCTION_COST_INF := 10
const SANCTION_REL_DELTA := -20
const LIFT_SANCTION_REL_DELTA := 10
const REINFORCE_COST_CASH := 100
const REINFORCE_COST_INF := 25
const REINFORCE_COOLDOWN := 3
const REINFORCE_STRENGTH := 85
const CEASEFIRE_COST_INF := 20
const CEASEFIRE_TURNS := 2
const CEASEFIRE_REL_DELTA := 8
const CEASEFIRE_THRESHOLD := 10
const DEESCALATE_COST_INF := 20
const DEESCALATE_REL_DELTA := 10
const MAX_INFLUENCE := 100
const MAX_DIPLO_LOG := 24


## Returns the canonical sorted pair key for two nation IDs.
static func pair_key(a: String, b: String) -> String:
	return "%s__%s" % [a, b] if a < b else "%s__%s" % [b, a]


## Returns the canonical directed key "actor->target".
static func sanction_key(actor: String, target: String) -> String:
	return "%s->%s" % [actor, target]


## Initializes default relations, escalation level 2 (Limited War), and empty diplomatic maps.
static func init_state(sim: CampaignSim) -> void:
	sim.escalation = ESC_START
	sim.deescalated_this_turn = false
	sim.relations.clear()
	sim.nation_sanctions.clear()
	sim.front_ceasefires.clear()
	sim.reinforce_cooldowns.clear()
	sim.diplo_used_pairs.clear()
	sim.diplomacy_log.clear()
	var ids := CampaignWorldData.ALL_NATION_ORDER
	for i: int in ids.size():
		for j: int in range(i + 1, ids.size()):
			var a := ids[i]
			var b := ids[j]
			sim.relations[pair_key(a, b)] = _initial_relation(sim, a, b)


## Returns the integer relation score (-100..100) between nation a and nation b.
static func get_relation(sim: CampaignSim, a: String, b: String) -> int:
	if a == b:
		return REL_MAX
	return int(sim.relations.get(pair_key(a, b), 0))


## Adjusts the relation score for pair (a, b) by delta (clamped -100..100) and returns it.
static func adjust_relation(sim: CampaignSim, a: String, b: String, delta: int) -> int:
	if a == b:
		return REL_MAX
	var clamped := clampi(get_relation(sim, a, b) + delta, REL_MIN, REL_MAX)
	sim.relations[pair_key(a, b)] = clamped
	return clamped


## Maps an integer relation score (-100..100) to allied, friendly, neutral, hostile, or at_war.
static func relation_state(score: int) -> String:
	if score >= STATE_ALLIED_MIN:
		return "allied"
	if score >= STATE_FRIENDLY_MIN:
		return "friendly"
	if score >= STATE_NEUTRAL_MIN:
		return "neutral"
	if score >= STATE_HOSTILE_MIN:
		return "hostile"
	return "at_war"


## Returns the player-readable label for a diplomatic state ID.
static func relation_state_label(state: String) -> String:
	match state:
		"allied":
			return "Allied"
		"friendly":
			return "Friendly"
		"neutral":
			return "Neutral"
		"hostile":
			return "Hostile"
		"at_war":
			return "At War"
		_:
			return "Neutral"


## Returns the relation state ID between nation a and nation b.
static func pair_state(sim: CampaignSim, a: String, b: String) -> String:
	return relation_state(get_relation(sim, a, b))


## Returns the label for an escalation level (0..5).
static func escalation_label(level: int) -> String:
	return ESCALATION_LABELS[clampi(level, ESC_MIN, ESC_MAX)]


## True when any nation has active bilateral sanctions against target_nation.
static func is_nation_sanctioned(sim: CampaignSim, target_nation: String) -> bool:
	var suffix := "->" + target_nation
	for key: String in sim.nation_sanctions.keys():
		if bool(sim.nation_sanctions[key]) and key.ends_with(suffix):
			return true
	return false


## True when actor_nation is imposing bilateral sanctions on any target.
static func is_imposing_nation_sanctions(sim: CampaignSim, actor_nation: String) -> bool:
	var prefix := actor_nation + "->"
	for key: String in sim.nation_sanctions.keys():
		if bool(sim.nation_sanctions[key]) and key.begins_with(prefix):
			return true
	return false


## Returns remaining ceasefire turns on front_id (0 if fighting is active).
static func ceasefire_turns_left(sim: CampaignSim, front_id: String) -> int:
	return maxi(0, int(sim.front_ceasefires.get(front_id, 0)))


## Computes integer war-momentum score (-25..25) for team based on regions held and front progress.
static func coalition_front_momentum(sim: CampaignSim, team: int) -> int:
	var my_regs := 0
	var en_regs := 0
	for r: Dictionary in sim.regions:
		var rt := sim.region_team(str(r["id"]))
		if rt == team:
			my_regs += 1
		elif rt == 1 - team:
			en_regs += 1
	var prog_delta_sum := 0
	for f: Dictionary in sim.fronts:
		var prog := int(f["progress"])
		prog_delta_sum += (prog - 50) if team == 0 else (50 - prog)
	var avg_prog := Fx.div(prog_delta_sum, maxi(1, sim.fronts.size()))
	return clampi((my_regs - en_regs) * 6 + avg_prog, -25, 25)


## Raises global escalation by amount; hitting level 5 triggers shared nuclear defeat.
static func raise_escalation(sim: CampaignSim, amount: int, reason: String) -> int:
	if amount <= 0 or sim.winner_team != -1:
		return sim.escalation
	var before := sim.escalation
	sim.escalation = clampi(before + amount, ESC_MIN, ESC_MAX)
	if sim.escalation == before:
		return sim.escalation
	var lbl := escalation_label(sim.escalation)
	record_diplo_log(sim, "ESCALATION Lv %d/5 (%s): %s" % [sim.escalation, lbl, reason])
	(
		sim
		. events
		. append(
			{
				"type": "escalation_changed",
				"level": sim.escalation,
				"delta": sim.escalation - before,
				"reason": reason,
			}
		)
	)
	if sim.escalation >= ESC_MAX:
		sim.winner_team = CampaignSim.OUTCOME_SHARED_LOSS
		record_diplo_log(sim, "NUCLEAR THRESHOLD (Lv 5): Both nuclear powers lose — mutual defeat!")
		sim.events.append({"type": "nuclear_defeat", "level": ESC_MAX, "reason": reason})
	return sim.escalation


## Lowers global escalation by amount (clamped >= 0) and logs the crisis de-escalation.
static func lower_escalation(sim: CampaignSim, amount: int, reason: String) -> int:
	if amount <= 0 or sim.winner_team != -1:
		return sim.escalation
	var before := sim.escalation
	sim.escalation = clampi(before - amount, ESC_MIN, ESC_MAX)
	if sim.escalation == before:
		return sim.escalation
	var lbl := escalation_label(sim.escalation)
	record_diplo_log(sim, "DE-ESCALATION Lv %d/5 (%s): %s" % [sim.escalation, lbl, reason])
	(
		sim
		. events
		. append(
			{
				"type": "escalation_changed",
				"level": sim.escalation,
				"delta": sim.escalation - before,
				"reason": reason,
			}
		)
	)
	return sim.escalation


## Advances influence regeneration, cooldowns, ceasefires, and neutral nation momentum drift.
static func advance_turn(sim: CampaignSim) -> void:
	var blue_mom := coalition_front_momentum(sim, 0)
	var red_mom := coalition_front_momentum(sim, 1)
	for nid: String in CampaignWorldData.ALL_NATION_ORDER:
		if not sim.nations.has(nid):
			continue
		var n: Dictionary = sim.nations[nid]
		var regen := int(n.get("influence_regen", 12))
		var team := int(n["team"])
		if team == 0 and blue_mom > red_mom:
			regen += 3
		elif team == 1 and red_mom > blue_mom:
			regen += 3
		n["influence"] = mini(MAX_INFLUENCE, int(n.get("influence", 40)) + regen)
	sim.diplo_used_pairs.clear()
	sim.deescalated_this_turn = false
	var next_cd: Dictionary = {}
	for ally_id: String in sim.reinforce_cooldowns.keys():
		var rem := int(sim.reinforce_cooldowns[ally_id]) - 1
		if rem > 0:
			next_cd[ally_id] = rem
	sim.reinforce_cooldowns = next_cd
	var next_cf: Dictionary = {}
	for fid: String in sim.front_ceasefires.keys():
		var rem := int(sim.front_ceasefires[fid]) - 1
		if rem > 0 and not sim.find_front(fid).is_empty():
			next_cf[fid] = rem
	sim.front_ceasefires = next_cf
	_apply_neutral_momentum_drift(sim, blue_mom, red_mom)


## Appends deterministic diplomacy state fields into CampaignSim.state_hash() parts.
static func append_hash(sim: CampaignSim, parts: Array) -> void:
	parts.append_array([sim.escalation, 1 if sim.deescalated_this_turn else 0])
	for rk: String in _sorted_keys(sim.relations):
		parts.append_array([rk, int(sim.relations[rk])])
	for sk: String in _sorted_keys(sim.nation_sanctions):
		if bool(sim.nation_sanctions[sk]):
			parts.append(sk)
	for cfk: String in _sorted_keys(sim.front_ceasefires):
		parts.append_array([cfk, int(sim.front_ceasefires[cfk])])
	for cdk: String in _sorted_keys(sim.reinforce_cooldowns):
		parts.append_array([cdk, int(sim.reinforce_cooldowns[cdk])])
	for uk: String in _sorted_keys(sim.diplo_used_pairs):
		if bool(sim.diplo_used_pairs[uk]):
			parts.append(uk)


## Writes deterministic diplomacy fields into a campaign save dictionary.
static func serialize_into(sim: CampaignSim, out: Dictionary) -> void:
	var rel_out: Dictionary = {}
	for rk: String in _sorted_keys(sim.relations):
		rel_out[rk] = int(sim.relations[rk])
	var ns_out: Dictionary = {}
	for sk: String in _sorted_keys(sim.nation_sanctions):
		if bool(sim.nation_sanctions[sk]):
			ns_out[sk] = true
	var cf_out: Dictionary = {}
	for cfk: String in _sorted_keys(sim.front_ceasefires):
		cf_out[cfk] = int(sim.front_ceasefires[cfk])
	var cd_out: Dictionary = {}
	for cdk: String in _sorted_keys(sim.reinforce_cooldowns):
		cd_out[cdk] = int(sim.reinforce_cooldowns[cdk])
	var u_out: Dictionary = {}
	for uk: String in _sorted_keys(sim.diplo_used_pairs):
		if bool(sim.diplo_used_pairs[uk]):
			u_out[uk] = true
	out["escalation"] = sim.escalation
	out["deescalated_this_turn"] = sim.deescalated_this_turn
	out["relations"] = rel_out
	out["nation_sanctions"] = ns_out
	out["front_ceasefires"] = cf_out
	out["reinforce_cooldowns"] = cd_out
	out["diplo_used_pairs"] = u_out
	out["diplomacy_log"] = sim.diplomacy_log.duplicate()


## Restores deterministic diplomacy fields from a migrated save dictionary into sim.
static func deserialize_from(sim: CampaignSim, data: Dictionary) -> void:
	sim.escalation = clampi(SaveData.as_int(data.get("escalation"), ESC_START), ESC_MIN, ESC_MAX)
	sim.deescalated_this_turn = bool(data.get("deescalated_this_turn", false))
	var rel_raw: Variant = data.get("relations", {})
	if rel_raw is Dictionary:
		for rk_v: Variant in (rel_raw as Dictionary).keys():
			var rk := str(rk_v)
			if sim.relations.has(rk):
				sim.relations[rk] = clampi(
					SaveData.as_int((rel_raw as Dictionary)[rk_v], int(sim.relations[rk])),
					REL_MIN,
					REL_MAX
				)
	_restore_bool_map(sim.nation_sanctions, data.get("nation_sanctions", {}))
	_restore_int_map(sim.front_ceasefires, data.get("front_ceasefires", {}), 10)
	_restore_int_map(sim.reinforce_cooldowns, data.get("reinforce_cooldowns", {}), 10)
	_restore_bool_map(sim.diplo_used_pairs, data.get("diplo_used_pairs", {}))
	sim.diplomacy_log.clear()
	var dlog_raw: Variant = data.get("diplomacy_log", [])
	if dlog_raw is Array:
		for line_v: Variant in dlog_raw as Array:
			sim.diplomacy_log.append(str(line_v))
		while sim.diplomacy_log.size() > MAX_DIPLO_LOG:
			sim.diplomacy_log.pop_front()


## Appends a diplomatic event line to both the diplomacy log and main campaign log.
static func record_diplo_log(sim: CampaignSim, entry: String) -> void:
	sim.diplomacy_log.append(entry)
	while sim.diplomacy_log.size() > MAX_DIPLO_LOG:
		sim.diplomacy_log.pop_front()
	sim.record_log(entry)


static func _sorted_keys(dict: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for k: Variant in dict.keys():
		out.append(str(k))
	out.sort()
	return out


static func _restore_bool_map(dst: Dictionary, raw: Variant) -> void:
	dst.clear()
	if raw is Dictionary:
		for k: Variant in (raw as Dictionary).keys():
			if bool((raw as Dictionary)[k]):
				dst[str(k)] = true


static func _restore_int_map(dst: Dictionary, raw: Variant, max_v: int) -> void:
	dst.clear()
	if raw is Dictionary:
		for k: Variant in (raw as Dictionary).keys():
			var v := clampi(SaveData.as_int((raw as Dictionary)[k], 0), 0, max_v)
			if v > 0:
				dst[str(k)] = v


static func _initial_relation(sim: CampaignSim, a: String, b: String) -> int:
	var ta := sim.nation_team(a)
	var tb := sim.nation_team(b)
	if ta >= 0 and tb >= 0:
		return 80 if ta == tb else -85
	if ta == -1 and tb == -1:
		return 0
	var neutral_id := a if ta == -1 else b
	var aligned_team := tb if ta == -1 else ta
	return CampaignWorldData.neutral_initial_relation(neutral_id, aligned_team)


static func _apply_neutral_momentum_drift(sim: CampaignSim, blue_mom: int, red_mom: int) -> void:
	var blue_inc := CampaignEconomy.coalition_income(sim, 0)
	var red_inc := CampaignEconomy.coalition_income(sim, 1)
	var blue_drift := (3 if blue_mom > red_mom else 0) + (2 if blue_inc > red_inc + 120 else 0)
	var red_drift := (3 if red_mom > blue_mom else 0) + (2 if red_inc > blue_inc + 120 else 0)
	for nid: String in CampaignWorldData.NEUTRAL_NATION_ORDER:
		if not sim.nations.has(nid) or sim.nation_team(nid) != -1:
			continue
		if blue_drift > 0:
			adjust_relation(sim, "usa", nid, blue_drift)
		if red_drift > 0:
			adjust_relation(sim, "russia", nid, red_drift)
		var r_blue := get_relation(sim, "usa", nid)
		var r_red := get_relation(sim, "russia", nid)
		if r_blue >= 75 and r_blue >= r_red + 25:
			CampaignDiplomacyActions.join_coalition(sim, nid, 0, "Coalition Momentum")
		elif r_red >= 75 and r_red >= r_blue + 25:
			CampaignDiplomacyActions.join_coalition(sim, nid, 1, "Coalition Momentum")
