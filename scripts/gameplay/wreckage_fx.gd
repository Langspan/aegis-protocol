## Manages persistent battlefield scars: pooled scorch Decal craters and dark
## burned vehicle husks that smoke for ~20 s before sinking and fading away.
class_name WreckageFx
extends Node3D

const SCORCH_POOL := 64
const MAX_WRECKS := 24
const MAX_RUINS := 24
const MAX_SMOKING_WRECKS := 4
const WRECK_ACTIVE_SMOKE_TIME := 6.0
const WRECK_SMOKE_TIME := 24.0
const WRECK_FADE_TIME := 3.0

var _assets: VfxAssets
var _scorches: Array[Decal] = []
var _scorch_cursor := 0
var _scorch_total := 0
var _wreck_seq := 0
var _wrecks: Array[Dictionary] = []
var _smoke_pm: ParticleProcessMaterial
var _glow_pm: ParticleProcessMaterial


func setup(assets: VfxAssets) -> void:
	_assets = assets
	for i in SCORCH_POOL:
		var d := Decal.new()
		d.texture_albedo = assets.scorch_tex
		d.texture_normal = assets.scorch_normal_tex
		d.albedo_mix = 0.78
		d.normal_fade = 0.45
		d.upper_fade = 0.2
		d.lower_fade = 0.2
		d.visible = false
		add_child(d)
		_scorches.append(d)


func clear_all() -> void:
	for d in _scorches:
		d.visible = false
	_scorch_cursor = 0
	_scorch_total = 0
	_wreck_seq = 0
	for entry in _wrecks:
		var node: Node3D = entry["node"]
		if is_instance_valid(node):
			node.queue_free()
	_wrecks.clear()


func wreck_count() -> int:
	return _wrecks.size()


## Number of active persistent scorched building foundations on the battlefield.
func building_ruin_count() -> int:
	var count := 0
	for entry: Dictionary in _wrecks:
		if bool(entry.get("persistent", false)):
			count += 1
	return count


## Hides any ruins or wrecks located inside UNSEEN shroud for `viewer` (opposing-POV safe).
func sync_fog(sim: Sim, viewer: int) -> void:
	if sim == null or _wrecks.is_empty():
		return
	for entry: Dictionary in _wrecks:
		var node: Node3D = entry["node"]
		if not is_instance_valid(node):
			continue
		if viewer < 0:
			node.visible = true
			continue
		var cell := WorldSpace.to_cell(node.position)
		node.visible = sim.fog.state_at(viewer, cell) != SimFog.UNSEEN


## Removes any cosmetic scorched building ruins overlapping a newly rebuilt footprint.
func clear_ruins_in_footprint(cell: Vector2i, footprint: Vector2i) -> int:
	return BuildingRuinFx.clear_in_footprint(_wrecks, cell, footprint)


func smoking_wreck_count() -> int:
	var count := 0
	for entry: Dictionary in _wrecks:
		var smoke: GPUParticles3D = entry["smoke"]
		if is_instance_valid(smoke) and smoke.emitting:
			count += 1
	return count


func active_crater_count() -> int:
	var count := 0
	for d: Decal in _scorches:
		if d.visible:
			count += 1
	return count


## Stamps a pooled normal-mapped blast crater Decal at `at` with diameter `diameter`.
func add_scorch(at: Vector3, diameter: float) -> void:
	if _scorches.is_empty():
		return
	var d := _scorches[_scorch_cursor]
	_scorch_cursor = (_scorch_cursor + 1) % _scorches.size()
	_scorch_total += 1
	var rng := _pose_rng(at, _scorch_cursor)
	# WHY: thin vertical projection hits ground without marking hulls; oval aspect breaks circularity.
	var aspect := rng.randf_range(0.86, 1.18)
	d.position = Vector3(at.x, 0.0, at.z)
	d.size = Vector3(diameter * aspect, 0.24, diameter / aspect)
	d.rotation.y = rng.randf() * TAU
	d.modulate = Color(1.0, 1.0, 1.0, rng.randf_range(0.62, 0.78))
	d.visible = true
	if _scorch_total >= SCORCH_POOL:
		var tail := 12
		for step_i: int in tail:
			var idx := (_scorch_cursor + step_i) % SCORCH_POOL
			_scorches[idx].modulate.a = 0.72 * float(step_i + 1) / float(tail)


