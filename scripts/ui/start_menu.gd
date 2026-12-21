## Skirmish setup: pick a side, how tough the enemy is, and a map.
class_name StartMenu
extends PanelContainer

signal start_requested(
	faction: String,
	aggression: int,
	map_seed: int,
	spectate: bool,
	personality: String,
	biome: String,
	difficulty: String,
	map_id: String
)
signal new_campaign_requested
signal continue_campaign_requested

const CREDIT_LINE := (
	"3D models by vinish.dev (vinish.dev/free-3d-models), CC BY 4.0. "
	+ "Missile by Jarlan Perez (CC BY 3.0). "
	+ "Sounds: Kenney, OpenGameArt (CC0). Voices: Kenney, Piper (CC0/PD). "
	+ "Textures and skies: ambientCG, Poly Haven (CC0). "
	+ "Full list: assets/CREDITS.txt"
)
const DIFFICULTY := [
	["Easy", 2, AiDifficulty.EASY],
	["Normal", 5, AiDifficulty.NORMAL],
	["Hard", 9, AiDifficulty.HARD],
]
const BIOMES := [["Desert", "desert"], ["Temperate (Eastern Europe)", "temperate"]]

var _faction := OptionButton.new()
var _difficulty := OptionButton.new()
var _personality := OptionButton.new()
var _biome := OptionButton.new()
var _map := OptionButton.new()
var _graphics := OptionButton.new()
var _seed := SpinBox.new()
var _spectate := CheckBox.new()
var _unit_voices := CheckBox.new()
var _new_campaign := Button.new()
var _continue_campaign := Button.new()


func _ready() -> void:
	custom_minimum_size = Vector2(520, 0)
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BOTH
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 10)
	add_child(rows)
	var title := Label.new()
	title.text = "AEGIS PROTOCOL"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 40)
	rows.add_child(title)
	var tagline := Label.new()
	tagline.text = "Build a base. Pump oil. Win with combined arms."
	tagline.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rows.add_child(tagline)
	for faction in Rules.FACTIONS:
		_faction.add_item(Rules.FACTION_NAMES[faction])
	_row(rows, "Your side", _faction)
	for d: Array in DIFFICULTY:
		_difficulty.add_item(str(d[0]))
	_difficulty.selected = 1
	_row(rows, "Difficulty", _difficulty)
	for style: String in AiPersonality.MENU_OPTIONS:
		_personality.add_item(AiPersonality.display_name(style))
	_personality.selected = 0
	_row(rows, "AI style", _personality)
	for b_entry: Array in BIOMES:
		_biome.add_item(str(b_entry[0]))
	_biome.selected = 0
	_row(rows, "Biome", _biome)
	for m_entry: Array in MapData.MENU_MAPS:
		_map.add_item(str(m_entry[1]))
	_map.selected = 0
	_row(rows, "Map", _map)
	for preset_id: String in GraphicsSettings.ORDER:
		_graphics.add_item(GraphicsSettings.display_name(preset_id))
	_sync_graphics_picker()
	_graphics.item_selected.connect(_on_graphics_selected)
	GraphicsSettings.notifier().changed.connect(_on_graphics_changed)
	_row(rows, "Graphics", _graphics)
	_seed.min_value = 1
	_seed.max_value = 9999
	_seed.value = 7
	_row(rows, "Map number", _seed)
	var opts_row := HBoxContainer.new()
	opts_row.add_theme_constant_override("separation", 18)
	_spectate.text = "Watch AI vs AI"
	opts_row.add_child(_spectate)
	_unit_voices.text = "Unit voices"
	_unit_voices.button_pressed = UnitVoice.is_enabled()
	_unit_voices.toggled.connect(func(on: bool) -> void: UnitVoice.set_enabled(on))
	opts_row.add_child(_unit_voices)
	rows.add_child(opts_row)
	var start := Button.new()
	start.text = "Start skirmish"
	start.add_theme_font_size_override("font_size", 24)
	start.pressed.connect(_on_start)
	rows.add_child(start)
	var camp_row := HBoxContainer.new()
	camp_row.add_theme_constant_override("separation", 8)
	_new_campaign.text = "New campaign"
	_new_campaign.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_new_campaign.add_theme_font_size_override("font_size", 18)
	_new_campaign.pressed.connect(func() -> void: new_campaign_requested.emit())
	camp_row.add_child(_new_campaign)
	_continue_campaign.text = "Continue campaign"
	_continue_campaign.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_continue_campaign.add_theme_font_size_override("font_size", 18)
	_continue_campaign.pressed.connect(func() -> void: continue_campaign_requested.emit())
	camp_row.add_child(_continue_campaign)
	rows.add_child(camp_row)
	refresh_campaign_buttons()
	visibility_changed.connect(refresh_campaign_buttons)
	var credits := Label.new()
	credits.text = CREDIT_LINE
	credits.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	credits.add_theme_font_size_override("font_size", 11)
	credits.modulate = Color(1, 1, 1, 0.6)
	rows.add_child(credits)
	set_anchors_and_offsets_preset.call_deferred(Control.PRESET_CENTER)


