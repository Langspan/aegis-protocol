## Animates helicopters: spinning motion-blurred dark rotor discs, turn banking,
## nose-up LZ deceleration flare, low-hover drop altitude, nose-down takeoff pitch,
## and rotor-wash ground intensity reporting.
class_name HeliAnimator
extends RefCounted

const TURN_SPEED := 5.0
const CLIMB_SPEED := 3.2
const DESCEND_SPEED := 2.8
const MAIN_ROTOR_SPEED := 28.0
const TAIL_ROTOR_SPEED := 38.0
const HOVER_BOB_SPEED := 2.8
const HOVER_BOB_AMP := 0.14
const LOW_HOVER_ALT := 1.25
const APPROACH_FLARE_DIST := 4.5 * Fx.ONE

static var _disc_tex: ImageTexture
static var _disc_mat: StandardMaterial3D
static var _disc_mesh: CylinderMesh

var _main_rotor: Node3D
var _tail_rotor: Node3D
var _main_disc: MeshInstance3D
var _tail_disc: MeshInstance3D
var _altitude := 0.0
var _bob_phase := 0.0
var _rotor_rpm := 0.0


static func clear_cache() -> void:
	_disc_tex = null
	_disc_mat = null
	_disc_mesh = null


func setup(entity: Entity, model: Node3D) -> void:
	_altitude = ModelLibrary.height_of(entity)
	_bob_phase = float(entity.id) * 1.7
	_rotor_rpm = 1.0 if _altitude > 0.4 else 0.15
	model.position.y = _altitude
	_main_rotor = model.find_child("Main_Rotor", true, false) as Node3D
	_tail_rotor = model.find_child("Tail_Rotor", true, false) as Node3D
	if _main_rotor == null:
		for child: Node in model.find_children("*rotor*", "Node3D", true, false):
			if not child.name.to_lower().contains("tail"):
				_main_rotor = child as Node3D
				break
	_attach_blur_discs()


func current_altitude() -> float:
	return _altitude


## Returns rotor-wash ground intensity in [0, 1.2] when below low-hover altitude, else 0.
func rotor_wash_intensity() -> float:
	if _rotor_rpm < 0.45 or _altitude > RotorWashFx.LOW_HOVER_ALT or _altitude < 0.12:
		return 0.0
	var alt_factor := 1.0 - clampf((_altitude - 0.8) / (RotorWashFx.LOW_HOVER_ALT - 0.8), 0.0, 1.0)
	return clampf(0.45 + alt_factor * 0.75, 0.0, 1.2)


func update(
	view: Node3D,
	model: Node3D,
	marker: Node3D,
	entity: Entity,
	yaw: float,
	delta: float,
	sim: Sim = null
) -> void:
	var turn := angle_difference(view.rotation.y, yaw)
	view.rotation.y += turn * clampf(delta * TURN_SPEED, 0.0, 1.0)
	var phase := SimTransport.drop_phase(sim, entity.id)
	var lz_dist := SimTransport.lz_distance(sim, entity)
	var target_alt := _target_altitude(entity, phase, lz_dist)
	var rate := DESCEND_SPEED if target_alt < _altitude else CLIMB_SPEED
	_altitude = move_toward(_altitude, target_alt, delta * rate)
	var airborne := _altitude > 0.35
	var spinning := airborne or entity.air_state != Entity.AirState.DOCKED
	_rotor_rpm = move_toward(_rotor_rpm, 1.0 if spinning else 0.12, delta * 1.6)
	_bob_phase += delta * HOVER_BOB_SPEED
	var bob := sin(_bob_phase) * HOVER_BOB_AMP if airborne else 0.0
	model.position.y = _altitude + bob
	var main_speed := lerpf(2.8, MAIN_ROTOR_SPEED, _rotor_rpm)
	var tail_speed := lerpf(4.2, TAIL_ROTOR_SPEED, _rotor_rpm)
	if _main_rotor != null:
		_main_rotor.rotate_y(delta * main_speed)
	if _main_disc != null:
		_main_disc.rotate_y(delta * main_speed)
	if _tail_rotor != null:
		_tail_rotor.rotate_x(delta * tail_speed)
	if _tail_disc != null:
		_tail_disc.rotate_x(delta * tail_speed)
	_sync_blur_discs()
	var bank := clampf(-turn * 1.1, -0.58, 0.58) if airborne else 0.0
	var moving := entity.prev_pos != entity.pos
	var pitch := _target_pitch(airborne, moving, phase, lz_dist)
	model.rotation.z = lerp_angle(model.rotation.z, bank, clampf(delta * 5.2, 0.0, 1.0))
	model.rotation.x = lerp_angle(model.rotation.x, pitch, clampf(delta * 4.6, 0.0, 1.0))
	marker.visible = not airborne


