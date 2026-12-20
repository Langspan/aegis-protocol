## Dark industrial production tile showing a 3D unit/building portrait, cost,
## power delta, hotkey badge, prerequisite lock, progress bar, queue count,
## and direct cancel (right-click or small x button).
class_name ProductionButton
extends PanelContainer

signal build_clicked(def_id: String)
signal cancel_clicked(def_id: String)
signal hovered(def_id: String)
signal unhovered(def_id: String)
signal inspected(def_id: String)

const TILE_SIZE := Vector2(122.0, 94.0)

var def_id: String = ""
var hotkey_label: String = ""
var is_disabled := false

var _accent := Color(0.32, 0.58, 0.94)
var _hovered := false
var _pressed := false
var _last_visual_key := ""

var _stage := PanelContainer.new()
var _portrait := TextureRect.new()
var _progress_fill := ColorRect.new()
var _hotkey_pill := PanelContainer.new()
var _hotkey_lbl := Label.new()
var _badge_row := HBoxContainer.new()
var _count_pill := PanelContainer.new()
var _count_lbl := Label.new()
var _cancel_btn := Button.new()
var _status_bar := PanelContainer.new()
var _status_lbl := Label.new()
var _progress_bar := ProgressBar.new()
var _name_lbl := Label.new()
var _cost_lbl := Label.new()
var _power_lbl := Label.new()


