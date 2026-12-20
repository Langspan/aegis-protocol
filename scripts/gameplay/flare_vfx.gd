## Pooled countermeasure flare salvos: tiny HDR white-yellow pinpoint cores that bloom
## under ACES, arcing downward with thin continuous curling white smoke ribbons and wisps.
class_name FlareVfx
extends Node3D

const CLUSTER_POOL := 6
const FLARES_PER_CLUSTER := 4
const BURN_SEC := 2.4
const HOLD_SEC := 6.2
const TRAIL_SAMPLE_SEC := 0.04
const TRAIL_MAX_PTS := 48
const TRAIL_LIFE_SEC := 4.4
const TRAIL_WISPS := 14

var _assets: VfxAssets
var _core_mat: StandardMaterial3D
var _halo_mat: StandardMaterial3D
var _ribbon_mat: StandardMaterial3D
var _ribbon_tex: ImageTexture
var _wisp_mat: ShaderMaterial
var _clusters: Array[Dictionary] = []
var _cursor := 0


func setup(assets: VfxAssets) -> void:
	_assets = assets
	_ribbon_tex = SmokeBillowAssets.make_ribbon_tex(64)
	var mats := SmokeBillowAssets.make_flare_materials(assets.flare_halo_tex, _ribbon_tex)
	_core_mat = mats["core"] as StandardMaterial3D
	_halo_mat = mats["halo"] as StandardMaterial3D
	_ribbon_mat = mats["ribbon"] as StandardMaterial3D
	_wisp_mat = assets.make_billow_smoke_mat(Color(0.84, 0.83, 0.80, 0.42), 0.75, 0.62, 1.55, 0.18)
	var pm := _make_wisp_pm()
	for i: int in CLUSTER_POOL:
		_clusters.append(_build_cluster(i, assets, pm))
	sync_presentation()


func clear_all() -> void:
	for fc: Dictionary in _clusters:
		fc["active"] = false
		(fc["root"] as Node3D).visible = false
		(fc["ribbon"] as ImmediateMesh).clear_surfaces()
		for sub: Dictionary in fc["flares"] as Array:
			(sub["trail"] as GPUParticles3D).emitting = false
			(sub["pts"] as Array).clear()
			(sub["ages"] as Array).clear()


func spawn(origin: Vector3, forward_dir := Vector3.FORWARD) -> void:
	if _clusters.is_empty():
		return
	var fc := _clusters[_cursor]
	_cursor = (_cursor + 1) % _clusters.size()
	var root := fc["root"] as Node3D
	root.position = origin
	root.visible = true
	fc["active"] = true
	fc["age"] = 0.0
	(fc["ribbon"] as ImmediateMesh).clear_surfaces()
	var fwd := Vector3(forward_dir.x, 0.0, forward_dir.z)
	fwd = fwd.normalized() if fwd.length_squared() >= 0.01 else Vector3(1.0, 0.0, 0.0)
	var right := Vector3(-fwd.z, 0.0, fwd.x)
	var flares: Array = fc["flares"]
	for i: int in flares.size():
		var sub: Dictionary = flares[i]
		var side := -1.0 if i % 2 == 0 else 1.0
		var spread := (float(i) / float(maxi(flares.size() - 1, 1)) - 0.5) * 2.0
		sub["vel"] = (
			right * (side * randf_range(3.6, 5.8))
			- fwd * randf_range(1.4, 3.2)
			+ Vector3(0.0, randf_range(0.5, 1.9) + spread * 0.45, 0.0)
		)
		var start_local := Vector3(side * 0.42, -0.12, randf_range(-0.28, 0.28))
		(sub["holder"] as Node3D).position = start_local
		var orb := sub["orb"] as MeshInstance3D
		orb.visible = true
		orb.scale = Vector3.ONE * randf_range(0.75, 1.0)
		var halo := sub["halo"] as MeshInstance3D
		halo.visible = true
		halo.scale = Vector3.ONE * randf_range(0.11, 0.16)
		(sub["pts"] as Array).clear()
		(sub["ages"] as Array).clear()
		(sub["pts"] as Array).append(start_local)
		(sub["ages"] as Array).append(0.0)
		sub["sample_t"] = 0.0
		var trail := sub["trail"] as GPUParticles3D
		trail.emitting = false
		trail.restart()
		trail.emitting = true
	sync_presentation()


func active_particle_count() -> int:
	var total := 0
	for fc: Dictionary in _clusters:
		if bool(fc["active"]):
			for sub: Dictionary in fc["flares"] as Array:
				var tr := sub["trail"] as GPUParticles3D
				if tr.emitting:
					total += int(roundf(float(tr.amount) * tr.amount_ratio))
	return total


func core_info() -> Dictionary:
	var radius := (
		_assets.flare_core_mesh.radius
		if _assets != null and _assets.flare_core_mesh != null
		else 0.0
	)
	var col := _core_mat.albedo_color if _core_mat != null else Color.BLACK
	return {"radius": radius, "hdr_color": col}


