## Single shared overlay visibility policy used by both the live HUD and capture tools.
## Keeps ordinary play driven by player toggles while letting capture apply a temporary
## mode/fade override without touching selection, commands, AI, or simulation state.
class_name OverlayPolicy
extends RefCounted

enum Mode { LIVE, COMMANDER_CAPTURE, CINEMATIC_CAPTURE }

const LAYER_SCREEN_WIDGETS := "screen_widgets"
const LAYER_WORLD_LABELS := "world_labels"
const LAYER_ORDER_LINES := "order_lines"
const LAYER_SELECTION_RINGS := "selection_rings"
const LAYER_RANGE_RINGS := "range_rings"
const LAYER_THREAT_RINGS := "threat_rings"

const ALL_LAYERS: Array[String] = [
	LAYER_SCREEN_WIDGETS,
	LAYER_WORLD_LABELS,
	LAYER_ORDER_LINES,
	LAYER_SELECTION_RINGS,
	LAYER_RANGE_RINGS,
	LAYER_THREAT_RINGS,
]

const LAYER_LABELS := {
	LAYER_SCREEN_WIDGETS: "Screen widgets (sidebar & panels)",
	LAYER_WORLD_LABELS: "World labels & status bars",
	LAYER_ORDER_LINES: "Path, order & target lines",
	LAYER_SELECTION_RINGS: "Selection & team ground rings",
	LAYER_RANGE_RINGS: "Range circles & sector borders",
	LAYER_THREAT_RINGS: "Strike reticles & EW dome",
}


class Notifier:
	extends RefCounted
	signal changed(revision: int)


static var _notifier: Notifier
static var _revision := 0
static var _live_flags: Dictionary[String, bool] = _default_flags()
static var _capture_active := false
static var _capture_mode := Mode.LIVE
static var _capture_flags: Dictionary[String, bool] = _default_flags()
static var _capture_fade := 1.0


static func _default_flags() -> Dictionary[String, bool]:
	return {
		LAYER_SCREEN_WIDGETS: true,
		LAYER_WORLD_LABELS: true,
		LAYER_ORDER_LINES: true,
		LAYER_SELECTION_RINGS: true,
		LAYER_RANGE_RINGS: true,
		LAYER_THREAT_RINGS: true,
	}


## Shared signal notifier emitted whenever any layer toggle, mode, or capture fade changes.
static func notifier() -> Notifier:
	if _notifier == null:
		_notifier = Notifier.new()
	return _notifier


## Monotonic counter incremented on every policy mutation (used by views to sync immediately).
static func revision() -> int:
	return _revision


## Resets live player toggles and clears any capture override (used in tests and match start).
static func reset() -> void:
	_live_flags = _default_flags()
	_capture_active = false
	_capture_mode = Mode.LIVE
	_capture_flags = _default_flags()
	_capture_fade = 1.0
	_bump()


## True when a temporary capture override is active (always false during ordinary play).
static func is_override_active() -> bool:
	return _capture_active


## Active presentation mode (LIVE in ordinary play, COMMANDER/CINEMATIC during capture).
static func active_mode() -> Mode:
	return _capture_mode if _capture_active else Mode.LIVE


## True when capture is in commander mode (selected group + active order/target emphasis).
static func is_commander_capture() -> bool:
	return _capture_active and _capture_mode == Mode.COMMANDER_CAPTURE


## Sets one player-controlled overlay layer toggle for live play.
static func set_live_layer(layer: String, enabled: bool) -> void:
	if not _live_flags.has(layer):
		return
	if _live_flags[layer] == enabled:
		return
	_live_flags[layer] = enabled
	_bump()


## Returns the player's own live preference for `layer` regardless of any capture override.
static func is_live_layer_enabled(layer: String) -> bool:
	return bool(_live_flags.get(layer, true))


## Applies a temporary capture presentation policy across all HUD and 3D overlay renderers.
static func set_capture_mode(mode: Mode, show_widgets := false, fade := 1.0) -> void:
	if mode == Mode.LIVE:
		clear_override()
		return
	_capture_active = true
	_capture_mode = mode
	if mode == Mode.CINEMATIC_CAPTURE:
		_capture_flags = {
			LAYER_SCREEN_WIDGETS: false,
			LAYER_WORLD_LABELS: false,
			LAYER_ORDER_LINES: false,
			LAYER_SELECTION_RINGS: false,
			LAYER_RANGE_RINGS: false,
			LAYER_THREAT_RINGS: false,
		}
		_capture_fade = 0.0
	else:
		_capture_flags = {
			LAYER_SCREEN_WIDGETS: show_widgets,
			LAYER_WORLD_LABELS: true,
			LAYER_ORDER_LINES: true,
			LAYER_SELECTION_RINGS: true,
			LAYER_RANGE_RINGS: true,
			LAYER_THREAT_RINGS: true,
		}
		_capture_fade = clampf(fade, 0.0, 1.0)
	_bump()


## Updates continuous capture overlay fade in [0.0, 1.0] without altering live preferences.
static func set_capture_fade(fade: float) -> void:
	if not _capture_active:
		return
	var next := clampf(fade, 0.0, 1.0)
	if absf(next - _capture_fade) <= 0.0005:
		return
	_capture_fade = next
	_bump()


## Exits capture override and immediately restores the player's authoritative live toggles.
static func clear_override() -> void:
	if not _capture_active and _capture_mode == Mode.LIVE and is_equal_approx(_capture_fade, 1.0):
		return
	_capture_active = false
	_capture_mode = Mode.LIVE
	_capture_fade = 1.0
	_bump()


## Effective enabled state for `layer` under the active live or capture policy.
static func is_enabled(layer: String) -> bool:
	if _capture_active:
		return bool(_capture_flags.get(layer, false)) and _capture_fade > 0.005
	return bool(_live_flags.get(layer, true))


## Effective opacity multiplier in [0.0, 1.0] for `layer` under the active policy.
static func layer_alpha(layer: String) -> float:
	if _capture_active:
		return _capture_fade if bool(_capture_flags.get(layer, false)) else 0.0
	return 1.0 if bool(_live_flags.get(layer, true)) else 0.0


static func world_labels_alpha() -> float:
	return layer_alpha(LAYER_WORLD_LABELS)


static func order_lines_alpha() -> float:
	return layer_alpha(LAYER_ORDER_LINES)


static func selection_rings_alpha() -> float:
	return layer_alpha(LAYER_SELECTION_RINGS)


static func range_rings_alpha() -> float:
	return layer_alpha(LAYER_RANGE_RINGS)


static func threat_rings_alpha() -> float:
	return layer_alpha(LAYER_THREAT_RINGS)


## Syncs a 2D screen widget's visibility and fade to OverlayPolicy while a match is running.
static func sync_screen_widget(node: CanvasItem, match_active: bool, base_alpha := 1.0) -> void:
	if node == null:
		return
	if not match_active:
		node.visible = false
		return
	var a := layer_alpha(LAYER_SCREEN_WIDGETS)
	node.visible = a > 0.005
	node.modulate.a = base_alpha * a


static func _bump() -> void:
	_revision += 1
	if _notifier != null:
		_notifier.changed.emit(_revision)
