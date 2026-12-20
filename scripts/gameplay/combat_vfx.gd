## Whole-game tactical combat VFX: pinpoint HDR countermeasure flares (FlareVfx),
## soft billowing grey-brown tactical smoke screens, heavy-gun muzzle smoke,
## close-only infantry puffs, and throttled vehicle dust scaled by Presentation.zoom_t().
class_name CombatVfx
extends Node3D

const SMOKE_SCREEN_POOL := 4
const SMOKE_SCREEN_PARTICLES := 18
const SMOKE_SCREEN_EMIT_SEC := 10.0
const SMOKE_SCREEN_HOLD_SEC := 16.5
const MUZZLE_PUFF_POOL := 16
const MUZZLE_PUFF_PARTICLES := 6
const VEHICLE_DUST_POOL := 10
const VEHICLE_DUST_PARTICLES := 6
const VEHICLE_DUST_COOLDOWN := 0.16

var _assets: VfxAssets
var _biome: String = "desert"
var _flares := FlareVfx.new()
var _smoke_screen_mat: ShaderMaterial
var _muzzle_smoke_mat: ShaderMaterial
var _veh_dust_mat: ShaderMaterial
var _smoke_screens: Array[Dictionary] = []
var _smoke_cursor := 0
var _muzzle_puffs: Array[Dictionary] = []
var _muzzle_cursor := 0
var _veh_dusts: Array[Dictionary] = []
var _veh_dust_cursor := 0
var _veh_dust_timer := 0.0


func setup(assets: VfxAssets) -> void:
	_assets = assets
	_flares.name = "Flares"
	add_child(_flares)
	_flares.setup(assets)
	_smoke_screen_mat = assets.make_billow_smoke_mat(
		Color(0.58, 0.56, 0.51, 0.86), 0.65, 0.56, 1.18, 0.18
	)
	_muzzle_smoke_mat = assets.make_billow_smoke_mat(
		Color(0.66, 0.64, 0.60, 0.52), 0.45, 0.56, 1.40, 0.24
	)
	var dc := _dust_color()
	_veh_dust_mat = assets.make_billow_smoke_mat(
		Color(dc.r, dc.g, dc.b, 0.46), 0.48, 0.60, 1.22, 0.22
	)
	var scr := _make_pm("screen")
	var muz := _make_pm("muzzle")
	var dst := _make_pm("dust")
	for i: int in SMOKE_SCREEN_POOL:
		var sp := _make_gpu_p(
			"SmokeScreen_%d" % i, _smoke_screen_mat, scr, SMOKE_SCREEN_PARTICLES, 6.6, 24.0, false
		)
		add_child(sp)
		_smoke_screens.append(
			{"node": sp, "active": false, "age": 0.0, "life": SMOKE_SCREEN_HOLD_SEC}
		)
	for i: int in MUZZLE_PUFF_POOL:
		var mp := _make_gpu_p(
			"MuzzleSmoke_%d" % i, _muzzle_smoke_mat, muz, MUZZLE_PUFF_PARTICLES, 1.35, 8.0, true
		)
		add_child(mp)
		_muzzle_puffs.append({"node": mp, "active": false, "age": 0.0, "life": 1.6})
	for i: int in VEHICLE_DUST_POOL:
		var vp := _make_gpu_p(
			"VehicleDust_%d" % i, _veh_dust_mat, dst, VEHICLE_DUST_PARTICLES, 1.85, 8.0, true
		)
		add_child(vp)
		_veh_dusts.append({"node": vp, "active": false, "age": 0.0, "life": 2.0})
	sync_presentation()


func set_biome(biome: String) -> void:
	_biome = biome
	if _veh_dust_mat != null:
		var c := _dust_color()
		var prev: Color = _veh_dust_mat.get_shader_parameter("tint_color")
		_veh_dust_mat.set_shader_parameter("tint_color", Color(c.r, c.g, c.b, prev.a))


func clear_all() -> void:
	_flares.clear_all()
	for pool: Array[Dictionary] in [_smoke_screens, _muzzle_puffs, _veh_dusts]:
		for item: Dictionary in pool:
			item["active"] = false
			var p := item["node"] as GPUParticles3D
			p.emitting = false
			p.visible = false


func spawn_flares(origin: Vector3, forward_dir := Vector3.FORWARD) -> void:
	_flares.spawn(origin, forward_dir)


