## Deterministic rail network supply BFS, cut-off attrition, and rail interdiction for CampaignSim.
class_name CampaignLogistics
extends RefCounted

const CUT_IMMEDIATE_PENALTY := 15
const CUT_DECAY_PER_TURN := 20
const CUT_RECOVERY_PER_TURN := 25
const MAX_CUT_PENALTY := 75
const INTERDICT_LINK_PENALTY := 15
const MIN_CUTOFF_SUPPLY_PCT := 10
const ATTRITION_SUPPLY_THRESHOLD := 35
const CUTOFF_ATTRITION_STRENGTH := 5


## Returns canonical link ID for an adjacent pair of regions.
static func link_id(a_id: String, b_id: String) -> String:
	return "%s--%s" % [a_id, b_id]


## Finds the region pair [a, b] matching target_link_id, or [] if invalid.
static func find_link_pair(sim: CampaignSim, target_link_id: String) -> Array:
	for pair: Array in sim.region_links:
		var a := str(pair[0])
		var b := str(pair[1])
		if link_id(a, b) == target_link_id or link_id(b, a) == target_link_id:
			return [a, b]
	return []


## True when the link between a_id and b_id is currently interdicted.
static func is_link_interdicted(sim: CampaignSim, a_id: String, b_id: String) -> bool:
	var lid := link_id(a_id, b_id)
	var rev := link_id(b_id, a_id)
	if sim.interdicted_links.has(lid):
		return int((sim.interdicted_links[lid] as Dictionary).get("turns_left", 0)) > 0
	if sim.interdicted_links.has(rev):
		return int((sim.interdicted_links[rev] as Dictionary).get("turns_left", 0)) > 0
	return false


## Returns visual/logical status of a rail link: interdicted, front_broken, cut, or active.
static func link_status(sim: CampaignSim, a_id: String, b_id: String) -> String:
	if is_link_interdicted(sim, a_id, b_id):
		return "interdicted"
	var ta := sim.region_team(a_id)
	var tb := sim.region_team(b_id)
	if ta != tb:
		return "front_broken"
	var ra: Dictionary = sim.regions_by_id[a_id]
	var rb: Dictionary = sim.regions_by_id[b_id]
	if not bool(ra.get("supplied", true)) or not bool(rb.get("supplied", true)):
		return "cut"
	return "active"


## Recomputes BFS supply connectivity from each coalition's capitals and ports along rail links.
static func recompute_network(sim: CampaignSim) -> void:
	for r: Dictionary in sim.regions:
		r["supplied"] = false
		r["supply_source"] = ""
	for team: int in [0, 1]:
		_bfs_team(sim, team)


## Computes effective supply % (10..100) from rail throughput, cut-off state, and interdiction.
static func effective_supply_pct(sim: CampaignSim, region_id: String) -> int:
	if not sim.regions_by_id.has(region_id):
		return CampaignSim.MIN_SUPPLY_PCT
	var reg: Dictionary = sim.regions_by_id[region_id]
	var cap := int(reg["rail_cap"]) * CampaignSim.RAIL_STRENGTH_PER_LEVEL
	var demand := maxi(CampaignSim.MIN_SUPPLY_DEMAND, sim.strength_in(region_id))
	var base := clampi(
		Fx.div(cap * 100, demand), CampaignSim.MIN_SUPPLY_PCT, CampaignSim.MAX_SUPPLY_PCT
	)
	var penalty := int(reg.get("cut_penalty", 0))
	if not bool(reg.get("supplied", true)):
		penalty += CUT_IMMEDIATE_PENALTY
	elif _touches_interdicted_friendly_link(sim, region_id):
		penalty += INTERDICT_LINK_PENALTY
	if penalty <= 0:
		return base
	return clampi(base - penalty, MIN_CUTOFF_SUPPLY_PCT, CampaignSim.MAX_SUPPLY_PCT)


