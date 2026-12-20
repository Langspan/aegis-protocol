## Full Campaign operations screen (Variant C — Fronts).
## Hosts the ops-room map canvas, top turn/action bar, inspector panel, log, and battle dialog.
class_name CampaignScreen
extends Control

signal battle_requested(setup: Dictionary)
signal return_to_menu_requested

var sim: CampaignSim
var map_canvas: CampaignMapCanvas
var battle_dialog: CampaignBattleDialog
var push_button: Button
var rail_button: Button
var raise_button: Button
var end_turn_button: Button
var save_button: Button
var menu_button: Button
var template_option: OptionButton

var _turn_label := Label.new()
var _treasury_label := Label.new()
var _status_label := Label.new()
var _inspector_label := RichTextLabel.new()
var _standings_label := RichTextLabel.new()
var _log_label := RichTextLabel.new()
var _victory_panel := PanelContainer.new()
var _victory_title := Label.new()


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


## Refreshes every HUD label, inspector card, button state, and map overlay from CampaignSim.
func refresh_ui() -> void:
	if sim == null:
		return
	var usa: Dictionary = sim.nations[sim.player_nation]
	_turn_label.text = "TURN %d" % sim.turn
	_treasury_label.text = (
		"%s   %s (+$%d/turn)   |   Active Fronts: %d"
		% [
			str(usa["name"]),
			UiTheme.format_credits(int(usa["treasury"])),
			int(usa["income"]),
			sim.fronts.size(),
		]
	)
	_refresh_buttons(int(usa["treasury"]))
	_inspector_label.text = CampaignMapDraw.format_inspector(
		sim, map_canvas.selected_front_id, map_canvas.selected_region_id
	)
	_standings_label.text = CampaignMapDraw.format_standings(sim)
	var start_idx := maxi(0, sim.log_entries.size() - 6)
	var recent: Array[String] = []
	for i: int in range(start_idx, sim.log_entries.size()):
		recent.append(sim.log_entries[i])
	_log_label.text = "\n".join(recent)
	_victory_panel.visible = sim.winner_team != -1
	if sim.winner_team == 0:
		_victory_title.text = "CAMPAIGN VICTORY — COALITION PREVAILS"
	elif sim.winner_team == 1:
		_victory_title.text = "CAMPAIGN DEFEAT — FRONTS COLLAPSED"
	map_canvas.queue_redraw()


func _bind_sim() -> void:
	map_canvas.sim = sim
	map_canvas.selected_region_id = ""
	map_canvas.selected_front_id = ""
	map_canvas.selected_division_id = -1
	map_canvas.battle_flashes.clear()
	battle_dialog.visible = false
	_status_label.text = ""


func _build_layout() -> void:
	map_canvas = CampaignMapCanvas.new()
	map_canvas.front_clicked.connect(_on_front_clicked)
	map_canvas.region_clicked.connect(_on_region_clicked)
	map_canvas.empty_clicked.connect(_on_empty_clicked)
	add_child(map_canvas)

	_build_top_bar()
	_build_right_panel()
	_build_log_panel()

	battle_dialog = CampaignBattleDialog.new()
	battle_dialog.fight_chosen.connect(_on_fight_battle)
	battle_dialog.auto_resolve_chosen.connect(_on_auto_resolve)
	add_child(battle_dialog)
	_build_victory_banner()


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

	for entry: Array in [
		["World", "world"], ["E. Europe", "europe"], ["Mid East", "mideast"], ["E. Asia", "asia"]
	]:
		var btn := Button.new()
		btn.text = str(entry[0])
		btn.focus_mode = Control.FOCUS_NONE
		var t_key := str(entry[1])
		btn.pressed.connect(func() -> void: map_canvas.focus_theater(t_key))
		hbox.add_child(btn)

	push_button = _make_action_btn("Push Front", _on_push_pressed)
	rail_button = _make_action_btn("Upgrade Rail $200", _on_rail_pressed)
	raise_button = _make_action_btn("Raise Div $240", _on_raise_pressed)
	save_button = _make_action_btn("Save", func() -> void: save_campaign())
	menu_button = _make_action_btn("Menu", func() -> void: return_to_menu_requested.emit())
	end_turn_button = _make_action_btn("END TURN", _on_end_turn_pressed)
	end_turn_button.add_theme_stylebox_override(
		"normal", UiTheme.make_box(Color(0.10, 0.34, 0.24), UiTheme.COL_READY, 1, 2, 2, 10.0, 5.0)
	)
	for b: Button in [
		push_button, rail_button, raise_button, save_button, menu_button, end_turn_button
	]:
		hbox.add_child(b)


