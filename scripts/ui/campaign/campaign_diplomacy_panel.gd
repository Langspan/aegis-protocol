## Diplomacy & Escalation modal panel for CampaignScreen.
## Displays nations with relation bars and states, diplomatic actions with costs/effects,
## escalation ladder gauge (0-5) with triggers, front ceasefires, and recent diplomatic events.
class_name CampaignDiplomacyPanel
extends Control

signal command_requested(cmd: CampaignCommand)
signal closed

const PANEL_WIDTH := 960.0
const PANEL_HEIGHT := 660.0

var selected_nation_id: String = "turkey"
var close_button: Button
var improve_button: Button
var alliance_button: Button
var sanction_button: Button
var reinforce_button: Button
var ceasefire_front_option: OptionButton
var ceasefire_button: Button
var deescalate_button: Button
var nation_buttons: Dictionary = {}

var _sim: CampaignSim
var _resources_label := Label.new()
var _esc_title_label := Label.new()
var _esc_pips: Array[ColorRect] = []
var _nations_box := VBoxContainer.new()
var _target_header := RichTextLabel.new()
var _ceasefire_hint := Label.new()
var _events_label := RichTextLabel.new()
var _front_ids: Array[String] = []


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_ui()


## Opens the Diplomacy panel and refreshes every widget from CampaignSim.
func open_for(sim: CampaignSim) -> void:
	visible = true
	refresh(sim)


## Refreshes nations list, relation bars, action costs/effects, escalation gauge, and log.
func refresh(sim: CampaignSim) -> void:
	if sim == null:
		return
	_sim = sim
	var p_nat: Dictionary = sim.nations[sim.player_nation]
	_resources_label.text = (
		"%s  |  Treasury: %s  |  Influence: %d/%d (+%d/turn)"
		% [
			str(p_nat["name"]),
			UiTheme.format_credits(int(p_nat["treasury"])),
			int(p_nat.get("influence", 0)),
			CampaignDiplomacy.MAX_INFLUENCE,
			int(p_nat.get("influence_regen", 14)),
		]
	)
	_refresh_escalation(sim, int(p_nat.get("influence", 0)))
	_refresh_nations_list(sim)
	_refresh_selected_actions(sim)
	_refresh_ceasefire_section(sim)
	_refresh_events_log(sim)


func _build_ui() -> void:
	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.02, 0.03, 0.05, 0.76)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var shell := PanelContainer.new()
	shell.custom_minimum_size = Vector2(PANEL_WIDTH, PANEL_HEIGHT)
	shell.add_theme_stylebox_override("panel", UiTheme.make_shell(CampaignMapCanvas.BLUE_ACCENT))
	center.add_child(shell)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	shell.add_child(root)
	root.add_child(_build_header())
	root.add_child(_build_escalation_card())
	var split := HBoxContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation", 12)
	root.add_child(split)
	split.add_child(_build_nations_column())
	split.add_child(_build_actions_column())


func _build_header() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var title := Label.new()
	title.text = "DIPLOMACY & ESCALATION"
	row.add_child(UiTheme.style_label(title, 16, UiTheme.COL_PROGRESS))
	row.add_child(UiTheme.style_label(_resources_label, 12, UiTheme.COL_CREDITS, true))
	close_button = _make_btn("Close", _close_panel)
	close_button.custom_minimum_size = Vector2(84.0, 28.0)
	row.add_child(close_button)
	return row


func _build_escalation_card() -> Control:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override(
		"panel", UiTheme.make_box(UiTheme.COL_BG_CARD, UiTheme.COL_BORDER, 1, 2, 1, 10.0, 7.0)
	)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 5)
	card.add_child(vbox)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	top.add_child(UiTheme.style_label(_esc_title_label, 13, UiTheme.COL_CREDITS, true))
	deescalate_button = _make_btn(
		"Hot-line De-escalate (20 INF) -> -1 Lv",
		func() -> void: _emit_cmd(CampaignCommand.deescalate(_actor()))
	)
	top.add_child(deescalate_button)
	vbox.add_child(top)
	var steps_row := HBoxContainer.new()
	steps_row.add_theme_constant_override("separation", 6)
	_esc_pips.clear()
	for i: int in 6:
		var cell := VBoxContainer.new()
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell.add_theme_constant_override("separation", 2)
		var bar := ColorRect.new()
		bar.custom_minimum_size = Vector2(0.0, 10.0)
		cell.add_child(bar)
		_esc_pips.append(bar)
		var lbl := Label.new()
		lbl.text = "%d: %s" % [i, CampaignDiplomacy.ESCALATION_LABELS[i]]
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cell.add_child(UiTheme.style_label(lbl, 10, UiTheme.COL_TEXT_MUTED))
		steps_row.add_child(cell)
	vbox.add_child(steps_row)
	var triggers := Label.new()
	triggers.text = CampaignDiplomacy.ESCALATION_TRIGGERS_TEXT
	vbox.add_child(UiTheme.style_label(triggers, 11, UiTheme.COL_POWER_WARN))
	return card