func add_building_rubble(def: EntityDef, at: Vector3, collapse_height: float = 0.0) -> void:
	if _assets == null:
		return
	BuildingRuinFx.evict_oldest(_wrecks, true, MAX_RUINS)
	_wreck_seq += 1
	var rng := _pose_rng(at, _wreck_seq)
	var holder := Node3D.new()
	holder.name = "Rubble_%s_%d" % [def.id, _wreck_seq]
	holder.position = Vector3(at.x, 0.0, at.z)
	var info := BuildingRuinFx.populate(holder, def, _assets, rng, collapse_height)
	var span: Vector2 = info["span"]
	var smoke := _make_wreck_smoke()
	holder.add_child(smoke)
	var fire := _make_wreck_glow()
	holder.add_child(fire)
	add_child(holder)
	add_scorch(at, maxf(span.x, span.y) * 1.18)
	var world_rect := Rect2(at.x - span.x * 0.5, at.z - span.y * 0.5, span.x, span.y)
	var entry := {
		"node": holder,
		"def": def.id,
		"smoke": smoke,
		"fire": fire,
		"rubble_mm": info["rubble_mm"],
		"settled": false,
		"persistent": true,
		"world_rect": world_rect,
		"age": 0.0,
	}
	_wrecks.append(entry)
	_cap_smoking_wrecks()


## Leaves a dark charred husk of a destroyed vehicle with lingering smoke and blast crater.
func add_wreck(def: EntityDef, at: Vector3, yaw: float) -> void:
	if _assets == null:
		return
	BuildingRuinFx.evict_oldest(_wrecks, false, MAX_WRECKS)
	_wreck_seq += 1
	var rng := _pose_rng(at, _wreck_seq)
	var holder := Node3D.new()
	holder.name = "Wreck_%s_%d" % [def.id, _wreck_seq]
	holder.position = Vector3(at.x, 0.0, at.z)
	holder.rotation = Vector3(
		rng.randf_range(-0.12, 0.12),
		yaw + rng.randf_range(-0.22, 0.22),
		rng.randf_range(-0.14, 0.14)
	)
	var husk := VehicleLod1Materials.build_wreck(def)
	husk.position.y = -0.06
	# WHY: remove any fallback LOD1 wrapper so one charred LOD1 hull renders cleanly at all zooms.
	for lod: Node in husk.find_children("LOD1", "Node3D", true, false):
		lod.free()
	var has_shadow_proxy := false
	var meshes: Array[MeshInstance3D] = []
	for child: Node in husk.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		meshes.append(mi)
		if mi.name.begins_with("ShadowProxy") or mi.name.begins_with("TurretShadowProxy"):
			has_shadow_proxy = true
	for mi: MeshInstance3D in meshes:
		mi.visibility_range_begin = 0.0
		mi.visibility_range_end = 180.0
		mi.material_override = _assets.wreck_mat
		if has_shadow_proxy:
			var is_proxy := (
				mi.name.begins_with("ShadowProxy") or mi.name.begins_with("TurretShadowProxy")
			)
			mi.cast_shadow = (
				GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
				if is_proxy
				else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			)
	for turret_node: Node in husk.find_children("Turret", "Node3D", true, false):
		var turret := turret_node as Node3D
		turret.rotation.y += rng.randf_range(-0.55, 0.55)
		turret.rotation.x += rng.randf_range(-0.16, 0.18)
		turret.rotation.z += rng.randf_range(-0.22, 0.22)
		turret.position += Vector3(
			rng.randf_range(-0.12, 0.12), -0.04, rng.randf_range(-0.12, 0.12)
		)
	for child: Node in husk.find_children("*", "AnimationPlayer", true, false):
		(child as AnimationPlayer).stop()
	holder.add_child(husk)
	var smoke := _make_wreck_smoke()
	holder.add_child(smoke)
	var fire := _make_wreck_glow()
	holder.add_child(fire)
	add_child(holder)
	add_scorch(at, 4.6)
	_wrecks.append({"node": holder, "def": def.id, "smoke": smoke, "fire": fire, "age": 0.0})
	_cap_smoking_wrecks()


