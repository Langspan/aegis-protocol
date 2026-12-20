## Collapsible bottom selection card: shows portrait, name, health bar,
## veterancy, status badges (unpowered/producing/pinned/jammed), context
## action buttons, weapons/stats, or a clickable multi-unit roster.
class_name SelectionPanel
extends PanelContainer

signal deploy_pressed
signal unload_pressed
signal repair_pressed
signal sell_pressed
signal filter_def_clicked(def_id: String)

var _collapsed := false
var _accent := Color(0.32, 0.58, 0.94)
var _info_text := ""
var _header_title := Label.new()
var _toggle_btn := Button.new()
var _body := VBoxContainer.new()
var _empty_lbl := Label.new()
var _single_box := VBoxContainer.new()
var _portrait_frame := PanelContainer.new()
var _portrait := TextureRect.new()
var _vet_badge := Label.new()
var _unit_name := Label.new()
var _unit_sub := Label.new()
var _status_flow := HFlowContainer.new()
var _hp_bar := ProgressBar.new()
var _hp_lbl := Label.new()
var _multi_box := VBoxContainer.new()
var _multi_grid := GridContainer.new()
var _multi_summary := Label.new()
var _last_multi_sig := ""
var _actions := HBoxContainer.new()
var _deploy_btn := Button.new()
var _unload_btn := Button.new()
var _repair_btn := Button.new()
var _sell_btn := Button.new()
var _stats_scroll := ScrollContainer.new()
var _stats_lbl := Label.new()


func setup(team_color: Color) -> void:
	_accent = UiTheme.team_accent(team_color)
	add_theme_stylebox_override(
		"panel", UiTheme.make_box(UiTheme.COL_BG_CARD, UiTheme.COL_BORDER, 1, 2, 2, 6, 5)
	)
	var root_box := VBoxContainer.new()
	root_box.add_theme_constant_override("separation", 4)
	add_child(root_box)

	var header := HBoxContainer.new()
	root_box.add_child(header)
	_header_title.text = "SELECTION"
	header.add_child(UiTheme.style_label(_header_title, 11, UiTheme.COL_TEXT_MUTED, true))
	_toggle_btn.text = "-"
	_toggle_btn.custom_minimum_size = Vector2(22.0, 18.0)
	_toggle_btn.focus_mode = Control.FOCUS_NONE
	_toggle_btn.tooltip_text = "Collapse / expand selection intel"
	_toggle_btn.add_theme_font_size_override("font_size", 11)
	_toggle_btn.pressed.connect(func() -> void: set_collapsed(not _collapsed))
	header.add_child(_toggle_btn)
	_body.add_theme_constant_override("separation", 5)
	root_box.add_child(_body)
	_empty_lbl.text = "No unit selected — click or drag"
	_body.add_child(UiTheme.style_label(_empty_lbl, 11, UiTheme.COL_TEXT_DIM))
	_build_single_view()
	_build_multi_view()
	_build_actions()
	_stats_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_stats_scroll.custom_minimum_size = Vector2(0.0, 108.0)
	_stats_scroll.visible = false
	_stats_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_stats_scroll.add_child(UiTheme.style_label(_stats_lbl, 11, Color(0.84, 0.89, 0.94), true))
	_body.add_child(_stats_scroll)


func set_team_color(team_color: Color) -> void:
	_accent = UiTheme.team_accent(team_color)


func info_text() -> String:
	return _info_text


func is_collapsed() -> bool:
	return _collapsed


func set_collapsed(collapsed: bool) -> void:
	_collapsed = collapsed
	_body.visible = not _collapsed
	_toggle_btn.text = "+" if _collapsed else "-"


