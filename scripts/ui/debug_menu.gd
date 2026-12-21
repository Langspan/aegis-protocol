## F1 debug menu: a slider for every SimTuning number, game speed, and
## cheats for testing. Cheats edit the Sim directly, so they are local-only
## and must never ship in a multiplayer build.
class_name DebugMenu
extends PanelContainer

const CHEAT_CREDITS := 5000

var game: Game
var _scroll := ScrollContainer.new()
var _rows := VBoxContainer.new()
var _values: Dictionary[String, Label] = {}
var _audio_sliders: Dictionary[StringName, HSlider] = {}
var _fog_toggle := CheckButton.new()
var _unit_voices_toggle := CheckButton.new()
var _graphics_picker := OptionButton.new()
var _tod_picker := OptionButton.new()
var _overlay_toggles: Dictionary[String, CheckButton] = {}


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
	position = Vector2(12, 90)
	custom_minimum_size = Vector2(320, 620)
	visible = false
	_scroll.custom_minimum_size = Vector2(304, 604)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(_scroll)
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_rows)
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
	_add_graphics_controls()
	_add_audio_mixer()
	_add_overlay_toggles()
	visibility_changed.connect(_sync_audio_controls)
	OverlayPolicy.notifier().changed.connect(_sync_overlay_toggles)
	GraphicsSettings.notifier().changed.connect(_sync_graphics_controls)


## Returns the dB volume slider for `bus_name`, or null if none.
func audio_slider(bus_name: StringName) -> HSlider:
	return _audio_sliders.get(bus_name)


## Returns the Unit voices on/off toggle in the F1 mixer.
func unit_voices_toggle() -> CheckButton:
	return _unit_voices_toggle


## Returns the F1 overlay visibility CheckButton for `layer`, or null if unknown.
func overlay_toggle(layer: String) -> CheckButton:
	return _overlay_toggles.get(layer)


## Returns the F1 Graphics preset OptionButton.
func graphics_picker() -> OptionButton:
	return _graphics_picker


## Returns the F1 Time of Day OptionButton.
func time_of_day_picker() -> OptionButton:
	return _tod_picker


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


func _slider_row(
	key: String, low: float, high: float, step: float, value_key: String = ""
) -> HSlider:
	var header := HBoxContainer.new()
	var name_label := Label.new()
	name_label.text = key.capitalize() if value_key == "" else key
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(name_label)
	var value_label := Label.new()
	header.add_child(value_label)
	_rows.add_child(header)
	_values[value_key if value_key != "" else key] = value_label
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


func _add_audio_mixer() -> void:
	var sep := HSeparator.new()
	_rows.add_child(sep)
	var header := Label.new()
	header.text = "Audio Mixer (dB)"
	header.add_theme_font_size_override("font_size", 16)
	_rows.add_child(header)
	_unit_voices_toggle.text = "Unit voices"
	_unit_voices_toggle.focus_mode = Control.FOCUS_NONE
	_unit_voices_toggle.button_pressed = UnitVoice.is_enabled()
	_unit_voices_toggle.toggled.connect(_on_unit_voices_toggled)
	_rows.add_child(_unit_voices_toggle)
	for bus_name: StringName in AudioCatalog.SLIDER_BUSES:
		var key := "audio_%s" % str(bus_name)
		var label := AudioCatalog.bus_display_name(bus_name)
		var slider := _slider_row(
			label, AudioCatalog.MIN_SLIDER_DB, AudioCatalog.MAX_SLIDER_DB, 1.0, key
		)
		var db := AudioCatalog.get_bus_db(bus_name)
		slider.value = db
		_values[key].text = _format_db(db)
		slider.value_changed.connect(_on_bus_db_changed.bind(bus_name, key))
		_audio_sliders[bus_name] = slider


func _on_unit_voices_toggled(enabled: bool) -> void:
	UnitVoice.set_enabled(enabled)


func _sync_audio_controls() -> void:
	if visible:
		_unit_voices_toggle.set_pressed_no_signal(UnitVoice.is_enabled())
		_sync_overlay_toggles()
		_sync_graphics_controls()


func _add_graphics_controls() -> void:
	_rows.add_child(HSeparator.new())
	var header := Label.new()
	header.text = "Graphics"
	header.add_theme_font_size_override("font_size", 16)
	_rows.add_child(header)
	var preset_row := HBoxContainer.new()
	var preset_lbl := Label.new()
	preset_lbl.text = "Preset"
	preset_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preset_row.add_child(preset_lbl)
	_graphics_picker.focus_mode = Control.FOCUS_NONE
	for preset_id: String in GraphicsSettings.ORDER:
		_graphics_picker.add_item(GraphicsSettings.display_name(preset_id))
	_graphics_picker.item_selected.connect(_on_graphics_selected)
	preset_row.add_child(_graphics_picker)
	_rows.add_child(preset_row)
	var tod_row := HBoxContainer.new()
	var tod_lbl := Label.new()
	tod_lbl.text = "Time of day"
	tod_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tod_row.add_child(tod_lbl)
	_tod_picker.focus_mode = Control.FOCUS_NONE
	_tod_picker.add_item("Day")
	_tod_picker.add_item("Late Afternoon")
	_tod_picker.item_selected.connect(_on_tod_selected)
	tod_row.add_child(_tod_picker)
	_rows.add_child(tod_row)
	_sync_graphics_controls()


func _on_graphics_selected(idx: int) -> void:
	if idx >= 0 and idx < GraphicsSettings.ORDER.size():
		GraphicsSettings.set_preset(GraphicsSettings.ORDER[idx], true)


func _on_tod_selected(idx: int) -> void:
	if idx >= 0 and idx < WorldLook.TIMES_OF_DAY.size():
		WorldLook.set_time_of_day(WorldLook.TIMES_OF_DAY[idx])


func _sync_graphics_controls(_preset_id: String = "") -> void:
	var p_idx := GraphicsSettings.ORDER.find(GraphicsSettings.current_preset())
	if p_idx >= 0:
		_graphics_picker.select(p_idx)
	var t_idx := WorldLook.TIMES_OF_DAY.find(WorldLook.current_time_of_day())
	if t_idx >= 0:
		_tod_picker.select(t_idx)


func _add_overlay_toggles() -> void:
	_rows.add_child(HSeparator.new())
	var header := Label.new()
	header.text = "Overlay Visibility"
	header.add_theme_font_size_override("font_size", 16)
	_rows.add_child(header)
	for layer: String in OverlayPolicy.ALL_LAYERS:
		var cb := CheckButton.new()
		cb.text = str(OverlayPolicy.LAYER_LABELS.get(layer, layer))
		cb.focus_mode = Control.FOCUS_NONE
		cb.button_pressed = OverlayPolicy.is_live_layer_enabled(layer)
		cb.toggled.connect(func(on: bool) -> void: OverlayPolicy.set_live_layer(layer, on))
		_rows.add_child(cb)
		_overlay_toggles[layer] = cb


func _sync_overlay_toggles(_rev: int = 0) -> void:
	for layer: String in _overlay_toggles:
		_overlay_toggles[layer].set_pressed_no_signal(OverlayPolicy.is_live_layer_enabled(layer))


func _on_bus_db_changed(db: float, bus_name: StringName, key: String) -> void:
	AudioCatalog.set_bus_db(bus_name, db)
	_values[key].text = _format_db(db)


func _format_db(db: float) -> String:
	if db <= AudioCatalog.MIN_SLIDER_DB + 0.05:
		return "MUTE"
	return "%d dB" % int(roundf(db))
