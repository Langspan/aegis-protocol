## One pooled explosion instance: additive fireball, sparks, debris, shockwave ring
## and a rising dark smoke column that lingers 6-10 seconds.
class_name ExplosionFx
extends Node3D

const RING_DURATION := 0.45

var age := 99.0
var duration := 9.0
var _fire: GPUParticles3D
var _flash: GPUParticles3D
var _sparks: GPUParticles3D
var _debris: GPUParticles3D
var _smoke: GPUParticles3D
var _ring: MeshInstance3D
var _ring_mat: StandardMaterial3D
var _ring_scale := 1.0
var _big := false
var _smoke_active := false


func setup(assets: VfxAssets, big: bool) -> void:
	_big = big
	var s := 1.7 if big else 0.85
	duration = 5.4 if big else 3.6
	_fire = _make_fire(assets, s, big)
	_flash = _make_flash(assets, s, big)
	_sparks = _make_sparks(assets, s, big)
	_debris = _make_debris(assets, s, big)
	_smoke = _make_smoke(assets, s, big)
	add_child(_fire)
	add_child(_flash)
	add_child(_sparks)
	add_child(_debris)
	add_child(_smoke)
	if big:
		_ring_mat = assets.ring_mat.duplicate() as StandardMaterial3D
		_ring = MeshInstance3D.new()
		_ring.mesh = assets.ring_mesh
		_ring.material_override = _ring_mat
		_ring.position.y = 0.16
		_ring.visible = false
		add_child(_ring)
	visible = false


func trigger(at: Vector3, scale_mul := 1.0, emit_smoke := true) -> void:
	position = at
	scale = Vector3.ONE * scale_mul
	age = 0.0
	visible = true
	_smoke_active = emit_smoke
	for emitter: GPUParticles3D in [_fire, _flash, _sparks, _debris]:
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
	for emitter: GPUParticles3D in [_fire, _flash, _sparks, _debris, _smoke]:
		emitter.emitting = false
	if _ring != null:
		_ring.visible = false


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
	if age >= duration:
		visible = false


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
	pm.scale_min = 1.15 * s
	pm.scale_max = 2.05 * s
	pm.scale_curve = VfxAssets.curve_tex(
		[Vector2(0.0, 0.32), Vector2(0.2, 1.25), Vector2(0.58, 1.55), Vector2(1.0, 1.1)]
	)
	var fire_cols: Array[Color] = [
		Color(3.4, 2.6, 1.25, 0.96),
		Color(2.6, 1.15, 0.18, 0.95),
		Color(1.75, 0.42, 0.05, 0.9),
		Color(0.75, 0.14, 0.02, 0.72),
		Color(0.2, 0.06, 0.03, 0.35),
		Color(0.12, 0.08, 0.06, 0.0),
	]
	pm.color_ramp = VfxAssets.hdr_ramp([0.0, 0.14, 0.36, 0.68, 0.88, 1.0], fire_cols)
	return _particles(
		pm, assets.quad_mesh, assets.fire_mat, 24 if big else 14, 0.82 if big else 0.55, 0.92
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
		Color(2.6, 2.0, 0.95, 0.85),
		Color(2.1, 0.95, 0.2, 0.65),
		Color(1.0, 0.28, 0.04, 0.22),
		Color(0.2, 0.04, 0.0, 0.0),
	]
	pm.color_ramp = VfxAssets.hdr_ramp([0.0, 0.25, 0.7, 1.0], flash_cols)
	return _particles(
		pm, assets.quad_mesh, assets.fire_add_mat, 4 if big else 3, 0.34 if big else 0.24, 0.98
	)


func _make_sparks(assets: VfxAssets, s: float, big: bool) -> GPUParticles3D:
	var pm := ParticleProcessMaterial.new()
	pm.particle_flag_align_y = true
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.25 * s
	pm.direction = Vector3(0.0, 1.0, 0.0)
	pm.spread = 74.0
	pm.initial_velocity_min = 6.0 * s
	pm.initial_velocity_max = 14.5 * s
	pm.damping_min = 0.9
	pm.damping_max = 2.0
	pm.gravity = Vector3(0.0, -15.0, 0.0)
	pm.scale_min = 0.42
	pm.scale_max = 0.95 if big else 0.72
	var spark_cols: Array[Color] = [
		Color(2.6, 2.0, 0.9, 1.0),
		Color(2.0, 0.9, 0.16, 0.92),
		Color(1.1, 0.28, 0.04, 0.6),
		Color(0.35, 0.06, 0.0, 0.0),
	]
	pm.color_ramp = VfxAssets.hdr_ramp([0.0, 0.35, 0.75, 1.0], spark_cols)
	return _particles(
		pm, assets.spark_mesh, assets.spark_mat, 34 if big else 16, 1.15 if big else 0.85, 0.96
	)


func _make_debris(assets: VfxAssets, s: float, big: bool) -> GPUParticles3D:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.35 * s
	pm.direction = Vector3(0.0, 1.0, 0.0)
	pm.spread = 60.0
	pm.initial_velocity_min = 4.5 * s
	pm.initial_velocity_max = 10.5 * s
	pm.gravity = Vector3(0.0, -18.5, 0.0)
	pm.angular_velocity_min = -360.0
	pm.angular_velocity_max = 360.0
	pm.scale_min = 0.35 if big else 0.28
	pm.scale_max = 0.82 if big else 0.56
	pm.color_ramp = VfxAssets.hdr_ramp(
		[0.0, 0.7, 1.0],
		[Color(0.2, 0.18, 0.16, 1.0), Color(0.15, 0.13, 0.12, 1.0), Color(0.15, 0.13, 0.12, 0.0)]
	)
	return _particles(
		pm, assets.debris_mesh, assets.debris_mat, 14 if big else 7, 1.15 if big else 0.9, 0.95
	)


func _make_smoke(assets: VfxAssets, s: float, big: bool) -> GPUParticles3D:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.45 * s
	pm.direction = Vector3(0.14, 1.0, 0.07)
	pm.spread = 26.0
	pm.initial_velocity_min = 1.8 * s
	pm.initial_velocity_max = 3.8 * s
	pm.damping_min = 0.55
	pm.damping_max = 1.05
	pm.gravity = Vector3(1.0, 1.25, 0.45)
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	pm.angular_velocity_min = -20.0
	pm.angular_velocity_max = 20.0
	pm.scale_min = 0.78 * s
	pm.scale_max = 1.32 * s
	pm.scale_curve = VfxAssets.curve_tex(
		[Vector2(0.0, 0.48), Vector2(0.22, 1.1), Vector2(0.65, 1.6), Vector2(1.0, 1.9)]
	)
	var smoke_cols: Array[Color] = [
		Color(0.36, 0.20, 0.10, 0.0),
		Color(0.16, 0.15, 0.14, 0.74),
		Color(0.22, 0.21, 0.20, 0.52),
		Color(0.30, 0.28, 0.26, 0.22),
		Color(0.38, 0.36, 0.34, 0.0),
	]
	pm.color_ramp = VfxAssets.hdr_ramp([0.0, 0.08, 0.32, 0.70, 1.0], smoke_cols)
	return _particles(
		pm, assets.quad_mesh, assets.dark_smoke_mat, 18 if big else 10, 4.0 if big else 2.8, 0.30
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
