## Whole-game tactical combat VFX: pinpoint HDR countermeasure flares (FlareVfx),
## soft billowing grey-brown tactical smoke screens, heavy-gun muzzle smoke,
## close-only infantry puffs, and throttled vehicle dust scaled by Presentation.zoom_t().
class_name CombatVfx
extends Node3D

const SMOKE_SCREEN_POOL := 4
const SMOKE_SCREEN_PARTICLES := 12
const SMOKE_SCREEN_EMIT_SEC := 10.0
const SMOKE_SCREEN_HOLD_SEC := 16.5
const MUZZLE_PUFF_POOL := 16
const MUZZLE_PUFF_PARTICLES := 5
const VEHICLE_DUST_POOL := 10
const VEHICLE_DUST_PARTICLES := 4
const VEHICLE_DUST_COOLDOWN := 0.18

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
		Color(0.80, 0.79, 0.75, 0.58), 0.65, 0.72, 1.12, 0.28
	)
	_smoke_screen_mat.set_shader_parameter("puff_aspect", Vector2(1.78, 0.80))
	_smoke_screen_mat.set_shader_parameter("rotation_scale", 0.28)
	_muzzle_smoke_mat = assets.make_billow_smoke_mat(
		Color(0.84, 0.83, 0.80, 0.42), 0.45, 0.66, 1.35, 0.28
	)
	_muzzle_smoke_mat.set_shader_parameter("puff_aspect", Vector2(1.42, 0.88))
	var dc := _dust_color()
	_veh_dust_mat = assets.make_billow_smoke_mat(
		Color(dc.r, dc.g, dc.b, 0.42), 0.42, 0.72, 1.15, 0.30
	)
	_veh_dust_mat.set_shader_parameter("puff_aspect", Vector2(1.95, 0.64))
	_veh_dust_mat.set_shader_parameter("rotation_scale", 0.20)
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


func spawn_flares(origin: Vector3, forward_dir := Vector3.FORWARD, entity_id := -1) -> bool:
	return _flares.spawn(origin, forward_dir, entity_id)


func active_flare_salvo_count() -> int:
	return _flares.active_salvo_count()


func flare_max_apex_above_origin() -> float:
	return _flares.max_apex_above_origin()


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
	var base_ratio := (
		lerpf(1.0, 0.52, Presentation.zoom_t()) if heavy else clampf(0.45 * micro_w, 0.0, 1.0)
	)
	p.amount_ratio = clampf(base_ratio * GraphicsSettings.vfx_scale(), 0.0, 1.0)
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
	p.amount_ratio = clampf(
		lerpf(1.0, 0.32, Presentation.zoom_t()) * GraphicsSettings.vfx_scale(), 0.0, 1.0
	)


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
	var gs := GraphicsSettings.vfx_scale()
	var screen_r := clampf(lerpf(1.0, 0.56, zt) * gs, 0.0, 1.0)
	for sc: Dictionary in _smoke_screens:
		(sc["node"] as GPUParticles3D).amount_ratio = screen_r
	if _smoke_screen_mat != null:
		_smoke_screen_mat.set_shader_parameter(
			"tint_color", Color(0.80, 0.79, 0.75, lerpf(0.58, 0.36, zt))
		)
	var dust_r := clampf(lerpf(1.0, 0.32, zt) * gs, 0.0, 1.0)
	for vd: Dictionary in _veh_dusts:
		(vd["node"] as GPUParticles3D).amount_ratio = dust_r
	if _veh_dust_mat != null:
		var c := _dust_color()
		var dust_tint := Color(c.r, c.g, c.b, lerpf(0.42, 0.18, zt))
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
		pm.emission_box_extents = Vector3(2.8, 0.22, 2.2) if is_scr else Vector3(0.85, 0.08, 0.55)
	pm.direction = (
		Vector3(0.24, 0.20, 0.10)
		if is_scr
		else (Vector3(0.0, 0.12, -1.0) if is_muz else Vector3(0.18, 0.08, 0.08))
	)
	pm.spread = 32.0 if is_scr else (28.0 if is_muz else 32.0)
	pm.initial_velocity_min = 0.22 if is_scr else (1.4 if is_muz else 0.25)
	pm.initial_velocity_max = 0.68 if is_scr else (3.2 if is_muz else 0.72)
	pm.damping_min = 0.55 if is_scr else (2.6 if is_muz else 1.2)
	pm.damping_max = 0.95 if is_scr else (4.2 if is_muz else 1.9)
	pm.gravity = (
		Vector3(0.32, 0.05, 0.14)
		if is_scr
		else (Vector3(0.16, 0.32, 0.06) if is_muz else Vector3(0.24, -0.04, 0.12))
	)
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	_apply_puff_profile(pm, is_scr, is_muz)
	return pm


func _apply_puff_profile(pm: ParticleProcessMaterial, is_scr: bool, is_muz: bool) -> void:
	var spin := 8.0 if is_scr else 16.0
	pm.angular_velocity_min = -spin
	pm.angular_velocity_max = spin
	pm.anim_offset_min = 0.0
	pm.anim_offset_max = 1.0
	# WHY: fewer, larger stretched puffs billow and drift naturally instead of round cotton balls.
	pm.scale_min = 4.8 if is_scr else (0.72 if is_muz else 1.65)
	pm.scale_max = 7.4 if is_scr else (1.40 if is_muz else 2.65)
	var scale_pts: Array[Vector2] = [Vector2(0.0, 0.56), Vector2(0.35, 1.12), Vector2(1.0, 1.78)]
	pm.scale_curve = VfxAssets.curve_tex(scale_pts)
	var base := Color(0.96, 0.94, 0.91)
	if is_scr:
		base = Color(0.95, 0.95, 0.93)
	elif is_muz:
		base = Color(0.96, 0.95, 0.92)
	var peak_a := 0.58 if is_scr else (0.46 if is_muz else 0.38)
	var ramp_colors: Array[Color] = [
		Color(base, 0.0),
		Color(base, peak_a),
		Color(base.r * 0.94, base.g * 0.93, base.b * 0.91, peak_a * 0.65),
		Color(base.r * 0.88, base.g * 0.87, base.b * 0.85, 0.0),
	]
	pm.color_ramp = VfxAssets.hdr_ramp([0.0, 0.16, 0.66, 1.0], ramp_colors)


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
	return Color(0.78, 0.74, 0.67) if _biome == "temperate" else Color(0.88, 0.82, 0.70)
