## Production Queue and National Economy sidebar panels for CampaignScreen.
## Replaces instant division raising with regional factory queues and displays GDP/oil/sanctions.
class_name CampaignPanels
extends RefCounted


## Builds the Production Queue card and returns its widget handles dictionary.
static func build_production_panel(
	on_factory_selected: Callable, on_queue_pressed: Callable
) -> Dictionary:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override(
		"panel", UiTheme.make_box(UiTheme.COL_BG_CARD, UiTheme.COL_BORDER, 1, 2, 1, 8.0, 6.0)
	)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 5)
	card.add_child(vbox)

	var header := Label.new()
	header.text = "FACTORY PRODUCTION QUEUE"
	vbox.add_child(UiTheme.style_label(header, 12, UiTheme.COL_PROGRESS))

	var fac_row := HBoxContainer.new()
	fac_row.add_theme_constant_override("separation", 6)
	var flbl := Label.new()
	flbl.text = "Factory:"
	fac_row.add_child(UiTheme.style_label(flbl, 11, UiTheme.COL_TEXT_MUTED))
	var fac_opt := OptionButton.new()
	fac_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fac_opt.focus_mode = Control.FOCUS_NONE
	fac_opt.item_selected.connect(on_factory_selected)
	fac_row.add_child(fac_opt)
	vbox.add_child(fac_row)

	var tmpl_row := HBoxContainer.new()
	tmpl_row.add_theme_constant_override("separation", 6)
	var tmpl_opt := OptionButton.new()
	tmpl_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tmpl_opt.focus_mode = Control.FOCUS_NONE
	for kind: String in CampaignWorldData.DIVISION_TEMPLATES:
		var spec := CampaignWorldData.template_spec(kind)
		var label := "%s ($%d, %dt)" % [str(spec["name"]), int(spec["cost"]), int(spec["turns"])]
		tmpl_opt.add_item(label)
	tmpl_opt.selected = 0
	tmpl_row.add_child(tmpl_opt)

	var queue_btn := Button.new()
	queue_btn.text = "Queue"
	queue_btn.focus_mode = Control.FOCUS_NONE
	queue_btn.custom_minimum_size = Vector2(72.0, 0.0)
	queue_btn.pressed.connect(on_queue_pressed)
	tmpl_row.add_child(queue_btn)
	vbox.add_child(tmpl_row)

	var slots_lbl := Label.new()
	slots_lbl.text = "Slots: 0"
	vbox.add_child(UiTheme.style_label(slots_lbl, 11, UiTheme.COL_TEXT_MUTED))

	var list_box := VBoxContainer.new()
	list_box.add_theme_constant_override("separation", 3)
	vbox.add_child(list_box)

	return {
		"panel": card,
		"factory_option": fac_opt,
		"template_option": tmpl_opt,
		"queue_button": queue_btn,
		"slots_label": slots_lbl,
		"queue_list": list_box,
		"factory_ids": [],
	}


