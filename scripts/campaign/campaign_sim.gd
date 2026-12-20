## Deterministic turn-based Campaign Simulation (Variant C — Fronts).
## Pure integer state (no floats, no wall-clock, seeded RNG), mutated only via issue(Command).
class_name CampaignSim
extends RefCounted

const PLAYER_NATION := "usa"
const RAIL_UPGRADE_COST := 200
const RAIL_UPGRADE_STEP := 2
const RAISE_COST := 240
const RAIL_STRENGTH_PER_LEVEL := 32
const MIN_SUPPLY_DEMAND := 40
const MIN_SUPPLY_PCT := 25
const MAX_SUPPLY_PCT := 100
const FRONT_START_PROGRESS := 50
const REINFORCE_SUPPLY_MIN := 80
const REINFORCE_AMOUNT := 5
const MAX_LOG_ENTRIES := 40

var seed_value: int = 303
var rng := RandomNumberGenerator.new()
var turn: int = 1
var player_nation: String = PLAYER_NATION
var nations: Dictionary = {}
var regions: Array[Dictionary] = []
var regions_by_id: Dictionary = {}
var region_links: Array[Array] = []
var fronts: Array[Dictionary] = []
var divisions: Array[Dictionary] = []
var next_division_id: int = 100
var winner_team: int = -1
var events: Array[Dictionary] = []
var log_entries: Array[String] = []


## Initializes a fresh deterministic campaign with the 6 nations and 15 theater regions.
func setup(campaign_seed: int = 303, chosen_nation: String = PLAYER_NATION) -> void:
	seed_value = campaign_seed
	rng = RandomNumberGenerator.new()
	rng.seed = campaign_seed
	turn = 1
	player_nation = chosen_nation
	nations = CampaignWorldData.make_nations()
	regions = CampaignWorldData.make_regions()
	region_links = CampaignWorldData.make_links()
	divisions = CampaignWorldData.make_divisions()
	next_division_id = 100
	winner_team = -1
	events.clear()
	log_entries.clear()
	_index_regions()
	refresh_derived()
	record_log("Campaign started (Turn 1). Select a front to push or a Blue region to redeploy.")


## The single public mutator: validates and applies a CampaignCommand deterministically.
func issue(cmd: CampaignCommand) -> Dictionary:
	events.clear()
	return apply_internal(cmd)


## Internal command executor used by both issue() and deterministic AI turn execution.
func apply_internal(cmd: CampaignCommand) -> Dictionary:
	if cmd == null:
		return {"ok": false, "reason": "null_command"}
	if winner_team != -1 and cmd.kind != CampaignCommand.Kind.END_TURN:
		return {"ok": false, "reason": "campaign_over"}
	var res := {"ok": false, "reason": "unknown_kind"}
	match cmd.kind:
		CampaignCommand.Kind.REDEPLOY:
			res = _cmd_redeploy(cmd)
		CampaignCommand.Kind.PUSH_FRONT:
			res = CampaignFronts.push_front(self, cmd)
			_check_victory()
		CampaignCommand.Kind.RESOLVE_BATTLE:
			res = CampaignFronts.resolve_battle(self, cmd)
			_check_victory()
		CampaignCommand.Kind.UPGRADE_RAIL:
			res = _cmd_upgrade_rail(cmd)
		CampaignCommand.Kind.RAISE_DIVISION:
			res = _cmd_raise_division(cmd)
		CampaignCommand.Kind.END_TURN:
			res = _cmd_end_turn()
	return res


## Returns supply % (25..100) for region_id from integer rail capacity vs stationed strength.
func region_supply_pct(region_id: String) -> int:
	if not regions_by_id.has(region_id):
		return MIN_SUPPLY_PCT
	var reg: Dictionary = regions_by_id[region_id]
	var cap := int(reg["rail_cap"]) * RAIL_STRENGTH_PER_LEVEL
	var demand := maxi(MIN_SUPPLY_DEMAND, strength_in(region_id))
	return clampi(Fx.div(cap * 100, demand), MIN_SUPPLY_PCT, MAX_SUPPLY_PCT)


## Returns total division strength stationed in region_id.
func strength_in(region_id: String) -> int:
	var total := 0
	for d: Dictionary in divisions:
		if str(d["region"]) == region_id:
			total += int(d["strength"])
	return total


