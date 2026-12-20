## Dual-scale presentation blend driven by camera distance (Game Bible: "Camera bands").
## Normalized zoom_t = clamp((zoom - 4) / (40 - 4), 0, 1) drives all distance blends:
## 0 = 4 m close spectator, 1 = 40 m strategic (>40 m stays 1 with overview extras).
## Read by shaders, entity scaling, ground rings, tactical UI, lighting and VFX.
class_name Presentation
extends RefCounted

const MIN_ZOOM := 4.0
const CLOSE_ZOOM := 14.0
const STRATEGIC_ZOOM := 40.0
const OVERVIEW_ZOOM := 80.0
const EPSILON := 0.0005

## Tunable zoom_t thresholds (0 = 4 m close spectator, 1 = 40 m strategic).
const BLEND_START_ZT := (CLOSE_ZOOM - MIN_ZOOM) / (STRATEGIC_ZOOM - MIN_ZOOM)
const BLEND_END_ZT := 1.0
const UI_FADE_START := 0.14
const UI_FADE_END := 0.55
const NAMEPLATE_PIP_ZT := 0.08
const ORDER_LINE_FADE_START := 0.18
const ORDER_LINE_FADE_END := 0.50
const SECTOR_BORDER_FADE_START := 0.22
const SECTOR_BORDER_FADE_END := 0.62
const RANGE_CIRCLE_FADE_START := 0.20
const RANGE_CIRCLE_FADE_END := 0.56
const MICRO_VFX_CUTOFF_ZT := 0.62
const TRACER_WIDTH_CLOSE := 1.0
const TRACER_WIDTH_STRATEGIC := 1.55
const RING_ALPHA_CLOSE := 0.0
const RING_ALPHA_STRATEGIC := 0.46
const SELECTION_ALPHA_CLOSE := 0.0
const SELECTION_ALPHA_STRATEGIC := 0.68
const UNIT_SCALE_STRATEGIC := 1.35
const UNIT_SCALE_OVERVIEW := 1.45
const INFANTRY_SCALE_STRATEGIC := 1.55
const INFANTRY_SCALE_OVERVIEW := 1.65
const HUD_CLOSE_ALPHA := 0.76
const HUD_STRATEGIC_ALPHA := 1.0


class Notifier:
	extends RefCounted
	signal changed(blend_t: float, zoom_m: float)


static var _zoom: float = RtsCamera.DEFAULT_ZOOM
static var _zoom_t: float = 1.0
static var _t: float = 1.0
static var _notifier: Notifier


## Returns the shared signal notifier emitted whenever zoom or blend t changes.
static func notifier() -> Notifier:
	if _notifier == null:
		_notifier = Notifier.new()
	return _notifier


## Resets presentation state to the default strategic camera (used in tests).
static func reset() -> void:
	_zoom = RtsCamera.DEFAULT_ZOOM
	_zoom_t = compute_zoom_t(_zoom)
	_t = compute_t(_zoom)


## Normalized camera distance in [0, 1]: 0 at <= 4 m close spectator, 1 at >= 40 m strategic.
static func compute_zoom_t(zoom_m: float) -> float:
	return clampf((zoom_m - MIN_ZOOM) / (STRATEGIC_ZOOM - MIN_ZOOM), 0.0, 1.0)


## Presentation blend t expressed through zoom_t: 0 up to 14 m, smoothstep to 1 at 40 m.
static func compute_t(zoom_m: float) -> float:
	return smoothstep(BLEND_START_ZT, BLEND_END_ZT, compute_zoom_t(zoom_m))


## Pure unit visual scale: 1.0 close (<=14 m), 1.35x strategic (1.55x infantry), 1.45x overview.
static func compute_unit_scale(zoom_m: float, is_infantry := false) -> float:
	var strat := INFANTRY_SCALE_STRATEGIC if is_infantry else UNIT_SCALE_STRATEGIC
	var over := INFANTRY_SCALE_OVERVIEW if is_infantry else UNIT_SCALE_OVERVIEW
	if zoom_m <= STRATEGIC_ZOOM:
		return lerpf(1.0, strat, compute_t(zoom_m))
	return lerpf(strat, over, smoothstep(STRATEGIC_ZOOM, OVERVIEW_ZOOM, zoom_m))


