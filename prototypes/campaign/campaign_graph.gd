class_name CampaignGraph
extends RefCounted
## Graph, movement, economy, and placeholder battle rules shared by Variants A and B.

var nations: Dictionary = {}
var nodes: Array[Dictionary] = []
var nodes_by_id: Dictionary = {}
var edges: Array[Dictionary] = []
var adj: Dictionary = {}
var armies: Array[Dictionary] = []
var next_army_id: int = 100
var rng := RandomNumberGenerator.new()


## Initializes fresh world state from CampaignWorld with a deterministic seed.
func reset(seed_val: int = 42) -> void:
	rng.seed = seed_val
	nations = CampaignWorld.make_nations()
	nodes = CampaignWorld.make_nodes()
	edges = CampaignWorld.make_edges()
	armies = CampaignWorld.make_armies()
	nodes_by_id.clear()
	adj.clear()
	for n: Dictionary in nodes:
		var nid: String = n["id"]
		nodes_by_id[nid] = n
		adj[nid] = []
	for e: Dictionary in edges:
		var a: String = e["a"]
		var b: String = e["b"]
		var k: String = e["kind"]
		(adj[a] as Array).append({"to": b, "kind": k})
		(adj[b] as Array).append({"to": a, "kind": k})
	recompute_income()


## Returns true if two nations belong to the same coalition.
func are_allied(a: String, b: String) -> bool:
	return int((nations[a] as Dictionary)["team"]) == int((nations[b] as Dictionary)["team"])


## Recomputes per-turn income for every nation from owned nodes.
func recompute_income() -> void:
	for nid: String in nations.keys():
		(nations[nid] as Dictionary)["income"] = 0
	for n: Dictionary in nodes:
		var owner: String = n["owner"]
		var inc := CampaignWorld.node_income(n["kind"] as String)
		(nations[owner] as Dictionary)["income"] = (
			int((nations[owner] as Dictionary)["income"]) + inc
		)


## Pays income to all nations at the start of a new turn.
func apply_economy_tick() -> void:
	recompute_income()
	for nid: String in nations.keys():
		var nation: Dictionary = nations[nid]
		nation["treasury"] = int(nation["treasury"]) + int(nation["income"])


