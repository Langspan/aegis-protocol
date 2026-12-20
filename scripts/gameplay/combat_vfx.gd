## Whole-game tactical combat VFX: starburst countermeasure flares with white smoke trails,
## opaque billowing tactical smoke screens, heavy-gun muzzle smoke puffs, close-only infantry
## weapon puffs, and throttled vehicle movement dust scaled by Presentation.zoom_t().
class_name CombatVfx
extends Node3D

const FLARE_CLUSTER_POOL := 6
const FLARES_PER_CLUSTER := 6
const FLARE_BURN_SEC := 2.4
const FLARE_HOLD_SEC := 5.2
const SMOKE_SCREEN_POOL := 4
const SMOKE_SCREEN_EMIT_SEC := 10.0
const SMOKE_SCREEN_HOLD_SEC := 16.0
const MUZZLE_PUFF_POOL := 16
const VEHICLE_DUST_POOL := 10
const VEHICLE_DUST_COOLDOWN := 0.16

var _assets: VfxAssets
var _biome: String = "desert"
var _flare_mat: StandardMaterial3D
var _smoke_screen_mat: StandardMaterial3D
var _muzzle_smoke_mat: StandardMaterial3D
var _veh_dust_mat: StandardMaterial3D
var _flare_clusters: Array[Dictionary] = []
var _flare_cursor := 0
var _smoke_screens: Array[Dictionary] = []
var _smoke_cursor := 0
var _muzzle_puffs: Array[Dictionary] = []
var _muzzle_cursor := 0
var _veh_dusts: Array[Dictionary] = []
var _veh_dust_cursor := 0
var _veh_dust_timer := 0.0


func setup(assets: VfxAssets) -> void:
	_assets = assets
	_flare_mat = _make_flare_mat(assets)
	_smoke_screen_mat = _make_smoke_mat(assets, Color(0.88, 0.90, 0.92, 0.94), 0.65)
	_muzzle_smoke_mat = _make_smoke_mat(assets, Color(0.80, 0.81, 0.82, 0.56), 0.0)
	var dc := _dust_color()
	_veh_dust_mat = _make_smoke_mat(assets, Color(dc.r, dc.g, dc.b, 0.36), 0.0)
	var scr := _make_pm("screen")
	var muz := _make_pm("muzzle")
	var dst := _make_pm("dust")
	var flr := _make_pm("flare")
	for i: int in FLARE_CLUSTER_POOL:
		_flare_clusters.append(_build_flare_cluster(i, assets, flr))
	for i: int in SMOKE_SCREEN_POOL:
		var sp := _make_gpu_p("SmokeScreen_%d" % i, _smoke_screen_mat, scr, 34, 5.4, 22.0, false)
		add_child(sp)
		_smoke_screens.append({"node": sp, "active": false, "age": 0.0, "life": 16.0})
	for i: int in MUZZLE_PUFF_POOL:
		var mp := _make_gpu_p("MuzzleSmoke_%d" % i, _muzzle_smoke_mat, muz, 10, 1.15, 8.0, true)
		add_child(mp)
		_muzzle_puffs.append({"node": mp, "active": false, "age": 0.0, "life": 1.4})
	for i: int in VEHICLE_DUST_POOL:
		var vp := _make_gpu_p("VehicleDust_%d" % i, _veh_dust_mat, dst, 8, 1.45, 8.0, true)
		add_child(vp)
		_veh_dusts.append({"node": vp, "active": false, "age": 0.0, "life": 1.6})
	sync_presentation()


func set_biome(biome: String) -> void:
	_biome = biome
	if _veh_dust_mat != null:
		var c := _dust_color()
		_veh_dust_mat.albedo_color = Color(c.r, c.g, c.b, _veh_dust_mat.albedo_color.a)


