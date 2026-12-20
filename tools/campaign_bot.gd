## Real-input end-to-end Campaign bot (Fronts Milestone 3) using Viewport.push_input.
## Windowed with screenshots: godot --path . -s res://tools/campaign_bot.gd -- <out_dir>
## Headless check:            godot --headless --path . -s res://tools/campaign_bot.gd
extends SceneTree

const MAIN_SCENE := "res://scenes/main.tscn"
const PlaythroughInput := preload("res://tools/playthrough_input.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var out_dir := _parse_out_dir()
	var headless := DisplayServer.get_name() == "headless"
	var runner := BotRunner.new(self, out_dir, headless)
	var res := await runner.run_all()
	var failed := 0
	for s_v: Variant in res["steps"] as Array:
		var s := s_v as Dictionary
		var tag := "PASS" if bool(s["ok"]) else "FAIL"
		print("%s  Step %d: %s — %s" % [tag, int(s["num"]), str(s["title"]), str(s["detail"])])
		if not bool(s["ok"]):
			failed += 1
	var errs := res["errors"] as Array
	print("Errors logged: %d" % errs.size())
	quit(0 if failed == 0 and errs.is_empty() else 1)


func _parse_out_dir() -> String:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		return ""
	var out := ProjectSettings.globalize_path(args[0])
	DirAccess.make_dir_recursive_absolute(out)
	return out


class BotRunner:
	extends RefCounted
	var tree: SceneTree
	var io: RefCounted
	var spy: Logger
	var main: Node
	var start_menu: StartMenu
	var screen: CampaignScreen
	var steps: Array[Dictionary] = []

	func _init(scene_tree: SceneTree, capture_dir: String, is_headless: bool) -> void:
		tree = scene_tree
		io = PlaythroughInput.new(tree, capture_dir, is_headless)

	func run_all() -> Dictionary:
		spy = PlaythroughInput.ErrorSpy.new()
		OS.add_logger(spy)
		var old_size := tree.root.size
		tree.root.size = PlaythroughInput.VIEWPORT_SIZE
		var old_save := SaveStore.default_path
		var bot_save := OS.get_cache_dir().path_join("aegis_campaign_bot_save.json")
		SaveStore.default_path = bot_save
		DirAccess.remove_absolute(ProjectSettings.globalize_path(bot_save))

		main = (load(MAIN_SCENE) as PackedScene).instantiate()
		tree.root.add_child(main)
		await io.frames(5)
		start_menu = main.get_node("UI/StartMenu") as StartMenu
		screen = main.get("campaign_screen") as CampaignScreen

		await _step_start_campaign()
		await _step_zoom_and_pan()
		await _step_upgrade_rail()
		await _step_interdict_rail_link()
		await _step_toggle_sanctions()
		await _step_queue_division_and_wait()
		await _step_push_and_autoresolve()
		await _step_diplomacy_court_neutral_to_alliance()
		await _step_superweapon_battle_escalation()
		await _step_save_and_continue()

		main.queue_free()
		await io.frames(3)
		tree.root.size = old_size
		DirAccess.remove_absolute(ProjectSettings.globalize_path(bot_save))
		SaveStore.default_path = old_save
		OS.remove_logger(spy)
		UiTheme.clear_cache()
		ModelLibrary.clear_cache()
		var errs: Array = (spy.get("errors") as Array).duplicate()
		return {"steps": steps, "errors": errs}

	func _step_start_campaign() -> void:
		await io.shot("01_start_menu")
		var new_btn := _find_button(start_menu, "New campaign")
		var ok := new_btn != null
		if new_btn != null:
			await io.push_click(new_btn.get_global_rect().get_center())
			await io.frames(4)
		var world_btn := _find_button(screen, "World")
		if world_btn != null:
			await io.push_click(world_btn.get_global_rect().get_center())
			await io.frames(4)
		ok = ok and screen != null and screen.visible and screen.sim != null
		await io.shot("02_world_overview")
		_rec(
			1,
			"Start Campaign & World Zoom Readability",
			ok,
			(
				"visible=%s zoom=%.2f"
				% [
					screen.visible if screen != null else false,
					screen.map_canvas.get_zoom() if screen != null else 0.0,
				]
			)
		)

	func _step_zoom_and_pan() -> void:
		var eu_btn := _find_button(screen, "E. Europe")
		if eu_btn != null:
			await io.push_click(eu_btn.get_global_rect().get_center())
			await io.frames(4)
		await io.shot("03_europe_theater")
		var canvas := screen.map_canvas
		var z0 := canvas.get_zoom()
		var center := Vector2(640.0, 520.0)
		await io.push_wheel(center, MOUSE_BUTTON_WHEEL_UP, 2)
		var z_wheel := canvas.get_zoom()
		var pinch := InputEventMagnifyGesture.new()
		pinch.factor = 1.15
		pinch.position = center
		tree.root.get_viewport().push_input(pinch)
		await io.frames(3)
		var z_pinch := canvas.get_zoom()
		var c0 := canvas.get_center_geo()
		await io.push_drag(center, center + Vector2(90.0, -40.0))
		await io.frames(3)
		var c1 := canvas.get_center_geo()
		if eu_btn != null:
			await io.push_click(eu_btn.get_global_rect().get_center())
			await io.frames(4)
		var ok := z_wheel > z0 and z_pinch > z_wheel and c0.distance_to(c1) > 0.5
		_rec(
			2,
			"Zoom (wheel/pinch) & Drag Pan",
			ok,
			"zoom %.2f->%.2f->%.2f pan=%.1f" % [z0, z_wheel, z_pinch, c0.distance_to(c1)]
		)

	func _step_upgrade_rail() -> void:
		var canvas := screen.map_canvas
		var before_cap := int((screen.sim.regions_by_id["east_ukraine"] as Dictionary)["rail_cap"])
		var before_sup := screen.sim.region_supply_pct("east_ukraine")
		var pos := canvas.get_global_position() + canvas.region_screen_pos("east_ukraine")
		await io.push_click(pos)
		await io.frames(3)
		await io.push_click(screen.rail_button.get_global_rect().get_center())
		await io.frames(4)
		var after_cap := int((screen.sim.regions_by_id["east_ukraine"] as Dictionary)["rail_cap"])
		var after_sup := screen.sim.region_supply_pct("east_ukraine")
		await io.shot("04_region_rail_upgrade")
		var ok := after_cap == before_cap + 2 and after_sup > before_sup
		_rec(
			3,
			"Select Region & Upgrade Rail",
			ok,
			"cap %d->%d sup %d%%->%d%%" % [before_cap, after_cap, before_sup, after_sup]
		)

	func _step_interdict_rail_link() -> void:
		var asia_btn := _find_button(screen, "E. Asia")
		if asia_btn != null:
			await io.push_click(asia_btn.get_global_rect().get_center())
			await io.frames(4)
		var canvas := screen.map_canvas
		var lid := CampaignLogistics.link_id("north_china", "east_china")
		var lpos := canvas.get_global_position() + canvas.link_screen_pos(lid)
		await io.push_click(lpos)
		await io.frames(3)
		var selected_ok := canvas.selected_link_id == lid and not screen.interdict_button.disabled
		if selected_ok:
			await io.push_click(screen.interdict_button.get_global_rect().get_center())
			await io.frames(4)
		var status := CampaignLogistics.link_status(screen.sim, "north_china", "east_china")
		var ec_cut := not bool((screen.sim.regions_by_id["east_china"] as Dictionary)["supplied"])
		await io.shot("05_rail_interdicted_cut")
		var ok := selected_ok and status == "interdicted" and ec_cut
		_rec(
			4,
			"Cut Enemy Rail Link (Interdiction)",
			ok,
			"selected=%s status=%s east_china_cut=%s" % [selected_ok, status, ec_cut]
		)

	func _step_toggle_sanctions() -> void:
		var ru_imp0 := int((screen.sim.nations["russia"] as Dictionary)["imports"])
		await io.push_click(screen.sanctions_button.get_global_rect().get_center())
		await io.frames(4)
		var ru_imp1 := int((screen.sim.nations["russia"] as Dictionary)["imports"])
		await io.shot("06_economy_sanctions")
		var ok := screen.sim.is_team_sanctioned(1) and ru_imp1 < ru_imp0
		_rec(
			5,
			"National Economy & Coalition Sanctions",
			ok,
			"ru_imports %d->%d" % [ru_imp0, ru_imp1]
		)

	func _step_queue_division_and_wait() -> void:
		var eu_btn := _find_button(screen, "E. Europe")
		if eu_btn != null:
			await io.push_click(eu_btn.get_global_rect().get_center())
			await io.frames(4)
		var canvas := screen.map_canvas
		var nc_pos := canvas.get_global_position() + canvas.region_screen_pos("nato_central")
		await io.push_click(nc_pos)
		await io.frames(3)
		screen.template_option.select(0)
		screen.refresh_ui()
		await io.frames(2)
		var divs_before := screen.sim.divisions.size()
		await io.push_click(screen.queue_button.get_global_rect().get_center())
		await io.frames(4)
		var nc_reg: Dictionary = screen.sim.regions_by_id["nato_central"]
		var queued_ok := (nc_reg["production_queue"] as Array).size() == 1
		await io.shot("07_production_queued")
		await io.push_click(screen.end_turn_button.get_global_rect().get_center())
		await io.frames(4)
		await io.push_click(screen.end_turn_button.get_global_rect().get_center())
		await io.frames(4)
		var arrived_ok := (
			(nc_reg["production_queue"] as Array).is_empty()
			and screen.sim.divisions.size() > divs_before
		)
		await io.shot("08_division_arrived")
		var ok := queued_ok and arrived_ok
		_rec(
			6,
			"Queue Division & End Turns Until Arrival",
			ok,
			(
				"queued=%s divs %d->%d turn=%d"
				% [queued_ok, divs_before, screen.sim.divisions.size(), screen.sim.turn]
			)
		)

	func _step_push_and_autoresolve() -> void:
		var canvas := screen.map_canvas
		var fid := "east_ukraine__south_russia"
		if screen.sim.find_front(fid).is_empty():
			for f: Dictionary in screen.sim.fronts:
				if screen.sim.is_front_contested(str(f["id"])):
					fid = str(f["id"])
					break
		var before_prog := int(screen.sim.find_front(fid)["progress"])
		var fpos := canvas.get_global_position() + canvas.front_screen_pos(fid)
		await io.push_click(fpos)
		await io.frames(3)
		await io.push_click(screen.push_button.get_global_rect().get_center())
		await io.frames(4)
		var dialog_open := screen.battle_dialog.visible
		await io.shot("09_battle_choice_dialog")
		if dialog_open:
			await io.push_click(screen.battle_dialog.auto_button.get_global_rect().get_center())
			await io.frames(4)
		await io.shot("10_after_autoresolve")
		var f_after := screen.sim.find_front(fid)
		var moved := f_after.is_empty() or int(f_after["progress"]) != before_prog
		var ok := dialog_open and not screen.battle_dialog.visible and moved
		_rec(
			7,
			"Push Front & Auto-resolve",
			ok,
			(
				"dialog=%s prog=%d->%s"
				% [dialog_open, before_prog, str(f_after.get("progress", "captured"))]
			)
		)

	func _step_diplomacy_court_neutral_to_alliance() -> void:
		await io.push_click(screen.diplomacy_button.get_global_rect().get_center())
		await io.frames(4)
		var panel := screen.diplomacy_panel
		var opened := panel.visible
		var turkey_btn: Button = panel.nation_buttons.get("turkey") as Button
		if turkey_btn != null:
			await io.push_click(turkey_btn.get_global_rect().get_center())
			await io.frames(3)
		await io.shot("11_diplomacy_panel_open")
		var rel0 := CampaignDiplomacy.get_relation(screen.sim, "usa", "turkey")
		await io.push_click(panel.improve_button.get_global_rect().get_center())
		await io.frames(4)
		await io.push_click(panel.close_button.get_global_rect().get_center())
		await io.frames(3)
		await io.push_click(screen.end_turn_button.get_global_rect().get_center())
		await io.frames(4)
		await io.push_click(screen.diplomacy_button.get_global_rect().get_center())
		await io.frames(4)
		var turkey_btn2: Button = panel.nation_buttons.get("turkey") as Button
		if turkey_btn2 != null:
			await io.push_click(turkey_btn2.get_global_rect().get_center())
			await io.frames(3)
		if not panel.improve_button.disabled:
			await io.push_click(panel.improve_button.get_global_rect().get_center())
			await io.frames(4)
		var rel1 := CampaignDiplomacy.get_relation(screen.sim, "usa", "turkey")
		if not panel.alliance_button.disabled:
			await io.push_click(panel.alliance_button.get_global_rect().get_center())
			await io.frames(4)
		var allied := screen.sim.nation_team("turkey") == 0
		var divs_before := screen.sim.divisions.size()
		if allied and not panel.reinforce_button.disabled:
			await io.push_click(panel.reinforce_button.get_global_rect().get_center())
			await io.frames(4)
		var reinf_ok := screen.sim.divisions.size() > divs_before
		await io.shot("12_diplomacy_turkey_allied")
		await io.push_click(panel.close_button.get_global_rect().get_center())
		await io.frames(3)
		var ok := opened and rel1 > rel0 and allied and reinf_ok
		_rec(
			8,
			"Open Diplomacy, Court Neutral to Alliance & Reinforce",
			ok,
			"rel %d->%d allied=%s reinf=%s" % [rel0, rel1, allied, reinf_ok]
		)

	func _step_superweapon_battle_escalation() -> void:
		var esc_before := screen.sim.escalation
		var fid := "levant__west_iran"
		if screen.sim.find_front(fid).is_empty() and not screen.sim.fronts.is_empty():
			fid = str(screen.sim.fronts[0]["id"])
		(
			screen
			. apply_battle_result(
				{
					"front_id": fid,
					"attacker_won": true,
					"attacker_surv_pct": 75,
					"defender_surv_pct": 25,
					"superweapons_used": 1,
				}
			)
		)
		await io.frames(4)
		var esc_after := screen.sim.escalation
		await io.shot("13_escalation_after_superweapon")
		var ok := (
			esc_after > esc_before and screen.escalation_label.text.contains("%d/5" % esc_after)
		)
		_rec(
			9,
			"Escalation Rises After Superweapon Battle Result",
			ok,
			"escalation %d->%d (%s)" % [esc_before, esc_after, screen.escalation_label.text]
		)

	func _step_save_and_continue() -> void:
		await io.push_click(screen.save_button.get_global_rect().get_center())
		await io.frames(3)
		var saved_hash := screen.sim.state_hash()
		await io.push_click(screen.menu_button.get_global_rect().get_center())
		await io.frames(4)
		var cont_btn := _find_button(start_menu, "Continue campaign")
		var can_continue := cont_btn != null and not cont_btn.disabled
		if can_continue:
			await io.push_click(cont_btn.get_global_rect().get_center())
			await io.frames(4)
		var resumed_ok := (
			screen.visible and screen.sim != null and screen.sim.state_hash() == saved_hash
		)
		var ok := can_continue and resumed_ok
		_rec(
			10,
			"Save, Return to Menu & Continue",
			ok,
			"continue=%s hash_match=%s" % [can_continue, resumed_ok]
		)

	func _find_button(root: Node, label: String) -> Button:
		for n: Node in root.find_children("*", "Button", true, false):
			var b := n as Button
			if b != null and b.text == label:
				return b
		return null

	func _rec(num: int, title: String, ok: bool, detail: String) -> void:
		steps.append({"num": num, "title": title, "ok": ok, "detail": detail})
