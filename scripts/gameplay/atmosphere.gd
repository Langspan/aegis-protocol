## Low drifting desert dust particles and a subtle cinematic vignette layer
## (placed on layer 0 so it sits over the 3D view and underneath the UI).
class_name BattleAtmosphere
extends Node3D

const VIGNETTE_SHADER := "res://scripts/gameplay/vignette.gdshader"

var _dust: GPUParticles3D
var _vignette_layer: CanvasLayer


func setup(assets: VfxAssets) -> void:
	_dust = _make_dust(assets)
	add_child(_dust)
	_add_vignette()


func _process(_delta: float) -> void:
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
		var t := clampf(-origin.y / fwd.y, 0.0, 45.0)
		return origin + fwd * t
	return origin + fwd * 22.0


func _make_dust(assets: VfxAssets) -> GPUParticles3D:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(36.0, 1.0, 36.0)
	pm.direction = Vector3(1.0, 0.06, 0.4)
	pm.spread = 14.0
	pm.initial_velocity_min = 2.4
	pm.initial_velocity_max = 5.2
	pm.gravity = Vector3(0.5, 0.04, 0.2)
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


func _add_vignette() -> void:
	_vignette_layer = CanvasLayer.new()
	_vignette_layer.name = "CinematicVignette"
	# WHY: UI sits on default layer 1; layer 0 frames the 3D scene while keeping HUD crisp.
	_vignette_layer.layer = 0
	var rect := ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	mat.shader = load(VIGNETTE_SHADER)
	rect.material = mat
	_vignette_layer.add_child(rect)
	add_child(_vignette_layer)