func setup(def: EntityDef, faction: String, hotkey: String, team_color: Color) -> void:
	def_id = def.id
	hotkey_label = hotkey
	_accent = UiTheme.team_accent(team_color)
	custom_minimum_size = TILE_SIZE
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_STOP
	tooltip_text = _build_tooltip(def, faction)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 2)
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(vbox)

	_stage.custom_minimum_size = Vector2(0.0, 56.0)
	_stage.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_theme_stylebox_override(
		"panel", UiTheme.make_box(UiTheme.COL_BG_RECESSED, UiTheme.COL_BORDER_SUBTLE, 1, 2, 1, 0, 0)
	)
	vbox.add_child(_stage)

	var overlay := Control.new()
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.clip_contents = true
	_stage.add_child(overlay)

	_progress_fill.color = Color(_accent.r, _accent.g, _accent.b, 0.24)
	_progress_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_progress_fill.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_progress_fill.offset_top = 0.0
	_progress_fill.visible = false
	overlay.add_child(_progress_fill)

	_portrait.set_anchors_preset(Control.PRESET_FULL_RECT)
	_portrait.offset_left = 4.0
	_portrait.offset_right = -4.0
	_portrait.offset_top = 2.0
	_portrait.offset_bottom = -2.0
	_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_portrait.texture = UiTheme.icon_for_def(def.id, faction)
	overlay.add_child(_portrait)

	_hotkey_pill.position = Vector2(3.0, 3.0)
	_hotkey_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hotkey_pill.add_theme_stylebox_override(
		"panel", UiTheme.make_box(Color(0.05, 0.07, 0.10, 0.88), UiTheme.COL_BORDER, 1, 2, 1, 4, 0)
	)
	_hotkey_lbl.text = hotkey
	_hotkey_lbl.add_theme_font_size_override("font_size", 10)
	_hotkey_lbl.add_theme_color_override("font_color", UiTheme.COL_TEXT_MUTED)
	_hotkey_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hotkey_pill.add_child(_hotkey_lbl)
	_hotkey_pill.visible = hotkey != ""
	overlay.add_child(_hotkey_pill)

	_badge_row.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_badge_row.offset_left = -64.0
	_badge_row.offset_right = -2.0
	_badge_row.offset_top = 2.0
	_badge_row.offset_bottom = 22.0
	_badge_row.alignment = BoxContainer.ALIGNMENT_END
	_badge_row.add_theme_constant_override("separation", 2)
	_badge_row.mouse_filter = Control.MOUSE_FILTER_PASS
	overlay.add_child(_badge_row)

	_count_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_count_pill.add_theme_stylebox_override(
		"panel", UiTheme.make_box(Color(0.08, 0.12, 0.18, 0.94), _accent, 1, 2, 1, 4, 0)
	)
	_count_lbl.add_theme_font_size_override("font_size", 11)
	_count_lbl.add_theme_color_override("font_color", UiTheme.COL_TEXT_PRIMARY)
	_count_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_count_pill.add_child(_count_lbl)
	_count_pill.visible = false
	_badge_row.add_child(_count_pill)

	_cancel_btn.text = "x"
	_cancel_btn.custom_minimum_size = Vector2(18.0, 18.0)
	_cancel_btn.focus_mode = Control.FOCUS_NONE
	_cancel_btn.tooltip_text = "Cancel (or Right-click)"
	_cancel_btn.add_theme_font_size_override("font_size", 11)
	_cancel_btn.add_theme_color_override("font_color", Color(1.0, 0.85, 0.85))
	_cancel_btn.add_theme_stylebox_override(
		"normal",
		UiTheme.make_box(Color(0.32, 0.10, 0.10, 0.92), Color(0.72, 0.24, 0.22), 1, 2, 1, 2, 0)
	)
	_cancel_btn.add_theme_stylebox_override(
		"hover",
		UiTheme.make_box(Color(0.62, 0.16, 0.14, 0.98), Color(1.0, 0.42, 0.38), 1, 2, 1, 2, 0)
	)
	_cancel_btn.add_theme_stylebox_override(
		"pressed",
		UiTheme.make_box(Color(0.45, 0.10, 0.10, 1.0), Color(0.95, 0.30, 0.26), 1, 2, 1, 2, 0)
	)
	_cancel_btn.pressed.connect(func() -> void: cancel_clicked.emit(def_id))
	_cancel_btn.visible = false
	_badge_row.add_child(_cancel_btn)

	_status_bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_status_bar.offset_top = -18.0
	_status_bar.offset_bottom = -4.0
	_status_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_status_bar.visible = false
	_status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_lbl.add_theme_font_size_override("font_size", 10)
	_status_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_status_bar.add_child(_status_lbl)
	overlay.add_child(_status_bar)

	_progress_bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_progress_bar.offset_top = -4.0
	_progress_bar.offset_bottom = 0.0
	_progress_bar.show_percentage = false
	_progress_bar.max_value = 100.0
	_progress_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_progress_bar.visible = false
	overlay.add_child(_progress_bar)

	_name_lbl.text = def.name_for(faction)
	_name_lbl.add_theme_font_size_override("font_size", 11)
	_name_lbl.add_theme_color_override("font_color", UiTheme.COL_TEXT_PRIMARY)
	_name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_name_lbl.clip_text = true
	_name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(_name_lbl)

	var footer := HBoxContainer.new()
	footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(footer)
	_cost_lbl.text = "$%d" % def.cost
	_cost_lbl.add_theme_font_size_override("font_size", 11)
	_cost_lbl.add_theme_color_override("font_color", UiTheme.COL_CREDITS)
	_cost_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cost_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	footer.add_child(_cost_lbl)

	_power_lbl.add_theme_font_size_override("font_size", 10)
	_power_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_power_lbl.visible = def.power != 0
	if def.power != 0:
		_power_lbl.text = "+%dW" % def.power if def.power > 0 else "%dW" % def.power
		_power_lbl.add_theme_color_override(
			"font_color", UiTheme.COL_POWER_OK if def.power > 0 else UiTheme.COL_TEXT_MUTED
		)
	footer.add_child(_power_lbl)

	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)
	_apply_panel_style("normal")