## True when actor_nation can spend its turn strike to interdict target_link_id.
static func can_interdict(sim: CampaignSim, actor_nation: String, target_link_id: String) -> bool:
	if sim.winner_team != -1 or not sim.nations.has(actor_nation):
		return false
	var nation: Dictionary = sim.nations[actor_nation]
	if bool(nation.get("strike_used", false)):
		return false
	var pair := find_link_pair(sim, target_link_id)
	if pair.is_empty():
		return false
	var a := str(pair[0])
	var b := str(pair[1])
	var actor_team := sim.nation_team(actor_nation)
	var enemy_team := 1 - actor_team
	if sim.region_team(a) != enemy_team or sim.region_team(b) != enemy_team:
		return false
	return not is_link_interdicted(sim, a, b)


## Moves a division via strategic rail to another friendly region.
static func redeploy(sim: CampaignSim, cmd: CampaignCommand) -> Dictionary:
	var div := sim.find_division(cmd.division_id)
	if div.is_empty() or not sim.regions_by_id.has(cmd.region_id):
		return {"ok": false, "reason": "invalid_target"}
	var actor_team := sim.nation_team(cmd.nation)
	if actor_team < 0 or sim.nation_team(str(div["owner"])) != actor_team:
		return {"ok": false, "reason": "wrong_team"}
	if not sim.can_redeploy_to(cmd.division_id, cmd.region_id):
		return {"ok": false, "reason": "cannot_redeploy"}
	var from_rid := str(div["region"])
	div["region"] = cmd.region_id
	div["moved"] = true
	sim.recompute_front_supply()
	var reg: Dictionary = sim.regions_by_id[cmd.region_id]
	sim.record_log("Redeployed %s to %s." % [str(div["name"]), str(reg["name"])])
	var ev := {"type": "redeployed", "division_id": cmd.division_id, "from": from_rid}
	ev["to"] = cmd.region_id
	sim.events.append(ev)
	return {"ok": true, "division_id": cmd.division_id, "to": cmd.region_id}


## Upgrades regional rail capacity (+2) to raise front supply %.
static func upgrade_rail(sim: CampaignSim, cmd: CampaignCommand) -> Dictionary:
	if not sim.regions_by_id.has(cmd.region_id):
		return {"ok": false, "reason": "unknown_region"}
	var reg: Dictionary = sim.regions_by_id[cmd.region_id]
	var actor_team := sim.nation_team(cmd.nation)
	if actor_team < 0 or sim.region_team(cmd.region_id) != actor_team:
		return {"ok": false, "reason": "wrong_team"}
	var payer_id := cmd.nation if cmd.nation == sim.player_nation else str(reg["owner"])
	var payer: Dictionary = sim.nations[payer_id]
	if int(payer["treasury"]) < CampaignSim.RAIL_UPGRADE_COST:
		return {"ok": false, "reason": "insufficient_funds"}
	payer["treasury"] = int(payer["treasury"]) - CampaignSim.RAIL_UPGRADE_COST
	reg["rail_cap"] = int(reg["rail_cap"]) + CampaignSim.RAIL_UPGRADE_STEP
	sim.recompute_front_supply()
	sim.record_log("Rail upgraded in %s (Cap %d)." % [str(reg["name"]), int(reg["rail_cap"])])
	var ev := {
		"type": "rail_upgraded", "region_id": cmd.region_id, "rail_cap": int(reg["rail_cap"])
	}
	sim.events.append(ev)
	return {"ok": true, "region_id": cmd.region_id, "rail_cap": int(reg["rail_cap"])}


## Executes a turn strike cutting an enemy rail link.
static func interdict_rail(sim: CampaignSim, cmd: CampaignCommand) -> Dictionary:
	if not can_interdict(sim, cmd.nation, cmd.link_id):
		return {"ok": false, "reason": "cannot_interdict"}
	var pair := find_link_pair(sim, cmd.link_id)
	var a := str(pair[0])
	var b := str(pair[1])
	var canonical := link_id(a, b)
	var actor_team := sim.nation_team(cmd.nation)
	# WHY: AI strikes during END_TURN tick once before the player's next turn, so give them 2 turns.
	var duration := 1 if actor_team == 0 else 2
	sim.interdicted_links[canonical] = {"by_team": actor_team, "turns_left": duration}
	var nation: Dictionary = sim.nations[cmd.nation]
	nation["strike_used"] = true
	recompute_network(sim)
	sim.recompute_front_supply()
	var ra: Dictionary = sim.regions_by_id[a]
	var rb: Dictionary = sim.regions_by_id[b]
	var ca := ra["center_mdeg"] as Vector2i
	var cb := rb["center_mdeg"] as Vector2i
	var mid_mdeg := Vector2i(Fx.div(ca.x + cb.x, 2), Fx.div(ca.y + cb.y, 2))
	sim.record_log("Rail interdicted: %s -- %s severed!" % [str(ra["name"]), str(rb["name"])])
	var ev := {
		"type": "rail_interdicted",
		"link_id": canonical,
		"a": a,
		"b": b,
		"mid_mdeg": mid_mdeg,
	}
	sim.events.append(ev)
	if str(ra.get("supply_hub", "")) == "capital" or str(rb.get("supply_hub", "")) == "capital":
		CampaignDiplomacy.raise_escalation(
			sim,
			1,
			"Homeland rail strike (%s -- %s)" % [str(ra["short_name"]), str(rb["short_name"])]
		)
	return {"ok": true, "link_id": canonical, "mid_mdeg": mid_mdeg}


