## Deterministic serialization and SaveStore bridge for CampaignSim.
## Uses SaveStore as the sole owner of user:// save files.
class_name CampaignSerializer
extends RefCounted


## Serializes full deterministic campaign state into a JSON-safe Dictionary.
static func to_dict(sim: CampaignSim) -> Dictionary:
	var nation_out: Dictionary = {}
	for nid: String in CampaignWorldData.NATION_ORDER:
		if not sim.nations.has(nid):
			continue
		var n: Dictionary = sim.nations[nid]
		nation_out[nid] = {"treasury": int(n["treasury"]), "income": int(n["income"])}
	var reg_out: Array[Dictionary] = []
	for r: Dictionary in sim.regions:
		reg_out.append(
			{"id": str(r["id"]), "owner": str(r["owner"]), "rail_cap": int(r["rail_cap"])}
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
	return {
		"seed": sim.seed_value,
		"rng_state": str(sim.rng.state),
		"turn": sim.turn,
		"player_nation": sim.player_nation,
		"next_division_id": sim.next_division_id,
		"winner_team": sim.winner_team,
		"nations": nation_out,
		"regions": reg_out,
		"fronts": front_out,
		"divisions": div_out,
		"log_entries": sim.log_entries.duplicate(),
	}


## Restores a CampaignSim from a Dictionary previously produced by to_dict().
static func from_dict(raw: Dictionary) -> CampaignSim:
	var sim := CampaignSim.new()
	var s := _to_int(raw.get("seed"), 303)
	var pn := str(raw.get("player_nation", CampaignSim.PLAYER_NATION))
	if not CampaignWorldData.NATION_ORDER.has(pn):
		pn = CampaignSim.PLAYER_NATION
	sim.setup(s, pn)
	sim.turn = maxi(_to_int(raw.get("turn"), 1), 1)
	sim.next_division_id = maxi(_to_int(raw.get("next_division_id"), 100), 100)
	sim.winner_team = clampi(_to_int(raw.get("winner_team"), -1), -1, 1)
	var rng_raw: Variant = raw.get("rng_state", "")
	if rng_raw is String and (rng_raw as String).is_valid_int():
		sim.rng.state = (rng_raw as String).to_int()
	elif rng_raw is int:
		sim.rng.state = int(rng_raw)
	_restore_nations(sim, raw.get("nations", {}))
	_restore_regions(sim, raw.get("regions", []))
	_restore_divisions(sim, raw.get("divisions", []))
	sim.refresh_derived()
	_restore_fronts(sim, raw.get("fronts", []))
	sim.recompute_front_supply()
	sim.log_entries.clear()
	var logs: Variant = raw.get("log_entries", [])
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


static func _restore_nations(sim: CampaignSim, n_raw: Variant) -> void:
	if not (n_raw is Dictionary):
		return
	var dict := n_raw as Dictionary
	for nid: String in sim.nations.keys():
		if dict.has(nid) and dict[nid] is Dictionary:
			var src: Dictionary = dict[nid]
			var dst: Dictionary = sim.nations[nid]
			dst["treasury"] = maxi(_to_int(src.get("treasury"), int(dst["treasury"])), 0)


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