func clear_all() -> void:
	for fc: Dictionary in _flare_clusters:
		fc["active"] = false
		(fc["root"] as Node3D).visible = false
		for sub: Dictionary in fc["flares"] as Array:
			(sub["trail"] as GPUParticles3D).emitting = false
	for pool: Array[Dictionary] in [_smoke_screens, _muzzle_puffs, _veh_dusts]:
		for item: Dictionary in pool:
			item["active"] = false
			var p := item["node"] as GPUParticles3D
			p.emitting = false
			p.visible = false


func spawn_flares(origin: Vector3, forward_dir := Vector3.FORWARD) -> void:
	if _flare_clusters.is_empty():
		return
	var fc := _flare_clusters[_flare_cursor]
	_flare_cursor = (_flare_cursor + 1) % _flare_clusters.size()
	var root := fc["root"] as Node3D
	root.position = origin
	root.visible = true
	fc["active"] = true
	fc["age"] = 0.0
	var fwd := Vector3(forward_dir.x, 0.0, forward_dir.z)
	fwd = fwd.normalized() if fwd.length_squared() >= 0.01 else Vector3(1.0, 0.0, 0.0)
	var right := Vector3(-fwd.z, 0.0, fwd.x)
	var flares: Array = fc["flares"]
	for i: int in flares.size():
		var sub: Dictionary = flares[i]
		var side := -1.0 if i % 2 == 0 else 1.0
		var spread := (float(i) / float(maxi(flares.size() - 1, 1)) - 0.5) * 2.0
		sub["vel"] = (
			right * (side * randf_range(3.2, 5.8))
			- fwd * randf_range(1.6, 3.8)
			+ Vector3(0.0, randf_range(-0.6, 1.4) + spread * 0.6, 0.0)
		)
		(sub["holder"] as Node3D).position = Vector3(side * 0.45, -0.1, randf_range(-0.3, 0.3))
		var orb := sub["orb"] as MeshInstance3D
		orb.visible = true
		orb.scale = Vector3.ONE * randf_range(0.18, 0.28)
		var trail := sub["trail"] as GPUParticles3D
		trail.emitting = false
		trail.restart()
		trail.emitting = true
	sync_presentation()


func spawn_smoke_screen(world_pos: Vector3, radius_mul := 1.0) -> void:
	if _smoke_screens.is_empty():
		return
	var sc := _smoke_screens[_smoke_cursor]
	_smoke_cursor = (_smoke_cursor + 1) % _smoke_screens.size()
	var p := sc["node"] as GPUParticles3D
	p.position = Vector3(world_pos.x, 0.45, world_pos.z)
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
	p.scale = Vector3.ONE * (1.25 if heavy else 0.34)
	p.amount_ratio = (
		lerpf(1.0, 0.55, Presentation.zoom_t()) if heavy else clampf(0.45 * micro_w, 0.0, 1.0)
	)
	p.visible = true
	p.emitting = false
	p.restart()
	p.emitting = true
	mp["active"] = true
	mp["age"] = 0.0
	mp["life"] = 1.6 if heavy else 0.75


func pulse_vehicle_dust(world_pos: Vector3, yaw: float) -> void:
	if _veh_dusts.is_empty() or _veh_dust_timer > 0.0:
		return
	_veh_dust_timer = VEHICLE_DUST_COOLDOWN
	var vd := _veh_dusts[_veh_dust_cursor]
	_veh_dust_cursor = (_veh_dust_cursor + 1) % _veh_dusts.size()
	var back := Vector3(sin(yaw), 0.0, cos(yaw)) * 0.95
	var p := vd["node"] as GPUParticles3D
	p.position = Vector3(world_pos.x + back.x, 0.16, world_pos.z + back.z)
	p.visible = true
	p.emitting = false
	p.restart()
	p.emitting = true
	vd["active"] = true
	vd["age"] = 0.0
	p.amount_ratio = lerpf(1.0, 0.32, Presentation.zoom_t())