func _row(rows: VBoxContainer, text: String, control: Control) -> void:
	var row := HBoxContainer.new()
	var label := Label.new()
	label.text = text
	label.custom_minimum_size.x = 140
	row.add_child(label)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(control)
	rows.add_child(row)


## Selects a faction in the picker by id ("usa", "russia", "iran").
func select_faction(faction_id: String) -> void:
	for i: int in Rules.FACTIONS.size():
		if Rules.FACTIONS[i] == faction_id:
			_faction.selected = i
			return


## Currently selected faction id ("usa", "russia", "iran").
func selected_faction() -> String:
	return Rules.FACTIONS[_faction.selected]


## Currently selected AI difficulty id ("easy", "normal", "hard").
func selected_difficulty() -> String:
	return str(DIFFICULTY[_difficulty.selected][2])


## Currently selected AI personality id ("auto", "rush", "boom", "tech", "turtle").
func selected_personality() -> String:
	return AiPersonality.MENU_OPTIONS[_personality.selected]


## Currently selected map biome id ("desert" or "temperate").
func selected_biome() -> String:
	return str(BIOMES[_biome.selected][1])


## Currently selected map id ("random", "crossroads", "ridge_line").
func selected_map() -> String:
	return str(MapData.MENU_MAPS[_map.selected][0])


## Selects a map in the picker by id ("random", "crossroads", "ridge_line").
func select_map(map_id: String) -> void:
	for i: int in MapData.MENU_MAPS.size():
		if str(MapData.MENU_MAPS[i][0]) == map_id:
			_map.selected = i
			return


## Returns the StartMenu Unit voices toggle checkbox.
func unit_voices_toggle() -> CheckBox:
	return _unit_voices


## Returns the StartMenu Graphics preset OptionButton.
func graphics_picker() -> OptionButton:
	return _graphics


## Selects a graphics preset in the StartMenu picker and applies/saves it.
func select_graphics_preset(preset_id: String) -> void:
	GraphicsSettings.set_preset(preset_id, true)
	_sync_graphics_picker()


## Updates Continue Campaign button enabled state from SaveStore.
func refresh_campaign_buttons() -> void:
	_continue_campaign.disabled = not CampaignSerializer.has_saved_campaign()
	_unit_voices.set_pressed_no_signal(UnitVoice.is_enabled())
	_sync_graphics_picker()


func _on_graphics_selected(idx: int) -> void:
	if idx >= 0 and idx < GraphicsSettings.ORDER.size():
		GraphicsSettings.set_preset(GraphicsSettings.ORDER[idx], true)


func _on_graphics_changed(_preset_id: String) -> void:
	_sync_graphics_picker()


func _sync_graphics_picker() -> void:
	var idx := GraphicsSettings.ORDER.find(GraphicsSettings.current_preset())
	if idx >= 0:
		_graphics.select(idx)


func _on_start() -> void:
	var faction := Rules.FACTIONS[_faction.selected]
	var aggression: int = DIFFICULTY[_difficulty.selected][1]
	start_requested.emit(
		faction,
		aggression,
		int(_seed.value),
		_spectate.button_pressed,
		selected_personality(),
		selected_biome(),
		selected_difficulty(),
		selected_map()
	)
