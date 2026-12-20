## Full Campaign operations screen (Variant C — Fronts).
## Hosts the ops-room map canvas, top turn/action bar, theater inspector, factory production queue,
## national economy/sanctions panel, log, and battle dialog.
class_name CampaignScreen
extends Control

signal battle_requested(setup: Dictionary)
signal return_to_menu_requested

var sim: CampaignSim
var map_canvas: CampaignMapCanvas
var battle_dialog: CampaignBattleDialog
var diplomacy_panel: CampaignDiplomacyPanel
var diplomacy_button: Button
var escalation_gauge_button: Button
var escalation_label: Label
var push_button: Button
var rail_button: Button
var interdict_button: Button
var end_turn_button: Button
var save_button: Button
var menu_button: Button
var queue_button: Button
var sanctions_button: Button
var factory_option: OptionButton
var template_option: OptionButton
var economy_nation_option: OptionButton

var _turn_label := Label.new()
var _treasury_label := Label.new()
var _status_label := Label.new()
var _inspector_label := RichTextLabel.new()
var _standings_label := RichTextLabel.new()
var _log_label: RichTextLabel
var _victory_panel: PanelContainer
var _victory_title: Label
var _victory_detail: Label
var _prod_ui: Dictionary = {}
var _econ_ui: Dictionary = {}
var _esc_gauge: Dictionary = {}


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UiTheme.for_team(CampaignMapCanvas.BLUE_ACCENT)
	_build_layout()


## Starts a fresh deterministic campaign and focuses the strategic map.
func start_new(campaign_seed: int = 303) -> void:
	sim = CampaignSim.new()
	sim.setup(campaign_seed)
	_bind_sim()
	map_canvas.focus_theater("default")
	refresh_ui()


## Loads the saved campaign from SaveStore; returns false if no saved campaign exists.
func load_saved(path: String = "") -> bool:
	var loaded := CampaignSerializer.load_from_store(path)
	if loaded == null:
		return false
	sim = loaded
	_bind_sim()
	map_canvas.focus_theater("default")
	refresh_ui()
	return true


## Saves the current campaign state via SaveStore.
func save_campaign(path: String = "") -> Error:
	if sim == null:
		return ERR_UNCONFIGURED
	var err := CampaignSerializer.save_to_store(sim, path)
	if err == OK:
		_status_label.text = "Saved (Turn %d)" % sim.turn
	return err


## Applies a completed real-time battle result back to the campaign map and auto-saves.
func apply_battle_result(result: Dictionary) -> Dictionary:
	if sim == null:
		return {"ok": false}
	var res := CampaignBattle.apply_result(sim, result)
	_record_flash_from_result(res)
	CampaignSerializer.save_to_store(sim)
	refresh_ui()
	return res


## Refreshes every HUD label, inspector card, production queue, economy panel, and map overlay.
func refresh_ui() -> void:
	if sim == null:
		return
	var usa: Dictionary = sim.nations[sim.player_nation]
	_turn_label.text = "TURN %d" % sim.turn
	_treasury_label.text = CampaignInspector.format_top_status(sim)
	CampaignDiplomacyWidgets.refresh_top_bar_gauge(_esc_gauge, sim)
	_refresh_buttons(int(usa["treasury"]))
	_inspector_label.text = CampaignInspector.format_inspector(
		sim,
		map_canvas.selected_front_id,
		map_canvas.selected_region_id,
		map_canvas.selected_link_id
	)
	CampaignPanels.refresh_production_panel(
		_prod_ui, sim, map_canvas.selected_region_id, _on_cancel_production
	)
	CampaignPanels.refresh_economy_panel(_econ_ui, sim)
	_standings_label.text = CampaignInspector.format_standings(sim)
	if diplomacy_panel.visible:
		diplomacy_panel.refresh(sim)
	_log_label.text = CampaignInspector.format_recent_log(sim, 6)
	CampaignInspector.update_victory_banner(
		_victory_panel, _victory_title, _victory_detail, sim.winner_team
	)
	map_canvas.queue_redraw()


