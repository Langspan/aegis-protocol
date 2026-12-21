## Low drifting desert dust, lingering close-up battlefield haze over long fights,
## vignette modulation and WorldLook presentation sync driven by Presentation blend t.
class_name BattleAtmosphere
extends Node3D

const VIGNETTE_SHADER := "res://scripts/gameplay/vignette.gdshader"
const VIGNETTE_CLOSE := 0.30
const VIGNETTE_STRATEGIC := 0.10
const HAZE_DECAY_PER_SEC := 0.025
const HAZE_STRATEGIC_MAX_ALPHA := 0.04
const HAZE_CLOSE_MAX_ALPHA := 0.42

var _dust: GPUParticles3D
var _haze: GPUParticles3D
var _dust_mat: StandardMaterial3D
var _haze_mat: StandardMaterial3D
var _vignette_layer: CanvasLayer
var _vignette_mat: ShaderMaterial
var _battle_haze := 0.0
var _haze_center := Vector3.ZERO
var _biome: String = "desert"


func set_biome(biome: String) -> void:
	_biome = biome
	if _dust_mat != null:
		var c := Color(0.62, 0.65, 0.62) if biome == "temperate" else Color(0.88, 0.78, 0.62)
		_dust_mat.albedo_color = Color(c.r, c.g, c.b, _dust_mat.albedo_color.a)
	if _haze_mat != null:
		var hc := Color(0.50, 0.52, 0.48) if biome == "temperate" else Color(0.66, 0.56, 0.46)
		_haze_mat.albedo_color = Color(hc.r, hc.g, hc.b, _haze_mat.albedo_color.a)


func setup(assets: VfxAssets) -> void:
	_dust_mat = assets.dust_mat
	_haze_mat = assets.dust_mat.duplicate() as StandardMaterial3D
	_haze_mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	_haze_mat.albedo_color = Color(0.66, 0.56, 0.46, 0.0)
	_dust = _make_dust(assets)
	_haze = _make_battle_haze(assets)
	add_child(_dust)
	add_child(_haze)
	_add_vignette()
	sync_presentation()


## Builds lingering battlefield haze after blasts and sustained combat (decays slowly over ~40 s).
func add_battle_haze(world_pos: Vector3, amount: float) -> void:
	var prev := _battle_haze
	_battle_haze = clampf(_battle_haze + amount, 0.0, 1.0)
	if prev < 0.05:
		_haze_center = Vector3(world_pos.x, 1.4, world_pos.z)
	else:
		_haze_center = _haze_center.lerp(Vector3(world_pos.x, 1.4, world_pos.z), 0.25)
	if _haze != null:
		_haze.global_position = _haze_center
	sync_presentation()


func clear_haze() -> void:
	_battle_haze = 0.0
	if _haze != null:
		_haze.emitting = false
	sync_presentation()


func battle_haze_level() -> float:
	return _battle_haze


func active_haze_particles() -> int:
	if _haze == null or not _haze.emitting:
		return 0
	return int(roundf(float(_haze.amount) * _haze.amount_ratio))


func active_dust_particles() -> int:
	if _dust == null or not _dust.emitting:
		return 0
	return int(roundf(float(_dust.amount) * _dust.amount_ratio))


## Updates dust, lingering battle haze, vignette and WorldLook from current Presentation blend t.
func sync_presentation() -> void:
	var t := Presentation.blend_t()
	var close_w := 1.0 - t
	var gs := GraphicsSettings.vfx_scale()
	if _dust_mat != null:
		_dust_mat.albedo_color.a = Presentation.dust_opacity()
	if _dust != null:
		_dust.amount_ratio = clampf(lerpf(1.0, 0.28, t) * gs, 0.0, 1.0)
	if _haze != null and _haze_mat != null:
		var haze_active := _battle_haze > 0.02 and close_w > 0.15
		_haze.emitting = haze_active
		_haze.amount_ratio = clampf(_battle_haze * close_w * gs, 0.0, 1.0)
		_haze_mat.albedo_color.a = (
			lerpf(HAZE_CLOSE_MAX_ALPHA, HAZE_STRATEGIC_MAX_ALPHA, t) * _battle_haze
		)
	if _vignette_mat != null:
		_vignette_mat.set_shader_parameter(
			"vignette_strength", lerpf(VIGNETTE_CLOSE, VIGNETTE_STRATEGIC, t)
		)
	WorldLook.sync_presentation(t, _battle_haze)