## Returns all divisions stationed in region_id.
func divisions_in(region_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for d: Dictionary in divisions:
		if str(d["region"]) == region_id:
			out.append(d)
	return out


## Finds a division dictionary by id, or {} if missing.
func find_division(div_id: int) -> Dictionary:
	for d: Dictionary in divisions:
		if int(d["id"]) == div_id:
			return d
	return {}


## Finds an active front dictionary by id, or {} if missing.
func find_front(front_id: String) -> Dictionary:
	for f: Dictionary in fronts:
		if str(f["id"]) == front_id:
			return f
	return {}


## True when both regions across front_id have stationed divisions (strength > 0).
func is_front_contested(front_id: String) -> bool:
	var f := find_front(front_id)
	return not f.is_empty() and strength_in(str(f["a"])) > 0 and strength_in(str(f["b"])) > 0


## Returns coalition team (0 = Blue, 1 = Red) for nation_id.
func nation_team(nation_id: String) -> int:
	return int((nations[nation_id] as Dictionary)["team"]) if nations.has(nation_id) else -1


## Returns treasury for nation_id.
func nation_treasury(nation_id: String) -> int:
	return int((nations[nation_id] as Dictionary)["treasury"]) if nations.has(nation_id) else 0


## Returns coalition team (0 = Blue, 1 = Red) for region_id.
func region_team(region_id: String) -> int:
	if not regions_by_id.has(region_id):
		return -1
	return nation_team(str((regions_by_id[region_id] as Dictionary)["owner"]))


## True when div_id can redeploy to target_region_id on this turn.
func can_redeploy_to(div_id: int, target_region_id: String) -> bool:
	var div := find_division(div_id)
	if div.is_empty() or bool(div["moved"]) or not regions_by_id.has(target_region_id):
		return false
	if str(div["region"]) == target_region_id:
		return false
	return nation_team(str(div["owner"])) == region_team(target_region_id)


## Recomputes nation income, active fronts, and regional supply %.
func refresh_derived() -> void:
	_recompute_income()
	_rebuild_fronts()
	recompute_front_supply()


## Updates blue_supply and red_supply on every active front from regional rail capacity.
func recompute_front_supply() -> void:
	for f: Dictionary in fronts:
		f["blue_supply"] = region_supply_pct(str(f["a"]))
		f["red_supply"] = region_supply_pct(str(f["b"]))


## Deterministic lockstep hash covering every piece of campaign state.
func state_hash() -> int:
	var parts: Array = [seed_value, turn, rng.state, player_nation, next_division_id, winner_team]
	for nid: String in CampaignWorldData.NATION_ORDER:
		if nations.has(nid):
			var n: Dictionary = nations[nid]
			parts.append_array([nid, int(n["treasury"]), int(n["income"])])
	for r: Dictionary in regions:
		parts.append_array([str(r["id"]), str(r["owner"]), int(r["rail_cap"]), int(r["income"])])
	for f: Dictionary in fronts:
		var f_row := [
			str(f["id"]),
			int(f["progress"]),
			int(f["blue_supply"]),
			int(f["red_supply"]),
			1 if bool(f["pushed_this_turn"]) else 0,
		]
		parts.append_array(f_row)
	for d: Dictionary in divisions:
		var d_row := [
			int(d["id"]),
			str(d["owner"]),
			str(d["region"]),
			str(d["kind"]),
			int(d["strength"]),
			1 if bool(d["moved"]) else 0,
		]
		parts.append_array(d_row)
	return hash(parts)


## Appends a log line while capping history length.
func record_log(entry: String) -> void:
	log_entries.append(entry)
	while log_entries.size() > MAX_LOG_ENTRIES:
		log_entries.pop_front()


func _rebuild_fronts() -> void:
	var old_state: Dictionary = {}
	for f: Dictionary in fronts:
		old_state[str(f["id"])] = {
			"progress": int(f["progress"]),
			"pushed": bool(f["pushed_this_turn"]),
		}
	fronts.clear()
	for pair: Array in region_links:
		var a_id := str(pair[0])
		var b_id := str(pair[1])
		var ta := region_team(a_id)
		var tb := region_team(b_id)
		if ta == tb or ta < 0 or tb < 0:
			continue
		var blue_id := a_id if ta == 0 else b_id
		var red_id := b_id if ta == 0 else a_id
		var fid := "%s__%s" % [blue_id, red_id]
		var prev: Dictionary = old_state.get(fid, {})
		var entry := {
			"id": fid,
			"a": blue_id,
			"b": red_id,
			"progress": int(prev.get("progress", FRONT_START_PROGRESS)),
			"blue_supply": MAX_SUPPLY_PCT,
			"red_supply": MAX_SUPPLY_PCT,
			"pushed_this_turn": bool(prev.get("pushed", false)),
		}
		fronts.append(entry)


func _cmd_redeploy(cmd: CampaignCommand) -> Dictionary:
	var div := find_division(cmd.division_id)
	if div.is_empty() or not regions_by_id.has(cmd.region_id):
		return {"ok": false, "reason": "invalid_target"}
	var actor_team := nation_team(cmd.nation)
	if actor_team < 0 or nation_team(str(div["owner"])) != actor_team:
		return {"ok": false, "reason": "wrong_team"}
	if not can_redeploy_to(cmd.division_id, cmd.region_id):
		return {"ok": false, "reason": "cannot_redeploy"}
	var from_rid := str(div["region"])
	div["region"] = cmd.region_id
	div["moved"] = true
	recompute_front_supply()
	var reg: Dictionary = regions_by_id[cmd.region_id]
	record_log("Redeployed %s to %s." % [str(div["name"]), str(reg["name"])])
	var ev := {"type": "redeployed", "division_id": cmd.division_id, "from": from_rid}
	ev["to"] = cmd.region_id
	events.append(ev)
	return {"ok": true, "division_id": cmd.division_id, "to": cmd.region_id}


func _cmd_upgrade_rail(cmd: CampaignCommand) -> Dictionary:
	if not regions_by_id.has(cmd.region_id):
		return {"ok": false, "reason": "unknown_region"}
	var reg: Dictionary = regions_by_id[cmd.region_id]
	var actor_team := nation_team(cmd.nation)
	if actor_team < 0 or region_team(cmd.region_id) != actor_team:
		return {"ok": false, "reason": "wrong_team"}
	var payer_id := cmd.nation if cmd.nation == player_nation else str(reg["owner"])
	var payer: Dictionary = nations[payer_id]
	if int(payer["treasury"]) < RAIL_UPGRADE_COST:
		return {"ok": false, "reason": "insufficient_funds"}
	payer["treasury"] = int(payer["treasury"]) - RAIL_UPGRADE_COST
	reg["rail_cap"] = int(reg["rail_cap"]) + RAIL_UPGRADE_STEP
	recompute_front_supply()
	record_log("Rail upgraded in %s (Cap %d)." % [str(reg["name"]), int(reg["rail_cap"])])
	var ev := {
		"type": "rail_upgraded", "region_id": cmd.region_id, "rail_cap": int(reg["rail_cap"])
	}
	events.append(ev)
	return {"ok": true, "region_id": cmd.region_id, "rail_cap": int(reg["rail_cap"])}


func _cmd_raise_division(cmd: CampaignCommand) -> Dictionary:
	if not regions_by_id.has(cmd.region_id):
		return {"ok": false, "reason": "unknown_region"}
	var actor_team := nation_team(cmd.nation)
	if actor_team < 0 or region_team(cmd.region_id) != actor_team:
		return {"ok": false, "reason": "wrong_team"}
	var nation: Dictionary = nations[cmd.nation]
	if int(nation["treasury"]) < RAISE_COST:
		return {"ok": false, "reason": "insufficient_funds"}
	var kind := cmd.template_id
	if not CampaignWorldData.DIVISION_TEMPLATES.has(kind):
		kind = "armored"
	nation["treasury"] = int(nation["treasury"]) - RAISE_COST
	next_division_id += 1
	var div_id := next_division_id
	var tag := cmd.nation.left(2).to_upper()
	var div_name := "%s %dth %s" % [tag, div_id % 90 + 1, CampaignWorldData.template_name(kind)]
	var div := {
		"id": div_id,
		"name": div_name,
		"owner": cmd.nation,
		"region": cmd.region_id,
		"kind": kind,
		"strength": 80,
		"max_strength": 100,
		"moved": false,
	}
	divisions.append(div)
	recompute_front_supply()
	var reg: Dictionary = regions_by_id[cmd.region_id]
	record_log("Raised %s in %s." % [div_name, str(reg["name"])])
	var ev := {"type": "division_raised", "division_id": div_id, "region_id": cmd.region_id}
	ev["kind"] = kind
	events.append(ev)
	return {"ok": true, "division_id": div_id, "region_id": cmd.region_id}


func _cmd_end_turn() -> Dictionary:
	if winner_team == -1:
		CampaignAi.run_ai_turns(self)
	turn += 1
	_recompute_income()
	for nid: String in CampaignWorldData.NATION_ORDER:
		if nations.has(nid):
			var n: Dictionary = nations[nid]
			n["treasury"] = int(n["treasury"]) + int(n["income"])
	for d: Dictionary in divisions:
		d["moved"] = false
		if region_supply_pct(str(d["region"])) >= REINFORCE_SUPPLY_MIN:
			d["strength"] = mini(int(d["max_strength"]), int(d["strength"]) + REINFORCE_AMOUNT)
	for f: Dictionary in fronts:
		f["pushed_this_turn"] = false
	refresh_derived()
	_check_victory()
	record_log("--- Turn %d: income paid & rail throughput refreshed ---" % turn)
	events.append({"type": "turn_ended", "turn": turn})
	return {"ok": true, "turn": turn}


func _index_regions() -> void:
	regions_by_id.clear()
	for r: Dictionary in regions:
		regions_by_id[str(r["id"])] = r


func _recompute_income() -> void:
	for nid: String in nations.keys():
		(nations[nid] as Dictionary)["income"] = 0
	for r: Dictionary in regions:
		var own := str(r["owner"])
		var n: Dictionary = nations[own]
		n["income"] = int(n["income"]) + int(r["income"])


func _check_victory() -> void:
	var blue_regions := 0
	var red_regions := 0
	for r: Dictionary in regions:
		if region_team(str(r["id"])) == 0:
			blue_regions += 1
		else:
			red_regions += 1
	if red_regions == 0:
		winner_team = 0
		events.append({"type": "victory", "team": 0})
	elif blue_regions == 0:
		winner_team = 1
		events.append({"type": "victory", "team": 1})