func _build_right_panel() -> void:
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	panel.offset_left = -316.0
	panel.offset_top = 60.0
	panel.offset_right = -8.0
	panel.offset_bottom = -8.0
	panel.add_theme_stylebox_override("panel", UiTheme.make_shell(CampaignMapCanvas.BLUE_ACCENT))
	add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	_setup_rich(_inspector_label, 12)
	_inspector_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(_inspector_label)

	var raise_row := HBoxContainer.new()
	raise_row.add_theme_constant_override("separation", 6)
	var rlbl := Label.new()
	rlbl.text = "Raise type:"
	raise_row.add_child(UiTheme.style_label(rlbl, 11, UiTheme.COL_TEXT_MUTED))
	template_option = OptionButton.new()
	template_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for k: String in CampaignWorldData.DIVISION_TEMPLATES:
		template_option.add_item(CampaignWorldData.template_name(k))
	template_option.selected = 1
	raise_row.add_child(template_option)
	vbox.add_child(raise_row)

	_setup_rich(_standings_label, 11)
	_standings_label.custom_minimum_size = Vector2(0.0, 126.0)
	vbox.add_child(_standings_label)

	var legend := RichTextLabel.new()
	_setup_rich(legend, 10)
	legend.custom_minimum_size = Vector2(0.0, 88.0)
	legend.text = (
		"[b][color=#38BDF8]OPS CONTROLS[/color][/b]\n"
		+ "Click Front -> Push Front (Fight or Auto-resolve)\n"
		+ "Click Blue region -> click friendly region to rail-redeploy\n"
		+ "Wheel / Pinch / Two-finger: Zoom · Drag: Pan\n"
		+ "Push front to 100% to capture enemy region."
	)
	vbox.add_child(legend)


func _build_log_panel() -> void:
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	panel.offset_left = 10.0
	panel.offset_top = -132.0
	panel.offset_right = 560.0
	panel.offset_bottom = -10.0
	var sb := UiTheme.make_box(UiTheme.COL_BG_SHELL, UiTheme.COL_BORDER, 1, 2, 1, 10.0, 6.0)
	panel.add_theme_stylebox_override("panel", sb)
	add_child(panel)
	_setup_rich(_log_label, 11)
	panel.add_child(_log_label)


func _build_victory_banner() -> void:
	_victory_panel.set_anchors_preset(Control.PRESET_CENTER)
	_victory_panel.custom_minimum_size = Vector2(460.0, 120.0)
	_victory_panel.visible = false
	var sb := UiTheme.make_box(UiTheme.COL_BG_SHELL, UiTheme.COL_CREDITS, 2, 3, 2, 20.0, 14.0)
	_victory_panel.add_theme_stylebox_override("panel", sb)
	var rows := VBoxContainer.new()
	rows.alignment = BoxContainer.ALIGNMENT_CENTER
	rows.add_theme_constant_override("separation", 10)
	_victory_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rows.add_child(UiTheme.style_label(_victory_title, 18, UiTheme.COL_CREDITS))
	var back := _make_action_btn(
		"Return to Start Menu", func() -> void: return_to_menu_requested.emit()
	)
	back.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	rows.add_child(back)
	_victory_panel.add_child(rows)
	add_child(_victory_panel)