## Updates the active camera distance and recomputes zoom_t & blend t, notifying listeners.
static func update_from_zoom(zoom_m: float) -> void:
	var clamped := maxf(zoom_m, 1.0)
	var next_zt := compute_zoom_t(clamped)
	var next_t := compute_t(clamped)
	if (
		absf(clamped - _zoom) <= EPSILON
		and absf(next_zt - _zoom_t) <= EPSILON
		and absf(next_t - _t) <= EPSILON
	):
		return
	_zoom = clamped
	_zoom_t = next_zt
	_t = next_t
	if _notifier != null:
		_notifier.changed.emit(_t, _zoom)


## Current camera distance in metres.
static func zoom() -> float:
	return _zoom


## Current normalized camera blend zoom_t in [0, 1] (0 = 4 m close, 1 = 40 m+ strategic).
static func zoom_t() -> float:
	return _zoom_t


## Current presentation blend t in [0, 1].
static func blend_t() -> float:
	return _t


## Unit size boost for the current camera distance (1.0 close, 1.35 strategic, 1.45 overview).
static func unit_scale(is_infantry := false) -> float:
	return compute_unit_scale(_zoom, is_infantry)


## Team-color paint strength on models: none close up (t=0), clean panels at strategic zoom.
static func team_color_strength() -> float:
	var overview := smoothstep(STRATEGIC_ZOOM, OVERVIEW_ZOOM, _zoom)
	return lerpf(0.0, 0.90, _t) + overview * 0.10


## Generic smoothstep UI fade driven by zoom_t (used for rings, order lines, sectors, ranges).
static func fade(start_zt: float, end_zt: float, zt: float = -1.0) -> float:
	var z := _zoom_t if zt < 0.0 else clampf(zt, 0.0, 1.0)
	return smoothstep(start_zt, end_zt, z)


## Ground ring opacity: fades out near close spectator, crisp subtle ring at strategic zoom.
static func ring_opacity(zt: float = -1.0) -> float:
	return lerpf(RING_ALPHA_CLOSE, RING_ALPHA_STRATEGIC, fade(UI_FADE_START, UI_FADE_END, zt))


## Tactical nameplate opacity in [0, 1]: 0 at 4 m close spectator, 1 at strategic zoom.
static func tactical_ui_alpha(zt: float = -1.0) -> float:
	return fade(UI_FADE_START, UI_FADE_END, zt)


## Micro-VFX weight (sparks, faint infantry weapon smoke, close muzzle lights): 1 at 4 m, 0 at 40 m.
static func micro_vfx_weight(zt: float = -1.0) -> float:
	return 1.0 - fade(0.0, MICRO_VFX_CUTOFF_ZT, zt)


## Tracer width multiplier: realistic 1.0x at 4 m close spectator, 1.55x at 40 m strategic.
static func tracer_width_scale(zt: float = -1.0) -> float:
	var z := _zoom_t if zt < 0.0 else clampf(zt, 0.0, 1.0)
	return lerpf(TRACER_WIDTH_CLOSE, TRACER_WIDTH_STRATEGIC, z)


## Smoke opacity multiplier: full close up (1.0), thin at strategic (0.38) and overview (0.28).
static func vfx_smoke_opacity() -> float:
	var overview := smoothstep(STRATEGIC_ZOOM, OVERVIEW_ZOOM, _zoom)
	return lerpf(1.0, 0.38, _t) - overview * 0.10


## VFX particle density/scale factor: full close up (1.0), restrained at strategic zoom (0.58).
static func vfx_density() -> float:
	return lerpf(1.0, 0.58, _t)


## Ambient ground dust haze opacity: visible close up (0.24), barely visible at strategic (0.05).
static func dust_opacity() -> float:
	return lerpf(0.24, 0.05, _t)
