## Right-hand military command sidebar: resources, power bar, radar minimap,
## tabbed ProductionDeck, SpectatePanel scoreboard, and collapsible SelectionPanel.
class_name Sidebar
extends PanelContainer

const WIDTH := 276.0
const REFRESH_SECONDS := 0.15
const ARMOR_NAMES := {
	EntityDef.Armor.NONE: "None",
	EntityDef.Armor.LIGHT: "Light",
	EntityDef.Armor.HEAVY: "Heavy",
	EntityDef.Armor.STRUCTURE: "Structure",
	EntityDef.Armor.AIR: "Air",
}

## Completed sidebar refreshes since start; tests wait on this instead of guessing timing.
static var refresh_count := 0

var game: Game
var input: PlayerInput
var minimap := Minimap.new()

var _accent := Color(0.32, 0.58, 0.94)
var _refresh := 0.0
var _resource_card := PanelContainer.new()
var _faction_lbl := Label.new()
var _clock_lbl := Label.new()
var _credits := Label.new()
var _power_lbl := Label.new()
var _power_badge := PanelContainer.new()
var _power_badge_lbl := Label.new()
var _power_bar := ProgressBar.new()
var _low_power_banner := PanelContainer.new()
var _low_power_lbl := Label.new()
var _radar_card := PanelContainer.new()
var _radar_status := Label.new()
var _prod_deck := ProductionDeck.new()
var _detail_card := BuildDetailCard.new()
var _spectate := SpectatePanel.new()
var _selection_panel := SelectionPanel.new()


func setup(game_node: Game, player_input: PlayerInput, cam: RtsCamera) -> void:
	game = game_node
	input = player_input
	minimap.setup(game, cam)
	game.match_started.connect(_rebuild)
	input.selection_changed.connect(_on_selection_changed)
	OverlayPolicy.notifier().changed.connect(_sync_overlay)

	theme = UiTheme.load_theme()
	set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	offset_left = -WIDTH
	offset_right = 0.0
	custom_minimum_size.x = WIDTH
	clip_contents = true
	add_theme_stylebox_override("panel", UiTheme.make_shell(_accent))

	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 6)
	add_child(rows)
	_build_resource_card(rows)
	rows.add_child(_spectate.header_label())
	_build_radar_card(rows)
	_prod_deck.setup()
	_prod_deck.build_requested.connect(_on_build_clicked)
	_prod_deck.cancel_requested.connect(_on_cancel_clicked)
	_prod_deck.strike_requested.connect(_on_strike_pressed)
	_prod_deck.item_event.connect(_forward_detail)
	_prod_deck.tab_changed.connect(func(_idx: int) -> void: _detail_card.clear_card())
	rows.add_child(_prod_deck)
	_detail_card.setup(_accent)
	rows.add_child(_detail_card)
	rows.add_child(_spectate)
	_selection_panel.setup(_accent)
	_selection_panel.deploy_pressed.connect(_issue_filtered.bind(Command.Type.DEPLOY, true))
	_selection_panel.unload_pressed.connect(_issue_filtered.bind(Command.Type.UNLOAD, false))
	_selection_panel.repair_pressed.connect(_issue_single_building.bind(Command.Type.REPAIR))
	_selection_panel.sell_pressed.connect(_issue_single_building.bind(Command.Type.SELL))
	_selection_panel.filter_def_clicked.connect(_on_filter_def_clicked)
	rows.add_child(_selection_panel)


func _build_resource_card(rows: VBoxContainer) -> void:
	_resource_card.add_theme_stylebox_override(
		"panel", UiTheme.make_box(UiTheme.COL_BG_CARD, UiTheme.COL_BORDER, 1, 2, 2, 8, 6)
	)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	_resource_card.add_child(box)

	var top := HBoxContainer.new()
	box.add_child(top)
	_faction_lbl.text = "COMMAND"
	top.add_child(UiTheme.style_label(_faction_lbl, 11, UiTheme.COL_TEXT_MUTED, true))
	_clock_lbl.text = "00:00"
	top.add_child(UiTheme.style_label(_clock_lbl, 11, UiTheme.COL_TEXT_MUTED))

	var econ := HBoxContainer.new()
	econ.add_theme_constant_override("separation", 6)
	box.add_child(econ)
	_credits.text = "$ 0"
	econ.add_child(UiTheme.style_label(_credits, 24, UiTheme.COL_CREDITS, true))
	_power_badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_power_badge_lbl.text = "PWR OK"
	_power_badge.add_child(UiTheme.style_label(_power_badge_lbl, 10, UiTheme.COL_POWER_OK))
	econ.add_child(_power_badge)

	_power_lbl.text = "POWER  0 / 0"
	box.add_child(UiTheme.style_label(_power_lbl, 12))
	_power_bar.show_percentage = false
	_power_bar.custom_minimum_size = Vector2(0.0, 10.0)
	box.add_child(_power_bar)

	_low_power_banner.add_theme_stylebox_override(
		"panel", UiTheme.make_box(Color(0.36, 0.09, 0.08), UiTheme.COL_ALERT, 1, 2, 1, 6, 2)
	)
	_low_power_lbl.text = "LOW POWER  -  50% BUILD / RADAR OFF"
	_low_power_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_low_power_banner.add_child(UiTheme.style_label(_low_power_lbl, 10, Color(1.0, 0.86, 0.84)))
	_low_power_banner.visible = false
	box.add_child(_low_power_banner)
	rows.add_child(_resource_card)


