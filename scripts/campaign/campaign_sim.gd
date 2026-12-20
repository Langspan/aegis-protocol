## Deterministic turn-based Campaign Simulation (Variant C — Fronts).
## Pure integer state (no floats, no wall-clock, seeded RNG), mutated only via issue(Command).
class_name CampaignSim
extends RefCounted

const PLAYER_NATION := "usa"
const RAIL_UPGRADE_COST := 200
const RAIL_UPGRADE_STEP := 2
const RAISE_COST := 260
const RAIL_STRENGTH_PER_LEVEL := 32
const MIN_SUPPLY_DEMAND := 40
const MIN_SUPPLY_PCT := 25
const MAX_SUPPLY_PCT := 100
const FRONT_START_PROGRESS := 50
const REINFORCE_SUPPLY_MIN := 80
const REINFORCE_AMOUNT := 5
const MAX_LOG_ENTRIES := 40
const OUTCOME_SHARED_LOSS := 2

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
var sanctions_on_team: Array[bool] = [false, false]
var interdicted_links: Dictionary = {}
var escalation: int = CampaignDiplomacy.ESC_START
var deescalated_this_turn: bool = false
var relations: Dictionary = {}
var nation_sanctions: Dictionary = {}
var front_ceasefires: Dictionary = {}
var reinforce_cooldowns: Dictionary = {}
var diplo_used_pairs: Dictionary = {}
var diplomacy_log: Array[String] = []
var next_division_id: int = 100
var next_queue_id: int = 1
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
	sanctions_on_team = [false, false]
	interdicted_links.clear()
	CampaignDiplomacy.init_state(self)
	next_division_id = 100
	next_queue_id = 1
	winner_team = -1
	events.clear()
	log_entries.clear()
	_index_regions()
	refresh_derived()
	record_log(
		"Campaign started (Turn 1). Select a front to push, region to produce, or rail to cut."
	)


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
			res = CampaignLogistics.redeploy(self, cmd)
		CampaignCommand.Kind.PUSH_FRONT:
			res = CampaignFronts.push_front(self, cmd)
			_check_victory()
		CampaignCommand.Kind.RESOLVE_BATTLE:
			res = CampaignFronts.resolve_battle(self, cmd)
			_check_victory()
		CampaignCommand.Kind.UPGRADE_RAIL:
			res = CampaignLogistics.upgrade_rail(self, cmd)
		CampaignCommand.Kind.INTERDICT_RAIL:
			res = CampaignLogistics.interdict_rail(self, cmd)
		CampaignCommand.Kind.SET_SANCTIONS:
			res = CampaignEconomy.set_sanctions(self, cmd)
		CampaignCommand.Kind.QUEUE_PRODUCTION, CampaignCommand.Kind.RAISE_DIVISION:
			res = CampaignProduction.queue_division(self, cmd)
		CampaignCommand.Kind.CANCEL_PRODUCTION:
			res = CampaignProduction.cancel_queued(self, cmd)
		CampaignCommand.Kind.END_TURN:
			res = _cmd_end_turn()
		_:
			res = CampaignDiplomacyActions.apply(self, cmd)
	return res


## Returns effective supply % (10..100) for region_id from rail network, capacity, and cuts.
func region_supply_pct(region_id: String) -> int:
	return CampaignLogistics.effective_supply_pct(self, region_id)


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


## Returns diplomatic influence pool (0..100) for nation_id.
func nation_influence(nation_id: String) -> int:
	return (
		int((nations[nation_id] as Dictionary).get("influence", 0)) if nations.has(nation_id) else 0
	)


## Returns coalition team (0 = Blue, 1 = Red) for region_id.
func region_team(region_id: String) -> int:
	if not regions_by_id.has(region_id):
		return -1
	return nation_team(str((regions_by_id[region_id] as Dictionary)["owner"]))


## True when coalition team (0 or 1) is currently under enemy sanctions.
func is_team_sanctioned(team: int) -> bool:
	return team >= 0 and team < sanctions_on_team.size() and sanctions_on_team[team]


## True when div_id can redeploy to target_region_id on this turn.
func can_redeploy_to(div_id: int, target_region_id: String) -> bool:
	var div := find_division(div_id)
	if div.is_empty() or bool(div["moved"]) or not regions_by_id.has(target_region_id):
		return false
	if str(div["region"]) == target_region_id:
		return false
	return nation_team(str(div["owner"])) == region_team(target_region_id)


