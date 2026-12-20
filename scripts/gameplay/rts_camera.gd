## Classic angled RTS camera with match-start MCV fly-in and a smooth
## low-angle cinematic follow mode (C) with depth of field.
class_name RtsCamera
extends Node3D

enum Mode { RTS, FLY_IN, CINEMATIC }

const EDGE_MARGIN := 12.0
const PITCH_DEG := -55.0
const RTS_FOV := 45.0
const FLY_IN_FOV := 38.0
const CINE_FOV := 36.0
const FLY_IN_DURATION := 3.5
## WHY: the default view is the one every model, map and effect is judged from (Game Bible,
## "Readability, scale and camera"): 40 m from the look point at 55 degrees down, about 33 m high.
const DEFAULT_ZOOM := 40.0
const MIN_ZOOM := 22.0
const MAX_ZOOM := 80.0
const ZOOM_STEP := 1.12
const SHAKE_RADIUS := 60.0
const SHAKE_DECAY := 2.2
const SHAKE_MAX_OFFSET := 0.85
const SHAKE_MAX_ROLL := 0.02
const CINE_DAMP := 4.5
const CINE_MIN_DIST_MUL := 0.65
const CINE_MAX_DIST_MUL := 1.85

@export var pan_speed := 40.0
@export var edge_scroll := true

var zoom := DEFAULT_ZOOM
var bounds := Rect2(0, 0, 128, 128)
var camera := Camera3D.new()
var _game: Game
var _mode := Mode.RTS
var _dragging := false
var _shake_trauma := 0.0
var _shake_phase := 0.0

var _fly_elapsed := 0.0
var _fly_duration := FLY_IN_DURATION
var _fly_start_pos := Vector3.ZERO
var _fly_start_look := Vector3.ZERO
var _fly_end_pivot := Vector3.ZERO
var _fly_end_pos := Vector3.ZERO

var _follow_ids: Array[int] = []
var _cine_pos := Vector3.ZERO
var _cine_look := Vector3.ZERO
var _cine_time := 0.0
var _cine_dist_mul := 1.0
var _cine_orbit := 0.0
var _cine_dof: CameraAttributesPractical


func _ready() -> void:
	camera.fov = RTS_FOV
	camera.far = 400.0
	add_child(camera)
	_apply_zoom()


## Connects the camera to the running Game so cinematic mode can follow live entities.
func bind(game_node: Game) -> void:
	_game = game_node


## Updates the entity IDs followed when cinematic camera mode is active.
func set_follow_ids(ids: Array[int]) -> void:
	_follow_ids = ids.duplicate()


func is_flying_in() -> bool:
	return _mode == Mode.FLY_IN


func is_cinematic() -> bool:
	return _mode == Mode.CINEMATIC


func focus(world: Vector3) -> void:
	if _mode == Mode.CINEMATIC:
		set_cinematic(false)
	elif _mode == Mode.FLY_IN:
		_mode = Mode.RTS
		camera.fov = RTS_FOV
	position = Vector3(world.x, 0.0, world.z)
	_clamp()
	_apply_zoom()


## Starts a 3-4 s sweep from low over the player's MCV up to the standard RTS camera.
func start_fly_in(mcv_world: Vector3, end_focus: Vector3, duration := FLY_IN_DURATION) -> void:
	if _mode == Mode.CINEMATIC:
		set_cinematic(false)
	_fly_end_pivot = Vector3(
		clampf(end_focus.x, bounds.position.x, bounds.end.x),
		0.0,
		clampf(end_focus.z, bounds.position.y, bounds.end.y)
	)
	var pitch := deg_to_rad(PITCH_DEG)
	var rts_offset := Vector3(0.0, -sin(pitch) * zoom, cos(pitch) * zoom)
	_fly_end_pos = _fly_end_pivot + rts_offset
	var mid := bounds.get_center()
	var inward := Vector3(mid.x - mcv_world.x, 0.0, mid.y - mcv_world.z)
	if inward.length_squared() < 0.01:
		inward = Vector3(1.0, 0.0, -1.0)
	inward = inward.normalized()
	var side := Vector3(-inward.z, 0.0, inward.x)
	_fly_start_look = mcv_world + Vector3(0.0, 1.15, 0.0)
	_fly_start_pos = mcv_world - inward * 10.5 + side * 4.8 + Vector3(0.0, 3.6, 0.0)
	_fly_elapsed = 0.0
	_fly_duration = maxf(duration, 0.1)
	_mode = Mode.FLY_IN
	_apply_fly_in(0.0)