func _process(delta: float) -> void:
	if _battle_haze > 0.0:
		_battle_haze = maxf(_battle_haze - delta * HAZE_DECAY_PER_SEC, 0.0)
	sync_presentation()
	var vp := get_viewport()
	if vp == null:
		return
	var cam := vp.get_camera_3d()
	if cam == null:
		return
	var focus := _camera_ground_focus(cam)
	_dust.global_position = Vector3(focus.x, 1.2, focus.z)


func _camera_ground_focus(cam: Camera3D) -> Vector3:
	var origin := cam.global_position
	var fwd := -cam.global_transform.basis.z
	if fwd.y < -0.05:
		var dist := clampf(-origin.y / fwd.y, 0.0, 45.0)
		return origin + fwd * dist
	return origin + fwd * 22.0


func _make_dust(assets: VfxAssets) -> GPUParticles3D:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(36.0, 1.0, 36.0)
	pm.direction = (
		Vector3(CombatSurface.SCENE_WIND.x, 0.06, CombatSurface.SCENE_WIND.z).normalized()
	)
	pm.spread = 14.0
	pm.initial_velocity_min = 2.4
	pm.initial_velocity_max = 5.2
	pm.gravity = CombatSurface.wind_drift(0.04, 0.60)
	pm.angle_min = -25.0
	pm.angle_max = 25.0
	pm.scale_min = 4.5
	pm.scale_max = 9.5
	var colors: Array[Color] = [
		Color(0.95, 0.84, 0.66, 0.0),
		Color(0.95, 0.84, 0.66, 0.45),
		Color(0.92, 0.8, 0.62, 0.38),
		Color(0.9, 0.78, 0.6, 0.0),
	]
	pm.color_ramp = VfxAssets.hdr_ramp([0.0, 0.25, 0.75, 1.0], colors)
	var p := GPUParticles3D.new()
	p.process_material = pm
	p.draw_pass_1 = assets.quad_mesh
	p.material_override = assets.dust_mat
	p.amount = 64
	p.lifetime = 6.0
	p.preprocess = 3.0
	p.local_coords = false
	p.visibility_aabb = AABB(Vector3(-60.0, -4.0, -60.0), Vector3(120.0, 20.0, 120.0))
	return p


func _make_battle_haze(assets: VfxAssets) -> GPUParticles3D:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(16.0, 1.4, 16.0)
	pm.direction = (
		Vector3(CombatSurface.SCENE_WIND.x, 0.15, CombatSurface.SCENE_WIND.z).normalized()
	)
	pm.spread = 22.0
	pm.initial_velocity_min = 0.8
	pm.initial_velocity_max = 2.0
	pm.gravity = CombatSurface.wind_drift(0.12, 0.35)
	pm.angle_min = -40.0
	pm.angle_max = 40.0
	pm.scale_min = 5.5
	pm.scale_max = 11.0
	var colors: Array[Color] = [
		Color(0.76, 0.62, 0.48, 0.0),
		Color(0.68, 0.56, 0.44, 0.55),
		Color(0.62, 0.52, 0.42, 0.42),
		Color(0.58, 0.50, 0.42, 0.0),
	]
	pm.color_ramp = VfxAssets.hdr_ramp([0.0, 0.25, 0.72, 1.0], colors)
	var p := GPUParticles3D.new()
	p.process_material = pm
	p.draw_pass_1 = assets.quad_mesh
	p.material_override = _haze_mat
	p.amount = 48
	p.lifetime = 7.5
	p.local_coords = false
	p.emitting = false
	p.visibility_aabb = AABB(Vector3(-40.0, -2.0, -40.0), Vector3(80.0, 24.0, 80.0))
	return p


func _add_vignette() -> void:
	_vignette_layer = CanvasLayer.new()
	_vignette_layer.name = "CinematicVignette"
	# WHY: UI sits on default layer 1; layer 0 frames the 3D scene while keeping HUD crisp.
	_vignette_layer.layer = 0
	var rect := ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vignette_mat = ShaderMaterial.new()
	_vignette_mat.shader = load(VIGNETTE_SHADER)
	rect.material = _vignette_mat
	_vignette_layer.add_child(rect)
	add_child(_vignette_layer)