func _bind_sim() -> void:
	map_canvas.sim = sim
	_select_target("", "", "")
	map_canvas.battle_flashes.clear()
	battle_dialog.visible = false
	diplomacy_panel.visible = false
	_status_label.text = ""


func _build_layout() -> void:
	map_canvas = CampaignMapCanvas.new()
	map_canvas.front_clicked.connect(
		func(fid: String) -> void: _pick_and_refresh(map_canvas.selected_region_id, fid, "")
	)
	map_canvas.link_clicked.connect(
		func(lid: String) -> void: _pick_and_refresh(map_canvas.selected_region_id, "", lid)
	)
	map_canvas.region_clicked.connect(_on_region_clicked)
	map_canvas.empty_clicked.connect(func() -> void: _pick_and_refresh("", "", ""))
	add_child(map_canvas)
	_build_top_bar()
	_build_right_panel()
	_log_label = CampaignInspector.build_log_panel(self)
	var vic := CampaignInspector.build_victory_banner(
		self, func() -> void: return_to_menu_requested.emit()
	)
	_victory_panel = vic["panel"] as PanelContainer
	_victory_title = vic["title"] as Label
	_victory_detail = vic["detail"] as Label
	battle_dialog = CampaignBattleDialog.new()
	battle_dialog.fight_chosen.connect(func(s: Dictionary) -> void: battle_requested.emit(s))
	battle_dialog.auto_resolve_chosen.connect(_on_auto_resolve)
	add_child(battle_dialog)
	diplomacy_panel = CampaignDiplomacyPanel.new()
	diplomacy_panel.command_requested.connect(_issue_and_refresh)
	add_child(diplomacy_panel)


func _build_top_bar() -> void:
	var bar := PanelContainer.new()
	bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	bar.offset_bottom = 54.0
	bar.add_theme_stylebox_override(
		"panel", UiTheme.make_box(UiTheme.COL_BG_SHELL, UiTheme.COL_BORDER, 1, 0, 2, 12.0, 6.0)
	)
	add_child(bar)
	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 8)
	bar.add_child(hbox)
	var title := Label.new()
	title.text = "CAMPAIGN: FRONTS"
	hbox.add_child(UiTheme.style_label(title, 15, UiTheme.COL_PROGRESS))
	hbox.add_child(UiTheme.style_label(_turn_label, 15, UiTheme.COL_CREDITS))
	hbox.add_child(UiTheme.style_label(_treasury_label, 12, UiTheme.COL_TEXT_PRIMARY, true))
	hbox.add_child(UiTheme.style_label(_status_label, 11, UiTheme.COL_READY))
	_esc_gauge = CampaignDiplomacyWidgets.build_top_bar_gauge(_on_diplomacy_pressed)
	escalation_gauge_button = _esc_gauge["button"] as Button
	escalation_label = _esc_gauge["label"] as Label
	hbox.add_child(escalation_gauge_button)
	for entry: Array in [
		["World", "world"], ["E. Europe", "europe"], ["Mid East", "mideast"], ["E. Asia", "asia"]
	]:
		var t_key := str(entry[1])
		_add_btn(hbox, str(entry[0]), func() -> void: map_canvas.focus_theater(t_key))
	diplomacy_button = _add_btn(hbox, "Diplomacy", _on_diplomacy_pressed)
	diplomacy_button.add_theme_stylebox_override(
		"normal", UiTheme.make_box(Color(0.11, 0.22, 0.34), UiTheme.COL_PROGRESS, 1, 2, 1, 8.0, 5.0)
	)
	push_button = _add_btn(hbox, "Push Front", _on_push_pressed)
	rail_button = _add_btn(hbox, "Upgrade Rail $200", _on_rail_pressed)
	interdict_button = _add_btn(hbox, "Interdict Rail", _on_interdict_pressed)
	save_button = _add_btn(hbox, "Save", func() -> void: save_campaign())
	menu_button = _add_btn(hbox, "Menu", func() -> void: return_to_menu_requested.emit())
	end_turn_button = _add_btn(hbox, "END TURN", _on_end_turn_pressed)
	end_turn_button.add_theme_stylebox_override(
		"normal", UiTheme.make_box(Color(0.10, 0.34, 0.24), UiTheme.COL_READY, 1, 2, 2, 10.0, 5.0)
	)


