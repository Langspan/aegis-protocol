## One pooled explosion instance with dual-scale presentation layers:
## fire, flash, sparks, airborne debris, radial shockwave dust ring, smoke column,
## and close-only rising heat shimmer driven by Presentation blend t.
class_name ExplosionFx
extends Node3D

const RING_DURATION := 0.45
const SHIMMER_SHADER := "res://scripts/gameplay/heat_shimmer.gdshader"
const SHIMMER_T_CUTOFF := 0.55
const SHIMMER_DURATION := 2.4

const FIRE_RATIO_STRATEGIC := 0.25
const FLASH_RATIO_STRATEGIC := 0.38
const SPARK_RATIO_STRATEGIC := 0.18
const DEBRIS_RATIO_STRATEGIC := 0.20
const DUST_RATIO_STRATEGIC := 0.12
const SMOKE_RATIO_STRATEGIC := 0.25

var age := 99.0
var duration := 9.0
var _fire: GPUParticles3D
var _flash: GPUParticles3D
var _sparks: GPUParticles3D
var _debris: GPUParticles3D
var _dust: GPUParticles3D
var _smoke: GPUParticles3D
var _ring: MeshInstance3D
var _ring_mat: StandardMaterial3D
var _shimmer: MeshInstance3D
var _shimmer_mat: ShaderMaterial
var _ring_scale := 1.0
var _big := false
var _smoke_active := false


func setup(assets: VfxAssets, big: bool) -> void:
	_big = big
	SmokeBillowAssets.configure_explosion_billows(assets)
	var s := 1.7 if big else 0.85
	duration = 5.4 if big else 3.6
	_fire = _make_fire(assets, s, big)
	_flash = _make_flash(assets, s, big)
	_sparks = _make_sparks(assets, s, big)
	_debris = _make_debris(assets, s, big)
	_dust = _make_shockwave_dust(assets, s, big)
	_smoke = _make_smoke(assets, s, big)
	for em: GPUParticles3D in [_fire, _flash, _sparks, _debris, _dust, _smoke]:
		add_child(em)
	if big:
		_ring_mat = assets.ring_mat.duplicate() as StandardMaterial3D
		_ring = MeshInstance3D.new()
		_ring.mesh = assets.ring_mesh
		_ring.material_override = _ring_mat
		_ring.position.y = 0.16
		_ring.visible = false
		add_child(_ring)
	_shimmer_mat = ShaderMaterial.new()
	_shimmer_mat.shader = load(SHIMMER_SHADER)
	_shimmer = MeshInstance3D.new()
	_shimmer.mesh = assets.quad_mesh
	_shimmer.material_override = _shimmer_mat
	_shimmer.scale = Vector3.ONE * (4.6 if big else 2.2)
	_shimmer.position.y = 1.6 if big else 0.9
	_shimmer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_shimmer.visible = false
	add_child(_shimmer)
	sync_presentation()
	visible = false


func trigger(at: Vector3, scale_mul := 1.0, emit_smoke := true) -> void:
	position = at
	scale = Vector3.ONE * scale_mul
	age = 0.0
	visible = true
	_smoke_active = emit_smoke
	sync_presentation()
	for emitter: GPUParticles3D in [_fire, _flash, _sparks, _debris, _dust]:
		emitter.emitting = false
		emitter.restart()
		emitter.emitting = true
	_smoke.emitting = false
	if emit_smoke:
		_smoke.restart()
		_smoke.emitting = true
	if _ring != null:
		_ring_scale = 1.0
		_ring.scale = Vector3(1.0, 1.0, 1.0)
		_ring_mat.albedo_color = Color(1.7, 1.25, 0.78, 0.85)
		_ring.visible = true
	_update_shimmer()


