## Reusable UiTheme widgets for Diplomacy: top-bar 0..5 Escalation Gauge,
## nation relation rows, and selected-nation diplomatic briefing formatter.
class_name CampaignDiplomacyWidgets
extends RefCounted

const ESC_COLORS: Array[Color] = [
	Color(0.22, 0.86, 0.46),
	Color(0.28, 0.72, 0.98),
	Color(0.98, 0.80, 0.28),
	Color(0.96, 0.56, 0.18),
	Color(0.95, 0.32, 0.24),
	Color(0.98, 0.14, 0.28),
]


## Returns the semantic UI color for an escalation level (0..5).
static func escalation_color(level: int) -> Color:
	return ESC_COLORS[clampi(level, 0, ESC_COLORS.size() - 1)]


## Returns the semantic UI color for a diplomatic relation state.
static func state_color(state: String) -> Color:
	match state:
		"allied":
			return UiTheme.COL_READY
		"friendly":
			return UiTheme.COL_PROGRESS
		"neutral":
			return UiTheme.COL_TEXT_MUTED
		"hostile":
			return UiTheme.COL_POWER_WARN
		"at_war":
			return UiTheme.COL_ALERT
		_:
			return UiTheme.COL_TEXT_MUTED


## Builds a compact 0-5 Escalation Gauge widget for the CampaignScreen top bar.
static func build_top_bar_gauge(on_clicked: Callable) -> Dictionary:
	var btn := Button.new()
	btn.focus_mode = Control.FOCUS_NONE
	btn.custom_minimum_size = Vector2(182.0, 34.0)
	btn.tooltip_text = CampaignDiplomacy.ESCALATION_TRIGGERS_TEXT
	btn.add_theme_stylebox_override(
		"normal", UiTheme.make_box(UiTheme.COL_BG_RECESSED, UiTheme.COL_BORDER, 1, 1, 1, 6.0, 2.0)
	)
	btn.pressed.connect(on_clicked)
	var vbox := VBoxContainer.new()
	vbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 2)
	btn.add_child(vbox)
	var lbl := Label.new()
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(UiTheme.style_label(lbl, 10, UiTheme.COL_CREDITS))
	var pips_row := HBoxContainer.new()
	pips_row.alignment = BoxContainer.ALIGNMENT_CENTER
	pips_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pips_row.add_theme_constant_override("separation", 3)
	var pips: Array[ColorRect] = []
	for _i: int in 6:
		var pip := ColorRect.new()
		pip.custom_minimum_size = Vector2(24.0, 6.0)
		pip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pips_row.add_child(pip)
		pips.append(pip)
	vbox.add_child(pips_row)
	return {"button": btn, "label": lbl, "pips": pips}


## Updates the top-bar Escalation Gauge colors, label, and trigger tooltip from CampaignSim.
static func refresh_top_bar_gauge(gauge: Dictionary, sim: CampaignSim) -> void:
	var lvl := sim.escalation
	var col := escalation_color(lvl)
	var lbl: Label = gauge["label"] as Label
	lbl.text = "ESC %d/5: %s" % [lvl, CampaignDiplomacy.escalation_label(lvl).to_upper()]
	lbl.add_theme_color_override("font_color", col)
	var pips: Array = gauge["pips"]
	for i: int in pips.size():
		var pip: ColorRect = pips[i] as ColorRect
		pip.color = ESC_COLORS[i] if i <= lvl else Color(0.16, 0.21, 0.27, 0.85)
	var btn: Button = gauge["button"] as Button
	var border := col if lvl >= 3 else UiTheme.COL_BORDER
	btn.add_theme_stylebox_override(
		"normal", UiTheme.make_box(UiTheme.COL_BG_RECESSED, border, 1, 2, 1, 6.0, 2.0)
	)
	btn.tooltip_text = (
		"Escalation Lv %d/5 (%s)\n%s"
		% [lvl, CampaignDiplomacy.escalation_label(lvl), CampaignDiplomacy.ESCALATION_TRIGGERS_TEXT]
	)


