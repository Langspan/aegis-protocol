## Free spectator camera controller: fly (WASD/QE + mouse), orbit, smooth entity tracking,
## pause, and slow motion (0.25x), restoring the RTS camera pose on exit.
class_name SpectatorCamera
extends RefCounted

const FOV := 42.0
const MIN_HEIGHT := 0.65
const FLY_SPEED := 14.0
const FAST_MUL := 2.6
const FINE_MUL := 0.35
const SLOW_MO := 0.25
const LOOK_SENS := 0.0045
const ORBIT_SENS := 0.006
const SPEED_STEPS := [0.1, 0.25, 0.5, 1.0, 2.0]

var pos := Vector3.ZERO
var orbit_pivot := Vector3.ZERO
var yaw := 0.0
var pitch := -0.45
var orbit_dist := 14.0
var slow_mo := false
var look_drag := false
var orbit_drag := false
var saved_pivot := Vector3.ZERO
var saved_zoom := RtsCamera.DEFAULT_ZOOM
var saved_paused := false
var saved_speed := 1.0
var track_entity_id := -1
var track_offset := Vector3(-3.8, 1.5, 2.8)
var _track_smooth_look := Vector3.ZERO
var _track_init := false


## Smoothly tracks a live entity (or stops tracking when entity_id < 0) without terrain clipping.
func set_track_entity(entity_id: int, offset := Vector3(-3.8, 1.5, 2.8)) -> void:
	track_entity_id = entity_id
	track_offset = offset
	_track_init = false


func enter(cam: RtsCamera, game: Game) -> void:
	saved_pivot = cam.position
	saved_zoom = cam.zoom
	saved_paused = game.paused if game != null else false
	saved_speed = game.speed if game != null else 1.0
	pos = cam.camera.global_position if cam.is_inside_tree() else cam.position + cam.camera.position
	orbit_pivot = Vector3(cam.position.x, 1.0, cam.position.z)
	orbit_dist = clampf(pos.distance_to(orbit_pivot), RtsCamera.MIN_ZOOM, RtsCamera.MAX_ZOOM)
	_sync_angles_toward(orbit_pivot)
	slow_mo = false
	look_drag = false
	orbit_drag = false
	track_entity_id = -1
	_track_init = false
	cam.camera.fov = FOV
	cam.camera.near = CameraMotion.NEAR_CLOSE
	_apply(cam)


func leave(cam: RtsCamera, game: Game) -> void:
	look_drag = false
	orbit_drag = false
	slow_mo = false
	if game != null:
		game.paused = saved_paused
		game.speed = saved_speed
	cam.position = saved_pivot
	cam.set_zoom(saved_zoom, true)


func process(cam: RtsCamera, delta: float) -> void:
	var k := Input.is_physical_key_pressed
	var z_in := float(k.call(KEY_W) or k.call(KEY_UP)) - float(k.call(KEY_S) or k.call(KEY_DOWN))
	var x_in := float(k.call(KEY_D) or k.call(KEY_RIGHT)) - float(k.call(KEY_A) or k.call(KEY_LEFT))
	var y_in := float(k.call(KEY_E)) - float(k.call(KEY_Q))
	var local_move := Vector3(x_in, y_in, z_in)
	if local_move != Vector3.ZERO:
		track_entity_id = -1
		var mul := FAST_MUL if k.call(KEY_SHIFT) else (FINE_MUL if k.call(KEY_CTRL) else 1.0)
		fly(cam, local_move, delta, mul)
	elif track_entity_id >= 0:
		_step_track(cam, delta)
	Presentation.update_from_zoom(RtsCamera.MIN_ZOOM)


func _step_track(cam: RtsCamera, delta: float) -> void:
	var game := cam.game_ref()
	if game == null or game.sim == null:
		return
	var ent := game.sim.get_entity(track_entity_id)
	if ent == null or ent.dead:
		track_entity_id = -1
		return
	var target := WorldSpace.lerp_world(ent.prev_pos, ent.pos, game.alpha)
	target.y = ModelLibrary.height_of(ent) * 0.55 + 0.65
	if not _track_init:
		_track_smooth_look = target
		_track_init = true
	var k := 1.0 - exp(-delta * 6.5)
	_track_smooth_look = _track_smooth_look.lerp(target, k)
	pos = _clamp_pos(cam, pos.lerp(_track_smooth_look + track_offset, k))
	orbit_pivot = _track_smooth_look
	orbit_dist = clampf(pos.distance_to(orbit_pivot), RtsCamera.MIN_ZOOM, RtsCamera.MAX_ZOOM)
	_sync_angles_toward(orbit_pivot)
	_apply(cam)