func spawn_smoke_screen(world_pos: Vector3, radius_mul := 1.0) -> void:
	if _smoke_screens.is_empty():
		return
	var sc := _smoke_screens[_smoke_cursor]
	_smoke_cursor = (_smoke_cursor + 1) % _smoke_screens.size()
	var p := sc["node"] as GPUParticles3D
	p.position = Vector3(world_pos.x, 0.55, world_pos.z)
	p.scale = Vector3.ONE * clampf(radius_mul, 0.7, 1.6)
	p.visible = true
	p.emitting = false
	p.restart()
	p.emitting = true
	sc["active"] = true
	sc["age"] = 0.0
	sync_presentation()


func spawn_muzzle_smoke(origin: Vector3, dir: Vector3, heavy: bool) -> void:
	if _muzzle_puffs.is_empty():
		return
	var micro_w := Presentation.micro_vfx_weight()
	if not heavy and micro_w <= 0.05:
		return
	var mp := _muzzle_puffs[_muzzle_cursor]
	_muzzle_cursor = (_muzzle_cursor + 1) % _muzzle_puffs.size()
	var p := mp["node"] as GPUParticles3D
	var fdir := dir.normalized() if dir.length_squared() > 0.001 else Vector3.FORWARD
	var up := Vector3.UP if absf(fdir.y) < 0.95 else Vector3.RIGHT
	p.look_at_from_position(origin, origin + fdir, up)
	p.scale = Vector3.ONE * (1.25 if heavy else 0.36)
	p.amount_ratio = (
		lerpf(1.0, 0.52, Presentation.zoom_t()) if heavy else clampf(0.45 * micro_w, 0.0, 1.0)
	)
	p.visible = true
	p.emitting = false
	p.restart()
	p.emitting = true
	mp["active"] = true
	mp["age"] = 0.0
	mp["life"] = 1.65 if heavy else 0.78


func pulse_vehicle_dust(world_pos: Vector3, yaw: float) -> void:
	if _veh_dusts.is_empty() or _veh_dust_timer > 0.0:
		return
	_veh_dust_timer = VEHICLE_DUST_COOLDOWN
	var vd := _veh_dusts[_veh_dust_cursor]
	_veh_dust_cursor = (_veh_dust_cursor + 1) % _veh_dusts.size()
	var back := Vector3(sin(yaw), 0.0, cos(yaw)) * 0.95
	var p := vd["node"] as GPUParticles3D
	p.position = Vector3(world_pos.x + back.x, 0.18, world_pos.z + back.z)
	p.visible = true
	p.emitting = false
	p.restart()
	p.emitting = true
	vd["active"] = true
	vd["age"] = 0.0
	p.amount_ratio = lerpf(1.0, 0.32, Presentation.zoom_t())


func active_particle_count() -> int:
	var total := _flares.active_particle_count()
	for pool: Array[Dictionary] in [_smoke_screens, _muzzle_puffs, _veh_dusts]:
		for item: Dictionary in pool:
			if bool(item["active"]):
				var p := item["node"] as GPUParticles3D
				total += int(roundf(float(p.amount) * p.amount_ratio))
	return total


## Returns the flare core mesh radius and HDR color (used by visual regression tests).
func flare_core_info() -> Dictionary:
	return _flares.core_info()


func sync_presentation() -> void:
	_flares.sync_presentation()
	var zt := Presentation.zoom_t()
	var screen_r := lerpf(1.0, 0.56, zt)
	for sc: Dictionary in _smoke_screens:
		(sc["node"] as GPUParticles3D).amount_ratio = screen_r
	if _smoke_screen_mat != null:
		_smoke_screen_mat.set_shader_parameter(
			"tint_color", Color(0.58, 0.56, 0.51, lerpf(0.86, 0.62, zt))
		)
	var dust_r := lerpf(1.0, 0.32, zt)
	for vd: Dictionary in _veh_dusts:
		(vd["node"] as GPUParticles3D).amount_ratio = dust_r
	if _veh_dust_mat != null:
		var c := _dust_color()
		var dust_tint := Color(c.r, c.g, c.b, lerpf(0.46, 0.22, zt))
		_veh_dust_mat.set_shader_parameter("tint_color", dust_tint)


func _process(delta: float) -> void:
	if _veh_dust_timer > 0.0:
		_veh_dust_timer = maxf(_veh_dust_timer - delta, 0.0)
	var cam := get_viewport().get_camera_3d() if get_viewport() != null else null
	var cam_pos := cam.global_position if cam != null else Vector3(0.0, 12.0, 12.0)
	_flares.step(delta, cam_pos)
	_step_timed_pool(_smoke_screens, delta, SMOKE_SCREEN_EMIT_SEC)
	_step_timed_pool(_muzzle_puffs, delta, 99.0)
	_step_timed_pool(_veh_dusts, delta, 99.0)


