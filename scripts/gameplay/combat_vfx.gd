## Whole-game tactical combat VFX: pinpoint HDR countermeasure flares (FlareVfx),
## soft billowing grey-brown tactical smoke screens, heavy-gun muzzle smoke,
## close-only infantry puffs, and throttled vehicle dust scaled by Presentation.zoom_t().
class_name CombatVfx
extends Node3D

const SMOKE_SCREEN_POOL := 4
const SMOKE_SCREEN_PARTICLES := 12
const SMOKE_SCREEN_EMIT_SEC := 10.0
const SMOKE_SCREEN_HOLD_SEC := 16.5
const MUZZLE_PUFF_POOL := 16
const MUZZLE_PUFF_PARTICLES := 5
const IMPACT_PUFF_POOL := 6
const IMPACT_PUFF_PARTICLES := 4
const VEHICLE_DUST_POOL := 12
const VEHICLE_DUST_PARTICLES := 4
const VEHICLE_DUST_COOLDOWN := 0.22

var _assets: VfxAssets
var _biome: String = "desert"
var _flares := FlareVfx.new()
var _smoke_screen_mat: ShaderMaterial
var _muzzle_smoke_mat: ShaderMaterial
var _veh_dust_mat: ShaderMaterial
var _veh_dust_mats: Dictionary[int, ShaderMaterial] = {}
var _smoke_screens: Array[Dictionary] = []
var _smoke_cursor := 0
var _muzzle_puffs: Array[Dictionary] = []
var _muzzle_cursor := 0
var _impact_puffs: Array[Dictionary] = []
var _impact_cursor := 0
var _veh_dusts: Array[Dictionary] = []
var _veh_dust_cursor := 0
var _veh_dust_timer := 0.0
var _entity_dust_cd: Dictionary[int, float] = {}
var _last_dust_info: Dictionary = {}


func setup(assets: VfxAssets) -> void:
	_assets = assets
	_flares.name = "Flares"
	add_child(_flares)
	_flares.setup(assets)
	# WHY: cosmetic smoke stays translucent so it never implies LOS/shot blocking rules lack.
	_smoke_screen_mat = assets.make_billow_smoke_mat(
		Color(0.80, 0.79, 0.75, 0.44), 0.65, 0.74, 1.12, 0.28
	)
	_smoke_screen_mat.set_shader_parameter("puff_aspect", Vector2(1.78, 0.80))
	_smoke_screen_mat.set_shader_parameter("rotation_scale", 0.28)
	_muzzle_smoke_mat = assets.make_billow_smoke_mat(
		Color(0.84, 0.83, 0.80, 0.40), 0.45, 0.66, 1.35, 0.28
	)
	_muzzle_smoke_mat.set_shader_parameter("puff_aspect", Vector2(1.42, 0.88))
	var dc := _dust_color()
	_veh_dust_mat = assets.make_billow_smoke_mat(
		Color(dc.r, dc.g, dc.b, 0.42), 0.42, 0.72, 1.15, 0.30
	)
	_veh_dust_mat.set_shader_parameter("puff_aspect", Vector2(1.95, 0.64))
	_veh_dust_mat.set_shader_parameter("rotation_scale", 0.20)
	_veh_dust_mats = VfxEjectaAssets.build_vehicle_dust_mats(assets, _biome)
	var scr := VfxEjectaAssets.make_combat_vfx_pm("screen")
	var muz := VfxEjectaAssets.make_combat_vfx_pm("muzzle")
	var imp := VfxEjectaAssets.make_combat_vfx_pm("impact")
	var dst := VfxEjectaAssets.make_combat_vfx_pm("dust")
	for i: int in SMOKE_SCREEN_POOL:
		var sp := _make_gpu_p("SmokeScreen_%d" % i, _smoke_screen_mat, scr, 12, 6.6, 24.0, false)
		add_child(sp)
		_smoke_screens.append({"node": sp, "active": false, "age": 0.0, "life": 16.5})
	for i: int in MUZZLE_PUFF_POOL:
		var mp := _make_gpu_p("MuzzleSmoke_%d" % i, _muzzle_smoke_mat, muz, 5, 1.35, 8.0, true)
		add_child(mp)
		_muzzle_puffs.append({"node": mp, "active": false, "age": 0.0, "life": 1.6})
	for i: int in IMPACT_PUFF_POOL:
		var ip := _make_gpu_p("ImpactPuff_%d" % i, _veh_dust_mat, imp, 4, 0.95, 6.0, true)
		add_child(ip)
		_impact_puffs.append({"node": ip, "active": false, "age": 0.0, "life": 1.1})
	for i: int in VEHICLE_DUST_POOL:
		var vp := _make_gpu_p("VehicleDust_%d" % i, _veh_dust_mat, dst, 4, 1.85, 8.0, true)
		add_child(vp)
		var entry := {"node": vp, "active": false, "age": 0.0, "life": 2.0, "drive_mul": 1.0}
		_veh_dusts.append(entry)
	sync_presentation()