## Immediately ends an active match-start fly-in and snaps to the normal RTS view.
func cancel_fly_in() -> void:
	if _mode != Mode.FLY_IN:
		return
	_mode = Mode.RTS
	position = _fly_end_pivot
	_clamp()
	camera.fov = RTS_FOV
	_apply_zoom()


## Toggles smooth low-angle cinematic follow with depth of field; returns new state.
func toggle_cinematic() -> bool:
	set_cinematic(_mode != Mode.CINEMATIC)
	return _mode == Mode.CINEMATIC


## Enables or disables cinematic follow mode cleanly.
func set_cinematic(enabled: bool) -> void:
	if enabled and _mode == Mode.CINEMATIC:
		return
	if not enabled and _mode != Mode.CINEMATIC:
		return
	if enabled:
		if _mode == Mode.FLY_IN:
			cancel_fly_in()
		_cine_pos = position + camera.position
		_cine_look = Vector3(position.x, 1.0, position.z)
		_cine_time = 0.0
		_cine_dist_mul = 1.0
		_cine_orbit = 0.0
		_mode = Mode.CINEMATIC
		_ensure_dof()
		camera.attributes = _cine_dof
		_update_cinematic(0.0, false)
	else:
		_mode = Mode.RTS
		camera.attributes = null
		camera.fov = RTS_FOV
		position = Vector3(_cine_look.x, 0.0, _cine_look.z)
		_clamp()
		_apply_zoom()


## Snaps cinematic camera immediately onto the target pose (useful for scripted captures).
func snap_cinematic() -> void:
	if _mode == Mode.CINEMATIC:
		_update_cinematic(0.0, true)


## Adds distance-attenuated trauma shake for a nearby blast.
func shake(world_pos: Vector3, strength: float) -> void:
	var focus_pt := Vector3(position.x, 0.0, position.z)
	var dist := Vector2(world_pos.x - focus_pt.x, world_pos.z - focus_pt.z).length()
	var atten := clampf(1.0 - dist / SHAKE_RADIUS, 0.0, 1.0)
	if atten <= 0.0:
		return
	_shake_trauma = minf(_shake_trauma + strength * atten * atten, 1.0)


func ground_point(screen: Vector2) -> Vector3:
	var origin := camera.project_ray_origin(screen)
	var dir := camera.project_ray_normal(screen)
	var hit: Variant = Plane(Vector3.UP, 0.0).intersects_ray(origin, dir)
	return hit if hit is Vector3 else Vector3.ZERO


func _process(delta: float) -> void:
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
	var move := Vector2.ZERO
	move.x = Input.get_axis("ui_left", "ui_right")
	move.y = Input.get_axis("ui_up", "ui_down")
	var vp := get_viewport()
	if edge_scroll and vp != null and DisplayServer.window_is_focused():
		var mouse := vp.get_mouse_position()
		var size := vp.get_visible_rect().size
		if Rect2(Vector2.ZERO, size).has_point(mouse):
			move.x += float(mouse.x > size.x - EDGE_MARGIN) - float(mouse.x < EDGE_MARGIN)
			move.y += float(mouse.y > size.y - EDGE_MARGIN) - float(mouse.y < EDGE_MARGIN)
	if move != Vector2.ZERO:
		var speed := pan_speed * (zoom / DEFAULT_ZOOM) * delta
		position += Vector3(move.x, 0.0, move.y).limit_length(1.0) * speed
		_clamp()
	if _shake_trauma > 0.0:
		_apply_zoom()