func _step_timed_pool(pool: Array[Dictionary], delta: float, emit_cutoff: float) -> void:
	for entry: Dictionary in pool:
		if not bool(entry["active"]):
			continue
		var age := float(entry["age"]) + delta
		entry["age"] = age
		var p := entry["node"] as GPUParticles3D
		if age >= emit_cutoff:
			p.emitting = false
		if age >= float(entry["life"]):
			entry["active"] = false
			p.emitting = false
			p.visible = false


func _make_pm(kind: String) -> ParticleProcessMaterial:
	var pm := ParticleProcessMaterial.new()
	var is_scr := kind == "screen"
	var is_muz := kind == "muzzle"
	var is_dst := kind == "dust"
	if is_scr or is_dst:
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
		pm.emission_box_extents = Vector3(1.65, 0.30, 1.25) if is_scr else Vector3(0.55, 0.12, 0.35)
	pm.direction = (
		Vector3(0.18, 0.52, 0.08)
		if is_scr
		else (Vector3(0.0, 0.12, -1.0) if is_muz else Vector3(0.1, 0.30, 0.05))
	)
	pm.spread = 38.0 if is_scr else (28.0 if is_muz else 40.0)
	pm.initial_velocity_min = 0.25 if is_scr else (1.4 if is_muz else 0.35)
	pm.initial_velocity_max = 0.72 if is_scr else (3.4 if is_muz else 0.95)
	pm.damping_min = 0.55 if is_scr else (2.6 if is_muz else 1.1)
	pm.damping_max = 0.95 if is_scr else (4.2 if is_muz else 1.8)
	pm.gravity = (
		Vector3(0.24, 0.16, 0.10)
		if is_scr
		else (Vector3(0.16, 0.42, 0.06) if is_muz else Vector3(0.18, 0.18, 0.09))
	)
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	_apply_puff_profile(pm, is_scr, is_muz)
	return pm


func _apply_puff_profile(pm: ParticleProcessMaterial, is_scr: bool, is_muz: bool) -> void:
	var spin := 10.0 if is_scr else 20.0
	pm.angular_velocity_min = -spin
	pm.angular_velocity_max = spin
	pm.anim_offset_min = 0.0
	pm.anim_offset_max = 1.0
	# WHY: far fewer, larger overlapping puffs billow naturally instead of round cotton balls.
	pm.scale_min = 4.2 if is_scr else (0.68 if is_muz else 1.05)
	pm.scale_max = 6.8 if is_scr else (1.35 if is_muz else 1.95)
	var scale_pts: Array[Vector2] = [Vector2(0.0, 0.54), Vector2(0.35, 1.10), Vector2(1.0, 1.72)]
	pm.scale_curve = VfxAssets.curve_tex(scale_pts)
	var base := Color(0.66, 0.60, 0.50)
	if is_scr:
		base = Color(0.66, 0.64, 0.59)
	elif is_muz:
		base = Color(0.72, 0.69, 0.64)
	var peak_a := 0.88 if is_scr else (0.58 if is_muz else 0.48)
	var ramp_colors: Array[Color] = [
		Color(base, 0.0),
		Color(base, peak_a),
		Color(base.r * 0.92, base.g * 0.91, base.b * 0.89, peak_a * 0.72),
		Color(base.r * 0.86, base.g * 0.85, base.b * 0.83, 0.0),
	]
	pm.color_ramp = VfxAssets.hdr_ramp([0.0, 0.18, 0.70, 1.0], ramp_colors)


func _make_gpu_p(
	label: String,
	mat: Material,
	pm: ParticleProcessMaterial,
	amt: int,
	life: float,
	span: float,
	shot: bool
) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	if label != "":
		p.name = label
	p.process_material = pm
	p.draw_pass_1 = _assets.quad_mesh
	p.material_override = mat
	p.amount = amt
	p.lifetime = life
	p.one_shot = shot
	p.explosiveness = 0.88 if shot else 0.0
	p.local_coords = false
	p.emitting = false
	p.visible = not shot and label == ""
	p.visibility_aabb = AABB(Vector3(-span, -6.0, -span), Vector3(span * 2.0, 24.0, span * 2.0))
	return p


func _dust_color() -> Color:
	return Color(0.55, 0.50, 0.41) if _biome == "temperate" else Color(0.76, 0.66, 0.51)
