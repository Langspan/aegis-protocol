## Dual-scale RTS camera with zoom-driven pitch bands (4-80 m), match-start MCV fly-in,
## low-angle cinematic follow (C), and a free spectator camera (V) with pause and slow motion.
class_name RtsCamera
extends Node3D

enum Mode { RTS, FLY_IN, CINEMATIC, SPECTATOR }

const EDGE_MARGIN := 12.0
const PITCH_DEG := -55.0
const RTS_FOV := 45.0
const FLY_IN_FOV := 38.0
const CINE_FOV := 36.0
const FLY_IN_DURATION := 3.5
## WHY: default 40 m / -55 deg RTS view per Game Bible ("Readability, scale and camera").
const DEFAULT_ZOOM := 40.0
const MIN_ZOOM := 4.0
const MAX_ZOOM := 80.0
const ZOOM_STEP := 1.12
const ZOOM_DAMP := 12.0
const YAW_DAMP := 10.0
const MAX_RTS_YAW_DEG := 35.0
const MIN_CAM_HEIGHT := 1.15
const CLOSE_LOOK_HEIGHT := 0.95
const SHAKE_RADIUS := 60.0
const SHAKE_DECAY := 2.2
const SHAKE_MAX_OFFSET := 0.85
const SHAKE_MAX_ROLL := 0.02
const CINE_DAMP := 4.5
const CINE_MIN_DIST_MUL := 0.65
const CINE_MAX_DIST_MUL := 1.85
const SPEC_SLOW_MO := SpectatorCamera.SLOW_MO
@export var pan_speed := 40.0
@export var edge_scroll := true
var zoom := DEFAULT_ZOOM:
	set(value):
		zoom = clampf(value, MIN_ZOOM, MAX_ZOOM)
		if not _smoothing_zoom:
			_target_zoom = zoom
		if is_inside_tree() and _mode == Mode.RTS:
			_apply_zoom()
var bounds := Rect2(0, 0, 128, 128)
var camera := Camera3D.new()
var spectator := SpectatorCamera.new()
var yaw_deg := 0.0
var _game: Game
var _mode := Mode.RTS
var _target_zoom := DEFAULT_ZOOM
var _smoothing_zoom := false
var _target_yaw_deg := 0.0
var _dragging := false
var _yaw_dragging := false
var _shake_trauma := 0.0
var _shake_phase := 0.0
var _fly_elapsed := 0.0
var _fly_duration := FLY_IN_DURATION
var _fly: Dictionary = {}
var _follow_ids: Array[int] = []
var _cine_pos := Vector3.ZERO
var _cine_look := Vector3.ZERO
var _cine_time := 0.0
var _cine_dist_mul := 1.0
var _cine_orbit := 0.0
var _cine_dof: CameraAttributesPractical
var _mouse_pos := Vector2(-1.0, -1.0)
var _pan_vel := Vector2.ZERO
var _safe_lift_y := 0.0


func _ready() -> void:
	camera.fov = RTS_FOV
	camera.near = CameraMotion.near_plane_for_zoom(zoom)
	camera.far = 400.0
	add_child(camera)
	_apply_zoom(0.0, true)


static func pitch_deg_for_zoom(zoom_m: float) -> float:
	return SpectatorCamera.pitch_deg_for_zoom(zoom_m)


func set_zoom(zoom_m: float, immediate := true) -> void:
	_target_zoom = clampf(zoom_m, MIN_ZOOM, MAX_ZOOM)
	if immediate:
		zoom = _target_zoom


func set_yaw_deg(deg: float, immediate := false) -> void:
	_target_yaw_deg = clampf(deg, -MAX_RTS_YAW_DEG, MAX_RTS_YAW_DEG)
	if immediate:
		yaw_deg = _target_yaw_deg
		if is_inside_tree() and _mode == Mode.RTS:
			_apply_zoom()


func bind(game_node: Game) -> void:
	_game = game_node


func game_ref() -> Game:
	return _game


func set_follow_ids(ids: Array[int]) -> void:
	_follow_ids = ids.duplicate()


func is_flying_in() -> bool:
	return _mode == Mode.FLY_IN


func is_cinematic() -> bool:
	return _mode == Mode.CINEMATIC


func is_spectator() -> bool:
	return _mode == Mode.SPECTATOR


func focus(world: Vector3) -> void:
	_return_to_rts()
	_pan_vel = Vector2.ZERO
	position = Vector3(world.x, 0.0, world.z)
	_clamp()
	_apply_zoom(0.0, true)