## Refreshes the Production Queue card from CampaignSim and attaches cancel callbacks.
static func refresh_production_panel(
	ui: Dictionary, sim: CampaignSim, preferred_rid: String, on_cancel: Callable
) -> void:
	var fac_opt: OptionButton = ui["factory_option"] as OptionButton
	var tmpl_opt: OptionButton = ui["template_option"] as OptionButton
	var queue_btn: Button = ui["queue_button"] as Button
	var slots_lbl: Label = ui["slots_label"] as Label
	var list_box: VBoxContainer = ui["queue_list"] as VBoxContainer

	var fac_ids: Array[String] = []
	for r: Dictionary in sim.regions:
		var rid := str(r["id"])
		if sim.region_team(rid) == 0 and int(r.get("factories", 0)) > 0:
			fac_ids.append(rid)
	var prev_ids: Array = ui["factory_ids"]
	var cur_rid := ""
	if fac_opt.selected >= 0 and fac_opt.selected < prev_ids.size():
		cur_rid = str(prev_ids[fac_opt.selected])
	if preferred_rid != "" and fac_ids.has(preferred_rid):
		cur_rid = preferred_rid
	elif not fac_ids.has(cur_rid):
		cur_rid = fac_ids[0] if not fac_ids.is_empty() else ""

	fac_opt.clear()
	for rid: String in fac_ids:
		var r: Dictionary = sim.regions_by_id[rid]
		var q_sz := (r["production_queue"] as Array).size()
		fac_opt.add_item("%s (F%d, Q%d)" % [str(r["short_name"]), int(r["factories"]), q_sz])
	ui["factory_ids"] = fac_ids
	var sel_idx := fac_ids.find(cur_rid)
	if sel_idx >= 0:
		fac_opt.select(sel_idx)

	for child: Node in list_box.get_children():
		child.queue_free()

	if cur_rid == "":
		slots_lbl.text = "No friendly factories available."
		queue_btn.disabled = true
		return

	var reg: Dictionary = sim.regions_by_id[cur_rid]
	var facs := int(reg["factories"])
	var queue: Array = reg["production_queue"]
	var tmpl_kind := CampaignWorldData.DIVISION_TEMPLATES[maxi(0, tmpl_opt.selected)]
	var cost := int(CampaignWorldData.template_spec(tmpl_kind)["cost"])
	var cash := sim.nation_treasury(sim.player_nation)
	var can_q := (
		sim.winner_team == -1
		and queue.size() < CampaignProduction.MAX_QUEUE_PER_REGION
		and cash >= cost
	)
	queue_btn.disabled = not can_q
	slots_lbl.text = (
		"%s · %d parallel slot(s) · %d/%d queued"
		% [str(reg["name"]), facs, queue.size(), CampaignProduction.MAX_QUEUE_PER_REGION]
	)
	if queue.is_empty():
		var empty_lbl := Label.new()
		empty_lbl.text = "Queue idle — select a unit type and click Queue."
		list_box.add_child(UiTheme.style_label(empty_lbl, 11, UiTheme.COL_TEXT_DIM))
		return

	for i: int in queue.size():
		var item: Dictionary = queue[i]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		var active := i < facs
		var status_txt := "ACTIVE" if active else "WAIT"
		var desc := Label.new()
		desc.text = (
			"[%s] %s · %d/%dt (%s)"
			% [
				CampaignWorldData.template_tag(str(item["kind"])),
				CampaignWorldData.template_name(str(item["kind"])),
				int(item["turns_left"]),
				int(item["total_turns"]),
				status_txt,
			]
		)
		var col := UiTheme.COL_READY if active else UiTheme.COL_TEXT_MUTED
		row.add_child(UiTheme.style_label(desc, 11, col, true))
		var cancel_btn := Button.new()
		cancel_btn.text = "x"
		cancel_btn.focus_mode = Control.FOCUS_NONE
		cancel_btn.custom_minimum_size = Vector2(22.0, 20.0)
		var c_rid := cur_rid
		var c_idx := i
		cancel_btn.pressed.connect(func() -> void: on_cancel.call(c_rid, c_idx))
		row.add_child(cancel_btn)
		list_box.add_child(row)


## Returns the currently selected factory region ID in the Production Queue panel.
static func selected_factory_id(ui: Dictionary) -> String:
	var fac_opt: OptionButton = ui["factory_option"] as OptionButton
	var fac_ids: Array = ui["factory_ids"]
	if fac_opt.selected >= 0 and fac_opt.selected < fac_ids.size():
		return str(fac_ids[fac_opt.selected])
	return ""


