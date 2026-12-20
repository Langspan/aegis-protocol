## Deterministic serialization, Milestone-1/2 save migration, and SaveStore bridge for CampaignSim.
## Uses SaveStore as the sole owner of user:// save files.
class_name CampaignSerializer
extends RefCounted

const CAMPAIGN_SCHEMA_VERSION := 3


## Serializes full deterministic campaign state into a JSON-safe Dictionary.
static func to_dict(sim: CampaignSim) -> Dictionary:
	var nation_out: Dictionary = {}
	for nid: String in CampaignWorldData.ALL_NATION_ORDER:
		if not sim.nations.has(nid):
			continue
		var n: Dictionary = sim.nations[nid]
		nation_out[nid] = {
			"team": int(n["team"]),
			"battle_faction": str(n.get("battle_faction", "")),
			"treasury": int(n["treasury"]),
			"influence": int(n.get("influence", 40)),
			"income": int(n["income"]),
			"strike_used": bool(n.get("strike_used", false)),
		}
	var reg_out: Array[Dictionary] = []
	for r: Dictionary in sim.regions:
		var q_out: Array[Dictionary] = []
		for q_v: Variant in r["production_queue"] as Array:
			var q := q_v as Dictionary
			(
				q_out
				. append(
					{
						"id": int(q["id"]),
						"owner": str(q["owner"]),
						"kind": str(q["kind"]),
						"turns_left": int(q["turns_left"]),
						"total_turns": int(q["total_turns"]),
						"cost": int(q["cost"]),
					}
				)
			)
		(
			reg_out
			. append(
				{
					"id": str(r["id"]),
					"owner": str(r["owner"]),
					"rail_cap": int(r["rail_cap"]),
					"cut_penalty": int(r.get("cut_penalty", 0)),
					"production_queue": q_out,
				}
			)
		)
	var front_out: Array[Dictionary] = []
	for f: Dictionary in sim.fronts:
		(
			front_out
			. append(
				{
					"id": str(f["id"]),
					"progress": int(f["progress"]),
					"pushed_this_turn": bool(f["pushed_this_turn"]),
				}
			)
		)
	var div_out: Array[Dictionary] = []
	for d: Dictionary in sim.divisions:
		(
			div_out
			. append(
				{
					"id": int(d["id"]),
					"name": str(d["name"]),
					"owner": str(d["owner"]),
					"region": str(d["region"]),
					"kind": str(d["kind"]),
					"strength": int(d["strength"]),
					"max_strength": int(d["max_strength"]),
					"moved": bool(d["moved"]),
				}
			)
		)
	var interdict_out: Dictionary = {}
	for lid: String in CampaignLogistics.sorted_interdicted_ids(sim):
		var info: Dictionary = sim.interdicted_links[lid]
		interdict_out[lid] = {
			"by_team": int(info["by_team"]),
			"turns_left": int(info["turns_left"]),
		}
	var out := {
		"campaign_version": CAMPAIGN_SCHEMA_VERSION,
		"seed": sim.seed_value,
		"rng_state": str(sim.rng.state),
		"turn": sim.turn,
		"player_nation": sim.player_nation,
		"next_division_id": sim.next_division_id,
		"next_queue_id": sim.next_queue_id,
		"winner_team": sim.winner_team,
		"sanctions_on_team": [sim.sanctions_on_team[0], sim.sanctions_on_team[1]],
		"interdicted_links": interdict_out,
		"nations": nation_out,
		"regions": reg_out,
		"fronts": front_out,
		"divisions": div_out,
		"log_entries": sim.log_entries.duplicate(),
	}
	CampaignDiplomacy.serialize_into(sim, out)
	return out


## Migrates Milestone-1/2 campaign dictionaries (version < 3) to the Milestone-3 schema.
static func migrate_dict(raw: Dictionary) -> Dictionary:
	var d := raw.duplicate(true)
	var ver := _to_int(d.get("campaign_version"), 1)
	if ver < 2:
		if not d.has("sanctions_on_team"):
			d["sanctions_on_team"] = [false, false]
		if not d.has("interdicted_links"):
			d["interdicted_links"] = {}
		if not d.has("next_queue_id"):
			d["next_queue_id"] = 1
		if d.get("nations") is Dictionary:
			var ndict: Dictionary = d["nations"]
			for nid: String in ndict.keys():
				if ndict[nid] is Dictionary:
					var n: Dictionary = ndict[nid]
					if not n.has("strike_used"):
						n["strike_used"] = false
		if d.get("regions") is Array:
			for entry_v: Variant in d["regions"] as Array:
				if entry_v is Dictionary:
					var reg: Dictionary = entry_v
					if not reg.has("cut_penalty"):
						reg["cut_penalty"] = 0
					if not reg.has("production_queue"):
						reg["production_queue"] = []
	if ver < 3:
		if not d.has("escalation"):
			d["escalation"] = CampaignDiplomacy.ESC_START
		if not d.has("deescalated_this_turn"):
			d["deescalated_this_turn"] = false
		if not d.has("relations"):
			d["relations"] = {}
		if not d.has("nation_sanctions"):
			d["nation_sanctions"] = {}
		if not d.has("front_ceasefires"):
			d["front_ceasefires"] = {}
		if not d.has("reinforce_cooldowns"):
			d["reinforce_cooldowns"] = {}
		if not d.has("diplo_used_pairs"):
			d["diplo_used_pairs"] = {}
		if not d.has("diplomacy_log"):
			d["diplomacy_log"] = []
	d["campaign_version"] = CAMPAIGN_SCHEMA_VERSION
	return d


