## Right-hand command bar: credits, power, minimap and build buttons.
## Left-click a button to build (or place a ready structure), right-click
## to cancel.
class_name Sidebar
extends PanelContainer

const WIDTH := 260.0
const REFRESH_SECONDS := 0.2
const ARMOR_NAMES := {
	EntityDef.Armor.NONE: "None",
	EntityDef.Armor.LIGHT: "Light",
	EntityDef.Armor.HEAVY: "Heavy",
	EntityDef.Armor.STRUCTURE: "Structure",
	EntityDef.Armor.AIR: "Air",
}
const SECTIONS := [
	["Structures", ["construction_yard"], false],
	["Defense", ["construction_yard"], true],
	["Infantry", ["barracks"], false],
	["Vehicles", ["war_factory"], false],
	["Aircraft", ["airfield", "helipad"], false],
]

var game: Game
var input: PlayerInput
var minimap := Minimap.new()
var _credits := Label.new()
var _power := Label.new()
var _power_bar := ProgressBar.new()
var _build_scroll := ScrollContainer.new()
var _spectate := SpectatePanel.new()
var _info_scroll := ScrollContainer.new()
var _info := Label.new()
var _actions := HBoxContainer.new()
var _deploy_btn := Button.new()
var _unload_btn := Button.new()
var _repair_btn := Button.new()
var _sell_btn := Button.new()
var _strike_grid := GridContainer.new()
var _strike_buttons: Dictionary[String, Button] = {}
var _grids: Array[GridContainer] = []
var _buttons: Dictionary[String, Button] = {}
var _refresh := 0.0


func setup(game_node: Game, player_input: PlayerInput, cam: RtsCamera) -> void:
	game = game_node
	input = player_input
	minimap.setup(game, cam)
	game.match_started.connect(_rebuild)
	input.selection_changed.connect(_on_selection_changed)
	set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	offset_left = -WIDTH
	var rows := VBoxContainer.new()
	add_child(rows)
	_credits.add_theme_font_size_override("font_size", 24)
	_credits.add_theme_color_override("font_color", Color(1.0, 0.85, 0.3))
	rows.add_child(_credits)
	_power_bar.show_percentage = false
	_power_bar.custom_minimum_size.y = 8
	rows.add_child(_power)
	rows.add_child(_power_bar)
	rows.add_child(_spectate.header_label())
	rows.add_child(minimap)
	_strike_grid.columns = 2
	rows.add_child(_strike_grid)
	_build_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_build_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	rows.add_child(_build_scroll)
	var list := VBoxContainer.new()
	_build_scroll.add_child(list)
	for section: Array in SECTIONS:
		var title := Label.new()
		title.text = str(section[0])
		title.add_theme_color_override("font_color", Color(0.7, 0.8, 0.9))
		list.add_child(title)
		var grid := GridContainer.new()
		grid.columns = 2
		list.add_child(grid)
		_grids.append(grid)
	rows.add_child(_spectate)
	_setup_actions(rows)
	_info_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_info_scroll.custom_minimum_size = Vector2(WIDTH - 12, 165)
	_info_scroll.visible = false
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info.custom_minimum_size.x = WIDTH - 24
	_info.add_theme_font_size_override("font_size", 12)
	_info_scroll.add_child(_info)
	rows.add_child(_info_scroll)


func _setup_actions(rows: VBoxContainer) -> void:
	for btn: Button in [_deploy_btn, _unload_btn, _repair_btn, _sell_btn]:
		btn.focus_mode = Control.FOCUS_NONE
		btn.add_theme_font_size_override("font_size", 12)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.visible = false
		_actions.add_child(btn)
	_deploy_btn.text = "Deploy EW (D)"
	_deploy_btn.pressed.connect(_on_deploy_pressed)
	_unload_btn.text = "Unload (D)"
	_unload_btn.pressed.connect(_on_unload_pressed)
	_repair_btn.text = "Repair (R)"
	_repair_btn.pressed.connect(_on_repair_pressed)
	_sell_btn.text = "Sell (X)"
	_sell_btn.pressed.connect(_on_sell_pressed)
	rows.add_child(_actions)