## Syncs particle density ratios and close-only heat shimmer with Presentation blend t and preset.
func sync_presentation() -> void:
	var t := Presentation.blend_t()
	var gs := GraphicsSettings.vfx_scale()
	if _fire != null:
		_fire.amount_ratio = clampf(lerpf(1.0, FIRE_RATIO_STRATEGIC, t) * gs, 0.0, 1.0)
	if _flash != null:
		_flash.amount_ratio = clampf(lerpf(1.0, FLASH_RATIO_STRATEGIC, t) * gs, 0.0, 1.0)
	if _sparks != null:
		# WHY: cull micro-sparks cleanly at 40 m strategic zoom while keeping full burst at 4 m.
		_sparks.amount_ratio = clampf(
			lerpf(0.0, 1.0, Presentation.micro_vfx_weight()) * gs, 0.0, 1.0
		)
		_sparks.emitting = _sparks.emitting and _sparks.amount_ratio > 0.02
	if _debris != null:
		_debris.amount_ratio = clampf(lerpf(1.0, DEBRIS_RATIO_STRATEGIC, t) * gs, 0.0, 1.0)
	if _dust != null:
		_dust.amount_ratio = clampf(lerpf(1.0, DUST_RATIO_STRATEGIC, t) * gs, 0.0, 1.0)
	if _smoke != null:
		_smoke.amount_ratio = clampf(lerpf(1.0, SMOKE_RATIO_STRATEGIC, t) * gs, 0.0, 1.0)
	_update_shimmer()


## Effective active particle budget across all live sub-emitters on this explosion.
func active_particle_count() -> int:
	if not visible:
		return 0
	var total := 0
	for em: GPUParticles3D in [_fire, _flash, _sparks, _debris, _dust, _smoke]:
		if em != null and age < em.lifetime and (em != _smoke or _smoke_active):
			total += int(roundf(float(em.amount) * em.amount_ratio))
	return total


func is_shimmer_visible() -> bool:
	return visible and _shimmer != null and _shimmer.visible


func is_smoking() -> bool:
	return visible and _smoke_active and age < _smoke.lifetime


func stop_smoke() -> void:
	_smoke_active = false
	if _smoke != null:
		_smoke.emitting = false


func reset_idle() -> void:
	age = duration + 1.0
	visible = false
	_smoke_active = false
	for emitter: GPUParticles3D in [_fire, _flash, _sparks, _debris, _dust, _smoke]:
		emitter.emitting = false
	if _ring != null:
		_ring.visible = false
	if _shimmer != null:
		_shimmer.visible = false


func _process(delta: float) -> void:
	if not visible:
		return
	age += delta
	if _ring != null and _ring.visible:
		var t := clampf(age / RING_DURATION, 0.0, 1.0)
		var r := lerpf(1.2, 11.5, 1.0 - pow(1.0 - t, 2.5)) * _ring_scale
		_ring.scale = Vector3(r, 1.0, r)
		_ring_mat.albedo_color.a = (1.0 - t) * (1.0 - t) * 0.85
		if t >= 1.0:
			_ring.visible = false
	_update_shimmer()
	if age >= duration:
		visible = false


func _update_shimmer() -> void:
	if _shimmer == null or _shimmer_mat == null:
		return
	var close_w := 1.0 - smoothstep(0.0, SHIMMER_T_CUTOFF, Presentation.blend_t())
	var time_w := clampf(1.0 - age / SHIMMER_DURATION, 0.0, 1.0)
	var active := visible and close_w > 0.05 and time_w > 0.02
	_shimmer.visible = active
	if active:
		_shimmer_mat.set_shader_parameter("intensity", close_w * time_w)


func _make_fire(assets: VfxAssets, s: float, big: bool) -> GPUParticles3D:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.4 * s
	pm.direction = Vector3(0.0, 1.0, 0.0)
	pm.spread = 82.0
	pm.initial_velocity_min = 1.8 * s
	pm.initial_velocity_max = 5.2 * s
	pm.damping_min = 4.8
	pm.damping_max = 7.4
	pm.gravity = Vector3(0.25, 2.3, 0.1)
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	pm.angular_velocity_min = -70.0
	pm.angular_velocity_max = 70.0
	pm.scale_min = 0.72 * s
	pm.scale_max = 1.38 * s
	pm.scale_curve = VfxAssets.curve_tex(
		[Vector2(0.0, 0.35), Vector2(0.18, 1.15), Vector2(0.55, 1.28), Vector2(1.0, 0.85)]
	)
	var fire_cols: Array[Color] = [
		Color(5.4, 4.2, 1.9, 0.98),
		Color(3.4, 1.65, 0.36, 0.94),
		Color(1.15, 0.34, 0.06, 0.85),
		Color(0.22, 0.14, 0.09, 0.72),
		Color(0.14, 0.13, 0.12, 0.44),
		Color(0.11, 0.10, 0.10, 0.0),
	]
	pm.color_ramp = VfxAssets.hdr_ramp([0.0, 0.12, 0.28, 0.50, 0.78, 1.0], fire_cols)
	return _particles(
		pm, assets.quad_mesh, assets.fire_mat, 48 if big else 26, 0.68 if big else 0.44, 0.94
	)


