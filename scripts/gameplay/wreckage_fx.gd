## Manages persistent battlefield scars: pooled scorch Decal craters and dark
## burned vehicle husks that smoke for ~20 s before sinking and fading away.
class_name WreckageFx
extends Node3D

const SCORCH_POOL := 48
const MAX_WRECKS := 20
const WRECK_SMOKE_TIME := 20.0
const WRECK_FADE_TIME := 2.5

var _assets: VfxAssets
var _scorches: Array[Decal] = []
var _scorch_cursor := 0
var _wrecks: Array[Dictionary] = []


func setup(assets: VfxAssets) -> void:
	_assets = assets
	for i in SCORCH_POOL:
		var d := Decal.new()
		d.texture_albedo = assets.scorch_tex
		d.albedo_mix = 1.0
		d.upper_fade = 0.25
		d.lower_fade = 0.25
		d.visible = false
		add_child(d)
		_scorches.append(d)


func clear_all() -> void:
	for d in _scorches:
		d.visible = false
	_scorch_cursor = 0
	for entry in _wrecks:
		var node: Node3D = entry["node"]
		if is_instance_valid(node):
			node.queue_free()
	_wrecks.clear()


## Stamps a pooled ground scorch Decal at `at` with diameter `diameter`.
func add_scorch(at: Vector3, diameter: float) -> void:
	if _scorches.is_empty():
		return
	var d := _scorches[_scorch_cursor]
	_scorch_cursor = (_scorch_cursor + 1) % _scorches.size()
	# WHY: thin vertical projection hits desert sand and building slabs without marking tank turrets.
	d.position = Vector3(at.x, 0.02, at.z)
	d.size = Vector3(diameter, 0.36, diameter)
	d.rotation.y = randf() * TAU
	d.modulate = Color(1.0, 1.0, 1.0, randf_range(0.82, 0.98))
	d.visible = true


## Leaves a dark charred husk of a destroyed vehicle with lingering smoke.
func add_wreck(def: EntityDef, at: Vector3, yaw: float) -> void:
	if _assets == null:
		return
	while _wrecks.size() >= MAX_WRECKS:
		var oldest: Dictionary = _wrecks.pop_front()
		var old_node: Node3D = oldest["node"]
		if is_instance_valid(old_node):
			old_node.queue_free()
	var holder := Node3D.new()
	holder.position = Vector3(at.x, 0.0, at.z)
	holder.rotation = Vector3(
		randf_range(-0.11, 0.11), yaw + randf_range(-0.18, 0.18), randf_range(-0.12, 0.12)
	)
	var husk := ModelLibrary.build(def)
	husk.position.y = -0.04
	for child in husk.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		mi.material_override = _assets.wreck_mat
	for child in husk.find_children("*", "AnimationPlayer", true, false):
		(child as AnimationPlayer).stop()
	holder.add_child(husk)
	var smoke := _make_wreck_smoke()
	holder.add_child(smoke)
	var fire := _make_wreck_glow()
	holder.add_child(fire)
	add_child(holder)
	add_scorch(at, 4.4)
	_wrecks.append({"node": holder, "smoke": smoke, "fire": fire, "age": 0.0})


func _process(delta: float) -> void:
	var keep: Array[Dictionary] = []
	for entry in _wrecks:
		var node: Node3D = entry["node"]
		if not is_instance_valid(node):
			continue
		var age: float = float(entry["age"]) + delta
		entry["age"] = age
		var smoke: GPUParticles3D = entry["smoke"]
		var fire: GPUParticles3D = entry["fire"]
		if age > 7.0 and fire.emitting:
			fire.emitting = false
		if age >= WRECK_SMOKE_TIME and smoke.emitting:
			smoke.emitting = false
		if age >= WRECK_SMOKE_TIME:
			var t := clampf((age - WRECK_SMOKE_TIME) / WRECK_FADE_TIME, 0.0, 1.0)
			node.position.y = lerpf(0.0, -1.6, t * t)
			if t >= 1.0:
				node.queue_free()
				continue
		keep.append(entry)
	_wrecks = keep


func _make_wreck_smoke() -> GPUParticles3D:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.45
	pm.direction = Vector3(0.14, 1.0, 0.06)
	pm.spread = 18.0
	pm.initial_velocity_min = 1.2
	pm.initial_velocity_max = 2.2
	pm.damping_min = 0.25
	pm.damping_max = 0.45
	pm.gravity = Vector3(0.8, 0.75, 0.35)
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	pm.angular_velocity_min = -16.0
	pm.angular_velocity_max = 16.0
	pm.scale_min = 0.95
	pm.scale_max = 1.6
	pm.scale_curve = VfxAssets.curve_tex(
		[Vector2(0.0, 0.45), Vector2(0.3, 1.15), Vector2(0.75, 2.0), Vector2(1.0, 2.6)]
	)
	var smoke_cols: Array[Color] = [
		Color(0.11, 0.1, 0.09, 0.0),
		Color(0.11, 0.1, 0.09, 0.8),
		Color(0.18, 0.17, 0.16, 0.5),
		Color(0.26, 0.24, 0.22, 0.0),
	]
	pm.color_ramp = VfxAssets.hdr_ramp([0.0, 0.14, 0.6, 1.0], smoke_cols)
	var p := GPUParticles3D.new()
	p.process_material = pm
	p.draw_pass_1 = _assets.quad_mesh
	p.material_override = _assets.dark_smoke_mat
	p.amount = 18
	p.lifetime = 4.6
	p.local_coords = false
	p.position.y = 0.6
	p.visibility_aabb = AABB(Vector3(-14.0, -2.0, -14.0), Vector3(28.0, 24.0, 28.0))
	return p


func _make_wreck_glow() -> GPUParticles3D:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.35
	pm.direction = Vector3(0.0, 1.0, 0.0)
	pm.spread = 25.0
	pm.initial_velocity_min = 0.7
	pm.initial_velocity_max = 1.5
	pm.gravity = Vector3(0.3, 1.2, 0.15)
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	pm.scale_min = 0.65
	pm.scale_max = 1.2
	var glow_cols: Array[Color] = [
		Color(2.4, 1.45, 0.4, 0.0),
		Color(2.0, 0.72, 0.1, 0.88),
		Color(1.0, 0.22, 0.03, 0.55),
		Color(0.2, 0.05, 0.02, 0.0),
	]
	pm.color_ramp = VfxAssets.hdr_ramp([0.0, 0.25, 0.65, 1.0], glow_cols)
	var p := GPUParticles3D.new()
	p.process_material = pm
	p.draw_pass_1 = _assets.quad_mesh
	p.material_override = _assets.fire_mat
	p.amount = 10
	p.lifetime = 0.75
	p.local_coords = true
	p.position.y = 0.45
	p.visibility_aabb = AABB(Vector3(-4.0, -1.0, -4.0), Vector3(8.0, 8.0, 8.0))
	return p
