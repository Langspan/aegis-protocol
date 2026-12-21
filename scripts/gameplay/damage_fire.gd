## Burning damage visuals for buildings: fire + light smoke under 50% HP,
## stronger flames and capped charcoal smoke under 25% HP.
class_name DamageFire
extends Node3D

const MAX_ACTIVE_SMOKE := 4
const MAX_ACTIVE_EMBERS := 3
const EMBER_GRAVITY := -12.0
const EMBER_LIFE := 0.58
const SHIMMER_SHADER := "res://scripts/gameplay/heat_shimmer.gdshader"

static var _smoking_fires: Array[DamageFire] = []

var _level := 0
var _smoke_allowed := false
var _embers_allowed := false
var _fire: GPUParticles3D
var _smoke: GPUParticles3D
var _heavy_smoke: GPUParticles3D
var _embers: GPUParticles3D
var _shimmer: MeshInstance3D
var _shimmer_mat: ShaderMaterial


## Number of building DamageFire nodes currently allowed to emit smoke plumes.
static func active_smoke_count() -> int:
	_prune_smoking()
	var count := 0
	for df: DamageFire in _smoking_fires:
		if df._smoke_allowed and df._level > 0:
			count += 1
	return count


## Resets static smoke budget tracking (used between matches and in tests).
static func clear_smoke_budget() -> void:
	_smoking_fires.clear()


func _exit_tree() -> void:
	_smoking_fires.erase(self)
	_rebalance_smoke_budget()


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
	_shimmer_mat = ShaderMaterial.new()
	_shimmer_mat.shader = load(SHIMMER_SHADER)
	_shimmer = MeshInstance3D.new()
	_shimmer.mesh = assets.quad_mesh
	_shimmer.material_override = _shimmer_mat
	_shimmer.scale = Vector3(maxf(span.x * 0.65, 2.2), 3.0, 1.0)
	_shimmer.position.y = 1.4
	_shimmer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_shimmer.visible = false
	add_child(_shimmer)
	sync_presentation()
	visible = false


func _process(_delta: float) -> void:
	if _level > 0:
		sync_presentation()


## Scales building fire/smoke density and close-only heat shimmer from Presentation blend t.
func sync_presentation() -> void:
	var t := Presentation.blend_t()
	var ratio := lerpf(1.0, 0.32, t)
	for em: GPUParticles3D in [_fire, _smoke, _heavy_smoke, _embers]:
		if em != null:
			em.amount_ratio = ratio
	if _shimmer != null and _shimmer_mat != null:
		var close_w := 1.0 - smoothstep(0.0, 0.55, t)
		_shimmer.visible = _level > 0 and close_w > 0.05
		if _shimmer.visible:
			_shimmer_mat.set_shader_parameter("intensity", close_w * (0.95 if _level >= 2 else 0.6))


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
		_smoke_allowed = false
		_embers_allowed = false
		_smoking_fires.erase(self)
		_rebalance_smoke_budget()
		return
	visible = true
	_fire.emitting = true
	if not _smoking_fires.has(self):
		_smoking_fires.append(self)
	_rebalance_smoke_budget()
	var pm := _fire.process_material as ParticleProcessMaterial
	if pm != null:
		pm.scale_min = 1.35 if level >= 2 else 0.90
		pm.scale_max = 2.25 if level >= 2 else 1.55


func is_emitting_smoke() -> bool:
	return (_smoke != null and _smoke.emitting) or (_heavy_smoke != null and _heavy_smoke.emitting)


func _apply_smoke_state() -> void:
	if _smoke == null or _heavy_smoke == null:
		return
	if _embers != null:
		_embers.emitting = _level >= 2 and _embers_allowed
	if _level <= 0 or not _smoke_allowed:
		_smoke.emitting = false
		_heavy_smoke.emitting = false
		return
	# WHY: level 2 swaps to heavy smoke instead of stacking both emitters on one building.
	_smoke.emitting = _level == 1
	_heavy_smoke.emitting = _level >= 2


static func _prune_smoking() -> void:
	var kept: Array[DamageFire] = []
	for df: DamageFire in _smoking_fires:
		if is_instance_valid(df) and df._level > 0:
			kept.append(df)
	_smoking_fires = kept


