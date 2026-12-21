## Pooled countermeasure flare salvos: tiny HDR white-yellow pinpoint cores that pop
## sideways/down from the airframe in a gentle downward arc (<= 1 m rise above launch),
## leaving thin drifting smoke trails that dissolve within ~2 s (capped at 3 active salvos).
class_name FlareVfx
extends Node3D

const CLUSTER_POOL := 3
const FLARES_PER_CLUSTER := 4
const BURN_SEC := 1.15
const TRAIL_LIFE_SEC := 1.45
const HOLD_SEC := 2.65
const TRAIL_SAMPLE_SEC := 0.032
const TRAIL_MAX_PTS := 44
const TRAIL_WISPS := 8
const GRAVITY := 4.8
const SALVO_COOLDOWN_SEC := 6.5
const SPATIAL_COOLDOWN_RADIUS := 3.5
const MIN_UP_VEL := -0.85
const MAX_UP_VEL := 0.45

var _assets: VfxAssets
var _core_mat: StandardMaterial3D
var _halo_mat: StandardMaterial3D
var _ribbon_mat: StandardMaterial3D
var _ribbon_tex: ImageTexture
var _wisp_mat: ShaderMaterial
var _clusters: Array[Dictionary] = []
var _clock := 0.0
var _entity_cooldowns: Dictionary[int, float] = {}
var _recent_spawns: Array[Dictionary] = []


func setup(assets: VfxAssets) -> void:
	_assets = assets
	_ribbon_tex = SmokeBillowAssets.make_ribbon_tex(64)
	var mats := SmokeBillowAssets.make_flare_materials(assets.flare_halo_tex, _ribbon_tex)
	_core_mat = mats["core"] as StandardMaterial3D
	_halo_mat = mats["halo"] as StandardMaterial3D
	_ribbon_mat = mats["ribbon"] as StandardMaterial3D
	_wisp_mat = assets.make_billow_smoke_mat(Color(0.86, 0.85, 0.82, 0.30), 0.75, 0.68, 1.55, 0.28)
	_wisp_mat.set_shader_parameter("puff_aspect", Vector2(1.45, 0.92))
	_wisp_mat.set_shader_parameter("rotation_scale", 0.55)
	var pm := SmokeBillowAssets.make_flare_wisp_pm()
	for i: int in CLUSTER_POOL:
		_clusters.append(_build_cluster(i, assets, pm))
	sync_presentation()


func clear_all() -> void:
	_clock = 0.0
	_entity_cooldowns.clear()
	_recent_spawns.clear()
	for fc: Dictionary in _clusters:
		fc["active"] = false
		fc["max_apex_y"] = 0.0
		(fc["root"] as Node3D).visible = false
		(fc["ribbon"] as ImmediateMesh).clear_surfaces()
		for sub: Dictionary in fc["flares"] as Array:
			(sub["trail"] as GPUParticles3D).emitting = false
			(sub["orb"] as MeshInstance3D).visible = false
			(sub["halo"] as MeshInstance3D).visible = false
			(sub["pts"] as Array).clear()
			(sub["ages"] as Array).clear()