func active_particle_count() -> int:
	var total := 0
	for fc: Dictionary in _flare_clusters:
		if bool(fc["active"]):
			for sub: Dictionary in fc["flares"] as Array:
				var tr := sub["trail"] as GPUParticles3D
				if tr.emitting:
					total += int(roundf(float(tr.amount) * tr.amount_ratio))
	for pool: Array[Dictionary] in [_smoke_screens, _muzzle_puffs, _veh_dusts]:
		for item: Dictionary in pool:
			if bool(item["active"]):
				var p := item["node"] as GPUParticles3D
				total += int(roundf(float(p.amount) * p.amount_ratio))
	return total


func sync_presentation() -> void:
	var zt := Presentation.zoom_t()
	var flare_r := lerpf(1.0, 0.55, zt)
	for fc: Dictionary in _flare_clusters:
		for sub: Dictionary in fc["flares"] as Array:
			(sub["trail"] as GPUParticles3D).amount_ratio = flare_r
	var screen_r := lerpf(1.0, 0.52, zt)
	for sc: Dictionary in _smoke_screens:
		(sc["node"] as GPUParticles3D).amount_ratio = screen_r
	var dust_r := lerpf(1.0, 0.32, zt)
	for vd: Dictionary in _veh_dusts:
		(vd["node"] as GPUParticles3D).amount_ratio = dust_r
	if _veh_dust_mat != null:
		var c := _dust_color()
		_veh_dust_mat.albedo_color = Color(c.r, c.g, c.b, lerpf(0.42, 0.20, zt))


func _process(delta: float) -> void:
	if _veh_dust_timer > 0.0:
		_veh_dust_timer = maxf(_veh_dust_timer - delta, 0.0)
	_step_flares(delta)
	_step_timed_pool(_smoke_screens, delta, SMOKE_SCREEN_EMIT_SEC)
	_step_timed_pool(_muzzle_puffs, delta, 99.0)
	_step_timed_pool(_veh_dusts, delta, 99.0)


func _step_flares(delta: float) -> void:
	for fc: Dictionary in _flare_clusters:
		if not bool(fc["active"]):
			continue
		var age := float(fc["age"]) + delta
		fc["age"] = age
		var root := fc["root"] as Node3D
		var burning := age < FLARE_BURN_SEC
		for sub: Dictionary in fc["flares"] as Array:
			var holder := sub["holder"] as Node3D
			var orb := sub["orb"] as MeshInstance3D
			var trail := sub["trail"] as GPUParticles3D
			if burning:
				var vel: Vector3 = sub["vel"]
				vel.x *= maxf(1.0 - delta * 1.15, 0.0)
				vel.z *= maxf(1.0 - delta * 1.15, 0.0)
				vel.y -= 2.4 * delta
				sub["vel"] = vel
				holder.position += vel * delta
				if root.position.y + holder.position.y < 0.15:
					holder.position.y = 0.15 - root.position.y
					vel.y = 0.0
					sub["vel"] = vel
				var flicker := 0.85 + 0.3 * sin(age * 46.0 + float(sub["phase"]))
				var fade := 1.0 - smoothstep(FLARE_BURN_SEC * 0.72, FLARE_BURN_SEC, age)
				orb.scale = Vector3.ONE * (0.24 * flicker * maxf(fade, 0.05))
			else:
				orb.visible = false
				trail.emitting = false
		if age >= FLARE_HOLD_SEC:
			fc["active"] = false
			root.visible = false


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


func _build_flare_cluster(
	idx: int, assets: VfxAssets, trail_pm: ParticleProcessMaterial
) -> Dictionary:
	var root := Node3D.new()
	root.name = "FlareCluster_%d" % idx
	root.visible = false
	var flares: Array = []
	for i: int in FLARES_PER_CLUSTER:
		var holder := Node3D.new()
		var orb := MeshInstance3D.new()
		orb.mesh = assets.muzzle_mesh
		orb.material_override = _flare_mat
		orb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		holder.add_child(orb)
		var trail := _make_gpu_p("", assets.missile_trail_mat, trail_pm, 28, 3.2, 24.0, false)
		holder.add_child(trail)
		root.add_child(holder)
		flares.append(
			{
				"holder": holder,
				"orb": orb,
				"trail": trail,
				"vel": Vector3.ZERO,
				"phase": float(i) * 1.9
			}
		)
	add_child(root)
	return {"root": root, "flares": flares, "active": false, "age": 0.0}