static func _rebalance_smoke_budget() -> void:
	_prune_smoking()
	var chosen: Array[DamageFire] = []
	var ember_chosen: Array[DamageFire] = []
	for tier: int in [2, 1]:
		for i: int in range(_smoking_fires.size() - 1, -1, -1):
			var df := _smoking_fires[i]
			if df._level == tier and chosen.size() < MAX_ACTIVE_SMOKE:
				chosen.append(df)
			if df._level >= 2 and ember_chosen.size() < MAX_ACTIVE_EMBERS:
				ember_chosen.append(df)
	for df: DamageFire in _smoking_fires:
		df._smoke_allowed = chosen.has(df)
		df._embers_allowed = ember_chosen.has(df)
		df._apply_smoke_state()


func _make_fire(assets: VfxAssets, ext: Vector3) -> GPUParticles3D:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = ext
	pm.direction = Vector3(0.08, 1.0, 0.04)
	pm.spread = 22.0
	pm.initial_velocity_min = 1.4
	pm.initial_velocity_max = 3.0
	pm.gravity = CombatSurface.wind_drift(1.8, 0.52)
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
	pm.emission_box_extents = ext * 0.72
	pm.direction = Vector3(0.16, 1.0, 0.08)
	pm.spread = 16.0
	pm.initial_velocity_min = 1.6 if heavy else 1.2
	pm.initial_velocity_max = 2.8 if heavy else 2.0
	pm.damping_min = 0.35
	pm.damping_max = 0.6
	pm.gravity = CombatSurface.wind_drift(0.85, 1.0)
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	pm.angular_velocity_min = -18.0
	pm.angular_velocity_max = 18.0
	pm.scale_min = 0.86 if heavy else 0.62
	pm.scale_max = 1.46 if heavy else 1.05
	pm.scale_curve = VfxAssets.curve_tex(
		[Vector2(0.0, 0.45), Vector2(0.28, 1.08), Vector2(0.75, 1.58), Vector2(1.0, 1.85)]
	)
	var darkness := 0.16 if heavy else 0.28
	var peak_a := 0.72 if heavy else 0.52
	var smoke_cols: Array[Color] = [
		Color(darkness, darkness, darkness, 0.0),
		Color(darkness, darkness * 0.97, darkness * 0.94, peak_a),
		Color(darkness + 0.08, darkness + 0.07, darkness + 0.06, peak_a * 0.55),
		Color(darkness + 0.16, darkness + 0.15, darkness + 0.14, 0.0),
	]
	pm.color_ramp = VfxAssets.hdr_ramp([0.0, 0.14, 0.58, 1.0], smoke_cols)
	var mat := assets.dark_smoke_mat if heavy else assets.smoke_mat
	return _emitter(pm, assets.quad_mesh, mat, 14 if heavy else 9, 3.4 if heavy else 2.5)


func _make_embers(assets: VfxAssets, ext: Vector3) -> GPUParticles3D:
	var pm := ParticleProcessMaterial.new()
	pm.particle_flag_align_y = true
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = ext
	pm.direction = Vector3(0.14, 1.0, 0.08)
	pm.spread = 48.0
	# WHY: clamped launch speed + real gravity ensure embers arc down and fade, never hang in sky.
	pm.initial_velocity_min = 1.6
	pm.initial_velocity_max = 3.4
	pm.damping_min = 0.15
	pm.damping_max = 0.40
	pm.gravity = CombatSurface.wind_drift(EMBER_GRAVITY, 0.25)
	pm.scale_min = 0.16
	pm.scale_max = 0.30
	pm.scale_curve = VfxAssets.curve_tex(
		[Vector2(0.0, 0.9), Vector2(0.55, 0.65), Vector2(1.0, 0.05)]
	)
	pm.color_ramp = (
		VfxAssets
		. hdr_ramp(
			[0.0, 0.35, 0.72, 1.0],
			[
				Color(2.2, 1.25, 0.35, 0.95),
				Color(1.4, 0.48, 0.08, 0.70),
				Color(0.45, 0.09, 0.01, 0.22),
				Color(0.12, 0.02, 0.0, 0.0),
			]
		)
	)
	return _emitter(pm, assets.spark_mesh, assets.spark_mat, 7, EMBER_LIFE)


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