func _build_radar_card(rows: VBoxContainer) -> void:
	_radar_card.add_theme_stylebox_override(
		"panel", UiTheme.make_box(UiTheme.COL_BG_RECESSED, UiTheme.COL_BORDER, 1, 2, 2, 6, 4)
	)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)
	_radar_card.add_child(box)
	var hdr := HBoxContainer.new()
	box.add_child(hdr)
	var title := Label.new()
	title.text = "TACTICAL RADAR"
	hdr.add_child(UiTheme.style_label(title, 10, UiTheme.COL_TEXT_MUTED, true))
	_radar_status.text = "OFFLINE"
	hdr.add_child(UiTheme.style_label(_radar_status, 10, UiTheme.COL_TEXT_DIM))
	var center := CenterContainer.new()
	center.add_child(minimap)
	box.add_child(center)
	rows.add_child(_radar_card)


func _rebuild() -> void:
	var team_col := (
		WorldSpace.player_color(game.local_player)
		if not game.spectating
		else Color(0.55, 0.65, 0.78)
	)
	_accent = UiTheme.team_accent(team_col)
	theme = UiTheme.for_team(team_col)
	add_theme_stylebox_override("panel", UiTheme.make_shell(_accent))
	_detail_card.set_team_color(team_col)
	_detail_card.clear_card()
	_selection_panel.set_team_color(team_col)

	var play_ui: Array[Control] = [_resource_card, _prod_deck]
	_spectate.apply_mode(game.spectating, play_ui, game.sim)
	if game.spectating:
		_detail_card.clear_card()
		_refresh_radar_status()
		return
	var faction := game.local_state().faction
	var fname := Rules.faction_name(faction)
	_faction_lbl.text = "%s COMMAND" % fname.to_upper()
	_faction_lbl.add_theme_color_override("font_color", _accent.lightened(0.22))
	_prod_deck.rebuild(faction, team_col)
	_refresh = 0.0


func select_tab(index: int) -> void:
	_prod_deck.select_tab(index)


func active_tab_index() -> int:
	return _prod_deck.active_tab_index()


func tab_count() -> int:
	return _prod_deck.tab_count()


func tab_button(index: int) -> Button:
	return _prod_deck.tab_button(index)


func detail_card() -> BuildDetailCard:
	return _detail_card


func production_buttons() -> Dictionary[String, ProductionButton]:
	return _prod_deck.buttons_map()


func is_queue_strip_visible() -> bool:
	return _prod_deck.is_queue_strip_visible()


func is_low_power_banner_visible() -> bool:
	return _low_power_banner.visible


func selection_panel() -> SelectionPanel:
	return _selection_panel


func is_build_panel_visible() -> bool:
	return _prod_deck.visible


func info_text() -> String:
	return _selection_panel.info_text()


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo or game == null or not game.is_running():
		return
	if game.spectating or key.ctrl_pressed or key.meta_pressed or key.alt_pressed:
		return
	var cam := input.rts_camera if input != null else null
	if cam != null and cam.is_spectator():
		return
	_prod_deck.handle_key(key)


func _process(delta: float) -> void:
	if game == null or not game.is_running():
		return
	_refresh -= delta
	if _refresh > 0.0:
		return
	_refresh = REFRESH_SECONDS
	refresh_count += 1
	_refresh_radar_status()
	if game.spectating:
		_spectate.refresh(game.sim)
		_refresh_selection(input.selected)
		return
	var p := game.local_state()
	_refresh_resources(p)
	_prod_deck.refresh(game.sim, p)
	_detail_card.refresh(p)
	_refresh_selection(input.selected)


func _refresh_resources(p: PlayerState) -> void:
	var secs := Fx.div(game.sim.tick, Rules.TICKS_PER_SECOND)
	_clock_lbl.text = "%02d:%02d" % [Fx.div(secs, 60), secs % 60]
	_credits.text = UiTheme.format_credits(p.credits)
	var low := p.low_power()
	var surplus := p.power_made - p.power_used
	var sign_txt := "+%d" % surplus if surplus >= 0 else "%d" % surplus
	_power_lbl.text = "POWER  %d / %d  (%s)" % [p.power_used, p.power_made, sign_txt]
	var pcol := UiTheme.COL_ALERT if low else UiTheme.COL_TEXT_PRIMARY
	_power_lbl.add_theme_color_override("font_color", pcol)
	_power_bar.max_value = float(maxi(p.power_made, 1))
	_power_bar.value = float(mini(p.power_used, p.power_made))
	var load_ratio := float(p.power_used) / float(maxi(p.power_made, 1))
	var bar_col := UiTheme.COL_POWER_WARN if load_ratio >= 0.85 else UiTheme.COL_POWER_OK
	if low:
		bar_col = UiTheme.COL_ALERT
	_power_bar.add_theme_stylebox_override("fill", UiTheme.make_bar_fill(bar_col))
	var badge_bg := Color(0.08, 0.22, 0.14)
	_power_badge_lbl.text = "PWR OK"
	if low:
		badge_bg = Color(0.55, 0.12, 0.10)
		_power_badge_lbl.text = "LOW PWR"
	elif load_ratio >= 0.85:
		badge_bg = Color(0.30, 0.22, 0.06)
		_power_badge_lbl.text = "HIGH LOAD"
	_power_badge_lbl.add_theme_color_override("font_color", bar_col.lightened(0.24))
	var bsb := UiTheme.make_box(badge_bg, bar_col, 1, 2, 1, 5, 1)
	_power_badge.add_theme_stylebox_override("panel", bsb)
	_low_power_banner.visible = low