func _build_nations_column() -> Control:
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(445.0, 0.0)
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override(
		"panel", UiTheme.make_box(UiTheme.COL_BG_CARD, UiTheme.COL_BORDER, 1, 2, 1, 8.0, 6.0)
	)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	card.add_child(vbox)
	var hdr := Label.new()
	hdr.text = "NATIONS & RELATIONS (-100 TO +100)"
	vbox.add_child(UiTheme.style_label(hdr, 12, UiTheme.COL_PROGRESS))
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(scroll)
	_nations_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_nations_box.add_theme_constant_override("separation", 4)
	scroll.add_child(_nations_box)
	return card


func _build_actions_column() -> Control:
	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 8)
	var act_card := PanelContainer.new()
	act_card.add_theme_stylebox_override(
		"panel", UiTheme.make_box(UiTheme.COL_BG_CARD, UiTheme.COL_BORDER, 1, 2, 1, 10.0, 8.0)
	)
	var act_box := VBoxContainer.new()
	act_box.add_theme_constant_override("separation", 6)
	act_card.add_child(act_box)
	CampaignInspector.setup_rich(_target_header, 12)
	_target_header.fit_content = true
	act_box.add_child(_target_header)
	improve_button = _make_btn(
		"Improve Relations",
		func() -> void: _emit_cmd(CampaignCommand.improve_relations(_actor(), selected_nation_id))
	)
	alliance_button = _make_btn(
		"Offer Alliance",
		func() -> void: _emit_cmd(CampaignCommand.offer_alliance(_actor(), selected_nation_id))
	)
	sanction_button = _make_btn("Impose Sanctions", _on_sanction_clicked)
	reinforce_button = _make_btn(
		"Request Reinforcements",
		func() -> void:
			_emit_cmd(CampaignCommand.request_reinforcements(_actor(), selected_nation_id))
	)
	for b: Button in [improve_button, alliance_button, sanction_button, reinforce_button]:
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(0.0, 30.0)
		act_box.add_child(b)
	vbox.add_child(act_card)

	var cf_card := PanelContainer.new()
	cf_card.add_theme_stylebox_override(
		"panel", UiTheme.make_box(UiTheme.COL_BG_CARD, UiTheme.COL_BORDER, 1, 2, 1, 10.0, 7.0)
	)
	var cf_box := VBoxContainer.new()
	cf_box.add_theme_constant_override("separation", 5)
	cf_card.add_child(cf_box)
	var cf_hdr := Label.new()
	cf_hdr.text = "LOCAL FRONT CEASEFIRE"
	cf_box.add_child(UiTheme.style_label(cf_hdr, 12, UiTheme.COL_CREDITS))
	var cf_row := HBoxContainer.new()
	cf_row.add_theme_constant_override("separation", 6)
	ceasefire_front_option = OptionButton.new()
	ceasefire_front_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ceasefire_front_option.focus_mode = Control.FOCUS_NONE
	cf_row.add_child(ceasefire_front_option)
	ceasefire_button = _make_btn("Ceasefire (20 INF)", _on_ceasefire_clicked)
	cf_row.add_child(ceasefire_button)
	cf_box.add_child(cf_row)
	cf_box.add_child(UiTheme.style_label(_ceasefire_hint, 11, UiTheme.COL_TEXT_MUTED))
	vbox.add_child(cf_card)

	var log_card := PanelContainer.new()
	log_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	log_card.add_theme_stylebox_override(
		"panel", UiTheme.make_box(UiTheme.COL_BG_RECESSED, UiTheme.COL_BORDER, 1, 2, 1, 10.0, 6.0)
	)
	var log_box := VBoxContainer.new()
	log_box.add_theme_constant_override("separation", 4)
	log_card.add_child(log_box)
	var log_hdr := Label.new()
	log_hdr.text = "RECENT DIPLOMATIC EVENTS"
	log_box.add_child(UiTheme.style_label(log_hdr, 11, UiTheme.COL_PROGRESS))
	CampaignInspector.setup_rich(_events_label, 11)
	_events_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	log_box.add_child(_events_label)
	vbox.add_child(log_card)
	return vbox


func _refresh_escalation(sim: CampaignSim, player_inf: int) -> void:
	var lvl := sim.escalation
	_esc_title_label.text = (
		"ESCALATION LADDER — LV %d/5: %s"
		% [lvl, CampaignDiplomacy.escalation_label(lvl).to_upper()]
	)
	_esc_title_label.add_theme_color_override(
		"font_color", CampaignDiplomacyWidgets.escalation_color(lvl)
	)
	for i: int in _esc_pips.size():
		_esc_pips[i].color = (
			CampaignDiplomacyWidgets.ESC_COLORS[i] if i <= lvl else Color(0.15, 0.20, 0.26, 0.85)
		)
	deescalate_button.disabled = (
		sim.winner_team != -1
		or sim.deescalated_this_turn
		or lvl <= CampaignDiplomacy.ESC_MIN
		or player_inf < CampaignDiplomacy.DEESCALATE_COST_INF
	)


