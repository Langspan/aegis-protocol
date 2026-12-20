## BBCode text formatters for CampaignScreen's theater inspector and coalition standings.
class_name CampaignInspector
extends RefCounted


## Formats the right-hand theater inspector BBCode for the selected front, rail link, or region.
static func format_inspector(
	sim: CampaignSim,
	selected_front_id: String,
	selected_region_id: String,
	selected_link_id: String = ""
) -> String:
	var lines: Array[String] = ["[b][color=#38BDF8]THEATER INSPECTOR[/color][/b]"]
	var front := sim.find_front(selected_front_id)
	if not front.is_empty():
		var ra: Dictionary = sim.regions_by_id[str(front["a"])]
		var rb: Dictionary = sim.regions_by_id[str(front["b"])]
		lines.append("[b][color=#FACC15]%s vs %s[/color][/b]" % [str(ra["name"]), str(rb["name"])])
		lines.append("Progress: %d%% (100%% captures)" % int(front["progress"]))
		var b_cut := "" if bool(ra.get("supplied", true)) else " [color=#F2473D]CUT OFF[/color]"
		var r_cut := "" if bool(rb.get("supplied", true)) else " [color=#F2473D]CUT OFF[/color]"
		var b_str := sim.strength_in(str(front["a"]))
		var r_str := sim.strength_in(str(front["b"]))
		lines.append("Blue: STR %d · SUP %d%%%s" % [b_str, int(front["blue_supply"]), b_cut])
		lines.append("Red:  STR %d · SUP %d%%%s" % [r_str, int(front["red_supply"]), r_cut])
		lines.append("Terrain: %s (%s)" % [str(rb["battle_map"]), str(rb["biome"])])
		var cf := CampaignDiplomacy.ceasefire_turns_left(sim, selected_front_id)
		if cf > 0:
			lines.append("[color=#47B8FA]CEASEFIRE: %d turn(s) remaining.[/color]" % cf)
		elif bool(front["pushed_this_turn"]):
			lines.append("[color=#94A3B8]Already pushed this turn.[/color]")
	elif selected_link_id != "":
		_append_link_inspector(lines, sim, selected_link_id)
	elif selected_region_id != "" and sim.regions_by_id.has(selected_region_id):
		_append_region_inspector(lines, sim, selected_region_id)
	else:
		lines.append("[color=#94A3B8]Click a Front, Region, or Rail Link on the map.[/color]")
	return "\n".join(lines)


## Formats coalition and nation standings BBCode.
static func format_standings(sim: CampaignSim) -> String:
	var counts: Dictionary = {}
	var totals: Dictionary = {}
	for r: Dictionary in sim.regions:
		var own := str(r["owner"])
		counts[own] = int(counts.get(own, 0)) + 1
	for d: Dictionary in sim.divisions:
		var own := str(d["owner"])
		totals[own] = int(totals.get(own, 0)) + int(d["strength"])
	var lines: Array[String] = ["[b][color=#38BDF8]COALITION STANDINGS[/color][/b]"]
	for nid: String in CampaignWorldData.NATION_ORDER:
		var n: Dictionary = sim.nations[nid]
		var col := "#3B82F6" if int(n["team"]) == 0 else "#EF4444"
		var sanc := " [color=#F59E0B]SANC[/color]" if bool(n.get("sanctioned", false)) else ""
		var row := (
			"[color=%s]■[/color] %-13s %2d reg | STR %3d | $%d (+%d)%s"
			% [
				col,
				str(n["name"]),
				int(counts.get(nid, 0)),
				int(totals.get(nid, 0)),
				int(n["treasury"]),
				int(n["income"]),
				sanc,
			]
		)
		lines.append(row)
	for nid: String in CampaignWorldData.NEUTRAL_NATION_ORDER:
		if not sim.nations.has(nid):
			continue
		var n: Dictionary = sim.nations[nid]
		var team := int(n["team"])
		if team < 0:
			continue
		var col := "#3B82F6" if team == 0 else "#EF4444"
		lines.append(
			(
				"[color=%s]■[/color] %-13s ALLIED | STR %3d"
				% [col, str(n["name"]), int(totals.get(nid, 0))]
			)
		)
	return "\n".join(lines)


