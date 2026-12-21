## Persistent low-profile battlefield marks: pooled vehicle track decals and physical
## bouncing debris chunks that settle and remain on the sand (oldest fade past cap ~256).
class_name BattlefieldMarks
extends Node3D

const TRACK_POOL := 112
const DEBRIS_POOL := 80
const MAX_TOTAL_MARKS := WreckageFx.SCORCH_POOL + TRACK_POOL + DEBRIS_POOL
const TRACK_STEP_DIST := 1.35
const DEBRIS_GRAVITY := -19.0
const HOT_SPARK_GRAVITY := -24.0
const HOT_SPARK_MAX_LIFE := 0.46
const HOT_SPARK_MAX_UP_VEL := 4.8
const HOT_SPARK_MAX_HORIZ_VEL := 5.6
const HOT_SPARK_MAX_HEIGHT := 2.4
const MAX_HOT_SPARKS_PER_FRAME := 4
const MAX_ACTIVE_HOT_SPARKS := 10
const DEBRIS_RESTITUTION := 0.38
const DEBRIS_FRICTION := 0.62
const FADE_TAIL := 20

var _tracks: Array[Decal] = []
var _track_cursor := 0
var _track_total := 0
var _track_tex: ImageTexture
var _last_vehicle_pos: Dictionary[int, Vector3] = {}

var _assets: VfxAssets
var _debris: Array[Dictionary] = []
var _debris_cursor := 0
var _debris_total := 0
var _hot_sparks_this_frame := 0
var _debris_mesh: BoxMesh
var _debris_mat: StandardMaterial3D


func setup(assets: VfxAssets) -> void:
	_assets = assets
	_track_tex = VfxEjectaAssets.make_track_tex(64)
	for i: int in TRACK_POOL:
		var d := Decal.new()
		d.texture_albedo = _track_tex
		d.albedo_mix = 0.85
		d.normal_fade = 0.4
		d.upper_fade = 0.16
		d.lower_fade = 0.16
		d.visible = false
		add_child(d)
		_tracks.append(d)

	_debris_mesh = BoxMesh.new()
	_debris_mesh.size = Vector3(0.09, 0.035, 0.13)
	_debris_mat = StandardMaterial3D.new()
	_debris_mat.albedo_color = Color(0.32, 0.30, 0.27)
	_debris_mat.roughness = 0.84
	_debris_mat.metallic = 0.24
	_debris_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	if assets != null and assets.wreck_mat != null and assets.wreck_mat.normal_texture != null:
		_debris_mat.normal_enabled = true
		_debris_mat.normal_texture = assets.wreck_mat.normal_texture
		_debris_mat.normal_scale = 0.65

	for i: int in DEBRIS_POOL:
		var mi := MeshInstance3D.new()
		mi.mesh = _debris_mesh
		mi.material_override = _debris_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = 90.0
		mi.visibility_range_end_margin = 12.0
		mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		mi.visible = false
		add_child(mi)
		(
			_debris
			. append(
				{
					"node": mi,
					"active": false,
					"resting": false,
					"vel": Vector3.ZERO,
					"ang_vel": Vector3.ZERO,
					"half_h": 0.05,
					"floor_y": 0.0,
					"bounces": 0,
					"seq": 0,
					"rest_age": 0.0,
					"spark_age": 0.0,
					"base_scale": Vector3.ONE,
					"is_spark": false,
					"surface": CombatSurface.Kind.SAND,
				}
			)
		)


func clear_all() -> void:
	for d: Decal in _tracks:
		d.visible = false
	_track_cursor = 0
	_track_total = 0
	_last_vehicle_pos.clear()
	for entry: Dictionary in _debris:
		(entry["node"] as MeshInstance3D).visible = false
		entry["active"] = false
		entry["resting"] = false
	_debris_cursor = 0
	_debris_total = 0
	_hot_sparks_this_frame = 0