func _gui_input(event: InputEvent) -> void:
	var click := event as InputEventMouseButton
	if click == null:
		return
	if click.button_index == MOUSE_BUTTON_RIGHT and click.pressed:
		cancel_clicked.emit(def_id)
		accept_event()
		return
	if click.button_index == MOUSE_BUTTON_LEFT:
		if click.pressed:
			inspected.emit(def_id)
			if not is_disabled:
				_pressed = true
				_refresh_panel_style()
				build_clicked.emit(def_id)
			accept_event()
		else:
			_pressed = false
			_refresh_panel_style()


## Refreshes live queue progress, ready/locked state, and affordability.
func update_state(p: PlayerState, def: EntityDef) -> void:
	var category := Rules.queue_of(def)
	var q := p.queue(category)
	var ready := p.ready_structure == def.id
	var active := not q.is_empty() and str(q[0]) == def.id
	var waiting := q.count(def.id)
	var pct := p.progress_percent(category) if active else 0
	var locked := not p.meets_requirements(def) and not ready and waiting == 0
	is_disabled = locked

	_count_pill.visible = waiting > 0
	if waiting > 0:
		_count_lbl.text = "x%d" % waiting
	_cancel_btn.visible = ready or waiting > 0
	_hotkey_pill.visible = hotkey_label != "" and not locked

	if ready:
		_portrait.modulate = Color.WHITE
		_name_lbl.add_theme_color_override("font_color", Color(0.86, 1.0, 0.90))
		_cost_lbl.add_theme_color_override("font_color", UiTheme.COL_READY)
		_progress_fill.visible = true
		_progress_fill.color = Color(0.18, 0.85, 0.42, 0.24)
		_progress_fill.offset_top = -56.0
		_progress_bar.visible = true
		_progress_bar.value = 100.0
		_progress_bar.add_theme_stylebox_override("fill", UiTheme.make_bar_fill(UiTheme.COL_READY))
		_show_status("READY - PLACE", Color(0.08, 0.34, 0.18, 0.94), UiTheme.COL_READY)
	elif active:
		_portrait.modulate = Color.WHITE
		_name_lbl.add_theme_color_override("font_color", UiTheme.COL_TEXT_PRIMARY)
		_cost_lbl.add_theme_color_override("font_color", UiTheme.COL_CREDITS)
		var bar_col := UiTheme.COL_POWER_WARN if p.low_power() else UiTheme.COL_PROGRESS
		_progress_fill.visible = true
		_progress_fill.color = Color(bar_col.r, bar_col.g, bar_col.b, 0.22)
		_progress_fill.offset_top = -56.0 * clampf(float(pct) / 100.0, 0.0, 1.0)
		_progress_bar.visible = true
		_progress_bar.value = float(pct)
		_progress_bar.add_theme_stylebox_override("fill", UiTheme.make_bar_fill(bar_col))
		var status := "%d%% (LOW)" % pct if p.low_power() else "%d%%" % pct
		if p.credits <= 0:
			status = "%d%% PAUSED" % pct
		_show_status(status, Color(0.05, 0.08, 0.12, 0.90), bar_col)
	elif locked:
		_portrait.modulate = Color(0.42, 0.46, 0.52, 0.68)
		_name_lbl.add_theme_color_override("font_color", UiTheme.COL_TEXT_DIM)
		_cost_lbl.add_theme_color_override("font_color", UiTheme.COL_TEXT_DIM)
		_progress_fill.visible = false
		_progress_bar.visible = false
		var req_name := _missing_requirement_label(p, def)
		_show_status("LOCK: %s" % req_name, Color(0.06, 0.07, 0.09, 0.90), UiTheme.COL_TEXT_MUTED)
	else:
		_portrait.modulate = Color.WHITE
		_name_lbl.add_theme_color_override("font_color", UiTheme.COL_TEXT_PRIMARY)
		var cost_col := UiTheme.COL_CREDITS if p.credits >= def.cost else Color(0.95, 0.52, 0.36)
		_cost_lbl.add_theme_color_override("font_color", cost_col)
		_progress_fill.visible = false
		_progress_bar.visible = false
		_status_bar.visible = false

	var state_key := "normal"
	if ready:
		state_key = "ready"
	elif active:
		state_key = "active"
	elif locked:
		state_key = "locked"
	_apply_panel_style(state_key)