## Recomputes national economies, rail supply connectivity, active fronts, and front supply %.
func refresh_derived() -> void:
	CampaignEconomy.recompute_all(self)
	CampaignLogistics.recompute_network(self)
	_rebuild_fronts()
	recompute_front_supply()


## Updates blue_supply and red_supply on every active front from regional rail logistics.
func recompute_front_supply() -> void:
	for f: Dictionary in fronts:
		f["blue_supply"] = region_supply_pct(str(f["a"]))
		f["red_supply"] = region_supply_pct(str(f["b"]))


## Deterministic lockstep hash covering every piece of campaign state.
func state_hash() -> int:
	var parts: Array = [
		seed_value,
		turn,
		rng.state,
		player_nation,
		next_division_id,
		next_queue_id,
		winner_team,
		1 if sanctions_on_team[0] else 0,
		1 if sanctions_on_team[1] else 0,
	]
	for lid: String in CampaignLogistics.sorted_interdicted_ids(self):
		var info: Dictionary = interdicted_links[lid]
		parts.append_array([lid, int(info["by_team"]), int(info["turns_left"])])
	CampaignDiplomacy.append_hash(self, parts)
	for nid: String in CampaignWorldData.ALL_NATION_ORDER:
		if nations.has(nid):
			var n: Dictionary = nations[nid]
			(
				parts
				. append_array(
					[
						nid,
						int(n["team"]),
						int(n["treasury"]),
						int(n.get("influence", 0)),
						int(n["gdp"]),
						int(n["oil_income"]),
						int(n["industry_level"]),
						int(n["imports"]),
						int(n["income"]),
						1 if bool(n["sanctioned"]) else 0,
						1 if bool(n["strike_used"]) else 0,
					]
				)
			)
	for r: Dictionary in regions:
		(
			parts
			. append_array(
				[
					str(r["id"]),
					str(r["owner"]),
					int(r["rail_cap"]),
					int(r["cut_penalty"]),
					1 if bool(r["supplied"]) else 0,
					str(r["supply_source"]),
				]
			)
		)
		for q_v: Variant in r["production_queue"] as Array:
			var q := q_v as Dictionary
			parts.append_array(
				[
					int(q["id"]),
					str(q["owner"]),
					str(q["kind"]),
					int(q["turns_left"]),
					int(q["cost"])
				]
			)
	for f: Dictionary in fronts:
		(
			parts
			. append_array(
				[
					str(f["id"]),
					int(f["progress"]),
					int(f["blue_supply"]),
					int(f["red_supply"]),
					1 if bool(f["pushed_this_turn"]) else 0,
					int(f.get("ceasefire_turns", 0)),
				]
			)
		)
	for d: Dictionary in divisions:
		(
			parts
			. append_array(
				[
					int(d["id"]),
					str(d["owner"]),
					str(d["region"]),
					str(d["kind"]),
					int(d["strength"]),
					1 if bool(d["moved"]) else 0,
				]
			)
		)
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
			"ceasefire_turns": CampaignDiplomacy.ceasefire_turns_left(self, fid),
		}
		fronts.append(entry)


func _cmd_end_turn() -> Dictionary:
	if winner_team == -1:
		CampaignAi.run_ai_turns(self)
	turn += 1
	CampaignLogistics.advance_turn(self)
	CampaignProduction.advance_turn(self)
	CampaignDiplomacy.advance_turn(self)
	CampaignEconomy.pay_turn_income(self)
	for d: Dictionary in divisions:
		d["moved"] = false
		var rid := str(d["region"])
		var reg: Dictionary = regions_by_id[rid]
		if bool(reg.get("supplied", true)) and region_supply_pct(rid) >= REINFORCE_SUPPLY_MIN:
			d["strength"] = mini(int(d["max_strength"]), int(d["strength"]) + REINFORCE_AMOUNT)
	for f: Dictionary in fronts:
		f["pushed_this_turn"] = false
	refresh_derived()
	_check_victory()
	record_log("--- Turn %d: economy paid, factories ticked & rail supply refreshed ---" % turn)
	events.append({"type": "turn_ended", "turn": turn})
	return {"ok": true, "turn": turn}


func _index_regions() -> void:
	regions_by_id.clear()
	for r: Dictionary in regions:
		regions_by_id[str(r["id"])] = r


func _check_victory() -> void:
	if winner_team != -1:
		return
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
