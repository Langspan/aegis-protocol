extends Control
## Variant C — Fronts: territory regions with dynamic front lines that push;
## logistics abstracted to a per-front supply percentage fed by rail capacity.

const PLAYER_NATION := "usa"
const RAIL_UPGRADE_COST := 200
const RAISE_COST := 240

var nations: Dictionary = {}
var regions: Array[Dictionary] = []
var regions_by_id: Dictionary = {}
var region_links: Array[Array] = []
var fronts: Array[Dictionary] = []
var armies: Array[Dictionary] = []
var map_view: CampaignMapView
var hud: CampaignHud
var turn: int = 1
var selected_region_id: String = ""
var selected_front_idx: int = -1
var selected_army_id: int = -1
var next_army_id: int = 300
var battle_flashes: Array[Dictionary] = []
var log_entries: Array[String] = []
var rng := RandomNumberGenerator.new()


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_init_world()
	_build_ui()
	rebuild_fronts()
	recompute_front_supply()
	_log("[color=#F472B6]Variant C (Fronts):[/color] Click a Front Line to push,")
	_log("or click a Blue region to rail-redeploy divisions & upgrade rail ($200)!")
	_refresh_ui()


## Advances one turn: AI upgrades rail and pushes fronts, pays regional income.
func end_turn() -> void:
	battle_flashes.clear()
	_run_ai_turns()
	turn += 1
	_apply_economy_tick()
	for a: Dictionary in armies:
		a["moved"] = false
	rebuild_fronts()
	recompute_front_supply()
	_log("[color=#FACC15]--- Turn %d: rail throughput refreshed & income paid ---[/color]" % turn)
	_refresh_ui()


## Rebuilds active opposing front lines while preserving push progress.
func rebuild_fronts() -> void:
	var old_progress: Dictionary = {}
	for f: Dictionary in fronts:
		old_progress[_front_key(f["a"] as String, f["b"] as String)] = int(f["progress"])
	fronts.clear()
	for pair: Array in region_links:
		var a_id: String = pair[0]
		var b_id: String = pair[1]
		var ta: int = _region_team(a_id)
		var tb: int = _region_team(b_id)
		if ta == tb:
			continue
		var blue_id := a_id if ta == 0 else b_id
		var red_id := b_id if ta == 0 else a_id
		var key := _front_key(blue_id, red_id)
		var entry := {
			"a": blue_id,
			"b": red_id,
			"progress": int(old_progress.get(key, 50)),
			"blue_supply": 100,
			"red_supply": 100,
		}
		fronts.append(entry)
	if selected_front_idx >= fronts.size():
		selected_front_idx = -1


## Computes per-front supply % from regional rail capacity vs army demand.
func recompute_front_supply() -> void:
	for f: Dictionary in fronts:
		f["blue_supply"] = region_supply_pct(f["a"] as String)
		f["red_supply"] = region_supply_pct(f["b"] as String)


## Launches an offensive across front_idx by attacker_team (0 = Blue, 1 = Red).
func push_front(front_idx: int, attacker_team: int) -> Dictionary:
	if front_idx < 0 or front_idx >= fronts.size():
		return {}
	var f: Dictionary = fronts[front_idx]
	var atk_reg_id: String = f["a"] as String if attacker_team == 0 else f["b"] as String
	var def_reg_id: String = f["b"] as String if attacker_team == 0 else f["a"] as String
	var atk_str := strength_in(atk_reg_id)
	if atk_str <= 0:
		return {}
	var def_str := maxi(25, strength_in(def_reg_id))
	var atk_sup: int = int(f["blue_supply"]) if attacker_team == 0 else int(f["red_supply"])
	var def_sup: int = int(f["red_supply"]) if attacker_team == 0 else int(f["blue_supply"])
	var atk_pow := float(atk_str) * (float(atk_sup) / 100.0) * rng.randf_range(0.92, 1.12)
	var def_pow := float(def_str) * (float(def_sup) / 100.0) * rng.randf_range(0.92, 1.08)

	var delta := clampi(int(round((atk_pow - def_pow * 0.72) * 0.28)), -12, 34)
	var prog: int = int(f["progress"]) + (delta if attacker_team == 0 else -delta)
	f["progress"] = clampi(prog, 0, 100)

	_apply_front_casualties(atk_reg_id, 10 if delta > 0 else 16)
	_apply_front_casualties(def_reg_id, 16 if delta > 0 else 8)

	var ra: Dictionary = regions_by_id[atk_reg_id]
	var rb: Dictionary = regions_by_id[def_reg_id]
	var mid := ((ra["center"] as Vector2) + (rb["center"] as Vector2)) * 0.5
	var captured := (
		(attacker_team == 0 and int(f["progress"]) >= 100)
		or (attacker_team == 1 and int(f["progress"]) <= 0)
	)
	if captured:
		rb["owner"] = ra["owner"]
		_apply_front_casualties(def_reg_id, 25)
		_log("[color=#4ADE80]BREAKTHROUGH:[/color] %s captured %s!" % [ra["name"], rb["name"]])
		rebuild_fronts()
	else:
		_log(
			(
				"FRONT %s vs %s (SUP %d%%/%d%%): push %+d -> %d%%"
				% [ra["name"], rb["name"], atk_sup, def_sup, delta, int(f["progress"])]
			)
		)
	battle_flashes.append({"geo": mid, "label": "PUSH %+d" % delta})
	recompute_front_supply()
	_refresh_ui()
	return {"delta": delta, "captured": captured}