static func _append_link_inspector(lines: Array[String], sim: CampaignSim, link_id: String) -> void:
	var pair := CampaignLogistics.find_link_pair(sim, link_id)
	if pair.is_empty():
		lines.append("[color=#94A3B8]Select a valid rail link.[/color]")
		return
	var a := str(pair[0])
	var b := str(pair[1])
	var ra: Dictionary = sim.regions_by_id[a]
	var rb: Dictionary = sim.regions_by_id[b]
	var status := CampaignLogistics.link_status(sim, a, b)
	lines.append(
		"[b][color=#FACC15]RAIL LINK: %s -- %s[/color][/b]" % [str(ra["name"]), str(rb["name"])]
	)
	var owner_lbl := "BLUE RAIL" if sim.region_team(a) == 0 else "RED RAIL"
	lines.append("Corridor: %s · Status: %s" % [owner_lbl, status.to_upper()])
	if CampaignLogistics.can_interdict(sim, sim.player_nation, link_id):
		lines.append("[color=#38DB75]Strike ready: click Interdict Rail to cut this line.[/color]")
	elif status == "interdicted":
		lines.append("[color=#F2473D]Rail line SEVERED by interdiction strike.[/color]")
	else:
		var used := bool((sim.nations[sim.player_nation] as Dictionary).get("strike_used", false))
		var msg := "Turn strike already spent." if used else "Friendly rail corridor."
		lines.append("[color=#94A3B8]%s[/color]" % msg)


static func _append_region_inspector(lines: Array[String], sim: CampaignSim, rid: String) -> void:
	var r: Dictionary = sim.regions_by_id[rid]
	var own_name := str((sim.nations[str(r["owner"])] as Dictionary)["name"])
	var hub := str(r.get("supply_hub", ""))
	var hub_tag := " [%s]" % hub.to_upper() if hub != "" else ""
	lines.append("[b]%s[/b] (%s)%s" % [str(r["name"]), own_name, hub_tag])
	var sup := sim.region_supply_pct(rid)
	var supplied := bool(r.get("supplied", true))
	var sup_txt := "%d%%" % sup
	if not supplied:
		sup_txt += " [color=#F2473D]CUT OFF (-20%%/turn)[/color]"
	else:
		var src_id := str(r.get("supply_source", ""))
		if src_id != "" and sim.regions_by_id.has(src_id):
			sup_txt += " via %s" % str((sim.regions_by_id[src_id] as Dictionary)["short_name"])
	lines.append("Rail Cap: %d · Supply: %s" % [int(r["rail_cap"]), sup_txt])
	var oil := int(r.get("oil_output", 0))
	var oil_txt := " · Oil +%d (%s)" % [oil, str(r.get("oil_basin", ""))] if oil > 0 else ""
	var facs := int(r.get("factories", 0))
	lines.append("GDP %d%s · Factories: %d" % [int(r.get("gdp", 0)), oil_txt, facs])
	var q: Array = r["production_queue"]
	if not q.is_empty():
		lines.append("Production queue: %d division(s) building" % q.size())
	for d: Dictionary in sim.divisions_in(rid):
		var state := "MOVED" if bool(d["moved"]) else "READY"
		var d_line := (
			"- %s [%s] STR %d (%s)"
			% [
				str(d["name"]),
				CampaignWorldData.template_name(str(d["kind"])),
				int(d["strength"]),
				state,
			]
		)
		lines.append(d_line)


## Configures a RichTextLabel with BBCode and dark ops-room typography.
static func setup_rich(rich: RichTextLabel, font_size: int) -> RichTextLabel:
	rich.bbcode_enabled = true
	rich.scroll_active = false
	rich.add_theme_font_size_override("normal_font_size", font_size)
	rich.add_theme_font_size_override("bold_font_size", font_size)
	rich.add_theme_color_override("default_color", UiTheme.COL_TEXT_PRIMARY)
	return rich


