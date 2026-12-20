## Modal battle choice card shown when pushing a contested campaign front.
## Offers "Fight this battle" (real Aegis RTS skirmish) or "Auto-resolve".
class_name CampaignBattleDialog
extends PanelContainer

signal fight_chosen(setup: Dictionary)
signal auto_resolve_chosen(front_id: String)
signal cancelled

var fight_button: Button
var auto_button: Button
var cancel_button: Button
var _title := Label.new()
var _meta := Label.new()
var _forces := RichTextLabel.new()
var _setup: Dictionary = {}


func _ready() -> void:
	theme = UiTheme.for_team(CampaignMapCanvas.BLUE_ACCENT)
	custom_minimum_size = Vector2(460.0, 0.0)
	set_anchors_preset(Control.PRESET_CENTER)
	offset_left = -230.0
	offset_right = 230.0
	offset_top = -108.0
	offset_bottom = 108.0
	visible = false
	var sb := UiTheme.make_box(
		UiTheme.COL_BG_SHELL, CampaignMapCanvas.BLUE_ACCENT, 2, 3, 2, 18.0, 14.0
	)
	sb.border_width_top = 4
	add_theme_stylebox_override("panel", sb)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	add_child(vbox)

	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(UiTheme.style_label(_title, 20, UiTheme.COL_TEXT_PRIMARY))

	_meta.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(UiTheme.style_label(_meta, 12, UiTheme.COL_PROGRESS))

	var card := PanelContainer.new()
	card.add_theme_stylebox_override(
		"panel", UiTheme.make_box(UiTheme.COL_BG_RECESSED, UiTheme.COL_BORDER, 1, 2, 1, 10.0, 8.0)
	)
	_forces.bbcode_enabled = true
	_forces.fit_content = true
	_forces.scroll_active = false
	_forces.add_theme_font_size_override("normal_font_size", 12)
	_forces.add_theme_color_override("default_color", UiTheme.COL_TEXT_PRIMARY)
	card.add_child(_forces)
	vbox.add_child(card)

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 10)
	vbox.add_child(btn_row)

	fight_button = Button.new()
	fight_button.text = "Fight this battle"
	fight_button.custom_minimum_size = Vector2(150.0, 34.0)
	fight_button.pressed.connect(_on_fight)
	btn_row.add_child(fight_button)

	auto_button = Button.new()
	auto_button.text = "Auto-resolve"
	auto_button.custom_minimum_size = Vector2(126.0, 34.0)
	auto_button.pressed.connect(_on_auto)
	btn_row.add_child(auto_button)

	cancel_button = Button.new()
	cancel_button.text = "Cancel"
	cancel_button.custom_minimum_size = Vector2(88.0, 34.0)
	cancel_button.pressed.connect(_on_cancel)
	btn_row.add_child(cancel_button)


## Populates and shows the modal dialog for a contested front battle setup.
func open_for_setup(setup: Dictionary) -> void:
	_setup = setup
	var atk := str(setup.get("attacker_region_name", ""))
	var defn := str(setup.get("defender_region_name", ""))
	_title.text = "BATTLE FOR %s" % defn.to_upper()
	var map_lbl := _map_display(str(setup.get("map_id", MapData.MAP_RANDOM)))
	var biome_lbl := str(setup.get("biome", "desert")).capitalize()
	_meta.text = "%s -> %s  |  Map: %s (%s)" % [atk, defn, map_lbl, biome_lbl]
	var lines: Array[String] = [
		(
			"[color=#60A5FA]BLUE TASK FORCE:[/color] STR %d · SUP %d%% · Start %s"
			% [
				int(setup.get("attacker_strength", 0)),
				int(setup.get("attacker_supply", 100)),
				UiTheme.format_credits(int(setup.get("player_credits", 5000))),
			]
		),
		(
			"  Divisions: %s (%d units unlocked)"
			% [
				_kinds_text(setup.get("attacker_kinds", []) as Array),
				(setup.get("player_allowed_defs", []) as Array).size(),
			]
		),
		(
			"[color=#F87171]RED GARRISON:[/color]    STR %d · SUP %d%% · Start %s"
			% [
				int(setup.get("defender_strength", 0)),
				int(setup.get("defender_supply", 100)),
				UiTheme.format_credits(int(setup.get("enemy_credits", 5000))),
			]
		),
		(
			"  Divisions: %s · AI: %s"
			% [
				_kinds_text(setup.get("defender_kinds", []) as Array),
				str(setup.get("difficulty", AiDifficulty.NORMAL)).capitalize(),
			]
		),
	]
	_forces.text = "\n".join(lines)
	visible = true


func _on_fight() -> void:
	visible = false
	fight_chosen.emit(_setup)


func _on_auto() -> void:
	visible = false
	auto_resolve_chosen.emit(str(_setup.get("front_id", "")))


func _on_cancel() -> void:
	visible = false
	cancelled.emit()


static func _map_display(map_id: String) -> String:
	for entry: Array in MapData.MENU_MAPS:
		if str(entry[0]) == map_id:
			return str(entry[1])
	return "Random"


static func _kinds_text(kinds: Array) -> String:
	var names: Array[String] = []
	for k: Variant in kinds:
		names.append(CampaignWorldData.template_name(str(k)))
	return ", ".join(names) if not names.is_empty() else "Mechanized"