func _rebuild() -> void:
	for grid in _grids:
		for child in grid.get_children():
			child.queue_free()
	_buttons.clear()
	for child in _strike_grid.get_children():
		child.queue_free()
	_strike_buttons.clear()
	var play_ui: Array[Control] = [_credits, _power, _power_bar, _strike_grid, _build_scroll]
	_spectate.apply_mode(game.spectating, play_ui, game.sim)
	if game.spectating:
		return
	var faction := game.local_state().faction
	for pid: String in RulesStrikes.powers_for(faction):
		var spec := RulesStrikes.power_def(pid)
		var sb := Button.new()
		sb.custom_minimum_size = Vector2(118, 42)
		sb.focus_mode = Control.FOCUS_NONE
		sb.tooltip_text = "%s\n%s" % [str(spec["name"]), str(spec["description"])]
		sb.add_theme_font_size_override("font_size", 12)
		sb.pressed.connect(_on_strike_pressed.bind(pid))
		_strike_grid.add_child(sb)
		_strike_buttons[pid] = sb
	for i in SECTIONS.size():
		var producers: Array = SECTIONS[i][1]
		var wants_defense: bool = SECTIONS[i][2]
		for producer_val: Variant in producers:
			var producer := str(producer_val)
			for def in Rules.buildable_for(faction, producer):
				if producer == "construction_yard" and Rules.is_defense(def) != wants_defense:
					continue
				var b := Button.new()
				b.custom_minimum_size = Vector2(118, 44)
				b.focus_mode = Control.FOCUS_NONE
				b.tooltip_text = "%s\n%s" % [def.name_for(faction), def.description]
				b.add_theme_font_size_override("font_size", 12)
				b.button_mask = MOUSE_BUTTON_MASK_LEFT | MOUSE_BUTTON_MASK_RIGHT
				b.gui_input.connect(_on_button_input.bind(def.id))
				_grids[i].add_child(b)
				_buttons[def.id] = b


func _process(delta: float) -> void:
	if game == null or not game.is_running():
		return
	_refresh -= delta
	if _refresh > 0.0:
		return
	_refresh = REFRESH_SECONDS
	if game.spectating:
		_spectate.refresh(game.sim)
		_refresh_selection(input.selected)
		return
	var p := game.local_state()
	_credits.text = "$ %d" % p.credits
	_power.text = (
		"Power %d / %d%s" % [p.power_used, p.power_made, "  LOW!" if p.low_power() else ""]
	)
	_power_bar.max_value = maxi(p.power_made, 1)
	_power_bar.value = mini(p.power_used, p.power_made)
	_power_bar.modulate = Color.RED if p.low_power() else Color(0.5, 1.0, 0.5)
	for id in _buttons:
		_update_button(p, Rules.get_def(id), _buttons[id])
	for pid: String in _strike_buttons:
		_update_strike_button(p, pid, _strike_buttons[pid])
	_refresh_selection(input.selected)


func _update_button(p: PlayerState, def: EntityDef, b: Button) -> void:
	var category := Rules.queue_of(def)
	var q := p.queue(category)
	var title := def.name_for(p.faction)
	var label := "%s\n$%d" % [title, def.cost]
	if p.ready_structure == def.id:
		label = "%s\nREADY - place" % title
	elif not q.is_empty() and q[0] == def.id:
		label = "%s\n%d%%" % [title, p.progress_percent(category)]
	var waiting := q.count(def.id)
	if waiting > 1:
		label += "  x%d" % waiting
	b.text = label
	b.disabled = not p.meets_requirements(def)
	b.modulate = Color(0.6, 1.0, 0.6) if p.ready_structure == def.id else Color.WHITE