## Builds one clickable nation row showing coalition badge, relation bar (-100..100), and state.
static func build_nation_row(
	sim: CampaignSim, nid: String, is_selected: bool, on_select: Callable
) -> Button:
	var n: Dictionary = sim.nations[nid]
	var rel := CampaignDiplomacy.get_relation(sim, sim.player_nation, nid)
	var st := CampaignDiplomacy.relation_state(rel)
	var st_col := state_color(st)
	var team := int(n["team"])
	var tag := "NEU" if team == -1 else ("BLUE" if team == 0 else "RED")

	var btn := Button.new()
	btn.focus_mode = Control.FOCUS_NONE
	btn.custom_minimum_size = Vector2(0.0, 44.0)
	var bg := Color(0.14, 0.20, 0.28) if is_selected else UiTheme.COL_BG_RECESSED
	var bdr := UiTheme.COL_CREDITS if is_selected else UiTheme.COL_BORDER
	btn.add_theme_stylebox_override("normal", UiTheme.make_box(bg, bdr, 1, 2, 1, 8.0, 4.0))
	var target_id := nid
	btn.pressed.connect(func() -> void: on_select.call(target_id))

	var hbox := HBoxContainer.new()
	hbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_theme_constant_override("separation", 8)
	btn.add_child(hbox)

	var name_col := VBoxContainer.new()
	name_col.custom_minimum_size = Vector2(148.0, 0.0)
	name_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_col.alignment = BoxContainer.ALIGNMENT_CENTER
	var nm := Label.new()
	nm.text = str(n["name"])
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_col.add_child(UiTheme.style_label(nm, 12, UiTheme.COL_TEXT_PRIMARY))
	var sub := Label.new()
	var sanc_txt := " · SANC" if bool(n.get("sanctioned", false)) else ""
	sub.text = "[%s]%s" % [tag, sanc_txt]
	sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tag_col := (
		UiTheme.COL_CREDITS
		if team == -1
		else (CampaignMapCanvas.BLUE_ACCENT if team == 0 else CampaignMapCanvas.RED_ACCENT)
	)
	name_col.add_child(UiTheme.style_label(sub, 10, tag_col))
	hbox.add_child(name_col)

	var bar_wrap := VBoxContainer.new()
	bar_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar_wrap.alignment = BoxContainer.ALIGNMENT_CENTER
	var bar := ProgressBar.new()
	bar.min_value = -100.0
	bar.max_value = 100.0
	bar.value = float(rel)
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0.0, 10.0)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_theme_stylebox_override("fill", UiTheme.make_box(st_col, st_col, 0, 0, 0, 0.0, 0.0))
	bar_wrap.add_child(bar)
	hbox.add_child(bar_wrap)

	var score_lbl := Label.new()
	score_lbl.text = "%+d" % rel
	score_lbl.custom_minimum_size = Vector2(38.0, 0.0)
	score_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	score_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_child(UiTheme.style_label(score_lbl, 12, st_col))

	var state_lbl := Label.new()
	state_lbl.text = CampaignDiplomacy.relation_state_label(st).to_upper()
	state_lbl.custom_minimum_size = Vector2(72.0, 0.0)
	state_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	state_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_child(UiTheme.style_label(state_lbl, 10, st_col))
	return btn


## Formats BBCode target briefing for the selected nation in DiplomacyPanel.
static func format_target_brief(sim: CampaignSim, target_id: String, eval: Dictionary) -> String:
	var p := sim.player_nation
	var tn: Dictionary = sim.nations[target_id]
	var rel := CampaignDiplomacy.get_relation(sim, p, target_id)
	var st := CampaignDiplomacy.relation_state(rel)
	var t_team := int(tn["team"])
	var coal_lbl := (
		"Neutral Actor" if t_team == -1 else ("Blue Coalition" if t_team == 0 else "Red Coalition")
	)
	var sanc_tag := " [color=#F2473D](SANCTIONED)[/color]" if bool(tn["sanctioned"]) else ""
	var lines: Array[String] = [
		"[b][color=#FACC15]%s[/color][/b]  (%s)" % [str(tn["name"]), coal_lbl],
		(
			"Relation: [b]%+d (%s)[/b]  ·  Imports: +$%d/t%s"
			% [rel, CampaignDiplomacy.relation_state_label(st), int(tn["imports"]), sanc_tag]
		),
	]
	if t_team == -1:
		var verdict := (
			"[color=#38DB75]WILL ACCEPT[/color]"
			if bool(eval["accepted"])
			else "[color=#F5B82E]NEEDS %d[/color]" % int(eval["threshold"])
		)
		(
			lines
			. append(
				(
					"Alliance Score: %d/%d (%s) · Rel %+d, Fronts %+d, Pay %+d"
					% [
						int(eval["score"]),
						int(eval["threshold"]),
						verdict,
						int(eval["rel"]),
						int(eval["momentum"]),
						int(eval["econ"]),
					]
				)
			)
		)
	else:
		var kind_lbl := CampaignWorldData.template_name(
			CampaignWorldData.reinforce_kind_for(target_id)
		)
		var reg_id := CampaignDiplomacyActions.best_reinforcement_region(sim, target_id, 0)
		var reg_lbl := (
			str((sim.regions_by_id[reg_id] as Dictionary)["short_name"])
			if reg_id != "" and sim.regions_by_id.has(reg_id)
			else "Front"
		)
		lines.append("Expeditionary Force: %s -> %s" % [kind_lbl, reg_lbl])
	return "\n".join(lines)


