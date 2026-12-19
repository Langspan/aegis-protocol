extends Control
## Variant A — Rail Network: move armies on real road/rail graphs (rail 3x faster),
## trace supply along friendly edges from capitals/hubs, and cut lines to starve foes.

const PLAYER_NATION := "usa"
const RAIL_COST := 1
const SEA_COST := 2
const ROAD_COST := 3
const REINFORCE_COST := 150
const RAISE_COST := 250
const ATTRITION_LOSS := 15
const SUPPLY_HUBS := [
	"norfolk", "warsaw", "kyiv", "moscow", "tehran", "beijing", "ramstein", "doha", "yokosuka"
]

var graph := CampaignGraph.new()
var map_view: CampaignMapView
var hud: CampaignHud
var turn: int = 1
var selected_army_id: int = -1
var selected_node_id: String = ""
var reachable: Dictionary = {}
var supplied_nodes: Dictionary = {}
var cut_edges: Dictionary = {}
var battle_flashes: Array[Dictionary] = []
var log_entries: Array[String] = []


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	graph.reset(101)
	_build_ui()
	recompute_supply()
	_log("[color=#38BDF8]Variant A (Rail Network):[/color] Click a US army, then a glowing ring.")
	_log("Rail = 1 MP (3x speed), Road = 3 MP. Cut enemy rail lines to starve pockets!")
	_refresh_ui()


## Advances one turn: cut-off attrition, AI moves, economy tick, MP reset.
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
	_log("[color=#FACC15]--- Turn %d: income paid across all 6 nations ---[/color]" % turn)
	_refresh_ui()


## Recomputes friendly supply connectivity from capitals/hubs along owned edges.
func recompute_supply() -> void:
	supplied_nodes.clear()
	cut_edges.clear()
	var team_supplied: Dictionary = {0: {}, 1: {}}
	for team: int in [0, 1]:
		var visited: Dictionary = {}
		var queue: Array[String] = []
		for hub_id: String in SUPPLY_HUBS:
			if not graph.nodes_by_id.has(hub_id):
				continue
			var n: Dictionary = graph.nodes_by_id[hub_id]
			if int((graph.nations[n["owner"] as String] as Dictionary)["team"]) == team:
				visited[hub_id] = true
				queue.append(hub_id)
		while not queue.is_empty():
			var cur: String = queue.pop_front()
			for step: Dictionary in graph.adj[cur] as Array:
				var nxt: String = step["to"]
				if visited.has(nxt):
					continue
				var nn: Dictionary = graph.nodes_by_id[nxt]
				if int((graph.nations[nn["owner"] as String] as Dictionary)["team"]) == team:
					visited[nxt] = true
					queue.append(nxt)
		team_supplied[team] = visited
		for nid: String in visited.keys():
			supplied_nodes[nid] = true

	for a: Dictionary in graph.armies:
		var team: int = int((graph.nations[a["owner"] as String] as Dictionary)["team"])
		var sup_map: Dictionary = team_supplied[team]
		a["supplied"] = sup_map.has(a["node"] as String)
		a["supply_pct"] = 100 if bool(a["supplied"]) else 0

	for e: Dictionary in graph.edges:
		var a_id: String = e["a"]
		var b_id: String = e["b"]
		if not supplied_nodes.has(a_id) or not supplied_nodes.has(b_id):
			var key := a_id + "|" + b_id if a_id < b_id else b_id + "|" + a_id
			cut_edges[key] = true


## Selects an army by id and updates its reachable rail/road highlights.
func select_army(army_id: int) -> void:
	selected_army_id = army_id
	reachable.clear()
	var army := graph.find_army(army_id)
	if not army.is_empty():
		selected_node_id = army["node"] as String
		if (army["owner"] as String) == PLAYER_NATION:
			reachable = graph.reachable_nodes(army, RAIL_COST, ROAD_COST, SEA_COST)
	_refresh_ui()