func _show_status(txt: String, bg: Color, text_col: Color) -> void:
	_status_bar.visible = true
	_status_bar.add_theme_stylebox_override(
		"panel", UiTheme.make_box(bg, text_col.darkened(0.35), 1, 1, 1, 3, 0)
	)
	_status_lbl.text = txt
	_status_lbl.add_theme_color_override("font_color", text_col.lightened(0.20))


func _on_mouse_entered() -> void:
	_hovered = true
	_refresh_panel_style()
	hovered.emit(def_id)


func _on_mouse_exited() -> void:
	_hovered = false
	_pressed = false
	_refresh_panel_style()
	unhovered.emit(def_id)


func _refresh_panel_style() -> void:
	var base := _last_visual_key.get_slice(":", 0)
	_last_visual_key = ""
	_apply_panel_style(base if base != "" else "normal")


func _apply_panel_style(mode: String) -> void:
	var key := "%s:%s:%s" % [mode, str(_hovered), str(_pressed)]
	if key == _last_visual_key:
		return
	_last_visual_key = key
	var bg := UiTheme.COL_BG_TILE
	var border := UiTheme.COL_BORDER
	var border_w := 1
	if mode == "locked":
		bg = UiTheme.COL_BG_TILE_LOCKED
		border = UiTheme.COL_BORDER_LOCKED
	elif mode == "ready":
		bg = Color(0.11, 0.24, 0.16, 1.0)
		border = UiTheme.COL_READY
		border_w = 2
	elif mode == "active":
		bg = Color(0.12, 0.18, 0.25, 1.0)
		border = _accent
		border_w = 2
	if _hovered:
		if mode == "locked":
			bg = bg.lightened(0.05)
			border = UiTheme.COL_BORDER.lightened(0.25)
		else:
			bg = bg.lightened(0.10)
			border = (
				_accent.lightened(0.18) if mode != "ready" else UiTheme.COL_READY.lightened(0.20)
			)
	if _pressed and mode != "locked":
		bg = bg.darkened(0.14)
	add_theme_stylebox_override("panel", UiTheme.make_box(bg, border, border_w, 2, 2, 4, 4))


static func _missing_requirement_label(p: PlayerState, def: EntityDef) -> String:
	for req: String in def.requires:
		if int(p.owned.get(req, 0)) <= 0:
			var rdef := Rules.get_def(req)
			return _short_req_name(rdef.name_for(p.faction) if rdef != null else req)
	if def.produced_by != "" and int(p.owned.get(def.produced_by, 0)) <= 0:
		var pdef := Rules.get_def(def.produced_by)
		return _short_req_name(pdef.name_for(p.faction) if pdef != null else def.produced_by)
	return "Tech"


static func _short_req_name(full: String) -> String:
	match full:
		"Construction Yard":
			return "ConYard"
		"Power Plant":
			return "Power"
		"Radar Station":
			return "Radar"
		"War Factory":
			return "War Fact"
		"Tech Center":
			return "Tech Ctr"
		_:
			return full


static func _build_tooltip(def: EntityDef, faction: String) -> String:
	var lines: Array[String] = ["%s  ($%d)" % [def.name_for(faction), def.cost]]
	if not def.requires.is_empty():
		var req_names: Array[String] = []
		for req: String in def.requires:
			var rdef := Rules.get_def(req)
			req_names.append(rdef.name_for(faction) if rdef != null else req)
		lines.append("Requires: " + ", ".join(req_names))
	if def.power != 0:
		lines.append("Power: %+d" % def.power)
	if def.description != "":
		lines.append(def.description)
	lines.append("Left-click: build / place  |  Right-click: cancel")
	return "\n".join(lines)