## Refreshes the 4 target-nation action buttons with costs, effects, and disabled states.
static func refresh_action_buttons(
	sim: CampaignSim,
	target_id: String,
	eval: Dictionary,
	improve_btn: Button,
	alliance_btn: Button,
	sanction_btn: Button,
	reinforce_btn: Button
) -> void:
	var p := sim.player_nation
	var tn: Dictionary = sim.nations[target_id]
	var cash := sim.nation_treasury(p)
	var inf := sim.nation_influence(p)
	var st := CampaignDiplomacy.pair_state(sim, p, target_id)
	var t_team := int(tn["team"])
	var used := bool(sim.diplo_used_pairs.get(CampaignDiplomacy.sanction_key(p, target_id), false))
	improve_btn.text = (
		"Improve Relations ($%d, %d INF)  ->  +%d Rel%s"
		% [
			CampaignDiplomacy.IMPROVE_COST_CASH,
			CampaignDiplomacy.IMPROVE_COST_INF,
			CampaignDiplomacy.IMPROVE_DELTA,
			" [DONE THIS TURN]" if used else "",
		]
	)
	improve_btn.disabled = (
		sim.winner_team != -1
		or used
		or cash < CampaignDiplomacy.IMPROVE_COST_CASH
		or inf < CampaignDiplomacy.IMPROVE_COST_INF
	)
	var ally_tag := (
		" [ALREADY ALIGNED]"
		if t_team != -1
		else (
			" [LIKELY ACCEPT]"
			if bool(eval["accepted"])
			else " [SCORE %d/%d]" % [int(eval["score"]), int(eval["threshold"])]
		)
	)
	alliance_btn.text = (
		"Offer Alliance ($%d, %d INF)  ->  Join Blue%s"
		% [CampaignDiplomacy.ALLIANCE_COST_CASH, CampaignDiplomacy.ALLIANCE_COST_INF, ally_tag]
	)
	alliance_btn.disabled = (
		sim.winner_team != -1
		or t_team != -1
		or cash < CampaignDiplomacy.ALLIANCE_COST_CASH
		or inf < CampaignDiplomacy.ALLIANCE_COST_INF
	)
	var has_sanc := bool(
		sim.nation_sanctions.get(CampaignDiplomacy.sanction_key(p, target_id), false)
	)
	if has_sanc:
		sanction_btn.text = (
			"Lift Sanctions (Free)  ->  Restore Imports, +%d Rel"
			% CampaignDiplomacy.LIFT_SANCTION_REL_DELTA
		)
		sanction_btn.disabled = sim.winner_team != -1
	else:
		sanction_btn.text = (
			"Impose Sanctions (%d INF)  ->  -65%% Imports, %d Rel"
			% [CampaignDiplomacy.SANCTION_COST_INF, CampaignDiplomacy.SANCTION_REL_DELTA]
		)
		sanction_btn.disabled = (
			sim.winner_team != -1
			or t_team == sim.nation_team(p)
			or inf < CampaignDiplomacy.SANCTION_COST_INF
		)
	var cd := maxi(0, int(sim.reinforce_cooldowns.get(target_id, 0)))
	var cd_txt := " [CD %dt]" % cd if cd > 0 else ""
	reinforce_btn.text = (
		"Request Reinforcements ($%d, %d INF)  ->  +1 Ally Division%s"
		% [CampaignDiplomacy.REINFORCE_COST_CASH, CampaignDiplomacy.REINFORCE_COST_INF, cd_txt]
	)
	reinforce_btn.disabled = not (
		sim.winner_team == -1
		and t_team == sim.nation_team(p)
		and st == "allied"
		and cd == 0
		and cash >= CampaignDiplomacy.REINFORCE_COST_CASH
		and inf >= CampaignDiplomacy.REINFORCE_COST_INF
	)