func sync_presentation() -> void:
	var zt := Presentation.zoom_t()
	var flare_r := lerpf(1.0, 0.50, zt)
	for fc: Dictionary in _clusters:
		for sub: Dictionary in fc["flares"] as Array:
			(sub["trail"] as GPUParticles3D).amount_ratio = flare_r
	if _ribbon_mat != null:
		_ribbon_mat.albedo_color.a = lerpf(0.68, 0.48, zt)


func step(delta: float, cam_pos: Vector3) -> void:
	for fc: Dictionary in _clusters:
		if not bool(fc["active"]):
			continue
		var age := float(fc["age"]) + delta
		fc["age"] = age
		var root := fc["root"] as Node3D
		var burning := age < BURN_SEC
		var cam_local := root.to_local(cam_pos)
		var ribbon := fc["ribbon"] as ImmediateMesh
		ribbon.clear_surfaces()
		var has_verts := false
		for sub: Dictionary in fc["flares"] as Array:
			if _step_flare(sub, root, delta, age, burning):
				if not has_verts:
					ribbon.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
					has_verts = true
				_emit_ribbon(
					ribbon,
					sub["pts"] as Array,
					sub["ages"] as Array,
					cam_local,
					burning,
					(sub["holder"] as Node3D).position
				)
		if has_verts:
			ribbon.surface_end()
		if age >= HOLD_SEC:
			fc["active"] = false
			root.visible = false
			ribbon.clear_surfaces()


func _step_flare(sub: Dictionary, root: Node3D, delta: float, age: float, burning: bool) -> bool:
	var holder := sub["holder"] as Node3D
	var orb := sub["orb"] as MeshInstance3D
	var halo := sub["halo"] as MeshInstance3D
	var trail := sub["trail"] as GPUParticles3D
	var pts: Array = sub["pts"]
	var ages: Array = sub["ages"]
	for k: int in ages.size():
		var a_k := float(ages[k]) + delta
		ages[k] = a_k
		var curl_x := sin(a_k * 3.1 + float(k) * 0.45 + float(sub["phase"])) * 0.14
		var curl_z := cos(a_k * 2.7 + float(k) * 0.37) * 0.12
		pts[k] = (pts[k] as Vector3) + Vector3(0.28 + curl_x, 0.16, 0.12 + curl_z) * delta
	while not ages.is_empty() and float(ages[0]) >= TRAIL_LIFE_SEC:
		ages.pop_front()
		pts.pop_front()
	if burning:
		var vel: Vector3 = sub["vel"]
		var drag := maxf(1.0 - delta * 1.05, 0.0)
		vel.x *= drag
		vel.z *= drag
		vel.y -= 4.6 * delta
		holder.position += vel * delta
		if root.position.y + holder.position.y < 0.14:
			holder.position.y = 0.14 - root.position.y
			vel.y = 0.0
			vel.x *= 0.45
			vel.z *= 0.45
		sub["vel"] = vel
		var sample_t := float(sub["sample_t"]) + delta
		if sample_t >= TRAIL_SAMPLE_SEC:
			sample_t = 0.0
			pts.append(holder.position)
			ages.append(0.0)
			while pts.size() > TRAIL_MAX_PTS:
				pts.pop_front()
				ages.pop_front()
		sub["sample_t"] = sample_t
		var flicker := 0.88 + 0.24 * sin(age * 52.0 + float(sub["phase"]))
		var fade := 1.0 - smoothstep(BURN_SEC * 0.74, BURN_SEC, age)
		orb.scale = Vector3.ONE * (0.85 * flicker * maxf(fade, 0.08))
		halo.scale = Vector3.ONE * (0.13 * flicker * maxf(fade, 0.06))
	else:
		orb.visible = false
		halo.visible = false
		trail.emitting = false
	return pts.size() >= 2


func _emit_ribbon(
	mesh: ImmediateMesh,
	pts: Array,
	ages: Array,
	cam_local: Vector3,
	burning: bool,
	tip_pos: Vector3
) -> void:
	var count := pts.size() + (1 if burning else 0)
	if count < 2:
		return
	var prev_l := Vector3.ZERO
	var prev_r := Vector3.ZERO
	var prev_u := 0.0
	var prev_a := 0.0
	for i: int in count:
		var p: Vector3 = tip_pos if (burning and i == count - 1) else (pts[i] as Vector3)
		var pt_age: float = 0.0 if (burning and i == count - 1) else float(ages[i])
		var p_prev: Vector3 = pts[maxi(i - 1, 0)] as Vector3 if i > 0 else p
		var p_next: Vector3 = (
			tip_pos
			if (burning and i + 1 == count - 1)
			else (pts[mini(i + 1, pts.size() - 1)] as Vector3)
		)
		var tang := p_next - p_prev
		tang = tang.normalized() if tang.length_squared() >= 0.0001 else Vector3.UP
		var side := tang.cross((cam_local - p).normalized())
		side = side.normalized() if side.length_squared() >= 0.0001 else Vector3.RIGHT
		var life_t := clampf(pt_age / TRAIL_LIFE_SEC, 0.0, 1.0)
		var half_w := lerpf(0.018, 0.125, pow(life_t, 0.82))
		var tail_fade := 1.0 - smoothstep(0.38, 1.0, life_t)
		var head_fade := smoothstep(0.0, 0.05, float(i) / float(maxi(count - 1, 1)))
		var alpha := clampf(tail_fade * (0.30 + 0.70 * head_fade), 0.0, 1.0)
		var cur_l := p - side * half_w
		var cur_r := p + side * half_w
		var cur_u := float(i) * 0.25
		if i > 0:
			var c0 := Color(0.92, 0.91, 0.88, prev_a)
			var c1 := Color(0.92, 0.91, 0.88, alpha)
			_add_ribbon_quad(mesh, prev_l, prev_r, cur_r, cur_l, prev_u, cur_u, c0, c1)
		prev_l = cur_l
		prev_r = cur_r
		prev_u = cur_u
		prev_a = alpha