func start_fly_in(mcv_world: Vector3, end_focus: Vector3, duration := FLY_IN_DURATION) -> void:
	_return_to_rts()
	_fly = SpectatorCamera.fly_in_poses(mcv_world, end_focus, bounds, zoom)
	_fly_elapsed = 0.0
	_fly_duration = maxf(duration, 0.1)
	_mode = Mode.FLY_IN
	_apply_fly_in(0.0)


func cancel_fly_in() -> void:
	if _mode != Mode.FLY_IN:
		return
	_exit_to_rts(_fly.get("end_pivot", position) as Vector3)


func toggle_cinematic() -> bool:
	set_cinematic(_mode != Mode.CINEMATIC)
	return _mode == Mode.CINEMATIC


func snap_cinematic() -> void:
	if _mode == Mode.CINEMATIC:
		_update_cinematic(0.0, true)


func toggle_spectator() -> bool:
	set_spectator(_mode != Mode.SPECTATOR)
	return _mode == Mode.SPECTATOR


func set_cinematic(enabled: bool) -> void:
	if (enabled and _mode == Mode.CINEMATIC) or (not enabled and _mode != Mode.CINEMATIC):
		return
	if enabled:
		_return_to_rts()
		_cine_pos = position + camera.position
		_cine_look = Vector3(position.x, 1.0, position.z)
		_cine_time = 0.0
		_cine_dist_mul = 1.0
		_cine_orbit = 0.0
		_mode = Mode.CINEMATIC
		_cine_dof = SpectatorCamera.update_dof(_cine_dof, 12.0, 1.0)
		camera.attributes = _cine_dof
		_update_cinematic(0.0, false)
		return
	_exit_to_rts(Vector3(_cine_look.x, 0.0, _cine_look.z))


func set_spectator(enabled: bool) -> void:
	if (enabled and _mode == Mode.SPECTATOR) or (not enabled and _mode != Mode.SPECTATOR):
		return
	_dragging = false
	if enabled:
		_return_to_rts()
		_shake_trauma = 0.0
		_mode = Mode.SPECTATOR
		_cine_dof = SpectatorCamera.update_dof(_cine_dof, 12.0, 2.5)
		camera.attributes = _cine_dof
		spectator.enter(self, _game)
		return
	spectator.leave(self, _game)
	_exit_to_rts(position)


func _exit_to_rts(pivot: Vector3) -> void:
	_mode = Mode.RTS
	camera.attributes = null
	camera.fov = RTS_FOV
	position = pivot
	_clamp()
	_apply_zoom()


func apply_spectator_pose(world_pos: Vector3, world_look: Vector3, focus_dist: float) -> void:
	_aim_local(world_pos, world_look)
	_cine_dof = SpectatorCamera.update_dof(_cine_dof, focus_dist, 2.5)
	Presentation.update_from_zoom(MIN_ZOOM)
	WorldLook.sync_presentation(0.0)


func shake(world_pos: Vector3, strength: float) -> void:
	if _mode == Mode.SPECTATOR or not CameraMotion.shake_enabled or CameraMotion.reduced_motion:
		return
	var dist := Vector2(world_pos.x - position.x, world_pos.z - position.z).length()
	var atten := clampf(1.0 - dist / SHAKE_RADIUS, 0.0, 1.0)
	if atten > 0.0:
		_shake_trauma = minf(_shake_trauma + strength * atten * atten, 1.0)


func ground_point(screen: Vector2) -> Vector3:
	return CameraMotion.ground_point(camera, screen, _game, bounds)


func _return_to_rts() -> void:
	if _mode == Mode.SPECTATOR:
		set_spectator(false)
	elif _mode == Mode.CINEMATIC:
		set_cinematic(false)
	elif _mode == Mode.FLY_IN:
		_mode = Mode.RTS
		camera.fov = RTS_FOV