func _on_front_clicked(front_id: String) -> void:
	map_canvas.selected_front_id = front_id
	map_canvas.selected_division_id = -1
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
		var res := sim.issue(cmd)
		if bool(res.get("ok", false)):
			map_canvas.selected_region_id = region_id
			map_canvas.selected_division_id = -1
			refresh_ui()
			return
	map_canvas.selected_region_id = region_id
	map_canvas.selected_front_id = ""
	map_canvas.selected_division_id = -1
	if sim.region_team(region_id) == 0:
		for d: Dictionary in sim.divisions_in(region_id):
			if not bool(d["moved"]):
				map_canvas.selected_division_id = int(d["id"])
				break
	refresh_ui()


func _on_empty_clicked() -> void:
	map_canvas.selected_region_id = ""
	map_canvas.selected_front_id = ""
	map_canvas.selected_division_id = -1
	refresh_ui()


func _on_push_pressed() -> void:
	var fid := map_canvas.selected_front_id
	if sim == null or fid == "":
		return
	var front := sim.find_front(fid)
	if front.is_empty() or bool(front["pushed_this_turn"]):
		return
	if sim.is_front_contested(fid):
		var setup := CampaignBattle.build_setup(sim, fid, 0)
		battle_dialog.open_for_setup(setup)
	else:
		_on_auto_resolve(fid)


func _on_fight_battle(setup: Dictionary) -> void:
	battle_requested.emit(setup)


func _on_auto_resolve(front_id: String) -> void:
	var res := sim.issue(CampaignCommand.push_front(sim.player_nation, front_id))
	_record_flash_from_result(res)
	if sim.find_front(map_canvas.selected_front_id).is_empty():
		map_canvas.selected_front_id = ""
	refresh_ui()


func _on_rail_pressed() -> void:
	var rid := map_canvas.selected_region_id
	if sim == null or rid == "":
		return
	sim.issue(CampaignCommand.upgrade_rail(sim.player_nation, rid))
	refresh_ui()


func _on_raise_pressed() -> void:
	var rid := map_canvas.selected_region_id
	if sim == null or rid == "":
		return
	var tmpl := CampaignWorldData.DIVISION_TEMPLATES[template_option.selected]
	sim.issue(CampaignCommand.raise_division(sim.player_nation, rid, tmpl))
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
	var can_push := (
		not front.is_empty()
		and not bool(front["pushed_this_turn"])
		and sim.strength_in(str(front["a"])) > 0
		and sim.winner_team == -1
	)
	push_button.disabled = not can_push
	var rid := map_canvas.selected_region_id
	var is_blue := rid != "" and sim.region_team(rid) == 0 and sim.winner_team == -1
	rail_button.disabled = not (is_blue and cash >= CampaignSim.RAIL_UPGRADE_COST)
	raise_button.disabled = not (is_blue and cash >= CampaignSim.RAISE_COST)
	end_turn_button.disabled = sim.winner_team != -1


func _record_flash_from_result(res: Dictionary) -> void:
	if bool(res.get("ok", false)) and res.has("mid_mdeg"):
		var label := (
			"CAPTURED!"
			if bool(res.get("captured", false))
			else "PUSH %+d" % int(res.get("delta", 0))
		)
		map_canvas.battle_flashes.append({"mid_mdeg": res["mid_mdeg"], "label": label})


func _make_action_btn(text: String, cb: Callable) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.focus_mode = Control.FOCUS_NONE
	btn.pressed.connect(cb)
	return btn


func _setup_rich(rich: RichTextLabel, font_size: int) -> void:
	rich.bbcode_enabled = true
	rich.scroll_active = false
	rich.add_theme_font_size_override("normal_font_size", font_size)
	rich.add_theme_font_size_override("bold_font_size", font_size)
	rich.add_theme_color_override("default_color", UiTheme.COL_TEXT_PRIMARY)
