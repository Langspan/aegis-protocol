## Skirmish setup: pick a side, how tough the enemy is, and a map.
class_name StartMenu
extends PanelContainer

signal start_requested(faction: String, aggression: int, map_seed: int, spectate: bool)

const CREDIT_LINE := (
	"3D models by vinish.dev (vinish.dev/free-3d-models), CC BY 4.0. "
	+ "Missile by Jarlan Perez (CC BY 3.0). "
	+ "Sounds: Kenney, OpenGameArt (CC0). Textures and skies: ambientCG, Poly Haven (CC0). "
	+ "Full list: assets/CREDITS.txt"
)
const DIFFICULTY := [["Easy", 2], ["Normal", 5], ["Hard", 9]]

var _faction := OptionButton.new()
var _difficulty := OptionButton.new()
var _seed := SpinBox.new()
var _spectate := CheckBox.new()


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
	_row(rows, "Enemy AI", _difficulty)
	_seed.min_value = 1
	_seed.max_value = 9999
	_seed.value = 7
	_row(rows, "Map number", _seed)
	_spectate.text = "Watch AI vs AI"
	rows.add_child(_spectate)
	var start := Button.new()
	start.text = "Start skirmish"
	start.add_theme_font_size_override("font_size", 24)
	start.pressed.connect(_on_start)
	rows.add_child(start)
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


func _on_start() -> void:
	var faction := Rules.FACTIONS[_faction.selected]
	var aggression: int = DIFFICULTY[_difficulty.selected][1]
	start_requested.emit(faction, aggression, int(_seed.value), _spectate.button_pressed)