func _on_button_input(event: InputEvent, def_id: String) -> void:
	var click := event as InputEventMouseButton
	if click == null or not click.pressed:
		return
	var p := game.local_state()
	if click.button_index == MOUSE_BUTTON_RIGHT:
		var cancel := Command.make(Command.Type.CANCEL, 0)
		cancel.def_id = def_id
		game.issue(cancel)
	elif click.button_index == MOUSE_BUTTON_LEFT and not _buttons[def_id].disabled:
		if p.ready_structure == def_id:
			input.begin_placement(def_id)
		else:
			var cmd := Command.make(Command.Type.QUEUE, 0)
			cmd.def_id = def_id
			game.issue(cmd)
		input.world.effects.play_sound("click")


func _on_selection_changed(ids: Array[int]) -> void:
	_refresh_selection(ids)


func info_text() -> String:
	return _info.text


## Formats full stats and weapon table for one selected unit or building.
static func format_unit_stats(e: Entity, owner_faction: String) -> String:
	var def := e.def
	var owner_name: String = Rules.FACTION_NAMES.get(owner_faction, "")
	var lines: Array[String] = []
	lines.append("%s (%s)" % [def.name_for(owner_faction), owner_name])
	var rank_line := SimVeterancy.format_rank_line(e)
	if rank_line != "":
		lines.append(rank_line)
	var hp_line := "HP %d / %d" % [e.hp, def.max_hp]
	if e.is_suppressed():
		hp_line += " | PINNED (%d%%)" % e.suppression_percent()
	elif e.suppression > 0:
		hp_line += " | Supp %d%%" % e.suppression_percent()
	lines.append(hp_line)
	var armor_label: String = ARMOR_NAMES.get(def.armor, "None")
	lines.append(SimVeterancy.format_armor_line(e, armor_label))
	var spd := Fx.div(def.speed, 2) if e.is_suppressed() else def.speed
	lines.append("Sight %d | Speed %d" % [def.sight, spd])
	if def.max_ammo > 0:
		lines.append("Ammo %d / %d" % [e.ammo, def.max_ammo])
	if def.batch_size > 1:
		lines.append("Salvo: %d drones" % def.batch_size)
	if def.ew_radius > 0:
		var ew_state := "DEPLOYED" if e.deployed else "packed"
		lines.append("EW Jam: %d cells (%s)" % [Fx.div(def.ew_radius, Fx.ONE), ew_state])
	if e.jammed_ticks > 0:
		lines.append("JAMMED - returning to base")
	if def.carry_capacity > 0:
		if e.passengers.is_empty():
			lines.append("Cargo: empty (0/%d)" % def.carry_capacity)
		else:
			lines.append("Cargo: %s" % e.passengers[0].def.name_for(owner_faction))
	if e.repairing:
		lines.append("Repairing...")
	if not def.weapons.is_empty():
		lines.append("Weapons:")
		for w: WeaponDef in def.weapons:
			var eff_dmg := SimVeterancy.weapon_damage_for(e, w)
			var dmg_text := "%dx%d" % [eff_dmg, w.burst] if w.burst > 1 else "%d" % eff_dmg
			var rng_cells := float(w.weapon_range) / float(Fx.ONE)
			var cycle := SimVeterancy.weapon_cycle_for(e, w)
			var rate := float(w.burst * Rules.TICKS_PER_SECOND) / float(cycle)
			lines.append("- %s" % w.name_for(owner_faction))
			lines.append(
				"  Dmg %s | Pen %d | Rng %.1f | %.1f/s" % [dmg_text, w.penetration, rng_cells, rate]
			)
	if def.description != "":
		lines.append(def.description)
	return "\n".join(lines)