## Stamps a dual-tread vehicle track decal whenever a ground vehicle moves TRACK_STEP_DIST metres.
func record_vehicle_track(entity_id: int, world_pos: Vector3, yaw: float, width := 1.35) -> void:
	if _tracks.is_empty():
		return
	var flat_pos := Vector3(world_pos.x, 0.0, world_pos.z)
	if not _last_vehicle_pos.has(entity_id):
		_last_vehicle_pos[entity_id] = flat_pos
		return
	var prev: Vector3 = _last_vehicle_pos[entity_id]
	if prev.distance_to(flat_pos) < TRACK_STEP_DIST:
		return
	_last_vehicle_pos[entity_id] = flat_pos
	var d := _tracks[_track_cursor]
	_track_cursor = (_track_cursor + 1) % _tracks.size()
	_track_total += 1
	d.position = flat_pos
	d.size = Vector3(width, 0.16, 1.45)
	d.rotation.y = yaw
	d.modulate = Color(1.0, 1.0, 1.0, 0.56)
	d.visible = true
	_fade_oldest_tracks()


## Spawns `count` surface-matched physical mesh fragments that arc, spin, hit ground, and settle.
func spawn_debris_burst(
	at: Vector3,
	count: int,
	power := 1.0,
	surface_kind: CombatSurface.Kind = CombatSurface.Kind.SAND,
	travel_dir: Vector3 = Vector3.ZERO,
	floor_y: float = 0.0
) -> void:
	if _debris.is_empty() or count <= 0:
		return
	var caps := GraphicsSettings.vfx_caps()
	var cap := clampi(int(caps["debris"]), 8, DEBRIS_POOL)
	var cam := get_viewport().get_camera_3d() if get_viewport() != null else null
	if cam != null:
		var cam_dist := cam.global_position.distance_to(at)
		var sec_dist := float(caps["secondary_dist"])
		if cam_dist > sec_dist:
			# WHY: cull distant secondary fragments first to protect frame time in big battles.
			count = mini(count, 1) if power >= 1.0 else 0
			if count <= 0:
				return
	var dir_h := Vector3(travel_dir.x, 0.0, travel_dir.z)
	var has_dir := dir_h.length_squared() > 0.01
	if has_dir:
		dir_h = dir_h.normalized()
	var right_h := Vector3(-dir_h.z, 0.0, dir_h.x) if has_dir else Vector3.RIGHT
	var active_sparks := active_hot_spark_count()
	var spark_cap := clampi(
		int(roundf(float(MAX_ACTIVE_HOT_SPARKS) * GraphicsSettings.vfx_scale())), 4, 14
	)
	var burst_spark_max := mini(2, maxi(Fx.div(count, 3), 1)) if count >= 2 else 0
	var burst_sparks := 0
	for i: int in count:
		var entry: Dictionary = _debris[_debris_cursor % cap]
		_debris_cursor = (_debris_cursor + 1) % cap
		_debris_total += 1
		var mi: MeshInstance3D = entry["node"]
		var is_spark := (
			surface_kind == CombatSurface.Kind.ARMOR
			and burst_sparks < burst_spark_max
			and _hot_sparks_this_frame < MAX_HOT_SPARKS_PER_FRAME
			and active_sparks < spark_cap
		)
		if is_spark:
			burst_sparks += 1
			_hot_sparks_this_frame += 1
			active_sparks += 1
		if _assets != null:
			var f_mesh := _assets.surface_frag_mesh(surface_kind, i + _debris_total)
			mi.mesh = _assets.frag_spark_mesh if is_spark else f_mesh
			var f_mat := _assets.surface_frag_mat(surface_kind)
			mi.material_override = _assets.frag_spark_mat if is_spark else f_mat
		var vel := Vector3.ZERO
		if has_dir:
			# WHY: deflect ejecta off armor/crater away from the shooter-to-target sightline.
			var side_sign := -1.0 if i % 2 == 0 else 1.0
			var forward_bias := (
				randf_range(-0.35, 0.55)
				if surface_kind == CombatSurface.Kind.ARMOR
				else randf_range(0.15, 0.85)
			)
			var lateral := right_h * (side_sign * randf_range(0.45, 1.15))
			var horiz_v := (dir_h * forward_bias + lateral).normalized()
			var spd := randf_range(2.4, 6.2 if is_spark else 5.2) * power
			var up_v := randf_range(2.8, 6.8 if is_spark else 6.0) * power
			vel = Vector3(horiz_v.x * spd, up_v, horiz_v.z * spd)
		else:
			var angle := randf() * TAU
			var horiz := randf_range(1.6, 5.2) * power
			var up := randf_range(2.8, 6.6) * power
			vel = Vector3(cos(angle) * horiz, up, sin(angle) * horiz)
		if is_spark:
			var h_spd := Vector2(vel.x, vel.z).length()
			if h_spd > HOT_SPARK_MAX_HORIZ_VEL:
				var hs := HOT_SPARK_MAX_HORIZ_VEL / h_spd
				vel.x *= hs
				vel.z *= hs
			vel.y = clampf(vel.y, 1.4, HOT_SPARK_MAX_UP_VEL)
		var size_mul := clampf(power, 0.72, 1.15)
		var sx := randf_range(0.65, 1.15) * size_mul
		var sy := randf_range(0.65, 1.15) * size_mul
		var sz := randf_range(0.65, 1.15) * size_mul
		if is_spark:
			sx = 0.68 * size_mul
			sy = randf_range(0.68, 1.05) * size_mul
			sz = 0.68 * size_mul
		var half_h := 0.045 * sy
		mi.scale = Vector3(sx, sy, sz)
		entry["base_scale"] = mi.scale
		mi.position = Vector3(at.x, maxf(at.y, floor_y + 0.18) + randf_range(0.04, 0.36), at.z)
		mi.rotation = Vector3(randf() * TAU, randf() * TAU, randf() * TAU)
		mi.visible = true
		entry["active"] = true
		entry["resting"] = false
		entry["vel"] = vel
		entry["ang_vel"] = Vector3(
			randf_range(-11.0, 11.0), randf_range(-11.0, 11.0), randf_range(-11.0, 11.0)
		)
		entry["half_h"] = half_h
		entry["floor_y"] = floor_y
		entry["bounces"] = 0
		entry["seq"] = _debris_total
		entry["rest_age"] = 0.0
		entry["spark_age"] = 0.0
		entry["is_spark"] = is_spark
		entry["surface"] = surface_kind
	_fade_oldest_debris(cap)