func _make_pm(kind: String) -> ParticleProcessMaterial:
	var pm := ParticleProcessMaterial.new()
	var is_scr := kind == "screen"
	var is_muz := kind == "muzzle"
	var is_dst := kind == "dust"
	if is_scr or is_dst:
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
		pm.emission_box_extents = Vector3(2.8, 0.35, 1.9) if is_scr else Vector3(0.55, 0.12, 0.35)
	pm.direction = (
		Vector3(0.22, 0.65, 0.1)
		if is_scr
		else (Vector3(0.0, 0.12, -1.0) if is_muz else Vector3(0.1, 0.35, 0.05))
	)
	pm.spread = 48.0 if is_scr else (32.0 if is_muz else (42.0 if is_dst else 20.0))
	pm.initial_velocity_min = 0.65 if is_scr else (1.6 if is_muz else (0.4 if is_dst else 0.12))
	pm.initial_velocity_max = 1.6 if is_scr else (4.2 if is_muz else (1.1 if is_dst else 0.35))
	pm.damping_min = 0.65 if is_scr else (2.8 if is_muz else (1.2 if is_dst else 0.0))
	pm.damping_max = 1.1 if is_scr else (4.5 if is_muz else (2.0 if is_dst else 0.0))
	pm.gravity = (
		Vector3(0.32, 0.22, 0.14)
		if is_scr
		else (Vector3(0.18, 0.55, 0.08) if is_muz else Vector3(0.22, 0.22, 0.11))
	)
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	pm.scale_min = 2.6 if is_scr else (0.55 if is_muz else (0.75 if is_dst else 0.42))
	pm.scale_max = 4.6 if is_scr else (1.15 if is_muz else (1.45 if is_dst else 0.82))
	pm.scale_curve = VfxAssets.curve_tex(
		[Vector2(0.0, 0.42), Vector2(0.32, 1.12), Vector2(1.0, 1.88)]
	)
	var c := (
		Color(0.90, 0.92, 0.95)
		if is_scr
		else (
			Color(0.86, 0.84, 0.80)
			if is_muz
			else (Color(0.72, 0.67, 0.58) if is_dst else Color(0.94, 0.94, 0.94))
		)
	)
	var a1 := 0.96 if is_scr else (0.72 if is_muz else (0.52 if is_dst else 0.84))
	pm.color_ramp = VfxAssets.hdr_ramp(
		[0.0, 0.14, 0.70, 1.0],
		[
			Color(c.r, c.g, c.b, 0.0),
			Color(c.r, c.g, c.b, a1),
			Color(c.r * 0.94, c.g * 0.94, c.b * 0.94, a1 * 0.78),
			Color(c.r * 0.9, c.g * 0.9, c.b * 0.9, 0.0)
		]
	)
	return pm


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


func _make_flare_mat(assets: VfxAssets) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = assets.muzzle_tex
	# WHY: HDR luminance > 5.0 produces crisp pinpoint starburst bloom against muted ground under ACES.
	mat.albedo_color = Color(6.8, 5.8, 3.6, 1.0)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	return mat


func _make_smoke_mat(assets: VfxAssets, col: Color, prox_fade: float) -> StandardMaterial3D:
	var mat := assets.smoke_mat.duplicate() as StandardMaterial3D
	mat.albedo_color = col
	if prox_fade > 0.0:
		mat.proximity_fade_enabled = true
		mat.proximity_fade_distance = prox_fade
	return mat


func _dust_color() -> Color:
	return Color(0.55, 0.51, 0.43) if _biome == "temperate" else Color(0.78, 0.68, 0.52)