func _refresh_selection(ids: Array[int]) -> void:
	_deploy_btn.visible = false
	_unload_btn.visible = false
	_repair_btn.visible = false
	_sell_btn.visible = false
	if ids.is_empty():
		_info.text = ""
		_info_scroll.visible = false
		return
	_info_scroll.visible = true
	var ews := _selected_ew(ids)
	if not ews.is_empty():
		_deploy_btn.visible = true
		var first_ew := game.sim.get_entity(ews[0])
		var is_dep := first_ew != null and first_ew.deployed
		_deploy_btn.text = "Pack EW (D)" if is_dep else "Deploy EW (D)"
	var transports := _selected_transports(ids)
	if not transports.is_empty():
		_unload_btn.visible = true
		var loaded := false
		for id in transports:
			var tr := game.sim.get_entity(id)
			if tr != null and not tr.passengers.is_empty():
				loaded = true
				break
		_unload_btn.disabled = not loaded
	var first := game.sim.get_entity(ids[0])
	if ids.size() > 1:
		_info.text = "%d selected" % ids.size()
	elif first != null:
		var owner_faction := game.sim.players[first.owner].faction if first.owner >= 0 else ""
		_info.text = format_unit_stats(first, owner_faction)
		if first.is_building() and first.owner == game.local_player and not game.spectating:
			_repair_btn.visible = true
			_repair_btn.disabled = first.hp >= first.def.max_hp
			_repair_btn.text = "Stop (R)" if first.repairing else "Repair (R)"
			_sell_btn.visible = first.def.income_amount <= 0
			_sell_btn.text = "Sell +$%d (X)" % Fx.div(first.def.cost, 2)


func _selected_transports(ids: Array[int]) -> Array[int]:
	var out: Array[int] = []
	if game.spectating:
		return out
	for id in ids:
		var e := game.sim.get_entity(id)
		if e != null and e.owner == game.local_player and e.def.carry_capacity > 0:
			out.append(id)
	return out


func _on_unload_pressed() -> void:
	var transports := _selected_transports(input.selected)
	if not transports.is_empty():
		game.issue(Command.make(Command.Type.UNLOAD, 0, transports))
		input.world.effects.play_sound("click")


func _on_repair_pressed() -> void:
	if input.selected.size() != 1:
		return
	var b := game.sim.get_entity(input.selected[0])
	if b != null and b.is_building() and b.owner == game.local_player:
		game.issue(Command.make(Command.Type.REPAIR, 0, [b.id]))
		input.world.effects.play_sound("click")


func _on_sell_pressed() -> void:
	if input.selected.size() != 1:
		return
	var b := game.sim.get_entity(input.selected[0])
	if b != null and b.is_building() and b.owner == game.local_player:
		game.issue(Command.make(Command.Type.SELL, 0, [b.id]))
		input.world.effects.play_sound("click")


func _update_strike_button(p: PlayerState, pid: String, b: Button) -> void:
	var spec := RulesStrikes.power_def(pid)
	var title := str(spec.get("name", pid))
	var req := str(spec.get("building", ""))
	var ready := SimStrikes.is_ready(game.sim, p.id, pid)
	if int(p.owned.get(req, 0)) <= 0:
		b.text = "%s\nLocked" % title
		b.disabled = true
		b.modulate = Color(0.65, 0.65, 0.65)
		return
	if ready:
		b.text = "%s\nREADY!" % title
		b.disabled = false
		b.modulate = Color(1.0, 0.78, 0.35) if bool(spec["superweapon"]) else Color(0.55, 1.0, 0.65)
		return
	var rem := int(p.power_cooldowns.get(pid, int(spec["cooldown"])))
	var secs := Fx.div(rem + Rules.TICKS_PER_SECOND - 1, Rules.TICKS_PER_SECOND)
	b.text = "%s\n%d:%02d" % [title, Fx.div(secs, 60), secs % 60]
	b.disabled = true
	b.modulate = Color.WHITE


func _on_strike_pressed(pid: String) -> void:
	if SimStrikes.is_ready(game.sim, game.local_player, pid):
		input.begin_strike(pid)
		input.world.effects.play_sound("click")


func _selected_ew(ids: Array[int]) -> Array[int]:
	var out: Array[int] = []
	if game.spectating:
		return out
	for id: int in ids:
		var e := game.sim.get_entity(id)
		if e != null and e.owner == game.local_player and e.def.ew_radius > 0:
			out.append(id)
	return out


func _on_deploy_pressed() -> void:
	var ews := _selected_ew(input.selected)
	if not ews.is_empty():
		game.issue(Command.make(Command.Type.DEPLOY, 0, ews))
		input.world.effects.play_sound("click")


func is_build_panel_visible() -> bool:
	return _build_scroll.visible