## Builds the bottom-left operations log card and returns its RichTextLabel.
static func build_log_panel(parent: Control) -> RichTextLabel:
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	panel.offset_left = 10.0
	panel.offset_top = -132.0
	panel.offset_right = 560.0
	panel.offset_bottom = -10.0
	var sb := UiTheme.make_box(UiTheme.COL_BG_SHELL, UiTheme.COL_BORDER, 1, 2, 1, 10.0, 6.0)
	panel.add_theme_stylebox_override("panel", sb)
	parent.add_child(panel)
	var log_lbl := setup_rich(RichTextLabel.new(), 11)
	panel.add_child(log_lbl)
	return log_lbl


## Builds the centered victory/defeat banner and returns {"panel", "title", "detail"}.
static func build_victory_banner(parent: Control, on_menu: Callable) -> Dictionary:
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.custom_minimum_size = Vector2(520.0, 148.0)
	panel.visible = false
	var vsb := UiTheme.make_box(UiTheme.COL_BG_SHELL, UiTheme.COL_CREDITS, 2, 3, 2, 20.0, 14.0)
	panel.add_theme_stylebox_override("panel", vsb)
	var rows := VBoxContainer.new()
	rows.alignment = BoxContainer.ALIGNMENT_CENTER
	rows.add_theme_constant_override("separation", 8)
	var title := Label.new()
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rows.add_child(UiTheme.style_label(title, 18, UiTheme.COL_CREDITS))
	var detail := Label.new()
	detail.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rows.add_child(UiTheme.style_label(detail, 12, UiTheme.COL_TEXT_PRIMARY))
	var back := Button.new()
	back.text = "Return to Start Menu"
	back.focus_mode = Control.FOCUS_NONE
	back.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	back.pressed.connect(on_menu)
	rows.add_child(back)
	panel.add_child(rows)
	parent.add_child(panel)
	return {"panel": panel, "title": title, "detail": detail}


## Updates victory, defeat, or mutual nuclear defeat banner text and visibility.
static func update_victory_banner(
	panel: PanelContainer, title: Label, detail: Label, winner_team: int
) -> void:
	panel.visible = winner_team != -1
	var accent := UiTheme.COL_ALERT if winner_team >= 1 else UiTheme.COL_CREDITS
	panel.add_theme_stylebox_override(
		"panel", UiTheme.make_box(UiTheme.COL_BG_SHELL, accent, 2, 3, 2, 20.0, 14.0)
	)
	title.add_theme_color_override("font_color", accent)
	if winner_team == 0:
		title.text = "CAMPAIGN VICTORY — COALITION PREVAILS"
		detail.text = "All opposing theater regions secured."
	elif winner_team == 1:
		title.text = "CAMPAIGN DEFEAT — FRONTS COLLAPSED"
		detail.text = "All friendly theater regions were lost."
	elif winner_team == CampaignSim.OUTCOME_SHARED_LOSS:
		title.text = "NUCLEAR THRESHOLD — MUTUAL DEFEAT"
		detail.text = "Escalation reached Level 5. Both nuclear powers launched — mutual loss."


## Formats the top-bar national resource, influence, and strike summary text.
static func format_top_status(sim: CampaignSim) -> String:
	var usa: Dictionary = sim.nations[sim.player_nation]
	var strike_txt := "RDY" if not bool(usa.get("strike_used", false)) else "USED"
	return (
		"%s %s (+$%d) | INF %d | Strike: %s"
		% [
			str(usa["name"]),
			UiTheme.format_credits(int(usa["treasury"])),
			int(usa["income"]),
			int(usa.get("influence", 0)),
			strike_txt,
		]
	)


## Formats the latest N lines of the campaign operations log.
static func format_recent_log(sim: CampaignSim, max_lines: int = 6) -> String:
	var start_idx := maxi(0, sim.log_entries.size() - max_lines)
	var recent: Array[String] = []
	for i: int in range(start_idx, sim.log_entries.size()):
		recent.append(sim.log_entries[i])
	return "\n".join(recent)