## Advances cut-off supply decay, cut-off attrition, and interdiction durations at end of turn.
static func advance_turn(sim: CampaignSim) -> void:
	recompute_network(sim)
	for r: Dictionary in sim.regions:
		var cur_pen := int(r.get("cut_penalty", 0))
		if bool(r.get("supplied", true)):
			r["cut_penalty"] = maxi(0, cur_pen - CUT_RECOVERY_PER_TURN)
		else:
			r["cut_penalty"] = mini(MAX_CUT_PENALTY, cur_pen + CUT_DECAY_PER_TURN)
	for d: Dictionary in sim.divisions:
		var rid := str(d["region"])
		var reg: Dictionary = sim.regions_by_id[rid]
		if not bool(reg.get("supplied", true)):
			if effective_supply_pct(sim, rid) <= ATTRITION_SUPPLY_THRESHOLD:
				d["strength"] = maxi(15, int(d["strength"]) - CUTOFF_ATTRITION_STRENGTH)
	var remaining: Dictionary = {}
	for lid: String in sim.interdicted_links.keys():
		var info: Dictionary = sim.interdicted_links[lid]
		var left := int(info.get("turns_left", 0)) - 1
		if left > 0:
			remaining[lid] = {"by_team": int(info.get("by_team", 0)), "turns_left": left}
	sim.interdicted_links = remaining
	for nid: String in sim.nations.keys():
		(sim.nations[nid] as Dictionary)["strike_used"] = false
	recompute_network(sim)


## Returns sorted active interdicted link IDs for deterministic hashing and serialization.
static func sorted_interdicted_ids(sim: CampaignSim) -> Array[String]:
	var ids: Array[String] = []
	for lid: String in sim.interdicted_links.keys():
		ids.append(lid)
	ids.sort()
	return ids


static func _bfs_team(sim: CampaignSim, team: int) -> void:
	var queue: Array[String] = []
	for r: Dictionary in sim.regions:
		var rid := str(r["id"])
		if sim.region_team(rid) != team:
			continue
		if str(r.get("supply_hub", "")) != "":
			r["supplied"] = true
			r["supply_source"] = rid
			queue.append(rid)
	var head := 0
	while head < queue.size():
		var cur := queue[head]
		head += 1
		var cur_src := str((sim.regions_by_id[cur] as Dictionary)["supply_source"])
		for pair: Array in sim.region_links:
			var a := str(pair[0])
			var b := str(pair[1])
			var nxt := ""
			if a == cur:
				nxt = b
			elif b == cur:
				nxt = a
			if nxt == "" or sim.region_team(nxt) != team:
				continue
			if is_link_interdicted(sim, a, b):
				continue
			var nreg: Dictionary = sim.regions_by_id[nxt]
			if not bool(nreg.get("supplied", false)):
				nreg["supplied"] = true
				nreg["supply_source"] = cur_src
				queue.append(nxt)


static func _touches_interdicted_friendly_link(sim: CampaignSim, region_id: String) -> bool:
	var team := sim.region_team(region_id)
	for pair: Array in sim.region_links:
		var a := str(pair[0])
		var b := str(pair[1])
		if a != region_id and b != region_id:
			continue
		if sim.region_team(a) == team and sim.region_team(b) == team:
			if is_link_interdicted(sim, a, b):
				return true
	return false