func _build_single_view() -> void:
	_single_box.add_theme_constant_override("separation", 4)
	_single_box.visible = false
	_body.add_child(_single_box)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 7)
	_single_box.add_child(top)
	_portrait_frame.custom_minimum_size = Vector2(56.0, 56.0)
	var stage := Control.new()
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_portrait_frame.add_child(stage)
	_portrait.set_anchors_preset(Control.PRESET_FULL_RECT)
	_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	stage.add_child(_portrait)
	_vet_badge.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_vet_badge.offset_left = -36.0
	_vet_badge.offset_top = -15.0
	_vet_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_vet_badge.add_theme_font_size_override("font_size", 11)
	_vet_badge.add_theme_color_override("font_color", UiTheme.COL_CREDITS)
	_vet_badge.add_theme_color_override("font_outline_color", Color.BLACK)
	_vet_badge.add_theme_constant_override("outline_size", 3)
	stage.add_child(_vet_badge)
	top.add_child(_portrait_frame)

	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 2)
	top.add_child(col)
	_unit_name.add_theme_font_size_override("font_size", 14)
	_unit_name.add_theme_color_override("font_color", UiTheme.COL_TEXT_PRIMARY)
	_unit_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_unit_name.clip_text = true
	col.add_child(_unit_name)
	_unit_sub.add_theme_font_size_override("font_size", 11)
	col.add_child(_unit_sub)
	_status_flow.add_theme_constant_override("h_separation", 4)
	_status_flow.add_theme_constant_override("v_separation", 2)
	col.add_child(_status_flow)

	var hp_row := HBoxContainer.new()
	hp_row.add_theme_constant_override("separation", 6)
	_single_box.add_child(hp_row)
	_hp_bar.show_percentage = false
	_hp_bar.custom_minimum_size = Vector2(0.0, 10.0)
	_hp_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hp_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hp_row.add_child(_hp_bar)
	_hp_lbl.add_theme_font_size_override("font_size", 11)
	hp_row.add_child(_hp_lbl)


func _build_multi_view() -> void:
	_multi_box.add_theme_constant_override("separation", 4)
	_multi_box.visible = false
	_body.add_child(_multi_box)
	_multi_grid.columns = 4
	_multi_grid.add_theme_constant_override("h_separation", 4)
	_multi_grid.add_theme_constant_override("v_separation", 4)
	_multi_box.add_child(_multi_grid)
	_multi_summary.clip_text = true
	_multi_summary.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_multi_summary.add_theme_font_size_override("font_size", 11)
	_multi_summary.add_theme_color_override("font_color", UiTheme.COL_TEXT_MUTED)
	_multi_box.add_child(_multi_summary)


func _build_actions() -> void:
	_actions.add_theme_constant_override("separation", 4)
	_actions.visible = false
	for btn: Button in [_deploy_btn, _unload_btn, _repair_btn, _sell_btn]:
		btn.focus_mode = Control.FOCUS_NONE
		btn.add_theme_font_size_override("font_size", 11)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.clip_text = true
		btn.visible = false
		_actions.add_child(btn)
	_deploy_btn.pressed.connect(func() -> void: deploy_pressed.emit())
	_unload_btn.pressed.connect(func() -> void: unload_pressed.emit())
	_repair_btn.pressed.connect(func() -> void: repair_pressed.emit())
	_sell_btn.pressed.connect(func() -> void: sell_pressed.emit())
	_unload_btn.text = "Unload (D)"
	_body.add_child(_actions)


## Refreshes selection intel, portrait, health bar, status badges, and context actions.
func refresh(game: Game, ids: Array[int], formatted_stats: String) -> void:
	for btn: Button in [_deploy_btn, _unload_btn, _repair_btn, _sell_btn]:
		btn.visible = false
	_actions.visible = false
	if ids.is_empty() or game == null or not game.is_running():
		_info_text = ""
		_header_title.text = "SELECTION"
		_empty_lbl.visible = true
		_single_box.visible = false
		_multi_box.visible = false
		_stats_scroll.visible = false
		_last_multi_sig = ""
		return
	_empty_lbl.visible = false
	_update_unit_actions(game, ids)
	if ids.size() > 1:
		_info_text = "%d selected" % ids.size()
		_header_title.text = "TASK FORCE (%d)" % ids.size()
		_single_box.visible = false
		_stats_scroll.visible = false
		_multi_box.visible = true
		_refresh_multi(game, ids)
		_actions.visible = _deploy_btn.visible or _unload_btn.visible
		return
	var entity := game.sim.get_entity(ids[0])
	if entity == null:
		_info_text = ""
		_empty_lbl.visible = true
		_single_box.visible = false
		_multi_box.visible = false
		_stats_scroll.visible = false
		return
	_show_single(game, entity, formatted_stats)


