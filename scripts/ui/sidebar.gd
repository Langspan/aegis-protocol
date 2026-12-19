## Right-hand command bar: credits, power, minimap and build buttons.
## Left-click a button to build (or place a ready structure), right-click
## to cancel.
class_name Sidebar
extends PanelContainer

const WIDTH := 260.0
const REFRESH_SECONDS := 0.2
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
var _info := Label.new()
var _grids: Array[GridContainer] = []
var _buttons: Dictionary[String, Button] = {}
var _refresh := 0.0


func setup(game_node: Game, player_input: PlayerInput, cam: RtsCamera) -> void:
	game = game_node
	input = player_input
	minimap.setup(game, cam)
	game.match_started.connect(_rebuild)
	input.selection_changed.connect(_on_selection_changed)
	set_anchors_preset(Control.PRESET_RIGHT_WIDE)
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
	rows.add_child(minimap)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	rows.add_child(scroll)
	var list := VBoxContainer.new()
	scroll.add_child(list)
	for section: Array in SECTIONS:
		var title := Label.new()
		title.text = str(section[0])
		title.add_theme_color_override("font_color", Color(0.7, 0.8, 0.9))
		list.add_child(title)
		var grid := GridContainer.new()
		grid.columns = 2
		list.add_child(grid)
		_grids.append(grid)
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info.custom_minimum_size.x = WIDTH - 20
	rows.add_child(_info)


func _rebuild() -> void:
	for grid in _grids:
		for child in grid.get_children():
			child.queue_free()
	_buttons.clear()
	if game.spectating:
		return
	var faction := game.local_state().faction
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
	if ids.is_empty():
		_info.text = ""
		return
	var first := game.sim.get_entity(ids[0])
	if ids.size() > 1:
		_info.text = "%d selected" % ids.size()
	elif first != null:
		var owner_name: String = Rules.FACTION_NAMES.get(game.sim.players[first.owner].faction, "")
		_info.text = (
			"%s (%s)\nHP %d / %d\n%s"
			% [
				first.def.name_for(game.sim.players[first.owner].faction),
				owner_name,
				first.hp,
				first.def.max_hp,
				first.def.description
			]
		)