## Enforces active preset debris cap immediately when GraphicsSettings changes.
func enforce_preset_caps() -> void:
	var cap := clampi(int(GraphicsSettings.vfx_caps()["debris"]), 8, DEBRIS_POOL)
	for i: int in range(cap, _debris.size()):
		var entry: Dictionary = _debris[i]
		if bool(entry["active"]):
			entry["active"] = false
			entry["resting"] = false
			(entry["node"] as MeshInstance3D).visible = false


## Returns distinct surface kinds currently represented among active mesh fragments (for tests).
func active_surface_kinds() -> Array[int]:
	var seen: Dictionary[int, bool] = {}
	for entry: Dictionary in _debris:
		if bool(entry["active"]):
			seen[int(entry["surface"])] = true
	var out: Array[int] = []
	for k: int in seen.keys():
		out.append(k)
	return out


func _process(delta: float) -> void:
	step_physics(delta)


## Advances airborne and bouncing debris chunks until they settle flat on the battlefield.
func step_physics(delta: float) -> void:
	_hot_sparks_this_frame = 0
	var dt := minf(delta, 0.05)
	if dt <= 0.0:
		return
	var max_life := float(GraphicsSettings.vfx_caps()["debris_life"])
	for entry: Dictionary in _debris:
		if not bool(entry["active"]):
			continue
		var mi: MeshInstance3D = entry["node"]
		if bool(entry["resting"]):
			var r_age := float(entry["rest_age"]) + dt
			entry["rest_age"] = r_age
			if r_age >= max_life:
				entry["active"] = false
				entry["resting"] = false
				mi.visible = false
			elif r_age >= max_life - 1.5:
				var ft := clampf((r_age - (max_life - 1.5)) / 1.5, 0.0, 1.0)
				var base_y := float(entry["floor_y"]) + float(entry["half_h"])
				mi.position.y = lerpf(base_y, float(entry["floor_y"]) - 0.08, ft)
			continue
		var is_sp := bool(entry["is_spark"])
		var vel: Vector3 = entry["vel"]
		var ang: Vector3 = entry["ang_vel"]
		vel.y += (HOT_SPARK_GRAVITY if is_sp else DEBRIS_GRAVITY) * dt
		var next_pos := mi.position + vel * dt
		var floor_y := float(entry["floor_y"])
		var floor_h := floor_y + float(entry["half_h"])
		if is_sp:
			var s_age := float(entry["spark_age"]) + dt
			entry["spark_age"] = s_age
			if next_pos.y > floor_y + HOT_SPARK_MAX_HEIGHT:
				next_pos.y = floor_y + HOT_SPARK_MAX_HEIGHT
				vel.y = minf(vel.y, 0.0)
			if next_pos.y <= floor_h or s_age >= HOT_SPARK_MAX_LIFE:
				# WHY: hot sparks cool and extinguish on ground contact or max life.
				entry["active"] = false
				mi.visible = false
				continue
			var life_fade := clampf(1.0 - s_age / HOT_SPARK_MAX_LIFE, 0.0, 1.0)
			var ground_fade := (
				clampf((next_pos.y - floor_h) / 0.35, 0.12, 1.0) if vel.y < 0.0 else 1.0
			)
			mi.scale = (entry["base_scale"] as Vector3) * minf(life_fade, ground_fade)
		elif next_pos.y <= floor_h:
			next_pos.y = floor_h
			var bounces := int(entry["bounces"]) + 1
			entry["bounces"] = bounces
			if absf(vel.y) < 1.15 or bounces >= 3:
				vel = Vector3.ZERO
				ang = Vector3.ZERO
				entry["resting"] = true
				entry["rest_age"] = 0.0
				mi.rotation.x = 0.0
				mi.rotation.z = 0.0
			else:
				vel.y = -vel.y * DEBRIS_RESTITUTION
				vel.x *= DEBRIS_FRICTION
				vel.z *= DEBRIS_FRICTION
				ang *= 0.55
		if not bool(entry["resting"]):
			if is_sp and vel.length_squared() > 0.04:
				var up := Vector3.UP if absf(vel.normalized().y) < 0.96 else Vector3.RIGHT
				mi.look_at_from_position(next_pos, next_pos + vel, up)
			elif not is_sp:
				mi.rotation += ang * dt
		mi.position = next_pos
		entry["vel"] = vel
		entry["ang_vel"] = ang