func _input(event: InputEvent) -> void:
	if _mode != Mode.FLY_IN:
		return
	var key := event as InputEventKey
	var button := event as InputEventMouseButton
	var skip_key := key != null and key.pressed and not key.echo
	var skip_btn := button != null and button.pressed
	if skip_key or skip_btn:
		cancel_fly_in()
		var vp := get_viewport()
		if vp != null:
			vp.set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	var button := event as InputEventMouseButton
	if button != null and button.pressed:
		if button.button_index == MOUSE_BUTTON_WHEEL_UP:
			if _mode == Mode.CINEMATIC:
				_cine_dist_mul = maxf(_cine_dist_mul / ZOOM_STEP, CINE_MIN_DIST_MUL)
			else:
				zoom = maxf(zoom / ZOOM_STEP, MIN_ZOOM)
				_apply_zoom()
		elif button.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if _mode == Mode.CINEMATIC:
				_cine_dist_mul = minf(_cine_dist_mul * ZOOM_STEP, CINE_MAX_DIST_MUL)
			else:
				zoom = minf(zoom * ZOOM_STEP, MAX_ZOOM)
				_apply_zoom()
	if button != null and button.button_index == MOUSE_BUTTON_MIDDLE:
		_dragging = button.pressed
	var motion := event as InputEventMouseMotion
	if motion != null and _dragging:
		if _mode == Mode.CINEMATIC:
			_cine_orbit -= motion.relative.x * 0.008
		else:
			position -= Vector3(motion.relative.x, 0.0, motion.relative.y) * zoom * 0.0025
			_clamp()


func _apply_fly_in(t: float) -> void:
	var u := t * t * (3.0 - 2.0 * t)
	var arc := Vector3(0.0, sin(u * PI) * 2.2, 0.0)
	var world_pos := _fly_start_pos.lerp(_fly_end_pos, u) + arc
	var world_look := _fly_start_look.lerp(_fly_end_pivot, u)
	position = Vector3(world_look.x, 0.0, world_look.z)
	camera.fov = lerpf(FLY_IN_FOV, RTS_FOV, u)
	_aim_local(world_pos, world_look)


func _update_cinematic(delta: float, snap: bool) -> void:
	_cine_time += delta
	var target := _resolve_follow_target()
	var center: Vector3 = target["center"]
	var yaw: float = float(target["yaw"])
	var spread: float = float(target["spread"])
	var drift := sin(_cine_time * 0.14) * 0.28 + _cine_orbit
	var angle := yaw + 2.38 + drift
	var dist := clampf(11.5 + spread * 1.35, 11.5, 25.0) * _cine_dist_mul
	var cam_h := center.y + clampf(2.6 + spread * 0.22, 2.6, 5.8)
	var desired_look := center + Vector3(0.0, 0.45, 0.0)
	var cam_y := maxf(cam_h, 2.2)
	var desired_pos := Vector3(center.x + sin(angle) * dist, cam_y, center.z + cos(angle) * dist)
	if snap or delta <= 0.0:
		_cine_pos = desired_pos
		_cine_look = desired_look
		camera.fov = CINE_FOV
	else:
		var k := 1.0 - exp(-delta * CINE_DAMP)
		_cine_pos = _cine_pos.lerp(desired_pos, k)
		_cine_look = _cine_look.lerp(desired_look, k)
		camera.fov = lerpf(camera.fov, CINE_FOV, k)
	position = Vector3(_cine_look.x, 0.0, _cine_look.z)
	_aim_local(_cine_pos, _cine_look)
	_update_dof(_cine_pos.distance_to(_cine_look), spread)


func _resolve_follow_target() -> Dictionary:
	var fallback := {"center": Vector3(position.x, 0.8, position.z), "yaw": 0.4, "spread": 1.0}
	if _game == null or _game.sim == null:
		return fallback
	var tracked: Array[Entity] = []
	for id in _follow_ids:
		var e := _game.sim.get_entity(id)
		if e != null and not e.dead:
			tracked.append(e)
	if tracked.is_empty():
		var best := _fallback_entity()
		if best != null:
			tracked.append(best)
	if tracked.is_empty():
		return fallback
	var sum := Vector3.ZERO
	var dir_sum := Vector2.ZERO
	var positions: Array[Vector3] = []
	for e in tracked:
		var p := WorldSpace.lerp_world(e.prev_pos, e.pos, _game.alpha)
		p.y = ModelLibrary.height_of(e) + (1.2 if e.is_building() else 0.7)
		positions.append(p)
		sum += p
		var yaw := WorldSpace.yaw_for(e.facing)
		dir_sum += Vector2(sin(yaw), cos(yaw))
	var center := sum / float(tracked.size())
	var spread := 0.0
	for p in positions:
		spread = maxf(spread, center.distance_to(p))
	var avg_yaw := atan2(dir_sum.x, dir_sum.y) if dir_sum.length_squared() > 0.001 else 0.4
	return {"center": center, "yaw": avg_yaw, "spread": spread}