## Restores a CampaignSim from a Dictionary (auto-migrating Milestone-1/2 saves if needed).
static func from_dict(raw: Dictionary) -> CampaignSim:
	var data := migrate_dict(raw)
	var sim := CampaignSim.new()
	var s := _to_int(data.get("seed"), 303)
	var pn := str(data.get("player_nation", CampaignSim.PLAYER_NATION))
	if not CampaignWorldData.NATION_ORDER.has(pn):
		pn = CampaignSim.PLAYER_NATION
	sim.setup(s, pn)
	sim.turn = maxi(_to_int(data.get("turn"), 1), 1)
	sim.next_division_id = maxi(_to_int(data.get("next_division_id"), 100), 100)
	sim.next_queue_id = maxi(_to_int(data.get("next_queue_id"), 1), 1)
	sim.winner_team = clampi(
		_to_int(data.get("winner_team"), -1), -1, CampaignSim.OUTCOME_SHARED_LOSS
	)
	var rng_raw: Variant = data.get("rng_state", "")
	if rng_raw is String and (rng_raw as String).is_valid_int():
		sim.rng.state = (rng_raw as String).to_int()
	elif rng_raw is int:
		sim.rng.state = int(rng_raw)
	_restore_sanctions(sim, data.get("sanctions_on_team", [false, false]))
	_restore_interdictions(sim, data.get("interdicted_links", {}))
	_restore_nations(sim, data.get("nations", {}))
	CampaignDiplomacy.deserialize_from(sim, data)
	_restore_regions(sim, data.get("regions", []))
	_restore_divisions(sim, data.get("divisions", []))
	sim.refresh_derived()
	_restore_fronts(sim, data.get("fronts", []))
	sim.recompute_front_supply()
	sim.log_entries.clear()
	var logs: Variant = data.get("log_entries", [])
	if logs is Array:
		for line_v: Variant in logs as Array:
			sim.record_log(str(line_v))
	return sim


## Saves a CampaignSim through SaveStore (never touching user:// directly).
static func save_to_store(sim: CampaignSim, path: String = "") -> Error:
	var data := SaveStore.load_data(path)
	data.campaign_state = to_dict(sim)
	return SaveStore.save_data(data, path)


## Loads a saved CampaignSim through SaveStore, or null if none is stored.
static func load_from_store(path: String = "") -> CampaignSim:
	var data := SaveStore.load_data(path)
	if data.campaign_state.is_empty():
		return null
	return from_dict(data.campaign_state)


## True when SaveStore holds a saved campaign state.
static func has_saved_campaign(path: String = "") -> bool:
	return not SaveStore.load_data(path).campaign_state.is_empty()


static func _restore_sanctions(sim: CampaignSim, raw: Variant) -> void:
	sim.sanctions_on_team = [false, false]
	if raw is Array:
		var arr := raw as Array
		if arr.size() >= 2:
			sim.sanctions_on_team[0] = bool(arr[0])
			sim.sanctions_on_team[1] = bool(arr[1])


static func _restore_interdictions(sim: CampaignSim, raw: Variant) -> void:
	sim.interdicted_links.clear()
	if not (raw is Dictionary):
		return
	var dict := raw as Dictionary
	for lid_v: Variant in dict.keys():
		var lid := str(lid_v)
		if CampaignLogistics.find_link_pair(sim, lid).is_empty():
			continue
		if dict[lid_v] is Dictionary:
			var info: Dictionary = dict[lid_v]
			var left := clampi(_to_int(info.get("turns_left"), 0), 0, 5)
			if left > 0:
				sim.interdicted_links[lid] = {
					"by_team": clampi(_to_int(info.get("by_team"), 0), 0, 1),
					"turns_left": left,
				}