func _build_right_panel() -> void:
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	panel.offset_left = -344.0
	panel.offset_top = 60.0
	panel.offset_right = -8.0
	panel.offset_bottom = -8.0
	panel.add_theme_stylebox_override("panel", UiTheme.make_shell(CampaignMapCanvas.BLUE_ACCENT))
	add_child(panel)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.add_child(scroll)
	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 8)
	scroll.add_child(vbox)
	CampaignInspector.setup_rich(_inspector_label, 12)
	_inspector_label.fit_content = true
	_inspector_label.custom_minimum_size = Vector2(0.0, 146.0)
	vbox.add_child(_inspector_label)
	_prod_ui = CampaignPanels.build_production_panel(
		func(_i: int) -> void: refresh_ui(), _on_queue_pressed
	)
	factory_option = _prod_ui["factory_option"] as OptionButton
	template_option = _prod_ui["template_option"] as OptionButton
	queue_button = _prod_ui["queue_button"] as Button
	vbox.add_child(_prod_ui["panel"] as Control)
	_econ_ui = CampaignPanels.build_economy_panel(
		func(_i: int) -> void: refresh_ui(), _on_sanctions_pressed
	)
	economy_nation_option = _econ_ui["nation_option"] as OptionButton
	sanctions_button = _econ_ui["sanctions_button"] as Button
	vbox.add_child(_econ_ui["panel"] as Control)
	CampaignInspector.setup_rich(_standings_label, 11)
	_standings_label.fit_content = true
	vbox.add_child(_standings_label)


func _select_target(region_id: String, front_id: String, link_id: String) -> void:
	map_canvas.selected_region_id = region_id
	map_canvas.selected_front_id = front_id
	map_canvas.selected_link_id = link_id
	map_canvas.selected_division_id = -1


func _pick_and_refresh(region_id: String, front_id: String, link_id: String) -> void:
	_select_target(region_id, front_id, link_id)
	refresh_ui()


func _on_region_clicked(region_id: String) -> void:
	if (
		map_canvas.selected_division_id != -1
		and region_id != map_canvas.selected_region_id
		and sim.can_redeploy_to(map_canvas.selected_division_id, region_id)
	):
		var cmd := CampaignCommand.redeploy(
			sim.player_nation, map_canvas.selected_division_id, region_id
		)
		if bool(sim.issue(cmd).get("ok", false)):
			_select_target(region_id, map_canvas.selected_front_id, "")
			refresh_ui()
			return
	_select_target(region_id, "", "")
	if sim.region_team(region_id) == 0:
		for d: Dictionary in sim.divisions_in(region_id):
			if not bool(d["moved"]):
				map_canvas.selected_division_id = int(d["id"])
				break
	var reg: Dictionary = sim.regions_by_id[region_id]
	var own_idx := CampaignWorldData.NATION_ORDER.find(str(reg["owner"]))
	if own_idx >= 0:
		economy_nation_option.select(own_idx)
	refresh_ui()


func _on_push_pressed() -> void:
	var fid := map_canvas.selected_front_id
	if sim == null or fid == "":
		return
	var front := sim.find_front(fid)
	if front.is_empty() or bool(front["pushed_this_turn"]):
		return
	if sim.is_front_contested(fid):
		battle_dialog.open_for_setup(CampaignBattle.build_setup(sim, fid, 0))
	else:
		_on_auto_resolve(fid)