func handle_input(cam: RtsCamera, event: InputEvent) -> void:
	var btn := event as InputEventMouseButton
	if btn != null:
		var bi := btn.button_index
		if bi == MOUSE_BUTTON_RIGHT or bi == MOUSE_BUTTON_LEFT:
			orbit_drag = btn.pressed if btn.alt_pressed else orbit_drag
			look_drag = btn.pressed if not btn.alt_pressed else look_drag
		elif bi == MOUSE_BUTTON_MIDDLE:
			orbit_drag = btn.pressed
		elif btn.pressed and (bi == MOUSE_BUTTON_WHEEL_UP or bi == MOUSE_BUTTON_WHEEL_DOWN):
			var fac := (
				1.0 / RtsCamera.ZOOM_STEP if bi == MOUSE_BUTTON_WHEEL_UP else RtsCamera.ZOOM_STEP
			)
			orbit_dist = clampf(orbit_dist * fac, RtsCamera.MIN_ZOOM, RtsCamera.MAX_ZOOM)
			pos = _clamp_pos(cam, orbit_pivot - _forward() * orbit_dist)
			_apply(cam)
	var m := event as InputEventMouseMotion
	if m != null:
		if orbit_drag:
			orbit(cam, -m.relative.x * ORBIT_SENS, -m.relative.y * ORBIT_SENS)
		elif look_drag:
			yaw -= m.relative.x * LOOK_SENS
			pitch = clampf(pitch - m.relative.y * LOOK_SENS, deg_to_rad(-85.0), deg_to_rad(75.0))
			orbit_pivot = pos + _forward() * orbit_dist
			_apply(cam)


func fly(cam: RtsCamera, local_move: Vector3, delta: float, speed_mul := 1.0) -> void:
	if local_move == Vector3.ZERO:
		return
	var b := _basis()
	var wd := b.x * local_move.x + Vector3.UP * local_move.y + (-b.z) * local_move.z
	if wd.length_squared() > 1.0:
		wd = wd.normalized()
	pos = _clamp_pos(cam, pos + wd * FLY_SPEED * speed_mul * delta)
	orbit_pivot = pos + (-b.z) * orbit_dist
	_apply(cam)


func orbit(
	cam: RtsCamera, delta_yaw: float, delta_pitch: float, pivot: Vector3 = Vector3.INF
) -> void:
	if pivot != Vector3.INF:
		orbit_pivot = pivot
		orbit_dist = clampf(pos.distance_to(pivot), RtsCamera.MIN_ZOOM, RtsCamera.MAX_ZOOM)
		_sync_angles_toward(pivot)
	yaw += delta_yaw
	pitch = clampf(pitch + delta_pitch, deg_to_rad(-82.0), deg_to_rad(35.0))
	pos = _clamp_pos(cam, orbit_pivot - _forward() * orbit_dist)
	_apply(cam)


func set_pose(cam: RtsCamera, world_pos: Vector3, world_look: Vector3) -> void:
	pos = _clamp_pos(cam, world_pos)
	orbit_pivot = world_look
	orbit_dist = clampf(pos.distance_to(world_look), RtsCamera.MIN_ZOOM, RtsCamera.MAX_ZOOM)
	_sync_angles_toward(world_look)
	_apply(cam)


func recenter_orbit(cam: RtsCamera) -> Vector3:
	var fwd := _forward()
	if fwd.y < -0.05:
		orbit_dist = clampf((0.8 - pos.y) / fwd.y, RtsCamera.MIN_ZOOM, RtsCamera.MAX_ZOOM)
	else:
		orbit_dist = clampf(orbit_dist, RtsCamera.MIN_ZOOM, 30.0)
	orbit_pivot = pos + fwd * orbit_dist
	_apply(cam)
	return orbit_pivot


func toggle_pause(game: Game) -> bool:
	if game == null:
		return false
	game.paused = not game.paused
	return game.paused


func toggle_slow_mo(game: Game) -> float:
	if game == null:
		return 1.0
	slow_mo = not slow_mo
	game.speed = SLOW_MO if slow_mo else 1.0
	return game.speed


func set_time_scale(game: Game, scale_val: float) -> float:
	if game == null:
		return 1.0
	game.speed = clampf(scale_val, 0.05, 4.0)
	slow_mo = game.speed < 0.99
	return game.speed


