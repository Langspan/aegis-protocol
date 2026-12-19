class_name CampaignHud
extends CanvasLayer
## Shared dark ops-room UI shell for the 3 campaign prototypes:
## top command bar, right tactical inspector, bottom-left combat log.

signal theater_selected(theater: String)
signal end_turn_pressed
signal action_pressed(action_id: String)

var title_label: Label
var turn_label: Label
var treasury_label: Label
var inspector_label: RichTextLabel
var standings_label: RichTextLabel
var log_label: RichTextLabel
var legend_label: RichTextLabel
var action_box: HBoxContainer
var _action_buttons: Dictionary = {}


## Builds the full dark ops-room HUD chrome.
func setup(variant_title: String, subtitle: String, actions: Array[Array]) -> void:
	_build_top_bar(variant_title, subtitle, actions)
	_build_right_panel()
	_build_log_panel()


## Refreshes top-bar turn/economy counters.
func set_header(turn: int, nation_name: String, treasury: int, income: int, extra: String) -> void:
	turn_label.text = "TURN %d" % turn
	var suffix := "" if extra.is_empty() else "   |   " + extra
	treasury_label.text = "%s   $%d (+$%d/turn)%s" % [nation_name, treasury, income, suffix]


## Updates the right-side selection inspector text (BBCode).
func set_inspector(bbcode: String) -> void:
	inspector_label.text = bbcode


## Updates the nation standings table (BBCode).
func set_standings(
	nations: Dictionary, node_counts: Dictionary, strength_totals: Dictionary
) -> void:
	var lines: Array[String] = ["[b][color=#7DD3FC]GLOBAL STANDINGS[/color][/b]"]
	for nid: String in ["usa", "poland", "ukraine", "russia", "iran", "china"]:
		if not nations.has(nid):
			continue
		var n: Dictionary = nations[nid]
		var col: Color = n["color"]
		var hex := col.to_html(false)
		var tag := "BLUE" if int(n["team"]) == 0 else "RED"
		var nc: int = int(node_counts.get(nid, 0))
		var st: int = int(strength_totals.get(nid, 0))
		lines.append(
			(
				"[color=#%s]■[/color] %-13s [%s] %2d | STR %3d | $%d"
				% [hex, n["name"], tag, nc, st, int(n["treasury"])]
			)
		)
	standings_label.text = "\n".join(lines)


## Updates the legend panel (BBCode).
func set_legend(bbcode: String) -> void:
	legend_label.text = bbcode


## Updates the bottom-left tactical event log.
func set_log(entries: Array[String]) -> void:
	var start := maxi(0, entries.size() - 7)
	var slice: Array[String] = []
	for i: int in range(start, entries.size()):
		slice.append(entries[i])
	log_label.text = "\n".join(slice)


## Enables or disables a named action button in the top bar.
func set_action_enabled(action_id: String, enabled: bool, label_text: String = "") -> void:
	if not _action_buttons.has(action_id):
		return
	var btn: Button = _action_buttons[action_id]
	btn.disabled = not enabled
	if not label_text.is_empty():
		btn.text = label_text