func spawn(origin: Vector3, forward_dir := Vector3.FORWARD, entity_id := -1) -> bool:
	if _clusters.is_empty():
		return false
	if _is_on_cooldown(origin, entity_id):
		return false
	var fc := _alloc_inactive_cluster()
	if fc.is_empty():
		return false
	_record_cooldown(origin, entity_id)
	var root := fc["root"] as Node3D
	root.position = origin
	root.visible = true
	fc["active"] = true
	fc["age"] = 0.0
	fc["max_apex_y"] = 0.0
	(fc["ribbon"] as ImmediateMesh).clear_surfaces()
	var fwd := Vector3(forward_dir.x, 0.0, forward_dir.z)
	fwd = fwd.normalized() if fwd.length_squared() >= 0.01 else Vector3(1.0, 0.0, 0.0)
	var right := Vector3(-fwd.z, 0.0, fwd.x)
	var flares: Array = fc["flares"]
	for i: int in flares.size():
		var sub: Dictionary = flares[i]
		var side := -1.0 if i % 2 == 0 else 1.0
		# WHY: eject sideways and slightly downward from fuselage dispensers with minimal rise.
		sub["vel"] = (
			right * (side * randf_range(3.0, 4.4))
			- fwd * randf_range(0.65, 1.55)
			+ Vector3(0.0, randf_range(MIN_UP_VEL, MAX_UP_VEL), 0.0)
		)
		var start_local := Vector3(side * 0.46, -0.22, randf_range(-0.20, 0.20))
		(sub["holder"] as Node3D).position = start_local
		sub["start_local"] = start_local
		sub["delay"] = float(i) * 0.055
		sub["started"] = false
		var orb := sub["orb"] as MeshInstance3D
		orb.visible = false
		orb.scale = Vector3.ONE * randf_range(0.75, 1.0)
		var halo := sub["halo"] as MeshInstance3D
		halo.visible = false
		halo.scale = Vector3.ONE * randf_range(0.11, 0.15)
		(sub["pts"] as Array).clear()
		(sub["ages"] as Array).clear()
		sub["sample_t"] = 0.0
		var trail := sub["trail"] as GPUParticles3D
		trail.emitting = false
	sync_presentation()
	return true


func active_salvo_count() -> int:
	var n := 0
	for fc: Dictionary in _clusters:
		if bool(fc["active"]):
			n += 1
	return n


## Returns the highest local Y reached above launch origin across all flare clusters.
func max_apex_above_origin() -> float:
	var best := -99.0
	for fc: Dictionary in _clusters:
		var apex := float(fc.get("max_apex_y", -99.0))
		if apex > best:
			best = apex
	return best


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
	var flare_r := lerpf(1.0, 0.45, zt)
	for fc: Dictionary in _clusters:
		for sub: Dictionary in fc["flares"] as Array:
			(sub["trail"] as GPUParticles3D).amount_ratio = flare_r
	if _ribbon_mat != null:
		_ribbon_mat.albedo_color.a = lerpf(0.38, 0.18, zt)


func step(delta: float, cam_pos: Vector3) -> void:
	_clock += delta
	for fc: Dictionary in _clusters:
		if not bool(fc["active"]):
			continue
		var age := float(fc["age"]) + delta
		fc["age"] = age
		var root := fc["root"] as Node3D
		var cam_local := root.to_local(cam_pos)
		var ribbon := fc["ribbon"] as ImmediateMesh
		ribbon.clear_surfaces()
		var has_verts := false
		var any_alive := false
		for sub: Dictionary in fc["flares"] as Array:
			var local_age := age - float(sub["delay"])
			if local_age < 0.0:
				any_alive = true
				continue
			var burning := local_age < BURN_SEC
			if burning:
				any_alive = true
			if _step_flare(fc, sub, root, delta, local_age, burning):
				any_alive = true
				if not has_verts:
					ribbon.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
					has_verts = true
				SmokeBillowAssets.emit_flare_ribbon(
					ribbon,
					sub["pts"] as Array,
					sub["ages"] as Array,
					cam_local,
					burning,
					(sub["holder"] as Node3D).position,
					TRAIL_LIFE_SEC
				)
		if has_verts:
			ribbon.surface_end()
		if age >= HOLD_SEC or (not any_alive and age > BURN_SEC):
			fc["active"] = false
			root.visible = false
			ribbon.clear_surfaces()


func _is_on_cooldown(origin: Vector3, entity_id: int) -> bool:
	if entity_id >= 0:
		if _entity_cooldowns.has(entity_id):
			return (_clock - float(_entity_cooldowns[entity_id])) < SALVO_COOLDOWN_SEC
		return false
	var r2 := SPATIAL_COOLDOWN_RADIUS * SPATIAL_COOLDOWN_RADIUS
	var kept: Array[Dictionary] = []
	var blocked := false
	for rec: Dictionary in _recent_spawns:
		if (_clock - float(rec["t"])) < SALVO_COOLDOWN_SEC:
			kept.append(rec)
			var p: Vector3 = rec["pos"]
			var d := Vector2(origin.x - p.x, origin.z - p.z)
			if d.length_squared() <= r2:
				blocked = true
	_recent_spawns = kept
	return blocked