func step_speed(game: Game, direction: int) -> float:
	if game == null:
		return 1.0
	var best_idx := 0
	var best_diff := INF
	for i: int in SPEED_STEPS.size():
		var diff := absf(float(SPEED_STEPS[i]) - game.speed)
		if diff < best_diff:
			best_diff = diff
			best_idx = i
	var next_idx := clampi(best_idx + direction, 0, SPEED_STEPS.size() - 1)
	return set_time_scale(game, float(SPEED_STEPS[next_idx]))


static func fly_in_poses(
	mcv_world: Vector3, end_focus: Vector3, bounds: Rect2, zoom_m: float
) -> Dictionary:
	var px := clampf(end_focus.x, bounds.position.x, bounds.end.x)
	var pz := clampf(end_focus.z, bounds.position.y, bounds.end.y)
	var pivot := Vector3(px, 0.0, pz)
	var p_rad := deg_to_rad(pitch_deg_for_zoom(zoom_m))
	var mid := bounds.get_center()
	var inward := Vector3(mid.x - mcv_world.x, 0.0, mid.y - mcv_world.z)
	if inward.length_squared() < 0.01:
		inward = Vector3(1.0, 0.0, -1.0)
	inward = inward.normalized()
	var side := Vector3(-inward.z, 0.0, inward.x)
	return {
		"end_pivot": pivot,
		"end_pos": pivot + Vector3(0.0, -sin(p_rad) * zoom_m, cos(p_rad) * zoom_m),
		"start_look": mcv_world + Vector3(0.0, 1.15, 0.0),
		"start_pos": mcv_world - inward * 10.5 + side * 4.8 + Vector3(0.0, 3.6, 0.0),
	}


static func pitch_deg_for_zoom(zoom_m: float) -> float:
	var z := clampf(zoom_m, RtsCamera.MIN_ZOOM, RtsCamera.MAX_ZOOM)
	if z >= 60.0:
		return -60.0
	if z >= RtsCamera.DEFAULT_ZOOM:
		return lerpf(-55.0, -60.0, smoothstep(RtsCamera.DEFAULT_ZOOM, 60.0, z))
	if z >= 30.0:
		return -55.0
	if z >= 14.0:
		return lerpf(-40.0, -55.0, smoothstep(14.0, 30.0, z))
	return lerpf(-15.0, -40.0, smoothstep(RtsCamera.MIN_ZOOM, 14.0, z))


static func update_dof(
	dof: CameraAttributesPractical, focus_dist: float, spread: float, amount := 0.085
) -> CameraAttributesPractical:
	var out := dof
	if out == null:
		out = CameraAttributesPractical.new()
		out.dof_blur_far_enabled = true
		out.dof_blur_far_transition = 14.0
		out.dof_blur_near_enabled = true
		out.dof_blur_near_transition = 3.5
	out.dof_blur_amount = amount
	out.dof_blur_far_distance = focus_dist + maxf(10.0, spread * 1.6)
	out.dof_blur_near_distance = maxf(1.8, focus_dist - maxf(6.5, spread * 1.2))
	return out


func toggle_notice(enabled: bool) -> String:
	return (
		"Free camera (WASD/QE fly, drag look, mid-drag orbit, P pause, T slow-mo, V exit)"
		if enabled
		else "RTS camera"
	)


func handle_key(cam: RtsCamera, game: Game, key: InputEventKey) -> String:
	var msg := ""
	match key.keycode:
		KEY_ESCAPE:
			cam.set_spectator(false)
			msg = "RTS camera"
		KEY_P, KEY_SPACE:
			msg = "Spectator paused" if toggle_pause(game) else "Spectator resumed"
		KEY_T:
			msg = "Spectator speed %.2fx" % toggle_slow_mo(game)
		KEY_BRACKETLEFT:
			msg = "Spectator speed %.2fx" % step_speed(game, -1)
		KEY_BRACKETRIGHT:
			msg = "Spectator speed %.2fx" % step_speed(game, 1)
		KEY_O:
			recenter_orbit(cam)
			msg = "Orbit pivot centered"
		KEY_C:
			msg = "Cinematic camera (C to exit)" if cam.toggle_cinematic() else "RTS camera"
	return msg