func _make_flash(assets: VfxAssets, s: float, big: bool) -> GPUParticles3D:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.25 * s
	pm.direction = Vector3(0.0, 1.0, 0.0)
	pm.spread = 45.0
	pm.initial_velocity_min = 0.5 * s
	pm.initial_velocity_max = 1.6 * s
	pm.gravity = Vector3(0.0, 0.6, 0.0)
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	pm.scale_min = 1.6 * s
	pm.scale_max = 2.4 * s
	pm.scale_curve = VfxAssets.curve_tex(
		[Vector2(0.0, 0.35), Vector2(0.28, 1.35), Vector2(1.0, 1.7)]
	)
	var flash_cols: Array[Color] = [
		Color(4.8, 3.6, 1.5, 0.90),
		Color(3.2, 1.35, 0.25, 0.70),
		Color(1.2, 0.32, 0.05, 0.24),
		Color(0.2, 0.04, 0.0, 0.0),
	]
	pm.color_ramp = VfxAssets.hdr_ramp([0.0, 0.25, 0.7, 1.0], flash_cols)
	return _particles(
		pm, assets.quad_mesh, assets.fire_add_mat, 8 if big else 5, 0.36 if big else 0.26, 0.98
	)


func _make_sparks(assets: VfxAssets, s: float, big: bool) -> GPUParticles3D:
	var pm := ParticleProcessMaterial.new()
	pm.particle_flag_align_y = true
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.25 * s
	pm.direction = Vector3(0.0, 1.0, 0.0)
	pm.spread = 76.0
	pm.initial_velocity_min = 6.0 * s
	pm.initial_velocity_max = 15.5 * s
	pm.damping_min = 0.9
	pm.damping_max = 2.0
	pm.gravity = Vector3(0.0, -15.0, 0.0)
	pm.scale_min = 0.42
	pm.scale_max = 0.98 if big else 0.74
	var spark_cols: Array[Color] = [
		Color(2.8, 2.1, 0.95, 1.0),
		Color(2.1, 0.92, 0.16, 0.92),
		Color(1.1, 0.28, 0.04, 0.6),
		Color(0.35, 0.06, 0.0, 0.0),
	]
	pm.color_ramp = VfxAssets.hdr_ramp([0.0, 0.35, 0.75, 1.0], spark_cols)
	return _particles(
		pm, assets.spark_mesh, assets.spark_mat, 96 if big else 44, 1.25 if big else 0.92, 0.96
	)


func _make_debris(assets: VfxAssets, s: float, big: bool) -> GPUParticles3D:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.35 * s
	pm.direction = Vector3(0.0, 1.0, 0.0)
	pm.spread = 62.0
	pm.initial_velocity_min = 4.5 * s
	pm.initial_velocity_max = 11.2 * s
	pm.gravity = Vector3(0.0, -18.5, 0.0)
	pm.angular_velocity_min = -360.0
	pm.angular_velocity_max = 360.0
	pm.scale_min = 0.15 if big else 0.11
	pm.scale_max = 0.34 if big else 0.24
	pm.color_ramp = VfxAssets.hdr_ramp(
		[0.0, 0.7, 1.0],
		[Color(0.2, 0.18, 0.16, 1.0), Color(0.15, 0.13, 0.12, 1.0), Color(0.15, 0.13, 0.12, 0.0)]
	)
	return _particles(
		pm, assets.debris_mesh, assets.debris_mat, 36 if big else 18, 1.25 if big else 0.95, 0.95
	)