func _cap_smoking_wrecks() -> void:
	var smoking: Array[Dictionary] = []
	for entry: Dictionary in _wrecks:
		var s: GPUParticles3D = entry["smoke"]
		if is_instance_valid(s) and s.emitting:
			smoking.append(entry)
	var excess := smoking.size() - MAX_SMOKING_WRECKS
	for i: int in maxi(excess, 0):
		var old_smoke: GPUParticles3D = smoking[i]["smoke"]
		old_smoke.emitting = false


func _process(delta: float) -> void:
	step_fx(delta)


## Advances active wrecks (fire cool-down, smoke cut-off, sink/fade and cleanup).
func step_fx(delta: float) -> void:
	var keep: Array[Dictionary] = []
	for entry in _wrecks:
		var node: Node3D = entry["node"]
		if not is_instance_valid(node):
			continue
		var age: float = float(entry["age"]) + delta
		entry["age"] = age
		BuildingRuinFx.step_collapse(entry, age)
		var smoke: GPUParticles3D = entry["smoke"]
		var fire: GPUParticles3D = entry["fire"]
		if age > 5.0 and fire.emitting:
			fire.emitting = false
		if age >= WRECK_ACTIVE_SMOKE_TIME and smoke.emitting:
			smoke.emitting = false
		if not bool(entry.get("persistent", false)) and age >= WRECK_SMOKE_TIME:
			var t := clampf((age - WRECK_SMOKE_TIME) / WRECK_FADE_TIME, 0.0, 1.0)
			node.position.y = lerpf(0.0, -1.65, t * t)
			node.scale = Vector3.ONE * lerpf(1.0, 0.72, t * t)
			if t >= 1.0:
				node.queue_free()
				continue
		keep.append(entry)
	_wrecks = keep


