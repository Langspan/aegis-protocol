extends Control
## Variant B — Supply Range: depots project circular supply radii and convoy
## routes; logistics is about building forward depots and protecting convoys.

const PLAYER_NATION := "usa"
const DEPOT_RADIUS_DEG := 11.0
const RAID_RADIUS_DEG := 5.2
const DEPOT_COST := 180
const REINFORCE_COST := 150
const RAISE_COST := 250
const ATTRITION_LOSS := 12

var graph := CampaignGraph.new()
var map_view: CampaignMapView
var hud: CampaignHud
var turn: int = 1
var selected_army_id: int = -1
var selected_node_id: String = ""
var reachable: Dictionary = {}
var convoy_lines: Array[Dictionary] = []
var battle_flashes: Array[Dictionary] = []
var log_entries: Array[String] = []


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	graph.reset(202)
	for nid: String in ["ramstein", "doha", "okinawa", "rostov", "fuzhou"]:
		if graph.nodes_by_id.has(nid):
			(graph.nodes_by_id[nid] as Dictionary)["depot"] = true
	_build_ui()
	recompute_supply()
	_log("[color=#34D399]Variant B (Supply Range):[/color] Depots project bubbles + convoys.")
	_log("Build forward depots ($180) to extend reach & guard convoys from raiders!")
	_refresh_ui()


## Advances one turn: attrition, AI moves & depot builds, economy tick.
func end_turn() -> void:
	battle_flashes.clear()
	recompute_supply()
	_apply_supply_attrition()
	_run_ai_turns()
	turn += 1
	graph.apply_economy_tick()
	for a: Dictionary in graph.armies:
		a["mp"] = 3
		a["moved"] = false
	recompute_supply()
	selected_army_id = -1
	reachable.clear()
	_log("[color=#FACC15]--- Turn %d: depots resupply armies & pay income ---[/color]" % turn)
	_refresh_ui()


## Recomputes every army's nearest friendly depot, radius coverage, and convoy raids.
func recompute_supply() -> void:
	convoy_lines.clear()
	for a: Dictionary in graph.armies:
		var owner: String = a["owner"]
		var node: Dictionary = graph.nodes_by_id[a["node"] as String]
		var army_geo := Vector2(float(node["lon"]), float(node["lat"]))
		var best_depot: Dictionary = {}
		var best_dist := 999.0
		for n: Dictionary in graph.nodes:
			if not bool(n.get("depot", false)):
				continue
			if not graph.are_allied(owner, n["owner"] as String):
				continue
			var d := army_geo.distance_to(Vector2(float(n["lon"]), float(n["lat"])))
			if d < best_dist:
				best_dist = d
				best_depot = n

		if best_depot.is_empty() or best_dist > DEPOT_RADIUS_DEG:
			a["supplied"] = false
			a["supply_pct"] = 0
			a["raided"] = false
			a["depot_name"] = "OUT OF RANGE"
			continue

		var depot_geo := Vector2(float(best_depot["lon"]), float(best_depot["lat"]))
		var raided := _is_convoy_raided(owner, depot_geo, army_geo)
		a["raided"] = raided
		a["supplied"] = not raided
		a["supply_pct"] = 35 if raided else 100
		a["depot_name"] = best_depot["name"] as String
		if best_dist > 0.2:
			convoy_lines.append({"from": depot_geo, "to": army_geo, "raided": raided})


## Builds a forward supply depot at node_id for owner if affordable.
func build_depot(owner: String, node_id: String) -> bool:
	if not graph.nodes_by_id.has(node_id):
		return false
	var n: Dictionary = graph.nodes_by_id[node_id]
	var nation: Dictionary = graph.nations[owner]
	if (n["owner"] as String) != owner or bool(n.get("depot", false)):
		return false
	if int(nation["treasury"]) < DEPOT_COST:
		return false
	nation["treasury"] = int(nation["treasury"]) - DEPOT_COST
	n["depot"] = true
	recompute_supply()
	_log("[color=#34D399]DEPOT BUILT:[/color] %s hub at %s." % [nation["name"], n["name"]])
	_refresh_ui()
	return true