## Redeploys an army to another allied region via strategic rail.
func redeploy_army(army_id: int, target_region_id: String) -> bool:
	var army := _find_army(army_id)
	if army.is_empty() or bool(army["moved"]) or not regions_by_id.has(target_region_id):
		return false
	var a_team: int = int((nations[army["owner"] as String] as Dictionary)["team"])
	if a_team != _region_team(target_region_id):
		return false
	army["region"] = target_region_id
	army["moved"] = true
	recompute_front_supply()
	var t_name: String = (regions_by_id[target_region_id] as Dictionary)["name"]
	_log("Rail-redeployed %s to %s." % [army["name"], t_name])
	_refresh_ui()
	return true


## Upgrades regional rail capacity (+2) for the region's owner.
func upgrade_rail(region_id: String) -> bool:
	if not regions_by_id.has(region_id):
		return false
	var reg: Dictionary = regions_by_id[region_id]
	var nation: Dictionary = nations[reg["owner"] as String]
	if int(nation["treasury"]) < RAIL_UPGRADE_COST:
		return false
	nation["treasury"] = int(nation["treasury"]) - RAIL_UPGRADE_COST
	reg["rail_cap"] = int(reg["rail_cap"]) + 2
	recompute_front_supply()
	_log("[color=#38BDF8]RAIL UPGRADED:[/color] %s cap %d." % [reg["name"], int(reg["rail_cap"])])
	_refresh_ui()
	return true


## Returns supply % for region_id based on rail capacity vs stationed strength.
func region_supply_pct(region_id: String) -> int:
	var r: Dictionary = regions_by_id[region_id]
	var cap: int = int(r["rail_cap"]) * 32
	var demand := maxi(40, strength_in(region_id))
	return clampi(int(round(float(cap) * 100.0 / float(demand))), 25, 100)


## Returns total army strength stationed inside region_id.
func strength_in(region_id: String) -> int:
	var total := 0
	for a: Dictionary in armies:
		if (a["region"] as String) == region_id:
			total += int(a["strength"])
	return total


func _init_world() -> void:
	rng.seed = 303
	nations = CampaignWorld.make_nations()
	regions = CampaignRegions.make_regions()
	region_links = CampaignRegions.make_links()
	armies = CampaignRegions.make_armies()
	regions_by_id.clear()
	for r: Dictionary in regions:
		regions_by_id[r["id"] as String] = r
	_recompute_income()


func _build_ui() -> void:
	map_view = CampaignMapView.new()
	map_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	map_view.nations = nations
	map_view.overlay_drawer = Callable(self, "_draw_overlay")
	map_view.map_clicked.connect(_on_map_clicked)
	add_child(map_view)
	map_view.focus_theater("default")

	hud = CampaignHud.new()
	add_child(hud)
	hud.setup(
		"CAMPAIGN C — FRONTS",
		"Operational regions · Pushing front lines · Rail capacity feeds per-front supply %",
		[["push", "Push Front >>"], ["rail", "Upgrade Rail $200"], ["raise", "Raise Div $240"]]
	)
	hud.theater_selected.connect(func(t: String) -> void: map_view.focus_theater(t))
	hud.end_turn_pressed.connect(end_turn)
	hud.action_pressed.connect(_on_action)
	hud.set_legend(
		(
			"[b][color=#7DD3FC]FRONTS LEGEND[/color][/b]\n"
			+ "[color=#F43F5E]━━━[/color] Active Front Line (click to select)\n"
			+ "[color=#38BDF8]SUP %[/color] Rail capacity vs division demand\n"
			+ "Click Blue region -> click Blue region to redeploy\n"
			+ "Click Front -> [Push Front >>] to advance\n"
			+ "Reach 100% to capture the enemy region!"
		)
	)


func _on_map_clicked(geo: Vector2, button: int) -> void:
	if button != MOUSE_BUTTON_LEFT:
		return
	var click_s := map_view.geo_to_screen(geo)
	var picked_front := CampaignOverlayDraw.pick_front(map_view, fronts, regions_by_id, click_s)
	if picked_front != -1:
		selected_front_idx = picked_front
		selected_army_id = -1
		_refresh_ui()
		return
	var picked_reg := CampaignOverlayDraw.pick_region(map_view, regions, click_s)
	if picked_reg.is_empty():
		selected_region_id = ""
		selected_front_idx = -1
		selected_army_id = -1
		_refresh_ui()
		return
	if selected_army_id != -1 and picked_reg != selected_region_id:
		if redeploy_army(selected_army_id, picked_reg):
			selected_region_id = picked_reg
			selected_army_id = -1
			_refresh_ui()
			return
	selected_region_id = picked_reg
	selected_front_idx = -1
	selected_army_id = -1
	for a: Dictionary in armies:
		if (a["region"] as String) == picked_reg and _region_team(picked_reg) == 0:
			selected_army_id = int(a["id"])
			break
	_refresh_ui()