static func _restore_nations(sim: CampaignSim, n_raw: Variant) -> void:
	if not (n_raw is Dictionary):
		return
	var dict := n_raw as Dictionary
	for nid: String in sim.nations.keys():
		if dict.has(nid) and dict[nid] is Dictionary:
			var src: Dictionary = dict[nid]
			var dst: Dictionary = sim.nations[nid]
			if src.has("team"):
				dst["team"] = clampi(_to_int(src.get("team"), int(dst["team"])), -1, 1)
			if src.has("battle_faction"):
				dst["battle_faction"] = str(src.get("battle_faction", dst["battle_faction"]))
			dst["treasury"] = maxi(_to_int(src.get("treasury"), int(dst["treasury"])), 0)
			if src.has("influence"):
				dst["influence"] = clampi(
					_to_int(src.get("influence"), int(dst.get("influence", 40))),
					0,
					CampaignDiplomacy.MAX_INFLUENCE
				)
			dst["strike_used"] = bool(src.get("strike_used", false))


static func _restore_regions(sim: CampaignSim, r_raw: Variant) -> void:
	if not (r_raw is Array):
		return
	for entry_v: Variant in r_raw as Array:
		if not (entry_v is Dictionary):
			continue
		var entry: Dictionary = entry_v
		var rid := str(entry.get("id", ""))
		if not sim.regions_by_id.has(rid):
			continue
		var reg: Dictionary = sim.regions_by_id[rid]
		var own := str(entry.get("owner", reg["owner"]))
		if sim.nations.has(own):
			reg["owner"] = own
		reg["rail_cap"] = maxi(_to_int(entry.get("rail_cap"), int(reg["rail_cap"])), 1)
		reg["cut_penalty"] = clampi(
			_to_int(entry.get("cut_penalty"), 0), 0, CampaignLogistics.MAX_CUT_PENALTY
		)
		var q_out: Array[Dictionary] = []
		var q_raw: Variant = entry.get("production_queue", [])
		if q_raw is Array:
			for q_v: Variant in q_raw as Array:
				if not (q_v is Dictionary):
					continue
				var q := q_v as Dictionary
				var q_own := str(q.get("owner", reg["owner"]))
				if not sim.nations.has(q_own):
					continue
				var kind := str(q.get("kind", "armored"))
				if not CampaignWorldData.DIVISION_TEMPLATES.has(kind):
					kind = "armored"
				var spec := CampaignWorldData.template_spec(kind)
				var tot := maxi(_to_int(q.get("total_turns"), int(spec["turns"])), 1)
				var left := clampi(_to_int(q.get("turns_left"), tot), 1, tot)
				(
					q_out
					. append(
						{
							"id": _to_int(q.get("id"), sim.next_queue_id),
							"owner": q_own,
							"kind": kind,
							"turns_left": left,
							"total_turns": tot,
							"cost": maxi(_to_int(q.get("cost"), int(spec["cost"])), 0),
						}
					)
				)
		reg["production_queue"] = q_out


static func _restore_divisions(sim: CampaignSim, d_raw: Variant) -> void:
	if not (d_raw is Array):
		return
	sim.divisions.clear()
	for entry_v: Variant in d_raw as Array:
		if not (entry_v is Dictionary):
			continue
		var entry: Dictionary = entry_v
		var own := str(entry.get("owner", ""))
		var rid := str(entry.get("region", ""))
		if not sim.nations.has(own) or not sim.regions_by_id.has(rid):
			continue
		var kind := str(entry.get("kind", "armored"))
		if not CampaignWorldData.DIVISION_TEMPLATES.has(kind):
			kind = "armored"
		var max_s := clampi(_to_int(entry.get("max_strength"), 100), 10, 200)
		var cur_s := clampi(_to_int(entry.get("strength"), 80), 1, max_s)
		(
			sim
			. divisions
			. append(
				{
					"id": _to_int(entry.get("id"), sim.next_division_id),
					"name": str(entry.get("name", "Division")),
					"owner": own,
					"region": rid,
					"kind": kind,
					"strength": cur_s,
					"max_strength": max_s,
					"moved": bool(entry.get("moved", false)),
				}
			)
		)


static func _restore_fronts(sim: CampaignSim, f_raw: Variant) -> void:
	if not (f_raw is Array):
		return
	var by_fid: Dictionary = {}
	for entry_v: Variant in f_raw as Array:
		if entry_v is Dictionary:
			var entry: Dictionary = entry_v
			by_fid[str(entry.get("id", ""))] = entry
	for f: Dictionary in sim.fronts:
		var fid := str(f["id"])
		if by_fid.has(fid):
			var src: Dictionary = by_fid[fid]
			f["progress"] = clampi(
				_to_int(src.get("progress"), CampaignSim.FRONT_START_PROGRESS), 0, 100
			)
			f["pushed_this_turn"] = bool(src.get("pushed_this_turn", false))


static func _to_int(value: Variant, fallback: int) -> int:
	if value is String and (value as String).is_valid_int():
		return (value as String).to_int()
	return SaveData.as_int(value, fallback)