## Returns all armies stationed at a given node.
func armies_at(node_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for a: Dictionary in armies:
		if (a["node"] as String) == node_id:
			out.append(a)
	return out


## Finds an army dictionary by id, or empty dictionary if missing.
func find_army(army_id: int) -> Dictionary:
	for a: Dictionary in armies:
		if int(a["id"]) == army_id:
			return a
	return {}


## Computes reachable nodes for an army using edge MP costs (rail vs road vs sea).
func reachable_nodes(army: Dictionary, rail_cost: int, road_cost: int, sea_cost: int) -> Dictionary:
	var start: String = army["node"]
	var budget: int = int(army["mp"])
	var owner: String = army["owner"]
	if budget <= 0:
		return {}
	var best_cost: Dictionary = {start: 0}
	var used_rail: Dictionary = {start: false}
	var queue: Array[String] = [start]
	while not queue.is_empty():
		var cur: String = queue.pop_front()
		var cur_cost: int = int(best_cost[cur])
		var cur_hostile := not are_allied(
			owner, (nodes_by_id[cur] as Dictionary)["owner"] as String
		)
		if cur != start and cur_hostile:
			continue
		for step: Dictionary in adj[cur] as Array:
			var nxt: String = step["to"]
			var kind: String = step["kind"]
			var edge_cost := (
				rail_cost if kind == "rail" else (sea_cost if kind == "sea" else road_cost)
			)
			var total := cur_cost + edge_cost
			if total > budget:
				continue
			if not best_cost.has(nxt) or total < int(best_cost[nxt]):
				best_cost[nxt] = total
				used_rail[nxt] = bool(used_rail[cur]) or kind == "rail"
				queue.append(nxt)
	var result: Dictionary = {}
	for nid: String in best_cost.keys():
		if nid == start:
			continue
		var hostile := not are_allied(owner, (nodes_by_id[nid] as Dictionary)["owner"] as String)
		result[nid] = {
			"cost": int(best_cost[nid]),
			"rail": bool(used_rail[nid]),
			"hostile": hostile,
		}
	return result


## Moves an army to target_id; resolves a placeholder battle if enemy forces defend it.
func move_or_attack(army: Dictionary, target_id: String, mp_cost: int) -> Dictionary:
	var target: Dictionary = nodes_by_id[target_id]
	var owner: String = army["owner"]
	var defenders: Array[Dictionary] = []
	for other: Dictionary in armies_at(target_id):
		if not are_allied(owner, other["owner"] as String):
			defenders.append(other)

	army["mp"] = maxi(0, int(army["mp"]) - mp_cost)
	army["moved"] = true

	if defenders.is_empty():
		army["node"] = target_id
		var captured := not are_allied(owner, target["owner"] as String)
		if captured:
			target["owner"] = owner
			recompute_income()
		return {
			"battle": false,
			"captured": captured,
			"summary": "%s moved to %s" % [army["name"], target["name"]]
		}

	return _resolve_battle(army, defenders, target)


## Counts owned nodes and total army strength per nation for HUD standings.
func compute_standings() -> Dictionary:
	var node_counts: Dictionary = {}
	var strengths: Dictionary = {}
	for n: Dictionary in nodes:
		var o: String = n["owner"]
		node_counts[o] = int(node_counts.get(o, 0)) + 1
	for a: Dictionary in armies:
		var o: String = a["owner"]
		strengths[o] = int(strengths.get(o, 0)) + int(a["strength"])
	return {"nodes": node_counts, "strengths": strengths}


## Spawns a new army at a friendly node if the nation can afford it.
func raise_army(owner: String, node_id: String, cost: int) -> Dictionary:
	var nation: Dictionary = nations[owner]
	if int(nation["treasury"]) < cost:
		return {}
	nation["treasury"] = int(nation["treasury"]) - cost
	next_army_id += 1
	var unit_name := "%s %dth Brigade" % [owner.left(2).to_upper(), next_army_id % 90 + 10]
	var created := {
		"id": next_army_id,
		"name": unit_name,
		"owner": owner,
		"node": node_id,
		"strength": 75,
		"max_strength": 100,
		"mp": 3,
		"supplied": true,
		"supply_pct": 100,
		"moved": false,
	}
	armies.append(created)
	return created


func _resolve_battle(
	attacker: Dictionary, defenders: Array[Dictionary], target: Dictionary
) -> Dictionary:
	var def_total := 0
	for d: Dictionary in defenders:
		var d_sup := 1.0 if bool(d["supplied"]) else 0.65
		def_total += int(round(float(int(d["strength"])) * d_sup))
	if (target["kind"] as String) == "airbase" or (target["kind"] as String) == "capital":
		def_total = int(round(float(def_total) * 1.12))

	var atk_sup := 1.0 if bool(attacker["supplied"]) else 0.65
	var atk_eff := float(int(attacker["strength"])) * atk_sup * rng.randf_range(0.92, 1.10)
	var def_eff := float(maxi(1, def_total)) * rng.randf_range(0.92, 1.08)

	if atk_eff >= def_eff:
		var loss := clampi(int(round(def_eff * 0.42)), 10, int(attacker["strength"]) - 8)
		attacker["strength"] = maxi(10, int(attacker["strength"]) - loss)
		attacker["node"] = target["id"]
		for d: Dictionary in defenders:
			armies.erase(d)
		target["owner"] = attacker["owner"]
		recompute_income()
		return {
			"battle": true,
			"won": true,
			"captured": true,
			"geo": Vector2(float(target["lon"]), float(target["lat"])),
			"label": "%s WON" % (attacker["owner"] as String).to_upper(),
			"summary":
			(
				"[color=#4ADE80]BATTLE at %s:[/color] %s won (-%d str) & captured!"
				% [target["name"], attacker["name"], loss]
			),
		}

	var atk_loss := clampi(int(round(def_eff * 0.55)), 15, int(attacker["strength"]))
	attacker["strength"] = maxi(0, int(attacker["strength"]) - atk_loss)
	if int(attacker["strength"]) <= 0:
		armies.erase(attacker)
	var def_loss := clampi(int(round(atk_eff * 0.35)), 8, 40)
	var lead: Dictionary = defenders[0]
	lead["strength"] = maxi(12, int(lead["strength"]) - def_loss)
	return {
		"battle": true,
		"won": false,
		"captured": false,
		"geo": Vector2(float(target["lon"]), float(target["lat"])),
		"label": "%s HELD" % (target["owner"] as String).to_upper(),
		"summary":
		(
			"[color=#F87171]BATTLE at %s:[/color] %s repulsed (-%d / -%d str)"
			% [target["name"], attacker["name"], atk_loss, def_loss]
		),
	}


## Returns total hostile army strength stationed at node_id.
func enemy_strength_at(node_id: String, attacker_nation: String) -> int:
	var total := 0
	for a: Dictionary in armies_at(node_id):
		if not are_allied(attacker_nation, a["owner"] as String):
			total += int(a["strength"])
	return total


## Returns bonus score if node_id borders an enemy-owned node.
func front_proximity_bonus(node_id: String, owner: String) -> int:
	for step: Dictionary in adj[node_id] as Array:
		var nb: Dictionary = nodes_by_id[step["to"] as String]
		if not are_allied(owner, nb["owner"] as String):
			return 22
	return 0


## Picks the closest strategic node (or army chit above it) to a screen position.
func pick_node(map_view: CampaignMapView, click_screen: Vector2) -> String:
	var best_id := ""
	var best_d := 26.0
	for n: Dictionary in nodes:
		var pos := map_view.geo_to_screen(Vector2(float(n["lon"]), float(n["lat"])))
		var d := minf(
			click_screen.distance_to(pos), click_screen.distance_to(pos + Vector2(0.0, -18.0))
		)
		if d < best_d:
			best_d = d
			best_id = n["id"] as String
	return best_id
