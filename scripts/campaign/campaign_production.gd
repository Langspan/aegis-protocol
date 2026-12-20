## Deterministic regional factory production queues for CampaignSim.
## Factories build divisions over N turns; losing a factory region immediately stops its queue.
class_name CampaignProduction
extends RefCounted

const MAX_QUEUE_PER_REGION := 4


## Queues a division build order in a friendly factory region and deducts cost from treasury.
static func queue_division(sim: CampaignSim, cmd: CampaignCommand) -> Dictionary:
	if not sim.regions_by_id.has(cmd.region_id):
		return {"ok": false, "reason": "unknown_region"}
	var actor_team := sim.nation_team(cmd.nation)
	if actor_team < 0 or sim.region_team(cmd.region_id) != actor_team:
		return {"ok": false, "reason": "wrong_team"}
	var reg: Dictionary = sim.regions_by_id[cmd.region_id]
	var fac_count := int(reg.get("factories", 0))
	if fac_count <= 0:
		return {"ok": false, "reason": "no_factory"}
	var queue: Array = reg["production_queue"]
	if queue.size() >= MAX_QUEUE_PER_REGION:
		return {"ok": false, "reason": "queue_full"}
	var kind := cmd.template_id
	if not CampaignWorldData.DIVISION_TEMPLATES.has(kind):
		kind = "armored"
	var spec := CampaignWorldData.template_spec(kind)
	var cost := int(spec["cost"])
	var build_turns := int(spec["turns"])
	var nation: Dictionary = sim.nations[cmd.nation]
	if int(nation["treasury"]) < cost:
		return {"ok": false, "reason": "insufficient_funds"}
	nation["treasury"] = int(nation["treasury"]) - cost
	sim.next_queue_id += 1
	var item := {
		"id": sim.next_queue_id,
		"owner": cmd.nation,
		"kind": kind,
		"turns_left": build_turns,
		"total_turns": build_turns,
		"cost": cost,
	}
	queue.append(item)
	sim.record_log(
		(
			"Queued %s in %s ($%d, %d turns)."
			% [CampaignWorldData.template_name(kind), str(reg["name"]), cost, build_turns]
		)
	)
	var ev := {
		"type": "production_queued",
		"queue_id": int(item["id"]),
		"region_id": cmd.region_id,
		"kind": kind,
		"turns_left": build_turns,
	}
	sim.events.append(ev)
	return {"ok": true, "queue_id": int(item["id"]), "region_id": cmd.region_id, "kind": kind}


## Cancels a queued build order at cmd.queue_index and refunds its cost to the owner nation.
static func cancel_queued(sim: CampaignSim, cmd: CampaignCommand) -> Dictionary:
	if not sim.regions_by_id.has(cmd.region_id):
		return {"ok": false, "reason": "unknown_region"}
	var actor_team := sim.nation_team(cmd.nation)
	if actor_team < 0 or sim.region_team(cmd.region_id) != actor_team:
		return {"ok": false, "reason": "wrong_team"}
	var reg: Dictionary = sim.regions_by_id[cmd.region_id]
	var queue: Array = reg["production_queue"]
	if cmd.queue_index < 0 or cmd.queue_index >= queue.size():
		return {"ok": false, "reason": "invalid_index"}
	var item: Dictionary = queue[cmd.queue_index]
	queue.remove_at(cmd.queue_index)
	var owner_id := str(item["owner"])
	var refund := int(item["cost"])
	if sim.nations.has(owner_id):
		var n: Dictionary = sim.nations[owner_id]
		n["treasury"] = int(n["treasury"]) + refund
	sim.record_log(
		(
			"Cancelled %s in %s (refunded $%d)."
			% [CampaignWorldData.template_name(str(item["kind"])), str(reg["name"]), refund]
		)
	)
	var ev := {
		"type": "production_cancelled",
		"region_id": cmd.region_id,
		"kind": str(item["kind"]),
		"refund": refund,
	}
	sim.events.append(ev)
	return {"ok": true, "refund": refund}


## Advances active factory slots across all regions by 1 turn and deploys completed divisions.
static func advance_turn(sim: CampaignSim) -> void:
	for r: Dictionary in sim.regions:
		var fac_count := int(r.get("factories", 0))
		if fac_count <= 0:
			continue
		var queue: Array = r["production_queue"]
		if queue.is_empty():
			continue
		var active_slots := mini(fac_count, queue.size())
		var completed: Array[Dictionary] = []
		var kept: Array[Dictionary] = []
		for i: int in queue.size():
			var item: Dictionary = queue[i]
			if i < active_slots:
				var left := int(item["turns_left"]) - 1
				item["turns_left"] = left
				if left <= 0:
					completed.append(item)
				else:
					kept.append(item)
			else:
				kept.append(item)
		r["production_queue"] = kept
		for done: Dictionary in completed:
			_spawn_division(sim, r, done)


## Stops and clears a region's factory production queue when captured by the enemy.
static func clear_queue_on_capture(sim: CampaignSim, region_id: String) -> int:
	if not sim.regions_by_id.has(region_id):
		return 0
	var reg: Dictionary = sim.regions_by_id[region_id]
	var queue: Array = reg["production_queue"]
	var lost := queue.size()
	if lost <= 0:
		return 0
	queue.clear()
	sim.record_log(
		"Factory captured in %s: %d queued division(s) halted!" % [str(reg["name"]), lost]
	)
	sim.events.append({"type": "production_halted", "region_id": region_id, "lost_count": lost})
	return lost


## Returns the first friendly factory region ID for team, preferring preferred_rid if valid.
static func default_factory_region(
	sim: CampaignSim, team: int, preferred_rid: String = ""
) -> String:
	if preferred_rid != "" and sim.regions_by_id.has(preferred_rid):
		var pref: Dictionary = sim.regions_by_id[preferred_rid]
		if sim.region_team(preferred_rid) == team and int(pref.get("factories", 0)) > 0:
			return preferred_rid
	for r: Dictionary in sim.regions:
		var rid := str(r["id"])
		if sim.region_team(rid) == team and int(r.get("factories", 0)) > 0:
			return rid
	return ""


static func _spawn_division(sim: CampaignSim, reg: Dictionary, item: Dictionary) -> void:
	var owner_id := str(item["owner"])
	var kind := str(item["kind"])
	var spec := CampaignWorldData.template_spec(kind)
	sim.next_division_id += 1
	var div_id := sim.next_division_id
	var tag := owner_id.left(2).to_upper()
	var div_name := "%s %dth %s" % [tag, div_id % 90 + 1, str(spec["name"])]
	var div := {
		"id": div_id,
		"name": div_name,
		"owner": owner_id,
		"region": str(reg["id"]),
		"kind": kind,
		"strength": int(spec["strength"]),
		"max_strength": 100,
		"moved": false,
	}
	sim.divisions.append(div)
	sim.record_log("Production complete: %s deployed in %s." % [div_name, str(reg["name"])])
	var ev := {
		"type": "division_produced",
		"division_id": div_id,
		"region_id": str(reg["id"]),
		"kind": kind,
	}
	sim.events.append(ev)
