## Shared continuous camera-facing aging exhaust ribbon for missiles, rockets, and strikes.
## Sub-samples along traveled paths so trails stay continuous and frame-rate independent.
class_name TrailRibbon
extends RefCounted

const DEFAULT_MAX_PTS := 36
const DEFAULT_STEP_DIST := 0.72
const DEFAULT_LIFE_SEC := 1.45

static var _shared_mat: StandardMaterial3D


## Releases cached ribbon material (called on cache reset / test cleanup).
static func clear_cache() -> void:
	_shared_mat = null


## Shared unshaded vertex-colored soft ribbon material with disabled depth write to cap overdraw.
static func material() -> StandardMaterial3D:
	if _shared_mat != null:
		return _shared_mat
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = SmokeBillowAssets.make_ribbon_tex(64)
	mat.albedo_color = Color(0.94, 0.92, 0.88, 0.62)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.vertex_color_use_as_albedo = true
	_shared_mat = mat
	return _shared_mat


## Appends sub-sampled points from `last` to `pos` capped at `max_pts` for smooth arcs at any FPS.
static func append_sampled(
	pts: Array[Vector3],
	ages: Array[float],
	pos: Vector3,
	step_dist: float = DEFAULT_STEP_DIST,
	max_pts: int = DEFAULT_MAX_PTS
) -> void:
	if pts.is_empty():
		pts.append(pos)
		ages.append(0.0)
		return
	var last := pts[pts.size() - 1]
	var dist := last.distance_to(pos)
	if dist < step_dist:
		return
	var steps := clampi(int(ceilf(dist / maxf(step_dist, 0.05))), 1, 8)
	for i: int in range(1, steps + 1):
		pts.append(last.lerp(pos, float(i) / float(steps)))
		ages.append(0.0)
	while pts.size() > max_pts:
		pts.pop_front()
		ages.pop_front()


## Advances ages, applies scene-wind drift, and prunes samples older than `life_sec`.
static func age_and_prune(
	pts: Array[Vector3],
	ages: Array[float],
	delta: float,
	life_sec: float = DEFAULT_LIFE_SEC,
	drift: Vector3 = Vector3.INF
) -> void:
	var eff_drift := CombatSurface.wind_drift(0.22, 0.40) if drift == Vector3.INF else drift
	for k: int in ages.size():
		ages[k] = ages[k] + delta
		pts[k] = pts[k] + eff_drift * delta
	while not ages.is_empty() and ages[0] >= life_sec:
		ages.pop_front()
		pts.pop_front()


## Emits one continuous camera-facing triangle strip into `im` with age-based width and opacity.
static func emit(
	im: ImmediateMesh,
	pts: Array[Vector3],
	ages: Array[float],
	cam_pos: Vector3,
	flying: bool,
	tip: Vector3,
	life_sec: float = DEFAULT_LIFE_SEC,
	width_near: float = 0.14,
	width_far: float = 0.56,
	alpha_scale: float = 0.72
) -> int:
	var chain: Array[Vector3] = pts.duplicate()
	var chain_ages: Array[float] = ages.duplicate()
	if flying and (chain.is_empty() or chain[chain.size() - 1].distance_squared_to(tip) > 0.02):
		chain.append(tip)
		chain_ages.append(0.0)
	if chain.size() < 2:
		return 0
	var last_i := chain.size() - 1
	var segs := 0
	var began := false
	for k: int in last_i:
		var p0 := chain[k]
		var p1 := chain[k + 1]
		var seg := p1 - p0
		if seg.length_squared() < 0.0001:
			continue
		if not began:
			im.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
			began = true
		var a0 := clampf(chain_ages[k] / life_sec, 0.0, 1.0)
		var a1 := clampf(chain_ages[k + 1] / life_sec, 0.0, 1.0)
		var w0 := lerpf(width_near, width_far, a0)
		var w1 := lerpf(width_near, width_far, a1)
		var al0 := (1.0 - a0) * (1.0 - a0) * alpha_scale
		var al1 := (1.0 - a1) * (1.0 - a1) * alpha_scale
		var side0 := seg.cross(cam_pos - p0)
		side0 = side0.normalized() if side0.length_squared() > 0.0001 else Vector3.RIGHT
		var side1 := seg.cross(cam_pos - p1)
		side1 = side1.normalized() if side1.length_squared() > 0.0001 else side0
		var c0 := Color(0.95, 0.92, 0.88, al0)
		var c1 := Color(0.98, 0.94, 0.86, al1)
		var u0 := float(k) / float(last_i)
		var u1 := float(k + 1) / float(last_i)
		im.surface_set_color(c0)
		im.surface_set_uv(Vector2(u0, 0.0))
		im.surface_add_vertex(p0 - side0 * w0)
		im.surface_set_color(c0)
		im.surface_set_uv(Vector2(u0, 1.0))
		im.surface_add_vertex(p0 + side0 * w0)
		im.surface_set_color(c1)
		im.surface_set_uv(Vector2(u1, 1.0))
		im.surface_add_vertex(p1 + side1 * w1)
		im.surface_set_color(c0)
		im.surface_set_uv(Vector2(u0, 0.0))
		im.surface_add_vertex(p0 - side0 * w0)
		im.surface_set_color(c1)
		im.surface_set_uv(Vector2(u1, 1.0))
		im.surface_add_vertex(p1 + side1 * w1)
		im.surface_set_color(c1)
		im.surface_set_uv(Vector2(u1, 0.0))
		im.surface_add_vertex(p1 - side1 * w1)
		segs += 1
	if began:
		im.surface_end()
	return segs