func _target_altitude(entity: Entity, phase: int, lz_dist: int) -> float:
	if phase == SimTransport.Phase.HOVER_DROP:
		return LOW_HOVER_ALT
	if phase == SimTransport.Phase.APPROACH and lz_dist >= 0 and lz_dist < APPROACH_FLARE_DIST:
		var u := clampf(float(lz_dist) / float(APPROACH_FLARE_DIST), 0.0, 1.0)
		return lerpf(LOW_HOVER_ALT, ModelLibrary.height_of(entity), u)
	return ModelLibrary.height_of(entity)


func _target_pitch(airborne: bool, moving: bool, phase: int, lz_dist: int) -> float:
	if not airborne:
		return 0.0
	if phase == SimTransport.Phase.APPROACH and lz_dist >= 0 and lz_dist < APPROACH_FLARE_DIST:
		# WHY: nose-up deceleration flare into the LZ reads immediately in close and strategic views.
		return 0.28
	if phase == SimTransport.Phase.HOVER_DROP:
		return 0.06
	if phase == SimTransport.Phase.LIFTOFF_RETURN:
		return -0.24
	return -0.15 if moving else 0.02


func _attach_blur_discs() -> void:
	_ensure_disc_resources()
	if _main_rotor != null and _main_rotor.get_parent() != null:
		var p := _main_rotor.get_parent()
		if p.get_node_or_null("MainRotorDisc") == null:
			var r := _rotor_radius(_main_rotor, 7.6)
			var disc := MeshInstance3D.new()
			disc.name = "MainRotorDisc"
			disc.mesh = _disc_mesh
			disc.material_override = _disc_mat
			disc.scale = Vector3(r, 1.0, r)
			disc.position = _main_rotor.position + Vector3(0.0, 0.08, 0.0)
			disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			p.add_child(disc)
			_main_disc = disc
	if _tail_rotor != null and _tail_rotor.get_parent() != null:
		var tp := _tail_rotor.get_parent()
		if tp.get_node_or_null("TailRotorDisc") == null:
			var tr := _rotor_radius(_tail_rotor, 1.45)
			var tdisc := MeshInstance3D.new()
			tdisc.name = "TailRotorDisc"
			tdisc.mesh = _disc_mesh
			tdisc.material_override = _disc_mat
			tdisc.rotation.z = PI * 0.5
			tdisc.scale = Vector3(tr, 1.0, tr)
			tdisc.position = _tail_rotor.position
			tdisc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			tp.add_child(tdisc)
			_tail_disc = tdisc


func _sync_blur_discs() -> void:
	var at_speed := _rotor_rpm > 0.6
	if _main_disc != null:
		_main_disc.visible = at_speed
		# WHY: hide rigid static blades at full RPM so the translucent motion-blurred disc reads cleanly.
		if _main_rotor != null:
			_main_rotor.visible = not at_speed
	if _tail_disc != null:
		_tail_disc.visible = at_speed
		if _tail_rotor != null:
			_tail_rotor.visible = not at_speed


static func _rotor_radius(rotor: Node3D, fallback: float) -> float:
	var max_r := 0.0
	for ch: Node in rotor.find_children("*", "MeshInstance3D", true, false):
		var mi := ch as MeshInstance3D
		if mi.mesh == null:
			continue
		var aabb := mi.mesh.get_aabb()
		max_r = maxf(max_r, maxf(aabb.size.x, maxf(aabb.size.y, aabb.size.z)) * 0.5)
	return max_r if max_r > 0.4 else fallback


static func _ensure_disc_resources() -> void:
	if _disc_mesh != null:
		return
	_disc_mesh = CylinderMesh.new()
	_disc_mesh.top_radius = 1.0
	_disc_mesh.bottom_radius = 1.0
	_disc_mesh.height = 0.03
	_disc_mesh.radial_segments = 28
	_disc_tex = _make_rotor_disc_tex(128)
	_disc_mat = StandardMaterial3D.new()
	_disc_mat.albedo_texture = _disc_tex
	_disc_mat.albedo_color = Color(0.11, 0.12, 0.12, 0.72)
	_disc_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_disc_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_disc_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_disc_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED


static func _make_rotor_disc_tex(size: int) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var half := float(size) * 0.5
	for y: int in size:
		for x: int in size:
			var dx := (float(x) + 0.5 - half) / half
			var dy := (float(y) + 0.5 - half) / half
			var r := sqrt(dx * dx + dy * dy)
			if r > 0.99:
				img.set_pixel(x, y, Color(0.08, 0.09, 0.09, 0.0))
				continue
			var ang := atan2(dy, dx)
			var blades := pow(0.5 + 0.5 * cos(ang * 4.0), 1.8)
			var rim := exp(-pow((r - 0.90) / 0.09, 2.0)) * 0.52
			var hub := 1.0 - smoothstep(0.08, 0.18, r)
			var sweep := smoothstep(0.10, 0.25, r) * (1.0 - smoothstep(0.92, 0.99, r))
			var alpha := clampf((0.18 + blades * 0.36) * sweep + rim + hub * 0.65, 0.0, 0.85)
			var shade := lerpf(0.08, 0.22, rim * 1.4 + blades * 0.25)
			img.set_pixel(x, y, Color(shade, shade * 1.02, shade, alpha))
	return ImageTexture.create_from_image(img)