func _process(delta: float) -> void:
	if _mode == Mode.SPECTATOR:
		_shake_trauma = 0.0
		spectator.process(self, delta)
		return
	if _shake_trauma > 0.0:
		_shake_phase += delta * 42.0
		_shake_trauma = maxf(_shake_trauma - delta * SHAKE_DECAY, 0.0)
	if _mode == Mode.FLY_IN:
		_fly_elapsed += delta
		var t := clampf(_fly_elapsed / _fly_duration, 0.0, 1.0)
		if t >= 1.0:
			cancel_fly_in()
		else:
			_apply_fly_in(t)
		return
	if _mode == Mode.CINEMATIC:
		_update_cinematic(delta, false)
		return
	var dt := CameraMotion.safe_dt(delta)
	var zoom_changed := false
	if absf(_target_zoom - zoom) > 0.004:
		_smoothing_zoom = true
		zoom = CameraMotion.step_log_zoom(zoom, _target_zoom, ZOOM_DAMP, dt)
		_smoothing_zoom = false
		zoom_changed = true
	if absf(_target_yaw_deg - yaw_deg) > 0.01:
		yaw_deg = lerpf(yaw_deg, _target_yaw_deg, 1.0 - exp(-dt * YAW_DAMP))
		zoom_changed = true
	var move := Vector2(Input.get_axis("ui_left", "ui_right"), Input.get_axis("ui_up", "ui_down"))
	var vp := get_viewport()
	if edge_scroll and vp != null and DisplayServer.window_is_focused():
		move += ZoomInput.edge_pan(_mouse_pos, vp.get_visible_rect().size, EDGE_MARGIN)
	var max_spd := pan_speed * CameraMotion.pan_speed_scale(zoom)
	_pan_vel = CameraMotion.step_pan_velocity(_pan_vel, move, max_spd, dt)
	if _pan_vel != Vector2.ZERO:
		var step := Vector3(_pan_vel.x, 0.0, _pan_vel.y).rotated(Vector3.UP, deg_to_rad(yaw_deg))
		position += step * dt
		_clamp()
		_apply_zoom(dt, false)
	elif zoom_changed or _shake_trauma > 0.0 or _safe_lift_y > 0.001:
		_apply_zoom(dt, false)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_MOUSE_EXIT:
		_mouse_pos = Vector2(-1.0, -1.0)


func _input(event: InputEvent) -> void:
	var mm := event as InputEventMouseMotion
	if mm != null:
		_mouse_pos = mm.position
	if _mode != Mode.FLY_IN:
		return
	var k := event as InputEventKey
	var b := event as InputEventMouseButton
	if (k != null and k.pressed and not k.echo) or (b != null and b.pressed):
		cancel_fly_in()
		if get_viewport() != null:
			get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if _mode == Mode.SPECTATOR:
		spectator.handle_input(self, event)
		return
	var step := ZoomInput.step(event, ZOOM_STEP)
	if step != 1.0:
		if _mode == Mode.CINEMATIC:
			_cine_dist_mul = clampf(_cine_dist_mul * step, CINE_MIN_DIST_MUL, CINE_MAX_DIST_MUL)
		else:
			_target_zoom = clampf(_target_zoom * step, MIN_ZOOM, MAX_ZOOM)
	var b := event as InputEventMouseButton
	if b != null and b.button_index == MOUSE_BUTTON_MIDDLE:
		_dragging = b.pressed and not b.alt_pressed
		_yaw_dragging = b.pressed and b.alt_pressed
	var m := event as InputEventMouseMotion
	if m != null and (_dragging or _yaw_dragging):
		if _mode == Mode.CINEMATIC:
			_cine_orbit -= m.relative.x * 0.008
		elif _yaw_dragging:
			set_yaw_deg(_target_yaw_deg - m.relative.x * 0.14, false)
		else:
			var d := Vector3(m.relative.x, 0.0, m.relative.y).rotated(
				Vector3.UP, deg_to_rad(yaw_deg)
			)
			position -= d * zoom * 0.0025 * CameraMotion.pan_sensitivity
			_pan_vel = Vector2.ZERO
			_clamp()
			_apply_zoom(0.016, false)


func _apply_fly_in(t: float) -> void:
	var u := t * t * (3.0 - 2.0 * t)
	var sp := _fly["start_pos"] as Vector3
	var wp := sp.lerp(_fly["end_pos"] as Vector3, u) + Vector3(0.0, sin(u * PI) * 2.2, 0.0)
	var wl := (_fly["start_look"] as Vector3).lerp(_fly["end_pivot"] as Vector3, u)
	position = Vector3(wl.x, 0.0, wl.z)
	camera.fov = lerpf(FLY_IN_FOV, RTS_FOV, u)
	_aim_local(wp, wl)