func _make_shockwave_dust(assets: VfxAssets, s: float, big: bool) -> GPUParticles3D:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	pm.emission_ring_axis = Vector3(0.0, 1.0, 0.0)
	pm.emission_ring_radius = 1.05 * s
	pm.emission_ring_inner_radius = 0.35 * s
	pm.emission_ring_height = 0.08
	pm.direction = Vector3(0.0, 0.12, 0.0)
	pm.spread = 42.0
	pm.initial_velocity_min = 0.35 * s
	pm.initial_velocity_max = 1.25 * s
	pm.radial_velocity_min = 5.0 * s
	pm.radial_velocity_max = 10.2 * s
	pm.damping_min = 2.6
	pm.damping_max = 4.2
	pm.gravity = Vector3(0.45, -0.55, 0.20)
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	pm.anim_offset_min = 0.0
	pm.anim_offset_max = 1.0
	pm.scale_min = 2.05 * s
	pm.scale_max = 3.45 * s
	pm.scale_curve = VfxAssets.curve_tex(
		[Vector2(0.0, 0.52), Vector2(0.32, 1.15), Vector2(1.0, 1.80)]
	)
	var dust_cols: Array[Color] = [
		Color(0.95, 0.93, 0.89, 0.0),
		Color(0.94, 0.91, 0.86, 0.48),
		Color(0.90, 0.87, 0.83, 0.28),
		Color(0.86, 0.84, 0.80, 0.0),
	]
	pm.color_ramp = VfxAssets.hdr_ramp([0.0, 0.14, 0.58, 1.0], dust_cols)
	var p := _particles(
		pm, assets.quad_mesh, assets.soft_dust_mat, 18 if big else 10, 2.5 if big else 1.7, 0.92
	)
	p.position.y = 0.18
	return p


func _make_smoke(assets: VfxAssets, s: float, big: bool) -> GPUParticles3D:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.65 * s
	pm.direction = Vector3(0.18, 1.0, 0.09)
	pm.spread = 32.0
	pm.initial_velocity_min = 1.05 * s
	pm.initial_velocity_max = 2.2 * s
	pm.damping_min = 0.72
	pm.damping_max = 1.25
	pm.gravity = Vector3(0.90, 0.65, 0.38)
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	pm.angular_velocity_min = -12.0
	pm.angular_velocity_max = 12.0
	pm.anim_offset_min = 0.0
	pm.anim_offset_max = 1.0
	pm.scale_min = 1.85 * s
	pm.scale_max = 3.10 * s
	pm.scale_curve = VfxAssets.curve_tex(
		[Vector2(0.0, 0.52), Vector2(0.28, 1.14), Vector2(0.68, 1.66), Vector2(1.0, 2.08)]
	)
	var smoke_cols: Array[Color] = [
		Color(0.66, 0.63, 0.59, 0.0),
		Color(0.62, 0.61, 0.59, 0.56),
		Color(0.70, 0.69, 0.67, 0.38),
		Color(0.76, 0.75, 0.73, 0.18),
		Color(0.80, 0.79, 0.77, 0.0),
	]
	pm.color_ramp = VfxAssets.hdr_ramp([0.0, 0.10, 0.36, 0.72, 1.0], smoke_cols)
	return _particles(
		pm,
		assets.quad_mesh,
		assets.soft_dark_smoke_mat,
		14 if big else 8,
		4.6 if big else 3.1,
		0.24
	)


func _particles(
	pm: ParticleProcessMaterial,
	mesh: Mesh,
	mat: Material,
	amount: int,
	life: float,
	explosiveness: float
) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.process_material = pm
	p.draw_pass_1 = mesh
	p.material_override = mat
	p.amount = amount
	p.lifetime = life
	p.one_shot = true
	p.explosiveness = explosiveness
	p.local_coords = true
	p.emitting = false
	p.position.y = 0.45
	p.visibility_aabb = AABB(Vector3(-24.0, -4.0, -24.0), Vector3(48.0, 42.0, 48.0))
	return p