func _refresh_nations_list(sim: CampaignSim) -> void:
	for child: Node in _nations_box.get_children():
		child.queue_free()
	nation_buttons.clear()
	var ordered: Array[String] = []
	for nid: String in CampaignWorldData.NEUTRAL_NATION_ORDER:
		if sim.nations.has(nid):
			ordered.append(nid)
	for nid: String in CampaignWorldData.NATION_ORDER:
		if nid != sim.player_nation and sim.nations.has(nid):
			ordered.append(nid)
	if not ordered.has(selected_nation_id) and not ordered.is_empty():
		selected_nation_id = ordered[0]
	for nid: String in ordered:
		var btn := CampaignDiplomacyWidgets.build_nation_row(
			sim, nid, nid == selected_nation_id, _on_nation_selected
		)
		_nations_box.add_child(btn)
		nation_buttons[nid] = btn


func _refresh_selected_actions(sim: CampaignSim) -> void:
	if not sim.nations.has(selected_nation_id):
		return
	var eval := CampaignDiplomacyActions.evaluate_alliance_offer(
		sim, sim.player_nation, selected_nation_id
	)
	_target_header.text = CampaignDiplomacyWidgets.format_target_brief(
		sim, selected_nation_id, eval
	)
	CampaignDiplomacyWidgets.refresh_action_buttons(
		sim,
		selected_nation_id,
		eval,
		improve_button,
		alliance_button,
		sanction_button,
		reinforce_button
	)


func _refresh_ceasefire_section(sim: CampaignSim) -> void:
	var prev_fid := ""
	if ceasefire_front_option.selected >= 0 and ceasefire_front_option.selected < _front_ids.size():
		prev_fid = _front_ids[ceasefire_front_option.selected]
	_front_ids.clear()
	ceasefire_front_option.clear()
	for f: Dictionary in sim.fronts:
		var fid := str(f["id"])
		var ra: Dictionary = sim.regions_by_id[str(f["a"])]
		var rb: Dictionary = sim.regions_by_id[str(f["b"])]
		var cf := CampaignDiplomacy.ceasefire_turns_left(sim, fid)
		var tag := " [TRUCE %dt]" % cf if cf > 0 else " (%d%%)" % int(f["progress"])
		_front_ids.append(fid)
		ceasefire_front_option.add_item(
			"%s vs %s%s" % [str(ra["short_name"]), str(rb["short_name"]), tag]
		)
	if _front_ids.is_empty():
		ceasefire_button.disabled = true
		_ceasefire_hint.text = "No active fronts available."
		return
	var sel_idx := maxi(0, _front_ids.find(prev_fid))
	ceasefire_front_option.select(sel_idx)
	var cur_fid := _front_ids[sel_idx]
	var cf_left := CampaignDiplomacy.ceasefire_turns_left(sim, cur_fid)
	var eval := CampaignDiplomacyActions.evaluate_ceasefire_offer(sim, sim.player_nation, cur_fid)
	ceasefire_button.disabled = (
		sim.winner_team != -1
		or cf_left > 0
		or sim.nation_influence(sim.player_nation) < CampaignDiplomacy.CEASEFIRE_COST_INF
	)
	if cf_left > 0:
		_ceasefire_hint.text = "Ceasefire active (%d turns remaining)." % cf_left
	else:
		var verdict := "Likely accepted" if bool(eval["accepted"]) else "Likely rejected"
		_ceasefire_hint.text = "Effect: 2-turn truce, -1 Escalation, +8 Rel · %s" % verdict


func _refresh_events_log(sim: CampaignSim) -> void:
	if sim.diplomacy_log.is_empty():
		_events_label.text = (
			"[color=#94A3B8]No diplomatic events yet. "
			+ "Court neutral nations or monitor escalation.[/color]"
		)
		return
	var start_idx := maxi(0, sim.diplomacy_log.size() - 8)
	var recent: Array[String] = []
	for i: int in range(sim.diplomacy_log.size() - 1, start_idx - 1, -1):
		recent.append("• " + sim.diplomacy_log[i])
	_events_label.text = "\n".join(recent)


func _on_nation_selected(nid: String) -> void:
	selected_nation_id = nid
	if _sim != null:
		refresh(_sim)


func _on_sanction_clicked() -> void:
	var active := sanction_button.text.begins_with("Impose")
	_emit_cmd(CampaignCommand.sanction_nation(_actor(), selected_nation_id, active))


func _on_ceasefire_clicked() -> void:
	if ceasefire_front_option.selected >= 0 and ceasefire_front_option.selected < _front_ids.size():
		_emit_cmd(
			CampaignCommand.offer_ceasefire(_actor(), _front_ids[ceasefire_front_option.selected])
		)


func _emit_cmd(cmd: CampaignCommand) -> void:
	command_requested.emit(cmd)


func _actor() -> String:
	return _sim.player_nation if _sim != null else CampaignSim.PLAYER_NATION


func _close_panel() -> void:
	visible = false
	closed.emit()


func _make_btn(text: String, cb: Callable) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.focus_mode = Control.FOCUS_NONE
	btn.pressed.connect(cb)
	return btn