func _update_cinematic(delta: float, snap: bool) -> void:
	_cine_time += delta
	var target := SpectatorCamera.resolve_follow_target(_game, _follow_ids, position)
	var center: Vector3 = target["center"]
	var spread: float = float(target["spread"])
	var angle := float(target["yaw"]) + 2.38 + sin(_cine_time * 0.14) * 0.28 + _cine_orbit
	var dist := clampf(11.5 + spread * 1.35, 11.5, 25.0) * _cine_dist_mul
	var cam_y := maxf(center.y + clampf(2.6 + spread * 0.22, 2.6, 5.8), 2.2)
	var d_look := center + Vector3(0.0, 0.45, 0.0)
	var raw_pos := Vector3(center.x + sin(angle) * dist, cam_y, center.z + cos(angle) * dist)
	var d_pos := SpectatorCamera.clamp_safe_camera_pos(_game, raw_pos, MIN_CAM_HEIGHT)
	var dt := CameraMotion.safe_dt(delta)
	var k := 1.0 if snap or dt <= 0.0 else (1.0 - exp(-dt * CINE_DAMP))
	_cine_pos = d_pos if k >= 1.0 else _cine_pos.lerp(d_pos, k)
	_cine_look = d_look if k >= 1.0 else _cine_look.lerp(d_look, k)
	camera.fov = CINE_FOV if k >= 1.0 else lerpf(camera.fov, CINE_FOV, k)
	var cdist := _cine_pos.distance_to(_cine_look)
	camera.near = CameraMotion.near_plane_for_zoom(cdist)
	position = Vector3(_cine_look.x, 0.0, _cine_look.z)
	_aim_local(_cine_pos, _cine_look)
	_cine_dof = SpectatorCamera.update_dof(_cine_dof, cdist, spread)
	Presentation.update_from_zoom(cdist)


func _aim_local(world_pos: Vector3, world_look: Vector3) -> void:
	var lp := world_pos - position
	var fwd := (world_look - position) - lp
	if fwd.length_squared() < 0.001:
		lp += Vector3(0.0, 2.0, 4.0)
		fwd = (world_look - position) - lp
	camera.transform = Transform3D(Basis.looking_at(fwd, Vector3.UP), lp)
	if _shake_trauma > 0.0 and _mode != Mode.SPECTATOR:
		_shake_cam()


func _shake_cam() -> void:
	CameraMotion.apply_shake(camera, _shake_trauma, _shake_phase, SHAKE_MAX_OFFSET, SHAKE_MAX_ROLL)


func _apply_zoom(delta: float = 0.0, immediate := true) -> void:
	var pitch := deg_to_rad(pitch_deg_for_zoom(zoom))
	var yaw_rad := deg_to_rad(yaw_deg)
	var bt := Presentation.compute_t(zoom)
	camera.near = CameraMotion.near_plane_for_zoom(zoom)
	var look_y := lerpf(CLOSE_LOOK_HEIGHT, 0.0, bt)
	var wl := Vector3(position.x, look_y, position.z)
	var off := Vector3(0.0, -sin(pitch) * zoom, cos(pitch) * zoom).rotated(Vector3.UP, yaw_rad)
	var desired := wl + off
	var safe_w := SpectatorCamera.clamp_safe_camera_pos(_game, desired, MIN_CAM_HEIGHT)
	_safe_lift_y = CameraMotion.step_safe_lift(_safe_lift_y, safe_w.y - desired.y, delta, immediate)
	if _safe_lift_y > 0.001 or absf(yaw_rad) > 0.0005:
		_aim_local(Vector3(safe_w.x, desired.y + _safe_lift_y, safe_w.z), wl)
	else:
		camera.position = Vector3(0.0, look_y - sin(pitch) * zoom, cos(pitch) * zoom)
		camera.rotation = Vector3(pitch, 0.0, 0.0)
		if _shake_trauma > 0.0:
			_shake_cam()
	var blur := lerpf(0.09, 0.0, smoothstep(0.0, 0.65, bt)) if bt < 0.65 else 0.0
	if blur > 0.0:
		_cine_dof = SpectatorCamera.update_dof(_cine_dof, zoom, maxf(zoom * 0.35, 1.5), blur)
	camera.attributes = _cine_dof if blur > 0.0 else null
	Presentation.update_from_zoom(zoom)
	WorldLook.sync_presentation(bt)


func _clamp() -> void:
	var cx := clampf(position.x, bounds.position.x, bounds.end.x)
	position = Vector3(cx, 0.0, clampf(position.z, bounds.position.y, bounds.end.y))