func _pose_rng(at: Vector3, salt: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = absi(
		int(roundf(at.x * 31.0)) * 73856093 ^ int(roundf(at.z * 97.0)) * 19349663 ^ salt
	)
	return rng


func _make_wreck_smoke() -> GPUParticles3D:
	if _smoke_pm == null:
		var pm := ParticleProcessMaterial.new()
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		pm.emission_sphere_radius = 0.34
		pm.direction = Vector3(0.15, 1.0, 0.07)
		pm.spread = 15.0
		pm.initial_velocity_min = 1.1
		pm.initial_velocity_max = 1.9
		pm.damping_min = 0.35
		pm.damping_max = 0.60
		pm.gravity = CombatSurface.wind_drift(0.72, 1.0)
		pm.angle_min = -180.0
		pm.angle_max = 180.0
		pm.angular_velocity_min = -16.0
		pm.angular_velocity_max = 16.0
		pm.scale_min = 0.95
		pm.scale_max = 1.65
		pm.scale_curve = VfxAssets.curve_tex(
			[Vector2(0.0, 0.48), Vector2(0.32, 1.08), Vector2(0.75, 1.54), Vector2(1.0, 1.85)]
		)
		var smoke_cols: Array[Color] = [
			Color(0.56, 0.54, 0.52, 0.0),
			Color(0.54, 0.53, 0.51, 0.46),
			Color(0.66, 0.65, 0.63, 0.28),
			Color(0.74, 0.73, 0.71, 0.0),
		]
		pm.color_ramp = VfxAssets.hdr_ramp([0.0, 0.14, 0.58, 1.0], smoke_cols)
		_smoke_pm = pm
	var p := GPUParticles3D.new()
	p.process_material = _smoke_pm
	p.draw_pass_1 = _assets.quad_mesh
	p.material_override = _assets.soft_dark_smoke_mat
	p.amount = 8
	p.lifetime = 3.2
	p.local_coords = false
	p.position.y = 0.55
	p.visibility_aabb = AABB(Vector3(-12.0, -2.0, -12.0), Vector3(24.0, 20.0, 24.0))
	return p


func _make_wreck_glow() -> GPUParticles3D:
	if _glow_pm == null:
		var pm := ParticleProcessMaterial.new()
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		pm.emission_sphere_radius = 0.35
		pm.direction = Vector3(0.0, 1.0, 0.0)
		pm.spread = 25.0
		pm.initial_velocity_min = 0.7
		pm.initial_velocity_max = 1.5
		pm.gravity = CombatSurface.wind_drift(1.2, 0.35)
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
		_glow_pm = pm
	var p := GPUParticles3D.new()
	p.process_material = _glow_pm
	p.draw_pass_1 = _assets.quad_mesh
	p.material_override = _assets.fire_mat
	p.amount = 10
	p.lifetime = 0.75
	p.local_coords = true
	p.position.y = 0.45
	p.visibility_aabb = AABB(Vector3(-4.0, -1.0, -4.0), Vector3(8.0, 8.0, 8.0))
	return p


## Generates a subtle OpenGL tangent-space normal map for shallow churned blast dirt.
static func make_crater_normal_tex(size: int) -> ImageTexture:
	var noise := FastNoiseLite.new()
	noise.seed = 419
	noise.frequency = 0.075
	noise.fractal_octaves = 4
	var clod := FastNoiseLite.new()
	clod.seed = 673
	clod.frequency = 0.19
	clod.fractal_octaves = 3
	var heights := PackedFloat32Array()
	heights.resize(size * size)
	var half := float(size) * 0.5
	for y in size:
		for x in size:
			var dx := (float(x) + 0.5 - half) / half
			var dy := (float(y) + 0.5 - half) / half
			var wx := noise.get_noise_2d(float(x) + 19.0, float(y) - 11.0) * 0.26
			var wy := noise.get_noise_2d(float(x) - 23.0, float(y) + 17.0) * 0.26
			var dist := sqrt((dx + wx) * (dx + wx) + (dy + wy) * (dy + wy))
			var raw_d := sqrt(dx * dx + dy * dy)
			var n := noise.get_noise_2d(float(x), float(y)) * 0.14
			var c := clod.get_noise_2d(float(x), float(y)) * 0.10
			# WHY: shallow noisy depression reads as blasted dirt, not a steep circular sinkhole.
			var pit := -0.30 * exp(-pow(dist / 0.42, 2.0))
			var rim := 0.14 * exp(-pow((dist - 0.58) / 0.18, 2.0)) * (0.6 + 0.8 * (n + 0.14))
			var fade := 1.0 - smoothstep(0.68, 0.95, raw_d)
			heights[y * size + x] = (pit + rim + n + c) * fade
	var img := Image.create(size, size, false, Image.FORMAT_RGB8)
	var strength := 1.15
	for y in size:
		var ym := maxi(y - 1, 0)
		var yp := mini(y + 1, size - 1)
		for x in size:
			var xm := maxi(x - 1, 0)
			var xp := mini(x + 1, size - 1)
			var hx := (heights[y * size + xp] - heights[y * size + xm]) * strength
			var hy := (heights[yp * size + x] - heights[ym * size + x]) * strength
			var normal := Vector3(-hx, hy, 1.0).normalized()
			img.set_pixel(
				x, y, Color(normal.x * 0.5 + 0.5, normal.y * 0.5 + 0.5, normal.z * 0.5 + 0.5)
			)
	return ImageTexture.create_from_image(img)