func _fallback_entity() -> Entity:
	var local := _game.local_player
	var pivot := Vector3(position.x, 0.0, position.z)
	var best: Entity = null
	var best_d := INF
	for e: Entity in _game.sim.entities.values():
		if e.dead:
			continue
		var own_bias := 0.5 if e.owner == local else 1.0
		var unit_bias := 0.7 if not e.is_building() else 1.4
		var d := WorldSpace.to_world(e.pos).distance_to(pivot) * own_bias * unit_bias
		if d < best_d:
			best_d = d
			best = e
	return best


func _ensure_dof() -> void:
	if _cine_dof != null:
		return
	_cine_dof = CameraAttributesPractical.new()
	_cine_dof.dof_blur_far_enabled = true
	_cine_dof.dof_blur_far_transition = 14.0
	_cine_dof.dof_blur_near_enabled = true
	_cine_dof.dof_blur_near_transition = 3.5
	_cine_dof.dof_blur_amount = 0.085


func _update_dof(focus_dist: float, spread: float) -> void:
	if _cine_dof == null:
		return
	_cine_dof.dof_blur_far_distance = focus_dist + maxf(10.0, spread * 1.6)
	_cine_dof.dof_blur_near_distance = maxf(1.8, focus_dist - maxf(6.5, spread * 1.2))


func _aim_local(world_pos: Vector3, world_look: Vector3) -> void:
	var local_pos := world_pos - position
	var local_look := world_look - position
	var forward := local_look - local_pos
	if forward.length_squared() < 0.001:
		local_pos += Vector3(0.0, 2.0, 4.0)
		forward = local_look - local_pos
	camera.transform = Transform3D(Basis.looking_at(forward, Vector3.UP), local_pos)
	if _shake_trauma > 0.0:
		var mag := _shake_trauma * _shake_trauma
		var ox := sin(_shake_phase * 1.13) * cos(_shake_phase * 0.47) * SHAKE_MAX_OFFSET * mag
		var oy := cos(_shake_phase * 1.37) * sin(_shake_phase * 0.61) * SHAKE_MAX_OFFSET * mag
		var roll := sin(_shake_phase * 0.91) * SHAKE_MAX_ROLL * mag
		camera.position += Vector3(ox, oy, 0.0)
		camera.rotation.z += roll


func _apply_zoom() -> void:
	var pitch := deg_to_rad(PITCH_DEG)
	var base_pos := Vector3(0.0, -sin(pitch) * zoom, cos(pitch) * zoom)
	var base_rot := Vector3(pitch, 0.0, 0.0)
	if _shake_trauma > 0.0:
		var mag := _shake_trauma * _shake_trauma
		var ox := sin(_shake_phase * 1.13) * cos(_shake_phase * 0.47) * SHAKE_MAX_OFFSET * mag
		var oy := cos(_shake_phase * 1.37) * sin(_shake_phase * 0.61) * SHAKE_MAX_OFFSET * mag
		var roll := sin(_shake_phase * 0.91) * SHAKE_MAX_ROLL * mag
		camera.position = base_pos + Vector3(ox, oy, 0.0)
		camera.rotation = base_rot + Vector3(0.0, 0.0, roll)
	else:
		camera.position = base_pos
		camera.rotation = base_rot


func _clamp() -> void:
	position.x = clampf(position.x, bounds.position.x, bounds.end.x)
	position.z = clampf(position.z, bounds.position.y, bounds.end.y)
