## Burning damage visuals for buildings: fire + smoke under 50% HP,
## heavy black smoke and roaring flames under 25% HP.
class_name DamageFire
extends Node3D

var _level := 0
var _fire: GPUParticles3D
var _smoke: GPUParticles3D
var _heavy_smoke: GPUParticles3D
var _embers: GPUParticles3D


func setup(assets: VfxAssets, footprint: Vector2i) -> void:
	var span := Vector2(footprint) * WorldSpace.CELL_SIZE
	var ext := Vector3(maxf(span.x * 0.28, 0.5), 0.35, maxf(span.y * 0.28, 0.5))
	position.y = 0.9
	_fire = _make_fire(assets, ext)
	_smoke = _make_smoke(assets, ext, false)
	_heavy_smoke = _make_smoke(assets, ext * 1.15, true)
	_embers = _make_embers(assets, ext)
	add_child(_fire)
	add_child(_smoke)
	add_child(_heavy_smoke)
	add_child(_embers)
	visible = false


## Sets damage state: 0 = healthy, 1 = below 50% HP, 2 = below 25% HP.
func set_level(level: int) -> void:
	if level == _level:
		return
	_level = level
	if level <= 0:
		_fire.emitting = false
		_smoke.emitting = false
		_heavy_smoke.emitting = false
		_embers.emitting = false
		return
	visible = true
	_fire.emitting = true
	_smoke.emitting = true
	_heavy_smoke.emitting = level >= 2
	_embers.emitting = level >= 2
	var pm := _fire.process_material as ParticleProcessMaterial
	if pm != null:
		pm.scale_min = 1.65 if level >= 2 else 1.05
		pm.scale_max = 2.8 if level >= 2 else 1.85


func _make_fire(assets: VfxAssets, ext: Vector3) -> GPUParticles3D:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = ext
	pm.direction = Vector3(0.08, 1.0, 0.04)
	pm.spread = 22.0
	pm.initial_velocity_min = 1.4
	pm.initial_velocity_max = 3.0
	pm.gravity = Vector3(0.45, 1.8, 0.2)
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	pm.angular_velocity_min = -45.0
	pm.angular_velocity_max = 45.0
	pm.scale_min = 1.05
	pm.scale_max = 1.85
	pm.scale_curve = VfxAssets.curve_tex(
		[Vector2(0.0, 0.5), Vector2(0.35, 1.15), Vector2(0.75, 0.85), Vector2(1.0, 0.2)]
	)
	var fire_cols: Array[Color] = [
		Color(2.8, 1.95, 0.65, 0.0),
		Color(2.3, 0.85, 0.12, 0.9),
		Color(1.25, 0.26, 0.03, 0.75),
		Color(0.35, 0.08, 0.02, 0.35),
		Color(0.15, 0.05, 0.02, 0.0),
	]
	pm.color_ramp = VfxAssets.hdr_ramp([0.0, 0.22, 0.58, 0.85, 1.0], fire_cols)
	return _emitter(pm, assets.quad_mesh, assets.fire_mat, 18, 0.82)


func _make_smoke(assets: VfxAssets, ext: Vector3, heavy: bool) -> GPUParticles3D:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = ext
	pm.direction = Vector3(0.14, 1.0, 0.07)
	pm.spread = 20.0
	pm.initial_velocity_min = 1.8 if heavy else 1.3
	pm.initial_velocity_max = 3.2 if heavy else 2.2
	pm.damping_min = 0.2
	pm.damping_max = 0.45
	pm.gravity = Vector3(0.85, 0.9, 0.35)
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	pm.angular_velocity_min = -18.0
	pm.angular_velocity_max = 18.0
	pm.scale_min = 1.7 if heavy else 1.25
	pm.scale_max = 2.8 if heavy else 2.1
	pm.scale_curve = VfxAssets.curve_tex(
		[Vector2(0.0, 0.45), Vector2(0.28, 1.15), Vector2(0.75, 2.1), Vector2(1.0, 2.8)]
	)
	var darkness := 0.08 if heavy else 0.22
	var peak_a := 0.94 if heavy else 0.68
	var smoke_cols: Array[Color] = [
		Color(darkness, darkness, darkness, 0.0),
		Color(darkness, darkness * 0.96, darkness * 0.92, peak_a),
		Color(darkness + 0.06, darkness + 0.05, darkness + 0.05, peak_a * 0.65),
		Color(darkness + 0.14, darkness + 0.13, darkness + 0.12, 0.0),
	]
	pm.color_ramp = VfxAssets.hdr_ramp([0.0, 0.14, 0.6, 1.0], smoke_cols)
	var mat := assets.dark_smoke_mat if heavy else assets.smoke_mat
	return _emitter(pm, assets.quad_mesh, mat, 26 if heavy else 18, 5.2 if heavy else 4.0)


func _make_embers(assets: VfxAssets, ext: Vector3) -> GPUParticles3D:
	var pm := ParticleProcessMaterial.new()
	pm.particle_flag_align_y = true
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = ext
	pm.direction = Vector3(0.2, 1.0, 0.1)
	pm.spread = 35.0
	pm.initial_velocity_min = 2.8
	pm.initial_velocity_max = 6.0
	pm.gravity = Vector3(1.2, 0.6, 0.5)
	pm.scale_min = 0.25
	pm.scale_max = 0.55
	pm.color_ramp = VfxAssets.hdr_ramp(
		[0.0, 0.5, 1.0],
		[Color(4.5, 2.8, 0.8, 1.0), Color(2.8, 0.9, 0.15, 0.85), Color(0.8, 0.15, 0.02, 0.0)]
	)
	return _emitter(pm, assets.spark_mesh, assets.spark_mat, 18, 1.8)


func _emitter(
	pm: ParticleProcessMaterial, mesh: Mesh, mat: Material, amount: int, life: float
) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.process_material = pm
	p.draw_pass_1 = mesh
	p.material_override = mat
	p.amount = amount
	p.lifetime = life
	p.local_coords = false
	p.emitting = false
	p.visibility_aabb = AABB(Vector3(-18.0, -2.0, -18.0), Vector3(36.0, 32.0, 36.0))
	return p