## Advances one pooled parabolic missile and updates its continuous aging smoke ribbon.
static func step_missile_entry(
	entry: Dictionary,
	delta: float,
	cam_pos: Vector3,
	trail_alpha: float,
	life: float,
	hold: float,
	step_dist: float,
	max_pts: int,
	sub_dt: float
) -> bool:
	var age: float = float(entry["age"]) + delta
	entry["age"] = age
	var flight: float = float(entry["flight"])
	var root: Node3D = entry["root"]
	var head: MeshInstance3D = entry["head"]
	var ribbon: ImmediateMesh = entry["ribbon"]
	var pts: Array[Vector3] = entry["pts"]
	var ages: Array[float] = entry["ages"]
	age_and_prune(pts, ages, delta, life)
	var flying := bool(entry["flying"])
	var hit_now := false
	if flying:
		var t := clampf(age / flight, 0.0, 1.0)
		var sample_t := float(entry["sample_t"])
		var start: Vector3 = entry["start"]
		var end: Vector3 = entry["end"]
		var arc: float = float(entry["arc"])
		# WHY: fixed parametric cursor ensures low and high FPS sample identical exhaust arcs.
		var step_t := clampf(sub_dt / maxf(flight, 0.05), 0.02, 0.08)
		while sample_t + step_t <= t:
			sample_t += step_t
			var sp := start.lerp(end, sample_t) + Vector3.UP * (sin(sample_t * PI) * arc)
			append_sampled(pts, ages, sp, step_dist, max_pts)
		if t >= 1.0 and sample_t < 1.0:
			append_sampled(pts, ages, end, step_dist, max_pts)
			sample_t = 1.0
		entry["sample_t"] = sample_t
		var pos := start.lerp(end, t) + Vector3.UP * (sin(t * PI) * arc)
		var next_t := minf(t + 0.05, 1.0)
		var next_pos := start.lerp(end, next_t) + Vector3.UP * (sin(next_t * PI) * arc)
		var dir := next_pos - pos
		if dir.length_squared() > 0.0001:
			var up := Vector3.UP if absf(dir.normalized().y) < 0.96 else Vector3.RIGHT
			root.look_at_from_position(pos, pos + dir, up)
		else:
			root.position = pos
		if t >= 1.0:
			entry["flying"] = false
			flying = false
			head.visible = false
			hit_now = true
	ribbon.clear_surfaces()
	var segs := 0
	if pts.size() >= 2 or (flying and pts.size() == 1):
		segs = emit(
			ribbon, pts, ages, cam_pos, flying, root.position, life, 0.11, 0.44, trail_alpha
		)
	entry["segs"] = segs
	if not flying and (age >= flight + hold or pts.is_empty()):
		entry["active"] = false
		root.visible = false
		ribbon.clear_surfaces()
		entry["segs"] = 0
	return hit_now