func set_biome(biome: String) -> void:
	_biome = biome
	if _veh_dust_mat != null:
		var c := _dust_color()
		var prev: Color = _veh_dust_mat.get_shader_parameter("tint_color")
		_veh_dust_mat.set_shader_parameter("tint_color", Color(c.r, c.g, c.b, prev.a))


func clear_all() -> void:
	_flares.clear_all()
	_entity_dust_cd.clear()
	_last_dust_info.clear()
	for pool: Array[Dictionary] in [_smoke_screens, _muzzle_puffs, _impact_puffs, _veh_dusts]:
		for item: Dictionary in pool:
			item["active"] = false
			var p := item["node"] as GPUParticles3D
			p.emitting = false
			p.visible = false


func spawn_flares(origin: Vector3, forward_dir := Vector3.FORWARD, entity_id := -1) -> bool:
	return _flares.spawn(origin, forward_dir, entity_id)


func active_flare_salvo_count() -> int:
	return _flares.active_salvo_count()


func flare_max_apex_above_origin() -> float:
	return _flares.max_apex_above_origin()


func spawn_smoke_screen(world_pos: Vector3, radius_mul := 1.0) -> void:
	if _smoke_screens.is_empty():
		return
	var sc := _smoke_screens[_smoke_cursor]
	_smoke_cursor = (_smoke_cursor + 1) % _smoke_screens.size()
	var p := sc["node"] as GPUParticles3D
	p.position = Vector3(world_pos.x, 0.55, world_pos.z)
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
	p.scale = Vector3.ONE * (1.25 if heavy else 0.36)
	var base_ratio := (
		lerpf(1.0, 0.52, Presentation.zoom_t()) if heavy else clampf(0.45 * micro_w, 0.0, 1.0)
	)
	p.amount_ratio = clampf(base_ratio * GraphicsSettings.vfx_scale(), 0.0, 1.0)
	p.visible = true
	p.emitting = false
	p.restart()
	p.emitting = true
	mp["active"] = true
	mp["age"] = 0.0
	mp["life"] = 1.65 if heavy else 0.78


## Spawns a compact surface-matched dust puff for bullet and light weapon impacts.
func spawn_impact_puff(
	origin: Vector3,
	dir: Vector3,
	surface_kind: CombatSurface.Kind = CombatSurface.Kind.SAND,
	scale_mul: float = 0.6
) -> void:
	if _impact_puffs.is_empty() or Presentation.blend_t() > 0.58:
		return
	var cam := get_viewport().get_camera_3d() if get_viewport() != null else null
	var sec_d := float(GraphicsSettings.vfx_caps()["secondary_dist"])
	if cam != null and cam.global_position.distance_to(origin) > sec_d:
		return
	var ip := _impact_puffs[_impact_cursor]
	_impact_cursor = (_impact_cursor + 1) % _impact_puffs.size()
	var p := ip["node"] as GPUParticles3D
	var fdir := dir.normalized() if dir.length_squared() > 0.001 else Vector3.UP
	var up := Vector3.UP if absf(fdir.y) < 0.95 else Vector3.RIGHT
	p.look_at_from_position(origin, origin + fdir, up)
	p.scale = Vector3.ONE * clampf(scale_mul, 0.35, 1.4)
	if _assets != null:
		p.material_override = _assets.surface_dust_mat(surface_kind)
	var ratio := lerpf(0.95, 0.35, Presentation.zoom_t()) * GraphicsSettings.vfx_scale()
	p.amount_ratio = clampf(ratio, 0.15, 1.0)
	p.visible = true
	p.emitting = false
	p.restart()
	p.emitting = true
	ip["active"] = true
	ip["age"] = 0.0
	ip["life"] = 0.95