## Selects an army and highlights its reachable nodes.
func select_army(army_id: int) -> void:
	selected_army_id = army_id
	reachable.clear()
	var army := graph.find_army(army_id)
	if not army.is_empty():
		selected_node_id = army["node"] as String
		if (army["owner"] as String) == PLAYER_NATION:
			reachable = graph.reachable_nodes(army, 1, 2, 2)
	_refresh_ui()


## Moves selected US army to target_id if reachable.
func command_move(target_id: String) -> bool:
	var army := graph.find_army(selected_army_id)
	if army.is_empty() or not reachable.has(target_id):
		return false
	var info: Dictionary = reachable[target_id]
	var res := graph.move_or_attack(army, target_id, int(info["cost"]))
	_log(res["summary"] as String)
	if bool(res.get("battle", false)):
		battle_flashes.append({"geo": res["geo"], "label": res["label"]})
	recompute_supply()
	if graph.find_army(selected_army_id).is_empty():
		selected_army_id = -1
		reachable.clear()
	else:
		selected_node_id = army["node"] as String
		reachable = graph.reachable_nodes(army, 1, 2, 2)
	_refresh_ui()
	return true


func _is_convoy_raided(owner: String, depot_geo: Vector2, army_geo: Vector2) -> bool:
	if depot_geo.distance_to(army_geo) < 0.5:
		return false
	for enemy: Dictionary in graph.armies:
		if graph.are_allied(owner, enemy["owner"] as String):
			continue
		var en: Dictionary = graph.nodes_by_id[enemy["node"] as String]
		var e_geo := Vector2(float(en["lon"]), float(en["lat"]))
		var closest := Geometry2D.get_closest_point_to_segment(e_geo, depot_geo, army_geo)
		var near_end := closest.distance_to(army_geo) < 0.5 or closest.distance_to(depot_geo) < 0.5
		if not near_end and e_geo.distance_to(closest) <= RAID_RADIUS_DEG:
			return true
	return false


func _build_ui() -> void:
	map_view = CampaignMapView.new()
	map_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	map_view.nations = graph.nations
	map_view.overlay_drawer = Callable(self, "_draw_overlay")
	map_view.map_clicked.connect(_on_map_clicked)
	add_child(map_view)
	map_view.focus_theater("default")

	hud = CampaignHud.new()
	add_child(hud)
	hud.setup(
		"CAMPAIGN B — SUPPLY RANGE",
		"Circular depot bubbles · Convoy routes · Enemies raid exposed convoys",
		[["depot", "Build Depot $180"], ["reinforce", "Reinforce $150"], ["raise", "Raise $250"]]
	)
	hud.theater_selected.connect(func(t: String) -> void: map_view.focus_theater(t))
	hud.end_turn_pressed.connect(end_turn)
	hud.action_pressed.connect(_on_action)
	hud.set_legend(
		(
			"[b][color=#7DD3FC]SUPPLY RANGE LEGEND[/color][/b]\n"
			+ "[color=#34D399]O[/color] Depot Supply Bubble (11.0°)\n"
			+ "[color=#4ADE80]━━▶[/color] Active Convoy Route\n"
			+ "[color=#FB923C]┄┄![/color] Raided Convoy (enemy nearby)\n"
			+ "[color=#EF4444](!)[/color] Out of range / raided (-12 str)\n"
			+ "Click owned node -> Build Depot ($180)"
		)
	)


