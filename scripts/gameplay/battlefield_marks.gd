## Persistent low-profile battlefield marks: pooled vehicle track decals and physical
## bouncing debris chunks that settle and remain on the sand (oldest fade past cap ~256).
class_name BattlefieldMarks
extends Node3D

const TRACK_POOL := 112
const DEBRIS_POOL := 80
const MAX_TOTAL_MARKS := WreckageFx.SCORCH_POOL + TRACK_POOL + DEBRIS_POOL
const TRACK_STEP_DIST := 1.35
const DEBRIS_GRAVITY := -19.0
const DEBRIS_RESTITUTION := 0.38
const DEBRIS_FRICTION := 0.62
const FADE_TAIL := 20

var _tracks: Array[Decal] = []
var _track_cursor := 0
var _track_total := 0
var _track_tex: ImageTexture
var _last_vehicle_pos: Dictionary[int, Vector3] = {}

var _debris: Array[Dictionary] = []
var _debris_cursor := 0
var _debris_total := 0
var _debris_mesh: BoxMesh
var _debris_mat: StandardMaterial3D


func setup(assets: VfxAssets) -> void:
	_track_tex = _make_track_tex(64)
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
	_debris_mat.albedo_color = Color(0.20, 0.17, 0.14)
	_debris_mat.roughness = 0.90
	_debris_mat.metallic = 0.24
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
					"bounces": 0,
					"seq": 0,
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


## Spawns `count` physical debris chunks that arc, tumble, bounce off the sand and stay.
func spawn_debris_burst(at: Vector3, count: int, power := 1.0) -> void:
	if _debris.is_empty() or count <= 0:
		return
	for i: int in count:
		var entry: Dictionary = _debris[_debris_cursor]
		_debris_cursor = (_debris_cursor + 1) % _debris.size()
		_debris_total += 1
		var mi: MeshInstance3D = entry["node"]
		var angle := randf() * TAU
		var horiz := randf_range(1.4, 4.8) * power
		var up := randf_range(2.6, 6.4) * power
		var sx := randf_range(0.55, 1.10) * clampf(power, 0.75, 1.25)
		var sy := randf_range(0.45, 0.95) * clampf(power, 0.75, 1.15)
		var sz := randf_range(0.55, 1.15) * clampf(power, 0.75, 1.25)
		var half_h := 0.018 * sy
		mi.scale = Vector3(sx, sy, sz)
		mi.position = Vector3(at.x, maxf(at.y, 0.25) + randf_range(0.05, 0.45), at.z)
		mi.rotation = Vector3(randf() * TAU, randf() * TAU, randf() * TAU)
		mi.visible = true
		entry["active"] = true
		entry["resting"] = false
		entry["vel"] = Vector3(cos(angle) * horiz, up, sin(angle) * horiz)
		entry["ang_vel"] = Vector3(
			randf_range(-9.0, 9.0), randf_range(-9.0, 9.0), randf_range(-9.0, 9.0)
		)
		entry["half_h"] = half_h
		entry["bounces"] = 0
		entry["seq"] = _debris_total
	_fade_oldest_debris()


func _process(delta: float) -> void:
	step_physics(delta)


## Advances airborne and bouncing debris chunks until they settle flat on the battlefield.
func step_physics(delta: float) -> void:
	var dt := minf(delta, 0.05)
	if dt <= 0.0:
		return
	for entry: Dictionary in _debris:
		if not bool(entry["active"]) or bool(entry["resting"]):
			continue
		var mi: MeshInstance3D = entry["node"]
		var vel: Vector3 = entry["vel"]
		var ang: Vector3 = entry["ang_vel"]
		vel.y += DEBRIS_GRAVITY * dt
		var next_pos := mi.position + vel * dt
		var half_h := float(entry["half_h"])
		if next_pos.y <= half_h:
			next_pos.y = half_h
			var bounces := int(entry["bounces"]) + 1
			entry["bounces"] = bounces
			if absf(vel.y) < 1.15 or bounces >= 3:
				vel = Vector3.ZERO
				ang = Vector3.ZERO
				entry["resting"] = true
				mi.rotation.x = 0.0
				mi.rotation.z = 0.0
			else:
				vel.y = -vel.y * DEBRIS_RESTITUTION
				vel.x *= DEBRIS_FRICTION
				vel.z *= DEBRIS_FRICTION
				ang *= 0.55
		else:
			mi.rotation += ang * dt
		mi.position = next_pos
		entry["vel"] = vel
		entry["ang_vel"] = ang


func active_track_count() -> int:
	var count := 0
	for d: Decal in _tracks:
		if d.visible:
			count += 1
	return count


func active_debris_count() -> int:
	var count := 0
	for entry: Dictionary in _debris:
		if bool(entry["active"]):
			count += 1
	return count


func resting_debris_count() -> int:
	var count := 0
	for entry: Dictionary in _debris:
		if bool(entry["active"]) and bool(entry["resting"]):
			count += 1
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


func _fade_oldest_debris() -> void:
	if _debris_total < DEBRIS_POOL:
		return
	var tail := mini(12, DEBRIS_POOL)
	for step_i: int in tail:
		var idx := (_debris_cursor + step_i) % DEBRIS_POOL
		var entry: Dictionary = _debris[idx]
		if bool(entry["active"]) and bool(entry["resting"]):
			var mi: MeshInstance3D = entry["node"]
			var frac := float(step_i + 1) / float(tail)
			mi.position.y = lerpf(-0.04, float(entry["half_h"]), frac)


func _make_track_tex(size: int) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y: int in size:
		var v := float(y) / float(size)
		var end_fade := smoothstep(0.0, 0.16, v) * smoothstep(1.0, 0.84, v)
		var cleat := 0.55 + 0.45 * absf(sin(v * PI * 7.0))
		for x: int in size:
			var u := float(x) / float(size)
			var left_t := 1.0 - smoothstep(0.05, 0.14, absf(u - 0.22))
			var right_t := 1.0 - smoothstep(0.05, 0.14, absf(u - 0.78))
			var band := maxf(left_t, right_t)
			var alpha := band * cleat * end_fade * 0.72
			img.set_pixel(x, y, Color(0.26, 0.21, 0.15, alpha))
	return ImageTexture.create_from_image(img)