## Emits surface-, speed-, and wheel/track-matched vehicle dust; returns false if suppressed.
func pulse_vehicle_dust(
	world_pos: Vector3,
	yaw: float,
	surface_kind: CombatSurface.Kind = CombatSurface.Kind.SAND,
	speed_ratio: float = 1.0,
	is_wheeled: bool = false,
	entity_id: int = -1
) -> bool:
	if _veh_dusts.is_empty():
		return false
	var surf_w := CombatSurface.vehicle_dust_strength(surface_kind)
	if surf_w <= 0.01 or speed_ratio < 0.08:
		return false
	if entity_id >= 0:
		if float(_entity_dust_cd.get(entity_id, 0.0)) > 0.0:
			return false
	elif _veh_dust_timer > 0.0:
		return false
	var spd := clampf(speed_ratio, 0.12, 1.35)
	var base_cd := VEHICLE_DUST_COOLDOWN * (0.85 if is_wheeled else 1.05) / maxf(spd, 0.35)
	if entity_id >= 0:
		_entity_dust_cd[entity_id] = clampf(base_cd, 0.14, 0.55)
	else:
		_veh_dust_timer = VEHICLE_DUST_COOLDOWN
	var vd := _veh_dusts[_veh_dust_cursor]
	_veh_dust_cursor = (_veh_dust_cursor + 1) % _veh_dusts.size()
	var back_dist := 1.05 if not is_wheeled else 0.88
	var back := Vector3(sin(yaw), 0.0, cos(yaw)) * back_dist
	var p := vd["node"] as GPUParticles3D
	p.position = Vector3(world_pos.x + back.x, world_pos.y + 0.16, world_pos.z + back.z)
	# WHY: tracked armor kicks up a wider, lower dual-tread wake than narrow wheeled tires.
	var width_mul := 0.74 if is_wheeled else 1.18
	var height_mul := 1.05 if is_wheeled else 0.84
	var speed_scale := lerpf(0.55, 1.15, clampf(spd, 0.0, 1.2) / 1.2)
	p.scale = Vector3(width_mul * speed_scale, height_mul * speed_scale, width_mul * speed_scale)
	var mat := _veh_dust_mats.get(int(surface_kind), _veh_dust_mat) as ShaderMaterial
	if mat != null:
		p.material_override = mat
	var drive_mul := (0.76 if is_wheeled else 1.08) * surf_w * clampf(spd, 0.25, 1.2)
	p.amount_ratio = clampf(
		lerpf(1.0, 0.34, Presentation.zoom_t()) * GraphicsSettings.vfx_scale() * drive_mul,
		0.12,
		1.0
	)
	p.visible = true
	p.emitting = false
	p.restart()
	p.emitting = true
	vd["active"] = true
	vd["age"] = 0.0
	vd["life"] = 1.65 if is_wheeled else 2.05
	vd["surface"] = surface_kind
	vd["drive_mul"] = drive_mul
	_last_dust_info = {
		"surface": surface_kind,
		"color": CombatSurface.dust_color(surface_kind, _biome),
		"strength": surf_w,
		"speed_ratio": spd,
		"is_wheeled": is_wheeled,
		"scale": p.scale,
		"amount_ratio": p.amount_ratio,
	}
	return true


## Returns metadata from the most recent emitted vehicle dust pulse (used by regression tests).
func last_vehicle_dust_info() -> Dictionary:
	return _last_dust_info


func active_particle_count() -> int:
	var total := _flares.active_particle_count()
	for pool: Array[Dictionary] in [_smoke_screens, _muzzle_puffs, _impact_puffs, _veh_dusts]:
		for item: Dictionary in pool:
			if bool(item["active"]):
				var p := item["node"] as GPUParticles3D
				total += int(roundf(float(p.amount) * p.amount_ratio))
	return total


## Returns the flare core mesh radius and HDR color (used by visual regression tests).
func flare_core_info() -> Dictionary:
	return _flares.core_info()


func sync_presentation() -> void:
	_flares.sync_presentation()
	var zt := Presentation.zoom_t()
	var gs := GraphicsSettings.vfx_scale()
	var screen_r := clampf(lerpf(1.0, 0.56, zt) * gs, 0.0, 1.0)
	for sc: Dictionary in _smoke_screens:
		(sc["node"] as GPUParticles3D).amount_ratio = screen_r
	if _smoke_screen_mat != null:
		_smoke_screen_mat.set_shader_parameter(
			"tint_color", Color(0.80, 0.79, 0.75, lerpf(0.44, 0.26, zt))
		)
	var dust_r := clampf(lerpf(1.0, 0.34, zt) * gs, 0.0, 1.0)
	for vd: Dictionary in _veh_dusts:
		var dm := float(vd.get("drive_mul", 1.0))
		(vd["node"] as GPUParticles3D).amount_ratio = clampf(dust_r * dm, 0.10, 1.0)
	if _veh_dust_mat != null:
		var c := _dust_color()
		var dust_tint := Color(c.r, c.g, c.b, lerpf(0.42, 0.18, zt))
		_veh_dust_mat.set_shader_parameter("tint_color", dust_tint)
	for k_val: int in _veh_dust_mats.keys():
		var kind := k_val as CombatSurface.Kind
		var sc := CombatSurface.dust_color(kind, _biome)
		var sw := maxf(CombatSurface.vehicle_dust_strength(kind), 0.14)
		var sa := lerpf(0.42, 0.20, zt) * sw
		_veh_dust_mats[k_val].set_shader_parameter("tint_color", Color(sc.r, sc.g, sc.b, sa))


func _process(delta: float) -> void:
	if _veh_dust_timer > 0.0:
		_veh_dust_timer = maxf(_veh_dust_timer - delta, 0.0)
	for eid: int in _entity_dust_cd.keys():
		var rem := float(_entity_dust_cd[eid]) - delta
		if rem <= 0.0:
			_entity_dust_cd.erase(eid)
		else:
			_entity_dust_cd[eid] = rem
	var cam := get_viewport().get_camera_3d() if get_viewport() != null else null
	var cam_pos := cam.global_position if cam != null else Vector3(0.0, 12.0, 12.0)
	_flares.step(delta, cam_pos)
	_step_timed_pool(_smoke_screens, delta, SMOKE_SCREEN_EMIT_SEC)
	_step_timed_pool(_muzzle_puffs, delta, 99.0)
	_step_timed_pool(_impact_puffs, delta, 99.0)
	_step_timed_pool(_veh_dusts, delta, 99.0)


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


func _dust_color() -> Color:
	return Color(0.78, 0.74, 0.67) if _biome == "temperate" else Color(0.88, 0.82, 0.70)