func _show_single(game: Game, entity: Entity, formatted_stats: String) -> void:
	_multi_box.visible = false
	_last_multi_sig = ""
	_single_box.visible = true
	_stats_scroll.visible = true
	_info_text = formatted_stats
	var owner_faction := game.sim.players[entity.owner].faction if entity.owner >= 0 else ""
	var owner_name := Rules.faction_name(owner_faction) if owner_faction != "" else "Neutral"
	var owner_col := (
		WorldSpace.player_color(entity.owner).lightened(0.20)
		if entity.owner >= 0
		else UiTheme.COL_TEXT_MUTED
	)
	_header_title.text = "BUILDING INTEL" if entity.is_building() else "UNIT INTEL"
	_portrait_frame.add_theme_stylebox_override(
		"panel", UiTheme.make_box(UiTheme.COL_BG_RECESSED, owner_col, 2, 2, 1, 2, 2)
	)
	_portrait.texture = UiTheme.icon_for_def(entity.def.id, owner_faction)
	_vet_badge.text = "^".repeat(entity.vet_rank) if entity.vet_rank > 0 else ""
	_unit_name.text = entity.def.name_for(owner_faction)
	var rank_txt := (
		"  |  %s" % SimVeterancy.rank_name(entity.vet_rank) if entity.vet_rank > 0 else ""
	)
	_unit_sub.text = "%s%s" % [owner_name, rank_txt]
	_unit_sub.add_theme_color_override("font_color", owner_col.lightened(0.18))
	var hp_ratio := clampf(float(entity.hp) / float(maxi(entity.def.max_hp, 1)), 0.0, 1.0)
	_hp_bar.max_value = float(maxi(entity.def.max_hp, 1))
	_hp_bar.value = float(entity.hp)
	_hp_bar.add_theme_stylebox_override(
		"fill", UiTheme.make_bar_fill(UiTheme.health_color(hp_ratio))
	)
	_hp_lbl.text = "%d / %d" % [entity.hp, entity.def.max_hp]
	_rebuild_status_badges(game.sim, entity)
	if entity.is_building() and entity.owner == game.local_player and not game.spectating:
		_repair_btn.visible = true
		_repair_btn.disabled = entity.hp >= entity.def.max_hp
		_repair_btn.text = "Stop (R)" if entity.repairing else "Repair (R)"
		_sell_btn.visible = entity.def.income_amount <= 0
		_sell_btn.text = "Sell +$%d" % Fx.div(entity.def.cost, 2)
	_actions.visible = (
		_deploy_btn.visible or _unload_btn.visible or _repair_btn.visible or _sell_btn.visible
	)
	var cov := RockCoverOverlay.cover_tooltip_line(game.sim, entity)
	_info_text = formatted_stats if cov == "" else "%s\n%s" % [formatted_stats, cov]
	var body := _compact_body_stats(formatted_stats)
	_stats_lbl.text = body if cov == "" else "%s\n%s" % [cov, body]


func _update_unit_actions(game: Game, ids: Array[int]) -> void:
	if game.spectating:
		return
	var first_ew: Entity = null
	var has_transport := false
	var has_loaded := false
	for id: int in ids:
		var e := game.sim.get_entity(id)
		if e == null or e.owner != game.local_player:
			continue
		if e.def.ew_radius > 0 and first_ew == null:
			first_ew = e
		if e.def.carry_capacity > 0:
			has_transport = true
			has_loaded = has_loaded or not e.passengers.is_empty()
	if first_ew != null:
		_deploy_btn.visible = true
		_deploy_btn.text = "Pack EW (D)" if first_ew.deployed else "Deploy EW (D)"
	if has_transport:
		_unload_btn.visible = true
		_unload_btn.disabled = not has_loaded