func _on_auto_resolve(front_id: String) -> void:
	var res := sim.issue(CampaignCommand.push_front(sim.player_nation, front_id))
	_record_flash_from_result(res)
	if sim.find_front(map_canvas.selected_front_id).is_empty():
		map_canvas.selected_front_id = ""
	refresh_ui()


func _on_rail_pressed() -> void:
	if map_canvas.selected_region_id != "":
		_issue_and_refresh(
			CampaignCommand.upgrade_rail(sim.player_nation, map_canvas.selected_region_id)
		)


func _on_interdict_pressed() -> void:
	if sim == null or map_canvas.selected_link_id == "":
		return
	var res := sim.issue(
		CampaignCommand.interdict_rail(sim.player_nation, map_canvas.selected_link_id)
	)
	if bool(res.get("ok", false)) and res.has("mid_mdeg"):
		map_canvas.battle_flashes.append({"mid_mdeg": res["mid_mdeg"], "label": "RAIL CUT!"})
	refresh_ui()


func _on_queue_pressed() -> void:
	var fac_rid := CampaignPanels.selected_factory_id(_prod_ui)
	if sim != null and fac_rid != "":
		var tmpl := CampaignWorldData.DIVISION_TEMPLATES[maxi(0, template_option.selected)]
		_issue_and_refresh(CampaignCommand.queue_production(sim.player_nation, fac_rid, tmpl))


func _on_cancel_production(region_id: String, queue_idx: int) -> void:
	if sim != null:
		_issue_and_refresh(
			CampaignCommand.cancel_production(sim.player_nation, region_id, queue_idx)
		)


func _on_sanctions_pressed() -> void:
	if sim != null:
		_issue_and_refresh(
			CampaignCommand.set_sanctions(sim.player_nation, 1, not sim.is_team_sanctioned(1))
		)


func _on_diplomacy_pressed() -> void:
	if sim == null:
		return
	if diplomacy_panel.visible:
		diplomacy_panel.visible = false
	else:
		diplomacy_panel.open_for(sim)


func _issue_and_refresh(cmd: CampaignCommand) -> void:
	if sim != null:
		sim.issue(cmd)
		refresh_ui()


func _on_end_turn_pressed() -> void:
	if sim == null:
		return
	map_canvas.battle_flashes.clear()
	sim.issue(CampaignCommand.end_turn(sim.player_nation))
	CampaignSerializer.save_to_store(sim)
	_status_label.text = "Auto-saved"
	refresh_ui()


func _refresh_buttons(cash: int) -> void:
	var front := sim.find_front(map_canvas.selected_front_id)
	push_button.disabled = not (
		not front.is_empty()
		and not bool(front["pushed_this_turn"])
		and CampaignDiplomacy.ceasefire_turns_left(sim, map_canvas.selected_front_id) == 0
		and sim.strength_in(str(front["a"])) > 0
		and sim.winner_team == -1
	)
	var rid := map_canvas.selected_region_id
	var is_blue := rid != "" and sim.region_team(rid) == 0 and sim.winner_team == -1
	rail_button.disabled = not (is_blue and cash >= CampaignSim.RAIL_UPGRADE_COST)
	interdict_button.disabled = not CampaignLogistics.can_interdict(
		sim, sim.player_nation, map_canvas.selected_link_id
	)
	end_turn_button.disabled = sim.winner_team != -1


func _record_flash_from_result(res: Dictionary) -> void:
	if bool(res.get("ok", false)) and res.has("mid_mdeg"):
		var label := (
			"CAPTURED!"
			if bool(res.get("captured", false))
			else "PUSH %+d" % int(res.get("delta", 0))
		)
		map_canvas.battle_flashes.append({"mid_mdeg": res["mid_mdeg"], "label": label})


func _add_btn(parent: Control, text: String, cb: Callable) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.focus_mode = Control.FOCUS_NONE
	btn.pressed.connect(cb)
	parent.add_child(btn)
	return btn