## Number of currently airborne hot spark fragments (used by caps and regression tests).
func active_hot_spark_count() -> int:
	var count := 0
	for entry: Dictionary in _debris:
		count += int(bool(entry["active"]) and bool(entry["is_spark"]))
	return count


func active_track_count() -> int:
	var count := 0
	for d: Decal in _tracks:
		count += int(d.visible)
	return count


func active_debris_count() -> int:
	var count := 0
	for entry: Dictionary in _debris:
		count += int(bool(entry["active"]))
	return count


func resting_debris_count() -> int:
	var count := 0
	for entry: Dictionary in _debris:
		count += int(bool(entry["active"]) and bool(entry["resting"]))
	return count


func total_mark_count(wreckage: WreckageFx) -> int:
	var scorches := wreckage.active_crater_count() if wreckage != null else 0
	return scorches + active_track_count() + active_debris_count()


func _fade_oldest_tracks() -> void:
	if _track_total < TRACK_POOL:
		return
	for step_i: int in FADE_TAIL:
		var idx := (_track_cursor + step_i) % TRACK_POOL
		var frac := float(step_i + 1) / float(FADE_TAIL)
		_tracks[idx].modulate.a = 0.56 * frac


func _fade_oldest_debris(cap: int = DEBRIS_POOL) -> void:
	if _debris_total < cap:
		return
	var tail := mini(12, cap)
	for step_i: int in tail:
		var idx := (_debris_cursor + step_i) % cap
		var entry: Dictionary = _debris[idx]
		if bool(entry["active"]) and bool(entry["resting"]):
			var mi: MeshInstance3D = entry["node"]
			var frac := float(step_i + 1) / float(tail)
			var fy := float(entry["floor_y"])
			mi.position.y = lerpf(fy - 0.05, fy + float(entry["half_h"]), frac)