func _on_map_clicked(geo: Vector2, button: int) -> void:
	if button != MOUSE_BUTTON_LEFT:
		return
	var picked := graph.pick_node(map_view, map_view.geo_to_screen(geo))
	if picked.is_empty():
		selected_army_id = -1
		selected_node_id = ""
		reachable.clear()
		_refresh_ui()
		return
	if selected_army_id != -1 and reachable.has(picked):
		command_move(picked)
		return
	selected_node_id = picked
	var here := graph.armies_at(picked)
	selected_army_id = -1
	reachable.clear()
	for a: Dictionary in here:
		if (a["owner"] as String) == PLAYER_NATION:
			select_army(int(a["id"]))
			return
	if not here.is_empty():
		selected_army_id = int(here[0]["id"])
	_refresh_ui()


func _on_action(action_id: String) -> void:
	var usa: Dictionary = graph.nations[PLAYER_NATION]
	if action_id == "depot":
		build_depot(PLAYER_NATION, selected_node_id)
	elif action_id == "reinforce":
		var army := graph.find_army(selected_army_id)
		if army.is_empty() or (army["owner"] as String) != PLAYER_NATION:
			return
		if not bool(army["supplied"]) or int(usa["treasury"]) < REINFORCE_COST:
			return
		usa["treasury"] = int(usa["treasury"]) - REINFORCE_COST
		army["strength"] = mini(100, int(army["strength"]) + 25)
		_log("Convoy reinforced %s (+25 str)." % army["name"])
		_refresh_ui()
	elif action_id == "raise":
		if selected_node_id.is_empty() or not graph.nodes_by_id.has(selected_node_id):
			return
		var n: Dictionary = graph.nodes_by_id[selected_node_id]
		if (n["owner"] as String) != PLAYER_NATION:
			return
		var created := graph.raise_army(PLAYER_NATION, selected_node_id, RAISE_COST)
		if not created.is_empty():
			recompute_supply()
			_log("Raised %s at %s." % [created["name"], n["name"]])
			select_army(int(created["id"]))


func _apply_supply_attrition() -> void:
	var dead: Array[Dictionary] = []
	for a: Dictionary in graph.armies:
		if not bool(a["supplied"]):
			a["strength"] = maxi(0, int(a["strength"]) - ATTRITION_LOSS)
			var why := "CONVOY RAIDED" if bool(a.get("raided", false)) else "OUT OF RANGE"
			_log("[color=#FB923C]%s:[/color] %s -%d str" % [why, a["name"], ATTRITION_LOSS])
			if int(a["strength"]) <= 0:
				dead.append(a)
	for d: Dictionary in dead:
		graph.armies.erase(d)


func _run_ai_turns() -> void:
	for nid: String in ["poland", "ukraine", "russia", "iran", "china"]:
		var nation: Dictionary = graph.nations[nid]
		var mine: Array[Dictionary] = []
		for a: Dictionary in graph.armies:
			if (a["owner"] as String) == nid:
				mine.append(a)
		for a: Dictionary in mine:
			if not graph.armies.has(a):
				continue
			if not bool(a["supplied"]) and not bool(a.get("raided", false)):
				if int(nation["treasury"]) >= DEPOT_COST:
					build_depot(nid, a["node"] as String)
			var reach := graph.reachable_nodes(a, 1, 2, 2)
			var best_target := ""
			var best_score := 15
			for tgt: String in reach.keys():
				var info: Dictionary = reach[tgt]
				var score := 12
				if bool(info["hostile"]):
					var def_str := graph.enemy_strength_at(tgt, nid)
					score = (
						75 if def_str == 0 else (55 if int(a["strength"]) >= def_str + 5 else -35)
					)
				if score > best_score:
					best_score = score
					best_target = tgt
			if not best_target.is_empty():
				var cost: int = int((reach[best_target] as Dictionary)["cost"])
				var res := graph.move_or_attack(a, best_target, cost)
				if bool(res.get("battle", false)):
					battle_flashes.append({"geo": res["geo"], "label": res["label"]})
					_log(res["summary"] as String)
				recompute_supply()