static func _add_ribbon_quad(
	mesh: ImmediateMesh,
	a: Vector3,
	b: Vector3,
	c: Vector3,
	d: Vector3,
	u0: float,
	u1: float,
	c0: Color,
	c1: Color
) -> void:
	mesh.surface_set_color(c0)
	mesh.surface_set_uv(Vector2(u0, 0.0))
	mesh.surface_add_vertex(a)
	mesh.surface_set_color(c0)
	mesh.surface_set_uv(Vector2(u0, 1.0))
	mesh.surface_add_vertex(b)
	mesh.surface_set_color(c1)
	mesh.surface_set_uv(Vector2(u1, 1.0))
	mesh.surface_add_vertex(c)
	mesh.surface_set_color(c0)
	mesh.surface_set_uv(Vector2(u0, 0.0))
	mesh.surface_add_vertex(a)
	mesh.surface_set_color(c1)
	mesh.surface_set_uv(Vector2(u1, 1.0))
	mesh.surface_add_vertex(c)
	mesh.surface_set_color(c1)
	mesh.surface_set_uv(Vector2(u1, 0.0))
	mesh.surface_add_vertex(d)


func _build_cluster(idx: int, assets: VfxAssets, pm: ParticleProcessMaterial) -> Dictionary:
	var root := Node3D.new()
	root.name = "FlareCluster_%d" % idx
	root.visible = false
	var ribbon := ImmediateMesh.new()
	var ribbon_mi := MeshInstance3D.new()
	ribbon_mi.name = "FlareSmokeRibbons"
	ribbon_mi.mesh = ribbon
	ribbon_mi.material_override = _ribbon_mat
	ribbon_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(ribbon_mi)
	var flares: Array = []
	for i: int in FLARES_PER_CLUSTER:
		var holder := Node3D.new()
		var orb := MeshInstance3D.new()
		orb.name = "FlareCore"
		orb.mesh = assets.flare_core_mesh
		orb.material_override = _core_mat
		orb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		holder.add_child(orb)
		var halo := MeshInstance3D.new()
		halo.name = "FlareHalo"
		halo.mesh = assets.quad_mesh
		halo.material_override = _halo_mat
		halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		holder.add_child(halo)
		var trail := GPUParticles3D.new()
		trail.process_material = pm
		trail.draw_pass_1 = assets.quad_mesh
		trail.material_override = _wisp_mat
		trail.amount = TRAIL_WISPS
		trail.lifetime = 3.6
		trail.local_coords = false
		trail.emitting = false
		trail.visibility_aabb = AABB(Vector3(-24.0, -6.0, -24.0), Vector3(48.0, 24.0, 48.0))
		holder.add_child(trail)
		root.add_child(holder)
		(
			flares
			. append(
				{
					"holder": holder,
					"orb": orb,
					"halo": halo,
					"trail": trail,
					"vel": Vector3.ZERO,
					"phase": float(i) * 1.9,
					"pts": [],
					"ages": [],
					"sample_t": 0.0,
				}
			)
		)
	add_child(root)
	return {"root": root, "ribbon": ribbon, "flares": flares, "active": false, "age": 0.0}


static func _make_wisp_pm() -> ParticleProcessMaterial:
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0.1, 0.30, 0.05)
	pm.spread = 14.0
	pm.initial_velocity_min = 0.06
	pm.initial_velocity_max = 0.20
	pm.damping_min = 0.15
	pm.damping_max = 0.35
	pm.gravity = Vector3(0.18, 0.18, 0.09)
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	pm.angular_velocity_min = -20.0
	pm.angular_velocity_max = 20.0
	pm.anim_offset_min = 0.0
	pm.anim_offset_max = 1.0
	pm.scale_min = 0.18
	pm.scale_max = 0.34
	pm.scale_curve = VfxAssets.curve_tex(
		[Vector2(0.0, 0.54), Vector2(0.35, 1.10), Vector2(1.0, 1.72)]
	)
	pm.color_ramp = (
		VfxAssets
		. hdr_ramp(
			[0.0, 0.18, 0.70, 1.0],
			[
				Color(0.88, 0.87, 0.84, 0.0),
				Color(0.88, 0.87, 0.84, 0.42),
				Color(0.82, 0.81, 0.78, 0.30),
				Color(0.76, 0.75, 0.72, 0.0),
			]
		)
	)
	return pm