func _rebuild_status_badges(sim: Sim, entity: Entity) -> void:
	for child: Node in _status_flow.get_children():
		child.queue_free()
	if UiTheme.is_building_unpowered(sim, entity):
		_add_badge("UNPOWERED", Color(0.42, 0.12, 0.10), UiTheme.COL_ALERT)
	var prod := UiTheme.building_production_ratio(sim, entity)
	if prod >= 0.0:
		var low := entity.owner >= 0 and sim.players[entity.owner].low_power()
		var col := UiTheme.COL_POWER_WARN if low else UiTheme.COL_PROGRESS
		_add_badge("PRODUCING %d%%" % int(round(prod * 100.0)), Color(0.08, 0.18, 0.26), col)
	if entity.repairing:
		_add_badge("REPAIRING", Color(0.08, 0.24, 0.14), UiTheme.COL_READY)
	if entity.is_suppressed():
		_add_badge("PINNED", Color(0.40, 0.18, 0.08), UiTheme.COL_POWER_WARN)
	if entity.jammed_ticks > 0:
		_add_badge("JAMMED", Color(0.28, 0.10, 0.34), Color(0.88, 0.45, 1.0))
	if entity.def.ew_radius > 0 and entity.deployed:
		_add_badge("EW ACTIVE", Color(0.08, 0.24, 0.30), Color(0.32, 0.90, 1.0))
	if entity.def.is_harvester and UiTheme.is_tanker_idle(entity):
		_add_badge("IDLE", Color(0.32, 0.22, 0.06), UiTheme.COL_POWER_WARN)
	if entity.def.carry_capacity > 0 and not entity.passengers.is_empty():
		_add_badge(
			"CARGO %d/%d" % [entity.passengers.size(), entity.def.carry_capacity],
			Color(0.10, 0.22, 0.30),
			UiTheme.COL_PROGRESS
		)
	var cov_badge := RockCoverOverlay.cover_badge_spec(sim, entity)
	if not cov_badge.is_empty():
		_add_badge(str(cov_badge[0]), cov_badge[1] as Color, cov_badge[2] as Color)


func _add_badge(text: String, bg: Color, col: Color) -> void:
	var pill := PanelContainer.new()
	pill.add_theme_stylebox_override("panel", UiTheme.make_box(bg, col, 1, 2, 1, 4, 0))
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", 10)
	lbl.add_theme_color_override("font_color", col.lightened(0.22))
	pill.add_child(lbl)
	_status_flow.add_child(pill)


func _refresh_multi(game: Game, ids: Array[int]) -> void:
	var counts: Dictionary[String, int] = {}
	var order: Array[String] = []
	var faction := game.local_state().faction
	var hp_sum := 0
	var hp_max := 0
	for id: int in ids:
		var e := game.sim.get_entity(id)
		if e == null:
			continue
		if not counts.has(e.def.id):
			order.append(e.def.id)
			counts[e.def.id] = 0
		counts[e.def.id] += 1
		hp_sum += e.hp
		hp_max += e.def.max_hp
		if e.owner >= 0:
			faction = game.sim.players[e.owner].faction
	var pct := int(round(100.0 * float(hp_sum) / float(maxi(hp_max, 1))))
	_multi_summary.text = "%d units  |  Avg HP %d%%  (click to filter)" % [ids.size(), pct]
	var sig := ""
	for did: String in order:
		sig += "%s:%d;" % [did, counts[did]]
	if sig == _last_multi_sig:
		return
	_last_multi_sig = sig
	for child: Node in _multi_grid.get_children():
		child.queue_free()
	for did: String in order:
		_multi_grid.add_child(_make_multi_tile(did, counts[did], faction))


func _make_multi_tile(did: String, count: int, faction: String) -> Button:
	var def := Rules.get_def(did)
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(56.0, 48.0)
	btn.focus_mode = Control.FOCUS_NONE
	btn.tooltip_text = "%s (x%d) — Click to select only these" % [def.name_for(faction), count]
	btn.add_theme_stylebox_override(
		"normal", UiTheme.make_box(UiTheme.COL_BG_RECESSED, UiTheme.COL_BORDER, 1, 2, 1, 2, 2)
	)
	var icon := UiTheme.make_icon(UiTheme.icon_for_def(did, faction))
	icon.set_anchors_preset(Control.PRESET_FULL_RECT)
	icon.offset_left = 3.0
	icon.offset_right = -3.0
	icon.offset_top = 2.0
	icon.offset_bottom = -2.0
	btn.add_child(icon)
	var cnt := UiTheme.style_label(Label.new(), 11, UiTheme.COL_CREDITS)
	cnt.text = "x%d" % count
	cnt.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	cnt.offset_left = -28.0
	cnt.offset_top = -15.0
	cnt.offset_right = -3.0
	cnt.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	cnt.add_theme_color_override("font_outline_color", Color.BLACK)
	cnt.add_theme_constant_override("outline_size", 3)
	cnt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(cnt)
	btn.pressed.connect(func() -> void: filter_def_clicked.emit(did))
	return btn


static func _compact_body_stats(full_text: String) -> String:
	var lines := full_text.split("\n")
	var out: Array[String] = []
	for i: int in range(1, lines.size()):
		if lines[i].begins_with("HP ") or lines[i].begins_with("Rank:"):
			continue
		out.append(lines[i])
	return "\n".join(out)