## Builds the National Economy card with nation selector, breakdown, and sanctions toggle.
static func build_economy_panel(
	on_nation_selected: Callable, on_sanctions_pressed: Callable
) -> Dictionary:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override(
		"panel", UiTheme.make_box(UiTheme.COL_BG_CARD, UiTheme.COL_BORDER, 1, 2, 1, 8.0, 6.0)
	)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 5)
	card.add_child(vbox)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	var header := Label.new()
	header.text = "NATION ECONOMY"
	top.add_child(UiTheme.style_label(header, 12, UiTheme.COL_CREDITS))
	var nat_opt := OptionButton.new()
	nat_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nat_opt.focus_mode = Control.FOCUS_NONE
	for nid: String in CampaignWorldData.ALL_NATION_ORDER:
		nat_opt.add_item(nid.capitalize())
	nat_opt.selected = 0
	nat_opt.item_selected.connect(on_nation_selected)
	top.add_child(nat_opt)
	vbox.add_child(top)

	var info := RichTextLabel.new()
	info.bbcode_enabled = true
	info.scroll_active = false
	info.fit_content = true
	info.add_theme_font_size_override("normal_font_size", 11)
	info.add_theme_font_size_override("bold_font_size", 11)
	info.add_theme_color_override("default_color", UiTheme.COL_TEXT_PRIMARY)
	vbox.add_child(info)

	var sanc_btn := Button.new()
	sanc_btn.text = "Impose Sanctions on Red"
	sanc_btn.focus_mode = Control.FOCUS_NONE
	sanc_btn.pressed.connect(on_sanctions_pressed)
	vbox.add_child(sanc_btn)

	return {
		"panel": card,
		"nation_option": nat_opt,
		"info_label": info,
		"sanctions_button": sanc_btn,
	}


## Refreshes the National Economy card from CampaignSim.
static func refresh_economy_panel(ui: Dictionary, sim: CampaignSim) -> void:
	var nat_opt: OptionButton = ui["nation_option"] as OptionButton
	var info: RichTextLabel = ui["info_label"] as RichTextLabel
	var sanc_btn: Button = ui["sanctions_button"] as Button

	for i: int in CampaignWorldData.ALL_NATION_ORDER.size():
		var nid := CampaignWorldData.ALL_NATION_ORDER[i]
		if sim.nations.has(nid):
			nat_opt.set_item_text(i, str((sim.nations[nid] as Dictionary)["name"]))
	var max_idx := CampaignWorldData.ALL_NATION_ORDER.size() - 1
	var sel_nid := CampaignWorldData.ALL_NATION_ORDER[clampi(nat_opt.selected, 0, max_idx)]
	var n: Dictionary = sim.nations[sel_nid]
	var gdp := int(n["gdp"])
	var gdp_tax := Fx.div(gdp * CampaignEconomy.GDP_TAX_PCT, 100)
	var oil := int(n["oil_income"])
	var ind := int(n["industry_level"])
	var ind_inc := ind * CampaignEconomy.INDUSTRY_INCOME_PER_FACTORY
	var imp := int(n["imports"])
	var base_imp := int(n["base_imports"])
	var basins := _oil_basins_for(sim, sel_nid)
	var oil_note := " (%s)" % ", ".join(basins) if not basins.is_empty() else ""
	var imp_note := ""
	if bool(n["sanctioned"]):
		imp_note = " [color=#F2473D]SANCTIONED (-65%)[/color]"
	elif imp < base_imp:
		imp_note = " [color=#F5B82E]TRADE FRICTION (-20%)[/color]"
	var lines: Array[String] = [
		"GDP: %d (War Tax +$%d)" % [gdp, gdp_tax],
		"Oil Income: +$%d%s" % [oil, oil_note],
		"Industry: Lv %d (+$%d)" % [ind, ind_inc],
		"Imports: +$%d / $%d%s" % [imp, base_imp, imp_note],
		(
			"[b]Net Income: +$%d/turn[/b] · Treasury: %s"
			% [int(n["income"]), UiTheme.format_credits(int(n["treasury"]))]
		),
	]
	if sim.is_team_sanctioned(0):
		lines.append("[color=#F5B82E]Red coalition has sanctioned Blue imports.[/color]")
	info.text = "\n".join(lines)

	var red_sanc := sim.is_team_sanctioned(1)
	sanc_btn.text = "Lift Sanctions on Red" if red_sanc else "Impose Sanctions on Red"
	sanc_btn.disabled = sim.winner_team != -1


static func _oil_basins_for(sim: CampaignSim, nid: String) -> Array[String]:
	var out: Array[String] = []
	for r: Dictionary in sim.regions:
		if str(r["owner"]) == nid and int(r.get("oil_output", 0)) > 0:
			var b := str(r.get("oil_basin", ""))
			if b != "" and not out.has(b):
				out.append(b)
	return out