func _draw_overlay(view: CampaignMapView) -> void:
	CampaignOverlayDraw.draw_depot_radii(view, graph.nodes, graph.nations, DEPOT_RADIUS_DEG)
	CampaignDraw.draw_edges(view, graph.nodes_by_id, graph.edges, {})
	CampaignOverlayDraw.draw_convoys(view, convoy_lines)
	CampaignDraw.draw_nodes(view, graph.nodes, graph.nations, selected_node_id, reachable, {}, true)
	CampaignDraw.draw_armies(
		view, graph.armies, graph.nodes_by_id, graph.nations, selected_army_id, PLAYER_NATION
	)
	CampaignDraw.draw_battles(view, battle_flashes)


func _refresh_ui() -> void:
	var usa: Dictionary = graph.nations[PLAYER_NATION]
	var depots := 0
	var raided := 0
	for n: Dictionary in graph.nodes:
		if bool(n.get("depot", false)) and (n["owner"] as String) == PLAYER_NATION:
			depots += 1
	for c: Dictionary in convoy_lines:
		if bool(c["raided"]):
			raided += 1
	hud.set_header(
		turn,
		usa["name"] as String,
		int(usa["treasury"]),
		int(usa["income"]),
		"US Depots: %d | Raided convoys: %d" % [depots, raided]
	)
	var standings := graph.compute_standings()
	hud.set_standings(
		graph.nations, standings["nodes"] as Dictionary, standings["strengths"] as Dictionary
	)
	hud.set_log(log_entries)

	var has_node := not selected_node_id.is_empty() and graph.nodes_by_id.has(selected_node_id)
	var node: Dictionary = graph.nodes_by_id[selected_node_id] if has_node else {}
	var is_mine := has_node and (node["owner"] as String) == PLAYER_NATION
	var no_depot := has_node and not bool(node.get("depot", false))
	var army := graph.find_army(selected_army_id)
	var can_reinf := (
		not army.is_empty()
		and (army["owner"] as String) == PLAYER_NATION
		and bool(army["supplied"])
		and int(usa["treasury"]) >= REINFORCE_COST
		and int(army["strength"]) < 100
	)
	hud.set_action_enabled("depot", is_mine and no_depot and int(usa["treasury"]) >= DEPOT_COST)
	hud.set_action_enabled("reinforce", can_reinf)
	hud.set_action_enabled("raise", is_mine and int(usa["treasury"]) >= RAISE_COST)
	hud.set_inspector(_inspector_text(army))
	map_view.queue_redraw()


func _inspector_text(army: Dictionary) -> String:
	var lines: Array[String] = ["[b][color=#7DD3FC]LOGISTICS INSPECTOR[/color][/b]"]
	if not selected_node_id.is_empty() and graph.nodes_by_id.has(selected_node_id):
		var n: Dictionary = graph.nodes_by_id[selected_node_id]
		var dep := (
			"[color=#34D399]ACTIVE DEPOT[/color]" if bool(n.get("depot", false)) else "No depot"
		)
		var o_name: String = (graph.nations[n["owner"] as String] as Dictionary)["name"]
		lines.append("[b]%s[/b] (%s)" % [n["name"], (n["kind"] as String).to_upper()])
		lines.append("Owner: %s · %s" % [o_name, dep])
	if not army.is_empty():
		var status := "[color=#4ADE80]SUPPLIED[/color]"
		if bool(army.get("raided", false)):
			status = "[color=#FB923C]CONVOY RAIDED (-12/turn)[/color]"
		elif not bool(army["supplied"]):
			status = "[color=#F87171]OUT OF RANGE (-12/turn)[/color]"
		lines.append("")
		lines.append("[b][color=#FDE047]%s[/color][/b]" % army["name"])
		lines.append("Strength: %d / 100 · MP: %d / 3" % [int(army["strength"]), int(army["mp"])])
		lines.append("Source: %s · %s" % [String(army.get("depot_name", "None")), status])
	else:
		lines.append("[color=#94A3B8]Click an army to move or owned city to build Depot.[/color]")
	return "\n".join(lines)


func _log(entry: String) -> void:
	log_entries.append(entry)
