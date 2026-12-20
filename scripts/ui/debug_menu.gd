## F1 debug menu: a slider for every SimTuning number, game speed, and
## cheats for testing. Cheats edit the Sim directly, so they are local-only
## and must never ship in a multiplayer build.
class_name DebugMenu
extends PanelContainer

const CHEAT_CREDITS := 5000

var game: Game
var _rows := VBoxContainer.new()
var _values: Dictionary[String, Label] = {}
var _fog_toggle := CheckButton.new()


## Names of every SimTuning field that has a slider range.
static func tunable_names(tuning: SimTuning) -> Array[String]:
	var out: Array[String] = []
	for prop in tuning.get_property_list():
		var usage: int = prop["usage"]
		var hint: int = prop["hint"]
		if usage & PROPERTY_USAGE_SCRIPT_VARIABLE and hint == PROPERTY_HINT_RANGE:
			out.append(prop["name"])
	return out


static func range_of(resource: Resource, property: String) -> Vector2i:
	for prop in resource.get_property_list():
		if prop["name"] == property and prop["hint"] == PROPERTY_HINT_RANGE:
			var parts := (prop["hint_string"] as String).split(",")
			return Vector2i(int(parts[0]), int(parts[1]))
	return Vector2i(0, 1)


func setup(game_node: Game) -> void:
	game = game_node
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	position = Vector2(12, 140)
	custom_minimum_size = Vector2(320, 0)
	visible = false
	add_child(_rows)
	var title := Label.new()
	title.text = "Debug (F1)"
	title.add_theme_font_size_override("font_size", 20)
	_rows.add_child(title)
	for property in tunable_names(game.tuning):
		_add_slider(property, range_of(game.tuning, property))
	_add_speed_slider()
	_fog_toggle.text = "Fog of war"
	_fog_toggle.focus_mode = Control.FOCUS_NONE
	_fog_toggle.button_pressed = game.fog_enabled
	_fog_toggle.toggled.connect(_on_fog_toggled)
	_rows.add_child(_fog_toggle)
	game.match_started.connect(_sync_fog_toggle)
	_add_button("+%d credits" % CHEAT_CREDITS, give_credits)
	_add_button("Destroy enemy Construction Yard", destroy_enemy_yard)


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key != null and key.pressed and not key.echo and key.keycode == KEY_F1:
		visible = not visible


func give_credits() -> void:
	if game.is_running():
		game.local_state().credits += CHEAT_CREDITS


func destroy_enemy_yard() -> void:
	if not game.is_running():
		return
	for e: Entity in game.sim.entities.values():
		if e.def.id == "construction_yard" and e.owner != game.local_player:
			game.sim.damage(e, e.hp)
		elif e.def.deploys_to != "" and e.owner != game.local_player:
			game.sim.damage(e, e.hp)


func _add_slider(property: String, range_values: Vector2i) -> void:
	var slider := _slider_row(property, range_values.x, range_values.y, 1.0)
	slider.value = float(game.tuning.get(property))
	_values[property].text = str(int(slider.value))
	slider.value_changed.connect(_on_tuning_changed.bind(property))


func _add_speed_slider() -> void:
	var slider := _slider_row("game_speed", 0.25, 4.0, 0.25)
	slider.value = game.speed
	_values["game_speed"].text = "%.2fx" % game.speed
	slider.value_changed.connect(_on_speed_changed)


func _slider_row(key: String, low: float, high: float, step: float) -> HSlider:
	var header := HBoxContainer.new()
	var name_label := Label.new()
	name_label.text = key.capitalize()
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(name_label)
	var value_label := Label.new()
	header.add_child(value_label)
	_rows.add_child(header)
	_values[key] = value_label
	var slider := HSlider.new()
	slider.focus_mode = Control.FOCUS_NONE
	slider.min_value = low
	slider.max_value = high
	slider.step = step
	_rows.add_child(slider)
	return slider


func _add_button(text: String, action: Callable) -> void:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(action)
	_rows.add_child(button)


func _on_tuning_changed(value: float, property: String) -> void:
	game.tuning.set(property, int(value))
	_values[property].text = str(int(value))


func _on_speed_changed(value: float) -> void:
	game.speed = value
	_values["game_speed"].text = "%.2fx" % value


func set_fog_enabled(enabled: bool) -> void:
	game.fog_enabled = enabled
	_fog_toggle.set_pressed_no_signal(enabled)


func _on_fog_toggled(enabled: bool) -> void:
	game.fog_enabled = enabled


func _sync_fog_toggle() -> void:
	_fog_toggle.set_pressed_no_signal(game.fog_enabled)
