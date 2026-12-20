## Manages the top-left tactical notification toast feed for Hud,
## merging identical consecutive toasts into one line with a "(xN)" count.
class_name HudToasts
extends RefCounted

const MESSAGE_SECONDS := 4.5
const MAX_MESSAGES := 5
const DEFAULT_ACCENT := Color(0.32, 0.62, 0.96)

var _log: VBoxContainer
var _last_toast: PanelContainer
var _last_label: Label
var _last_text: String = ""
var _last_count: int = 0
var _last_tween: Tween
var _last_click: Callable = Callable()


func _init(container: VBoxContainer) -> void:
	_log = container


func clear() -> void:
	_reset_last()
	for child: Node in _log.get_children():
		_log.remove_child(child)
		child.queue_free()


## Returns the text of every currently active toast in display order.
func active_texts() -> Array[String]:
	var out: Array[String] = []
	for child: Node in _log.get_children():
		if child.is_queued_for_deletion():
			continue
		if child.get_child_count() > 0 and child.get_child(0) is Label:
			out.append((child.get_child(0) as Label).text)
	return out


## Posts a toast, merging consecutive identical messages with a "(xN)" count.
## Optional `on_click` makes the toast clickable (e.g. to focus camera on production site).
func say(text: String, accent: Color = DEFAULT_ACCENT, on_click: Callable = Callable()) -> void:
	if (
		is_instance_valid(_last_toast)
		and not _last_toast.is_queued_for_deletion()
		and _last_toast.get_parent() == _log
		and is_instance_valid(_last_label)
		and _last_text == text
	):
		_last_count += 1
		_last_label.text = "%s (x%d)" % [text, _last_count]
		_last_toast.modulate.a = 1.0
		if on_click.is_valid():
			_last_click = on_click
			_last_toast.set_meta("on_click", on_click)
		if is_instance_valid(_last_tween):
			_last_tween.kill()
		_last_tween = _start_tween(_last_toast)
		return
	var col := _resolve_color(text, accent)
	var toast := PanelContainer.new()
	toast.mouse_filter = (
		Control.MOUSE_FILTER_STOP if on_click.is_valid() else Control.MOUSE_FILTER_IGNORE
	)
	if on_click.is_valid():
		toast.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		toast.set_meta("on_click", on_click)
		toast.gui_input.connect(_on_toast_input.bind(toast))
	toast.add_theme_stylebox_override(
		"panel", UiTheme.make_accent_card(Color(0.055, 0.075, 0.102, 0.88), col, 3, 10, 5)
	)
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 14)
	label.add_theme_color_override("font_color", UiTheme.COL_TEXT_PRIMARY)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast.add_child(label)
	_log.add_child(toast)
	while _log.get_child_count() > MAX_MESSAGES:
		var oldest := _log.get_child(0)
		if oldest == _last_toast:
			_reset_last()
		_log.remove_child(oldest)
		oldest.queue_free()
	_last_toast = toast
	_last_label = label
	_last_text = text
	_last_count = 1
	_last_click = on_click
	_last_tween = _start_tween(toast)


func _on_toast_input(event: InputEvent, toast: PanelContainer) -> void:
	var mb := event as InputEventMouseButton
	if mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
		var cb: Variant = toast.get_meta("on_click", Callable())
		if cb is Callable and (cb as Callable).is_valid():
			(cb as Callable).call()


func _resolve_color(text: String, accent: Color) -> Color:
	if accent != DEFAULT_ACCENT:
		return accent
	var up := text.to_upper()
	if up.contains("WARNING") or up.contains("LOW POWER") or up.contains("SABOTAGED"):
		return UiTheme.COL_ALERT
	if up.contains("COMPLETE") or up.contains("READY") or up.contains("PROMOTED"):
		return UiTheme.COL_READY
	if up.contains("CAN'T") or up.contains("JAMMED") or up.contains("NO FREE"):
		return UiTheme.COL_POWER_WARN
	return accent


func _start_tween(toast: PanelContainer) -> Tween:
	var tween := toast.create_tween()
	tween.tween_interval(MESSAGE_SECONDS)
	tween.tween_property(toast, "modulate:a", 0.0, 0.45)
	tween.tween_callback(_expire.bind(toast))
	return tween


func _expire(toast: PanelContainer) -> void:
	if toast == _last_toast:
		_reset_last()
	if is_instance_valid(toast):
		toast.queue_free()


func _reset_last() -> void:
	_last_toast = null
	_last_label = null
	_last_text = ""
	_last_count = 0
	_last_tween = null
	_last_click = Callable()


## Returns a short 3x3 compass sector name (NW..SE) for a sim milli-cell position.
static func sector_label(sim_pos: Vector2i, map: MapData) -> String:
	var w := maxi(map.width, 1) if map != null else 96
	var h := maxi(map.height, 1) if map != null else 96
	var cell := Fx.to_cell(sim_pos)
	var col := 0 if cell.x * 3 < w else (2 if cell.x * 3 >= w * 2 else 1)
	var row := 0 if cell.y * 3 < h else (2 if cell.y * 3 >= h * 2 else 1)
	const NAMES: Array[String] = ["NW", "N", "NE", "W", "Center", "E", "SW", "S", "SE"]
	return NAMES[row * 3 + col]