func _build_top_bar(variant_title: String, subtitle: String, actions: Array[Array]) -> void:
	var bar := _make_panel()
	bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	bar.offset_bottom = 58.0
	add_child(bar)

	var hbox := HBoxContainer.new()
	hbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	hbox.offset_left = 14.0
	hbox.offset_right = -14.0
	hbox.offset_top = 8.0
	hbox.offset_bottom = -8.0
	hbox.add_theme_constant_override("separation", 12)
	bar.add_child(hbox)

	var title_col := VBoxContainer.new()
	title_col.add_theme_constant_override("separation", 0)
	hbox.add_child(title_col)

	title_label = Label.new()
	title_label.text = variant_title
	title_label.add_theme_font_size_override("font_size", 16)
	title_label.add_theme_color_override("font_color", Color(0.82, 0.94, 1.0))
	title_col.add_child(title_label)

	var sub := Label.new()
	sub.text = subtitle
	sub.add_theme_font_size_override("font_size", 11)
	sub.add_theme_color_override("font_color", Color(0.54, 0.72, 0.86))
	title_col.add_child(sub)

	turn_label = Label.new()
	turn_label.add_theme_font_size_override("font_size", 15)
	turn_label.add_theme_color_override("font_color", Color(0.98, 0.84, 0.34))
	hbox.add_child(turn_label)

	treasury_label = Label.new()
	treasury_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	treasury_label.add_theme_font_size_override("font_size", 13)
	treasury_label.add_theme_color_override("font_color", Color(0.84, 0.93, 0.98))
	hbox.add_child(treasury_label)

	for item: Array in [
		["World", "world"],
		["E. Europe", "europe"],
		["Mid East", "mideast"],
		["E. Asia", "asia"],
	]:
		var tbtn := _make_button(item[0] as String, Color(0.11, 0.20, 0.30))
		var key: String = item[1]
		tbtn.pressed.connect(func() -> void: theater_selected.emit(key))
		hbox.add_child(tbtn)

	action_box = HBoxContainer.new()
	action_box.add_theme_constant_override("separation", 6)
	hbox.add_child(action_box)
	for act: Array in actions:
		var aid: String = act[0]
		var btn := _make_button(act[1] as String, Color(0.14, 0.30, 0.44))
		btn.pressed.connect(func() -> void: action_pressed.emit(aid))
		action_box.add_child(btn)
		_action_buttons[aid] = btn

	var end_btn := _make_button("END TURN ▶", Color(0.12, 0.48, 0.34))
	end_btn.pressed.connect(func() -> void: end_turn_pressed.emit())
	hbox.add_child(end_btn)


func _build_right_panel() -> void:
	var panel := _make_panel()
	panel.anchor_left = 1.0
	panel.anchor_right = 1.0
	panel.anchor_top = 0.0
	panel.anchor_bottom = 1.0
	panel.offset_left = -310.0
	panel.offset_top = 66.0
	panel.offset_right = -10.0
	panel.offset_bottom = -10.0
	add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	vbox.offset_left = 12.0
	vbox.offset_right = -12.0
	vbox.offset_top = 10.0
	vbox.offset_bottom = -10.0
	vbox.add_theme_constant_override("separation", 10)
	panel.add_child(vbox)

	inspector_label = _make_rich(12)
	inspector_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(inspector_label)

	standings_label = _make_rich(11)
	standings_label.custom_minimum_size = Vector2(0.0, 130.0)
	vbox.add_child(standings_label)

	legend_label = _make_rich(11)
	legend_label.custom_minimum_size = Vector2(0.0, 128.0)
	vbox.add_child(legend_label)


func _build_log_panel() -> void:
	var panel := _make_panel()
	panel.anchor_left = 0.0
	panel.anchor_right = 0.0
	panel.anchor_top = 1.0
	panel.anchor_bottom = 1.0
	panel.offset_left = 10.0
	panel.offset_top = -152.0
	panel.offset_right = 560.0
	panel.offset_bottom = -10.0
	add_child(panel)

	log_label = _make_rich(11)
	log_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	log_label.offset_left = 10.0
	log_label.offset_right = -10.0
	log_label.offset_top = 8.0
	log_label.offset_bottom = -8.0
	panel.add_child(log_label)


func _make_panel() -> Panel:
	var p := Panel.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.035, 0.062, 0.108, 0.88)
	sb.border_color = Color(0.20, 0.44, 0.64, 0.65)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(4)
	p.add_theme_stylebox_override("panel", sb)
	return p


func _make_button(label_text: String, bg: Color) -> Button:
	var b := Button.new()
	b.text = label_text
	b.add_theme_font_size_override("font_size", 12)
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = Color(0.36, 0.68, 0.90, 0.70)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(4)
	sb.set_content_margin_all(6)
	b.add_theme_stylebox_override("normal", sb)
	var hov := sb.duplicate() as StyleBoxFlat
	hov.bg_color = bg.lightened(0.15)
	b.add_theme_stylebox_override("hover", hov)
	var dis := sb.duplicate() as StyleBoxFlat
	dis.bg_color = Color(0.08, 0.11, 0.16, 0.7)
	dis.border_color = Color(0.2, 0.28, 0.36, 0.4)
	b.add_theme_stylebox_override("disabled", dis)
	return b


func _make_rich(font_size: int) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = false
	r.scroll_active = false
	r.add_theme_font_size_override("normal_font_size", font_size)
	r.add_theme_font_size_override("bold_font_size", font_size)
	r.add_theme_color_override("default_color", Color(0.84, 0.91, 0.97))
	return r
