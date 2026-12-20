## Pure camera motion, near-plane, safe-height smoothing, bridge-aware ground picking,
## and player camera preference helpers shared by RtsCamera and SpectatorCamera.
class_name CameraMotion
extends RefCounted

const NEAR_CLOSE := 0.24
const NEAR_STRATEGIC := 0.65
const NEAR_OVERVIEW := 0.90
const PAN_SCALE_MIN := 0.28
const PAN_SCALE_MAX := 1.85
const PAN_ACCEL := 26.0
const PAN_DECEL := 32.0
const LIFT_UP_DAMP := 20.0
const LIFT_DOWN_DAMP := 7.5
const MAX_STEP_DT := 0.05
const TREE_FADE_MIN := 1.6
const TREE_FADE_MAX := 4.8

static var shake_enabled := true
static var reduced_motion := false
static var pan_sensitivity := 1.0


## Resets camera motion preferences to defaults (used in tests).
static func reset_preferences() -> void:
	shake_enabled = true
	reduced_motion = false
	pan_sensitivity = 1.0


## Distance-adaptive camera near plane: prevents close-up clipping and boosts far depth precision.
static func near_plane_for_zoom(zoom_m: float) -> float:
	var z := clampf(zoom_m, RtsCamera.MIN_ZOOM, RtsCamera.MAX_ZOOM)
	if z <= RtsCamera.DEFAULT_ZOOM:
		var bt := Presentation.compute_t(z)
		return lerpf(NEAR_CLOSE, NEAR_STRATEGIC, bt)
	return lerpf(
		NEAR_STRATEGIC, NEAR_OVERVIEW, smoothstep(RtsCamera.DEFAULT_ZOOM, RtsCamera.MAX_ZOOM, z)
	)


## Clamps per-frame camera delta so frame hitches never cause pan jumps or zoom overshoot.
static func safe_dt(delta: float) -> float:
	return clampf(delta, 0.0, MAX_STEP_DT)


## Zoom-proportional pan speed multiplier clamped to Game Bible bounds [0.28x, 1.85x].
static func pan_speed_scale(zoom_m: float) -> float:
	return clampf(zoom_m / RtsCamera.DEFAULT_ZOOM, PAN_SCALE_MIN, PAN_SCALE_MAX) * pan_sensitivity


## Steps 2D RTS pan velocity with instant reversal (zero overshoot) and crisp stop damping.
static func step_pan_velocity(
	vel: Vector2, input_dir: Vector2, max_speed: float, delta: float
) -> Vector2:
	var dt := safe_dt(delta)
	if input_dir == Vector2.ZERO:
		if reduced_motion or vel.length_squared() < 0.04:
			return Vector2.ZERO
		return vel.lerp(Vector2.ZERO, 1.0 - exp(-dt * PAN_DECEL))
	var dir := input_dir.limit_length(1.0)
	var target := dir * max_speed
	if reduced_motion:
		return target
	var cur := vel
	# WHY: zero velocity opposing a reversal so rapid back-and-forth pans never overshoot.
	if cur.x * target.x < 0.0:
		cur.x = 0.0
	if cur.y * target.y < 0.0:
		cur.y = 0.0
	return cur.lerp(target, 1.0 - exp(-dt * PAN_ACCEL))


## Logarithmic zoom smoothing: uniform angular speed across 4-80 m with zero snap.
static func step_log_zoom(cur_zoom: float, target_zoom: float, damp: float, delta: float) -> float:
	var cur := clampf(cur_zoom, RtsCamera.MIN_ZOOM, RtsCamera.MAX_ZOOM)
	var tgt := clampf(target_zoom, RtsCamera.MIN_ZOOM, RtsCamera.MAX_ZOOM)
	if absf(tgt - cur) <= 0.004:
		return tgt
	var dt := safe_dt(delta)
	var k := 1.0 - exp(-dt * damp)
	if reduced_motion:
		k = clampf(k * 1.45, 0.0, 1.0)
	return clampf(exp(lerpf(log(cur), log(tgt), k)), RtsCamera.MIN_ZOOM, RtsCamera.MAX_ZOOM)


## Smooths camera obstacle-clearance height lift: fast upward attack, gentle downward release.
static func step_safe_lift(
	cur_lift: float, target_lift: float, delta: float, immediate: bool
) -> float:
	var tgt := maxf(target_lift, 0.0)
	if immediate or delta <= 0.0:
		return tgt
	var dt := safe_dt(delta)
	var rate := LIFT_UP_DAMP if tgt > cur_lift else LIFT_DOWN_DAMP
	var next := lerpf(cur_lift, tgt, 1.0 - exp(-dt * rate))
	return tgt if absf(next - tgt) < 0.002 else next


## Applies bounded trauma camera shake offset to `camera` (respects shake/reduced-motion prefs).
static func apply_shake(
	camera: Camera3D, trauma: float, phase: float, max_off: float, max_roll: float
) -> void:
	if not shake_enabled or reduced_motion or trauma <= 0.0:
		return
	var m := trauma * trauma
	var ox := sin(phase * 1.13) * cos(phase * 0.47) * max_off * m
	var oy := cos(phase * 1.37) * sin(phase * 0.61) * max_off * m
	camera.position += Vector3(ox, oy, 0.0)
	camera.rotation.z += sin(phase * 0.91) * max_roll * m


## Projects a screen point onto the active ground or bridge deck plane with map-bounds safety.
static func ground_point(camera: Camera3D, screen: Vector2, game: Game, bounds: Rect2) -> Vector3:
	if camera == null:
		return Vector3.ZERO
	var orig := camera.project_ray_origin(screen)
	var dir := camera.project_ray_normal(screen)
	# WHY: test elevated bridge deck plane first so clicking armor/infantry on bridges is exact.
	if game != null and game.sim != null and game.sim.map != null:
		var bridge_hit: Variant = Plane(Vector3.UP, BridgeView.DECK_TOP_Y).intersects_ray(orig, dir)
		if bridge_hit is Vector3:
			var bp := bridge_hit as Vector3
			if game.sim.map.is_bridge(WorldSpace.to_cell(bp)):
				return bp
	var hit: Variant = Plane(Vector3.UP, 0.0).intersects_ray(orig, dir)
	if hit is Vector3:
		var p := hit as Vector3
		var max_pad := 48.0
		return Vector3(
			clampf(p.x, bounds.position.x - max_pad, bounds.end.x + max_pad),
			0.0,
			clampf(p.z, bounds.position.y - max_pad, bounds.end.y + max_pad)
		)
	var fallback := orig + dir * 40.0
	return Vector3(
		clampf(fallback.x, bounds.position.x, bounds.end.x),
		0.0,
		clampf(fallback.z, bounds.position.y, bounds.end.y)
	)