func _record_cooldown(origin: Vector3, entity_id: int) -> void:
	if entity_id >= 0:
		_entity_cooldowns[entity_id] = _clock
	_recent_spawns.append({"pos": origin, "t": _clock})


func _alloc_inactive_cluster() -> Dictionary:
	for fc: Dictionary in _clusters:
		if not bool(fc["active"]):
			return fc
	return {}


func _step_flare(
	fc: Dictionary, sub: Dictionary, root: Node3D, delta: float, local_age: float, burning: bool
) -> bool:
	var holder := sub["holder"] as Node3D
	var orb := sub["orb"] as MeshInstance3D
	var halo := sub["halo"] as MeshInstance3D
	var trail := sub["trail"] as GPUParticles3D
	var pts: Array = sub["pts"]
	var ages: Array = sub["ages"]
	if not bool(sub["started"]):
		sub["started"] = true
		var start_local: Vector3 = sub["start_local"]
		holder.position = start_local
		orb.visible = true
		halo.visible = true
		pts.append(start_local)
		ages.append(0.0)
		trail.emitting = false
		trail.restart()
		trail.emitting = true
		fc["max_apex_y"] = maxf(float(fc["max_apex_y"]), start_local.y)
	for k: int in ages.size():
		var a_k := float(ages[k]) + delta
		ages[k] = a_k
		var life_frac := clampf(a_k / TRAIL_LIFE_SEC, 0.0, 1.0)
		var curl_amp := lerpf(0.06, 0.34, life_frac)
		var curl_x := sin(a_k * 3.5 + float(k) * 0.55 + float(sub["phase"])) * curl_amp
		var curl_z := cos(a_k * 2.9 + float(k) * 0.43 + float(sub["phase"]) * 0.7) * curl_amp
		var curl_y := sin(a_k * 2.1 + float(k) * 0.38) * 0.04
		var wind := CombatSurface.wind_drift(-0.03, 0.50)
		var p_next := (
			(pts[k] as Vector3) + Vector3(wind.x + curl_x, wind.y + curl_y, wind.z + curl_z) * delta
		)
		pts[k] = p_next
		fc["max_apex_y"] = maxf(float(fc["max_apex_y"]), p_next.y)
	while not ages.is_empty() and float(ages[0]) >= TRAIL_LIFE_SEC:
		ages.pop_front()
		pts.pop_front()
	if burning:
		var vel: Vector3 = sub["vel"]
		var drag := maxf(1.0 - delta * 0.80, 0.0)
		vel.x *= drag
		vel.z *= drag
		vel.y -= GRAVITY * delta
		holder.position += vel * delta
		if root.position.y + holder.position.y < 0.12:
			holder.position.y = 0.12 - root.position.y
			vel.y = 0.0
			vel.x *= 0.40
			vel.z *= 0.40
		fc["max_apex_y"] = maxf(float(fc["max_apex_y"]), holder.position.y)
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
		var flicker := 0.88 + 0.24 * sin(local_age * 52.0 + float(sub["phase"]))
		var fade := 1.0 - smoothstep(BURN_SEC * 0.70, BURN_SEC, local_age)
		orb.scale = Vector3.ONE * (0.82 * flicker * maxf(fade, 0.08))
		halo.scale = Vector3.ONE * (0.12 * flicker * maxf(fade, 0.06))
	else:
		orb.visible = false
		halo.visible = false
		trail.emitting = false
	return pts.size() >= 2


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
		trail.lifetime = 1.65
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
					"start_local": Vector3.ZERO,
					"delay": 0.0,
					"started": false,
					"phase": float(i) * 1.9,
					"pts": [],
					"ages": [],
					"sample_t": 0.0,
				}
			)
		)
	add_child(root)
	return {
		"root": root,
		"ribbon": ribbon,
		"flares": flares,
		"active": false,
		"age": 0.0,
		"max_apex_y": 0.0,
	}