## Moves the currently selected US army to target_id if reachable.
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
		reachable = graph.reachable_nodes(army, RAIL_COST, ROAD_COST, SEA_COST)
	_refresh_ui()
	return true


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
		"CAMPAIGN A — RAIL NETWORK",
		"Rail 3x speed (1 MP) · Road 1x (3 MP) · Cut friendly rail edges to starve pockets",
		[["reinforce", "Reinforce $150"], ["raise", "Raise Army $250"]]
	)
	hud.theater_selected.connect(func(t: String) -> void: map_view.focus_theater(t))
	hud.end_turn_pressed.connect(end_turn)
	hud.action_pressed.connect(_on_action)
	hud.set_legend(
		(
			"[b][color=#7DD3FC]RAIL NETWORK LEGEND[/color][/b]\n"
			+ "[color=#67E8F9]━━[/color] Rail (1 MP, 3 hops/turn)\n"
			+ "[color=#FBBF24]━━[/color] Road (3 MP, 1 hop/turn)\n"
			+ "[color=#38BDF8]┄┄[/color] Sea/Air corridor (2 MP)\n"
			+ "[color=#F87171]┄┄[/color] Severed / Unsupplied line\n"
			+ "[color=#EF4444](!)[/color] Cut off: -15 str/turn, 65% fight\n"
			+ "Wheel: zoom · Right-drag: pan"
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
	if action_id == "reinforce":
		var army := graph.find_army(selected_army_id)
		if army.is_empty() or (army["owner"] as String) != PLAYER_NATION:
			return
		if not bool(army["supplied"]) or int(usa["treasury"]) < REINFORCE_COST:
			return
		usa["treasury"] = int(usa["treasury"]) - REINFORCE_COST
		army["strength"] = mini(100, int(army["strength"]) + 25)
		_log("Reinforced %s (+25 str, now %d)." % [army["name"], int(army["strength"])])
	elif action_id == "raise":
		if selected_node_id.is_empty() or not graph.nodes_by_id.has(selected_node_id):
			return
		var n: Dictionary = graph.nodes_by_id[selected_node_id]
		if (n["owner"] as String) != PLAYER_NATION or not supplied_nodes.has(selected_node_id):
			return
		var created := graph.raise_army(PLAYER_NATION, selected_node_id, RAISE_COST)
		if not created.is_empty():
			_log("Raised %s at %s." % [created["name"], n["name"]])
			select_army(int(created["id"]))
			return
	_refresh_ui()


func _apply_supply_attrition() -> void:
	var dead: Array[Dictionary] = []
	for a: Dictionary in graph.armies:
		if not bool(a["supplied"]):
			a["strength"] = maxi(0, int(a["strength"]) - ATTRITION_LOSS)
			var n_name: String = (graph.nodes_by_id[a["node"] as String] as Dictionary)["name"]
			_log(
				(
					"[color=#F87171]SUPPLY CUT:[/color] %s at %s -%d str (%d left)"
					% [a["name"], n_name, ATTRITION_LOSS, int(a["strength"])]
				)
			)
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
			if (
				int(a["strength"]) < 70
				and bool(a["supplied"])
				and int(nation["treasury"]) >= REINFORCE_COST
			):
				nation["treasury"] = int(nation["treasury"]) - REINFORCE_COST
				a["strength"] = mini(100, int(a["strength"]) + 25)
			var reach := graph.reachable_nodes(a, RAIL_COST, ROAD_COST, SEA_COST)
			var best_target := _pick_ai_target(a, nid, reach)
			if not best_target.is_empty():
				var cost: int = int((reach[best_target] as Dictionary)["cost"])
				var res := graph.move_or_attack(a, best_target, cost)
				if bool(res.get("battle", false)):
					battle_flashes.append({"geo": res["geo"], "label": res["label"]})
					_log(res["summary"] as String)
				elif bool(res.get("captured", false)):
					var t_name: String = (graph.nodes_by_id[best_target] as Dictionary)["name"]
					_log("[color=#FBBF24]%s[/color] seized %s!" % [a["name"], t_name])
				recompute_supply()


func _pick_ai_target(army: Dictionary, nid: String, reach: Dictionary) -> String:
	var best_target := ""
	var best_score := 10
	for tgt: String in reach.keys():
		var info: Dictionary = reach[tgt]
		var n: Dictionary = graph.nodes_by_id[tgt]
		var score := 0
		if bool(info["hostile"]):
			var def_str := graph.enemy_strength_at(tgt, nid)
			var my_str: int = int(army["strength"])
			if def_str == 0:
				score = 80 + CampaignWorld.node_income(n["kind"] as String)
			elif my_str >= def_str + 5:
				score = 50 + (my_str - def_str)
			else:
				score = -40
		elif not bool(army["supplied"]) and supplied_nodes.has(tgt):
			score = 95
		else:
			score = graph.front_proximity_bonus(tgt, nid)
		if score > best_score:
			best_score = score
			best_target = tgt
	return best_target


func _draw_overlay(view: CampaignMapView) -> void:
	CampaignDraw.draw_edges(view, graph.nodes_by_id, graph.edges, cut_edges)
	CampaignDraw.draw_nodes(
		view, graph.nodes, graph.nations, selected_node_id, reachable, supplied_nodes, false
	)
	CampaignDraw.draw_armies(
		view, graph.armies, graph.nodes_by_id, graph.nations, selected_army_id, PLAYER_NATION
	)
	CampaignDraw.draw_battles(view, battle_flashes)


func _refresh_ui() -> void:
	var usa: Dictionary = graph.nations[PLAYER_NATION]
	var cut_count := 0
	for a: Dictionary in graph.armies:
		if not bool(a["supplied"]):
			cut_count += 1
	hud.set_header(
		turn,
		usa["name"] as String,
		int(usa["treasury"]),
		int(usa["income"]),
		"Cut-off armies: %d" % cut_count
	)
	var standings := graph.compute_standings()
	hud.set_standings(
		graph.nations, standings["nodes"] as Dictionary, standings["strengths"] as Dictionary
	)
	hud.set_log(log_entries)

	var army := graph.find_army(selected_army_id)
	var can_reinf := (
		not army.is_empty()
		and (army["owner"] as String) == PLAYER_NATION
		and bool(army["supplied"])
		and int(usa["treasury"]) >= REINFORCE_COST
		and int(army["strength"]) < 100
	)
	var has_node := not selected_node_id.is_empty() and graph.nodes_by_id.has(selected_node_id)
	var node_owner := (
		((graph.nodes_by_id[selected_node_id] as Dictionary)["owner"] as String) if has_node else ""
	)
	var can_raise := (
		node_owner == PLAYER_NATION
		and supplied_nodes.has(selected_node_id)
		and int(usa["treasury"]) >= RAISE_COST
	)
	hud.set_action_enabled("reinforce", can_reinf)
	hud.set_action_enabled("raise", can_raise)
	hud.set_inspector(_inspector_text(army))
	map_view.queue_redraw()


func _inspector_text(army: Dictionary) -> String:
	var lines: Array[String] = ["[b][color=#7DD3FC]OPERATIONAL INSPECTOR[/color][/b]"]
	if not selected_node_id.is_empty() and graph.nodes_by_id.has(selected_node_id):
		var n: Dictionary = graph.nodes_by_id[selected_node_id]
		var sup_txt := (
			"[color=#4ADE80]SUPPLIED[/color]"
			if supplied_nodes.has(selected_node_id)
			else "[color=#F87171]CUT OFF[/color]"
		)
		var o_name: String = (graph.nations[n["owner"] as String] as Dictionary)["name"]
		var inc := CampaignWorld.node_income(n["kind"] as String)
		lines.append("[b]%s[/b] (%s)" % [n["name"], (n["kind"] as String).to_upper()])
		lines.append("Owner: %s · Income: +$%d" % [o_name, inc])
		lines.append("Rail/Supply status: %s" % sup_txt)
	if not army.is_empty():
		var sup_tag := (
			"[color=#4ADE80]Connected[/color]"
			if bool(army["supplied"])
			else "[color=#F87171]CUT OFF (-15/turn)[/color]"
		)
		lines.append("")
		lines.append("[b][color=#FDE047]%s[/color][/b]" % army["name"])
		lines.append("Strength: %d / 100 · MP: %d / 3" % [int(army["strength"]), int(army["mp"])])
		lines.append("Supply: %s" % sup_tag)
	else:
		lines.append("[color=#94A3B8]Click a blue US army to view rail/road reach.[/color]")
	return "\n".join(lines)


func _log(entry: String) -> void:
	log_entries.append(entry)