static func resolve_follow_target(
	game: Game, follow_ids: Array[int], pivot_pos: Vector3
) -> Dictionary:
	var fallback := {"center": Vector3(pivot_pos.x, 0.8, pivot_pos.z), "yaw": 0.4, "spread": 1.0}
	if game == null or game.sim == null:
		return fallback
	var tracked: Array[Entity] = []
	for id: int in follow_ids:
		var e := game.sim.get_entity(id)
		if e != null and not e.dead:
			tracked.append(e)
	if tracked.is_empty() and follow_ids.is_empty():
		var best := _fallback_entity(game, pivot_pos)
		if best != null:
			tracked.append(best)
	if tracked.is_empty():
		return fallback
	var sum := Vector3.ZERO
	var dir_sum := Vector2.ZERO
	var positions: Array[Vector3] = []
	for e: Entity in tracked:
		var p := WorldSpace.lerp_world(e.prev_pos, e.pos, game.alpha)
		p.y = ModelLibrary.height_of(e) + (1.2 if e.is_building() else 0.7)
		positions.append(p)
		sum += p
		var e_yaw := WorldSpace.yaw_for(e.facing)
		dir_sum += Vector2(sin(e_yaw), cos(e_yaw))
	var center := sum / float(tracked.size())
	var spread := 0.0
	for p: Vector3 in positions:
		spread = maxf(spread, center.distance_to(p))
	var avg_yaw := atan2(dir_sum.x, dir_sum.y) if dir_sum.length_squared() > 0.001 else 0.4
	return {"center": center, "yaw": avg_yaw, "spread": spread}


static func _fallback_entity(game: Game, pivot_pos: Vector3) -> Entity:
	var pivot := Vector3(pivot_pos.x, 0.0, pivot_pos.z)
	var best: Entity = null
	var best_d := INF
	for e: Entity in game.sim.entities.values():
		if e.dead:
			continue
		var bias := (
			(0.5 if e.owner == game.local_player else 1.0) * (0.7 if not e.is_building() else 1.4)
		)
		var d := WorldSpace.to_world(e.pos).distance_to(pivot) * bias
		if d < best_d:
			best_d = d
			best = e
	return best


static func clamp_safe_camera_pos(game: Game, world_pos: Vector3, min_h: float) -> Vector3:
	var out := world_pos
	out.y = maxf(out.y, min_h)
	if game == null or game.sim == null:
		return out
	var map := game.sim.map
	var cell := WorldSpace.to_cell(out)
	if map.terrain_at(cell) == MapData.Terrain.ROCK:
		out.y = maxf(out.y, 3.2)
	elif map.is_well(cell):
		out.y = maxf(out.y, 2.8)
	if out.y >= 5.2:
		return out
	for e: Entity in game.sim.entities.values():
		if e.dead or e.def.is_air():
			continue
		var ep := WorldSpace.to_world(e.pos)
		if Vector2(out.x - ep.x, out.z - ep.z).length() < EntityView.entity_radius(e.def) + 0.65:
			out.y = maxf(out.y, 4.4 if e.is_building() else 2.35)
	return out


func _apply(cam: RtsCamera) -> void:
	pos = clamp_safe_camera_pos(cam.game_ref(), pos, MIN_HEIGHT)
	cam.position = Vector3(orbit_pivot.x, 0.0, orbit_pivot.z)
	var look_pt := pos + _forward() * maxf(orbit_dist, 2.0)
	cam.apply_spectator_pose(pos, look_pt, pos.distance_to(orbit_pivot))


func _basis() -> Basis:
	return Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)


func _forward() -> Vector3:
	return -_basis().z


func _sync_angles_toward(target: Vector3) -> void:
	var dir := target - pos
	if dir.length_squared() < 0.0001:
		return
	dir = dir.normalized()
	yaw = atan2(-dir.x, -dir.z)
	pitch = clampf(asin(clampf(dir.y, -0.99, 0.99)), deg_to_rad(-85.0), deg_to_rad(75.0))


func _clamp_pos(cam: RtsCamera, wp: Vector3) -> Vector3:
	var pad := 24.0
	var cx := clampf(wp.x, cam.bounds.position.x - pad, cam.bounds.end.x + pad)
	var cy := clampf(wp.y, MIN_HEIGHT, RtsCamera.MAX_ZOOM * 1.4)
	var cz := clampf(wp.z, cam.bounds.position.y - pad, cam.bounds.end.y + pad)
	return clamp_safe_camera_pos(cam.game_ref(), Vector3(cx, cy, cz), MIN_HEIGHT)