func _on_action(action_id: String) -> void:
	if action_id == "push" and selected_front_idx != -1:
		push_front(selected_front_idx, 0)
	elif action_id == "rail" and not selected_region_id.is_empty():
		if _region_team(selected_region_id) == 0:
			upgrade_rail(selected_region_id)
	elif action_id == "raise" and not selected_region_id.is_empty():
		var usa: Dictionary = nations[PLAYER_NATION]
		if _region_team(selected_region_id) == 0 and int(usa["treasury"]) >= RAISE_COST:
			usa["treasury"] = int(usa["treasury"]) - RAISE_COST
			next_army_id += 1
			var div := {
				"id": next_army_id,
				"name": "US %dth Div" % (next_army_id % 90),
				"owner": PLAYER_NATION,
				"region": selected_region_id,
				"strength": 80,
				"moved": false,
			}
			armies.append(div)
			recompute_front_supply()
			var r_name: String = (regions_by_id[selected_region_id] as Dictionary)["name"]
			_log("Raised division in %s." % r_name)
			_refresh_ui()


func _run_ai_turns() -> void:
	for r: Dictionary in regions:
		var owner: String = r["owner"]
		if owner == PLAYER_NATION:
			continue
		var rid: String = r["id"]
		var cash: int = int((nations[owner] as Dictionary)["treasury"])
		if region_supply_pct(rid) < 75 and cash >= RAIL_UPGRADE_COST:
			upgrade_rail(rid)
	for i: int in fronts.size():
		if i >= fronts.size():
			break
		var f: Dictionary = fronts[i]
		var red_s := strength_in(f["b"] as String)
		var blue_s := strength_in(f["a"] as String)
		if red_s >= blue_s - 10 and int(f["red_supply"]) >= 65:
			push_front(i, 1)


func _region_team(region_id: String) -> int:
	var owner: String = (regions_by_id[region_id] as Dictionary)["owner"]
	return int((nations[owner] as Dictionary)["team"])


func _apply_front_casualties(region_id: String, loss: int) -> void:
	for a: Dictionary in armies:
		if (a["region"] as String) == region_id:
			a["strength"] = maxi(15, int(a["strength"]) - loss)
			return


func _find_army(army_id: int) -> Dictionary:
	for a: Dictionary in armies:
		if int(a["id"]) == army_id:
			return a
	return {}


func _recompute_income() -> void:
	for nid: String in nations.keys():
		(nations[nid] as Dictionary)["income"] = 0
	for r: Dictionary in regions:
		var o: String = r["owner"]
		var cur: int = int((nations[o] as Dictionary)["income"])
		(nations[o] as Dictionary)["income"] = cur + int(r["income"])


func _apply_economy_tick() -> void:
	_recompute_income()
	for nid: String in nations.keys():
		var n: Dictionary = nations[nid]
		n["treasury"] = int(n["treasury"]) + int(n["income"])


func _draw_overlay(view: CampaignMapView) -> void:
	CampaignOverlayDraw.draw_fronts_overlay(
		view,
		regions,
		regions_by_id,
		nations,
		fronts,
		selected_region_id,
		selected_front_idx,
		Callable(self, "strength_in"),
		Callable(self, "region_supply_pct"),
		battle_flashes
	)


func _refresh_ui() -> void:
	var usa: Dictionary = nations[PLAYER_NATION]
	hud.set_header(
		turn,
		usa["name"] as String,
		int(usa["treasury"]),
		int(usa["income"]),
		"Active Fronts: %d" % fronts.size()
	)
	var r_counts: Dictionary = {}
	var s_totals: Dictionary = {}
	for r: Dictionary in regions:
		r_counts[r["owner"]] = int(r_counts.get(r["owner"], 0)) + 1
	for a: Dictionary in armies:
		s_totals[a["owner"]] = int(s_totals.get(a["owner"], 0)) + int(a["strength"])
	hud.set_standings(nations, r_counts, s_totals)
	hud.set_log(log_entries)

	var is_blue := not selected_region_id.is_empty() and _region_team(selected_region_id) == 0
	hud.set_action_enabled("push", selected_front_idx != -1)
	hud.set_action_enabled("rail", is_blue and int(usa["treasury"]) >= RAIL_UPGRADE_COST)
	hud.set_action_enabled("raise", is_blue and int(usa["treasury"]) >= RAISE_COST)
	hud.set_inspector(
		CampaignOverlayDraw.format_fronts_inspector(
			regions_by_id,
			nations,
			fronts,
			selected_front_idx,
			selected_region_id,
			Callable(self, "strength_in"),
			Callable(self, "region_supply_pct")
		)
	)
	map_view.queue_redraw()


func _front_key(a: String, b: String) -> String:
	return a + "|" + b if a < b else b + "|" + a


func _log(entry: String) -> void:
	log_entries.append(entry)