func _refresh_radar_status() -> void:
	if minimap.online():
		_radar_status.text = "ONLINE"
		_radar_status.add_theme_color_override("font_color", UiTheme.COL_POWER_OK)
		return
	var jammed := (
		game != null
		and game.is_running()
		and not game.spectating
		and game.local_state().has_radar()
		and SimEw.is_radar_jammed(game.sim, game.local_player)
	)
	_radar_status.text = "JAMMED" if jammed else "OFFLINE"
	_radar_status.add_theme_color_override(
		"font_color", UiTheme.COL_ALERT if jammed else UiTheme.COL_TEXT_DIM
	)


func _on_build_clicked(def_id: String) -> void:
	if game == null or not game.is_running() or game.spectating:
		return
	if _prod_deck.is_button_disabled(def_id):
		return
	if game.local_state().ready_structure == def_id:
		input.begin_placement(def_id)
	else:
		var cmd := Command.make(Command.Type.QUEUE, 0)
		cmd.def_id = def_id
		game.issue(cmd)
		input.world.audio.unit_voice.play_game_voice(game, "production")
	input.world.effects.play_sound("click")
	_refresh = 0.0


func _on_cancel_clicked(def_id: String) -> void:
	if game == null or not game.is_running() or game.spectating:
		return
	var cancel := Command.make(Command.Type.CANCEL, 0)
	cancel.def_id = def_id
	game.issue(cancel)
	input.world.effects.play_sound("click")
	_refresh = 0.0


func _on_strike_pressed(pid: String) -> void:
	if SimStrikes.is_ready(game.sim, game.local_player, pid):
		input.begin_strike(pid)
		input.world.effects.play_sound("click")


func _forward_detail(kind: String, item_id: String, is_strike: bool) -> void:
	if game == null or not game.is_running() or game.spectating:
		return
	var p := game.local_state()
	if kind == "hover":
		_detail_card.on_item_hovered(item_id, is_strike, p)
	elif kind == "unhover":
		_detail_card.on_item_unhovered(item_id, p)
	else:
		_detail_card.on_item_inspected(item_id, is_strike, p)


func _on_selection_changed(ids: Array[int]) -> void:
	_refresh_selection(ids)


func _on_filter_def_clicked(def_id: String) -> void:
	var filtered: Array[int] = []
	for id: int in input.selected:
		var e := game.sim.get_entity(id)
		if e != null and e.def.id == def_id:
			filtered.append(id)
	if not filtered.is_empty():
		input.select(filtered)
		input.world.audio.unit_voice.play_game_voice(game, "select", filtered)


func _refresh_selection(ids: Array[int]) -> void:
	var stats := ""
	if ids.size() == 1 and game != null and game.is_running():
		var first := game.sim.get_entity(ids[0])
		if first != null:
			var fac := game.sim.players[first.owner].faction if first.owner >= 0 else ""
			stats = format_unit_stats(first, fac)
	_selection_panel.refresh(game, ids, stats)


## Formats full stats and weapon table for one selected unit or building.
static func format_unit_stats(e: Entity, owner_faction: String) -> String:
	return UiTheme.format_unit_stats(e, owner_faction, ARMOR_NAMES)


func _issue_single_building(cmd_type: Command.Type) -> void:
	if input.selected.size() == 1:
		var b := game.sim.get_entity(input.selected[0])
		if b != null and b.is_building() and b.owner == game.local_player:
			game.issue(Command.make(cmd_type, 0, [b.id]))
			input.world.audio.unit_voice.play_game_voice(game, "order", [b.id])


func _sync_overlay(_rev: int = 0) -> void:
	if is_inside_tree() and game != null and game.is_running():
		OverlayPolicy.sync_screen_widget(self, true)


func _issue_filtered(cmd_type: Command.Type, check_ew: bool) -> void:
	if game.spectating:
		return
	var out: Array[int] = []
	for id: int in input.selected:
		var e := game.sim.get_entity(id)
		if e == null or e.owner != game.local_player:
			continue
		if (check_ew and e.def.ew_radius > 0) or (not check_ew and e.def.carry_capacity > 0):
			out.append(id)
	if not out.is_empty():
		game.issue(Command.make(cmd_type, 0, out))
		input.world.audio.unit_voice.play_game_voice(game, "order", out)
