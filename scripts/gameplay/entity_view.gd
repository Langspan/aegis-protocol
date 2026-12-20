## The 3D look of one sim Entity: model, team marker, selection ring.
class_name EntityView
extends Node3D

const TURN_SPEED := 10.0
const JET_TURN_SPEED := 3.0
const CLIMB_SPEED := 3.0
const BANK := 1.2

var entity_id: int = 0
var def: EntityDef
var owner_id: int = -1
var model: Node3D
var _marker: MeshInstance3D
var _slab: MeshInstance3D
var _inf_shadow: MeshInstance3D
var _ring: MeshInstance3D
var _fire: DamageFire
var _vfx_assets: VfxAssets
var _animators: Array[AnimationPlayer] = []
var _wheels: Array[Node3D] = []
var _walking := false
var _heli: HeliAnimator
var _turret: TurretAnimator
var _squad: SquadAnimator
var _building_anim: BuildingAnimator
var _ew_dish: Node3D
var _ew_beacon: Node3D
var _aa_radars: Array[Node3D] = []
var _pusher_prop: Node3D
var _applied_unit_scale := 1.0
var _prev_world_pos := Vector3.ZERO
var _prev_speed := 0.0
var _prev_yaw := 0.0
var _chassis_pitch := 0.0
var _chassis_roll := 0.0
var _motion_init := false
var _is_selected := false


func setup(entity: Entity, vfx_assets: VfxAssets = null, faction: String = "") -> void:
	entity_id = entity.id
	def = entity.def
	_vfx_assets = vfx_assets
	name = "%s_%d" % [def.id, entity.id]
	var resolved_faction := faction
	if resolved_faction == "":
		resolved_faction = (
			def.faction if def.faction != "" else ("russia" if entity.owner == 1 else "usa")
		)
	model = ModelLibrary.build(def, resolved_faction)
	model.position.y = ModelLibrary.height_of(entity)
	add_child(model)
	_marker = MeshInstance3D.new()
	_ring = MeshInstance3D.new()
	_ring.mesh = TeamVisuals.selection_brackets_mesh(
		entity_radius(def), def.is_building(), def.footprint
	)
	_ring.material_override = TeamVisuals.selection_material()
	_ring.position.y = 0.06
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring.visible = false
	_marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_ring)
	add_child(_marker)
	if def.category == EntityDef.Category.INFANTRY:
		_squad = SquadAnimator.new()
		_squad.setup(entity, model, _vfx_assets)
		_add_infantry_shadow()
	else:
		_find_animators(model)
		var turret := TurretAnimator.new()
		turret.setup(model)
		if turret.has_turret():
			_turret = turret
	if def.is_jet():
		for wheel_name: String in ["Wheel_Nose", "Wheel_L", "Wheel_R"]:
			var wheel := model.find_child(wheel_name, true, false) as Node3D
			if wheel != null:
				_wheels.append(wheel)
		_set_gear_visible(model.position.y < 0.5)
	if def.is_heli():
		_heli = HeliAnimator.new()
		_heli.setup(entity, model)
	if def.ew_radius > 0:
		_ew_dish = model.find_child("EwDish", true, false) as Node3D
		_ew_beacon = model.find_child("EwBeacon", true, false) as Node3D
	for radar_n: Node in model.find_children("AaRadarBar", "Node3D", true, false):
		_aa_radars.append(radar_n as Node3D)
	if def.is_drone():
		_pusher_prop = model.find_child("PusherProp", true, false) as Node3D
		if _pusher_prop == null:
			_pusher_prop = model.find_child("Prop", true, false) as Node3D
	set_owner_id(entity.owner)
	if def.category == EntityDef.Category.VEHICLE or def.is_heli():
		VehicleMaterials.apply_variation(model, entity.id)
	if def.is_building():
		BuildingMaterials.apply_to(model, def.id, entity.owner)
		_building_anim = BuildingAnimator.new()
		_building_anim.setup(model, def.id, _vfx_assets)
	if not def.is_building():
		_apply_unit_scale(Presentation.unit_scale(def.category == EntityDef.Category.INFANTRY))
	if def.is_super_bomber:
		_marker.visible = false
	elif def.is_kamikaze:
		_marker.scale = Vector3(0.5, 1.0, 0.5)
	rotation.y = WorldSpace.yaw_for(entity.facing) if not def.is_building() else 0.0


func set_owner_id(player: int) -> void:
	if player == owner_id:
		return
	owner_id = player
	if def.is_building():
		var span := Vector2(def.footprint) * WorldSpace.CELL_SIZE
		_marker.mesh = TeamVisuals.building_frame_mesh(def.footprint)
		_marker.position.y = 0.11
		_marker.material_override = TeamVisuals.frame_material(player)
		_add_slab(span)
	else:
		_marker.mesh = TeamVisuals.ground_ring_mesh(entity_radius(def))
		_marker.position.y = 0.04
		_marker.material_override = TeamVisuals.ring_material(player)
	TeamVisuals.apply_team(model, def, player)
	if _building_anim != null:
		_building_anim.reapply_status()


func _add_slab(span: Vector2) -> void:
	if _slab != null:
		return
	# WHY: full-footprint concrete pad covers painted runway/apron markings cleanly under buildings.
	var slab := BoxMesh.new()
	slab.size = Vector3(span.x - 0.14, 0.10, span.y - 0.14)
	_slab = MeshInstance3D.new()
	_slab.mesh = slab
	_slab.position.y = 0.05
	_slab.material_override = _concrete_slab_material()
	add_child(_slab)


func _add_infantry_shadow() -> void:
	var disc := CylinderMesh.new()
	disc.top_radius = entity_radius(def) * 0.92
	disc.bottom_radius = disc.top_radius
	disc.height = 0.01
	disc.radial_segments = 16
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.05, 0.06, 0.05, 0.36)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_inf_shadow = MeshInstance3D.new()
	_inf_shadow.name = "InfantryContactShadow"
	_inf_shadow.mesh = disc
	_inf_shadow.material_override = mat
	_inf_shadow.position.y = 0.025
	_inf_shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# WHY: anchors tiny squads on bright sand at 40 m; hidden close up where real shadows read.
	_inf_shadow.visibility_range_begin = 16.0
	_inf_shadow.visibility_range_end = 220.0
	add_child(_inf_shadow)


static func _concrete_slab_material() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.84, 0.80, 0.74)
	mat.roughness = 0.92
	mat.uv1_triplanar = true
	mat.uv1_scale = Vector3.ONE * 0.42
	var alb := ModelLibrary.texture_path("weathered_concrete", "albedo")
	if alb != "" and ResourceLoader.exists(alb):
		mat.albedo_texture = load(alb) as Texture2D
	var norm := ModelLibrary.texture_path("weathered_concrete", "normal")
	if norm != "" and ResourceLoader.exists(norm):
		mat.normal_enabled = true
		mat.normal_texture = load(norm) as Texture2D
		mat.normal_scale = 0.85
	var rgh := ModelLibrary.texture_path("weathered_concrete", "roughness")
	if rgh != "" and ResourceLoader.exists(rgh):
		mat.roughness_texture = load(rgh) as Texture2D
	return mat


func set_selected(selected: bool) -> void:
	_is_selected = selected
	_ring.visible = selected and OverlayPolicy.selection_rings_alpha() > 0.01


## Syncs selection bracket and ground team-ring visibility to OverlayPolicy.
func sync_overlay_policy() -> void:
	var shown := OverlayPolicy.selection_rings_alpha() > 0.01
	_ring.visible = _is_selected and shown
	if _marker != null and def != null and not def.is_super_bomber:
		_marker.visible = shown and not (def.is_jet() and model != null and model.position.y >= 0.5)


func update_from(entity: Entity, alpha: float, delta: float, sim: Sim = null) -> void:
	set_owner_id(entity.owner)
	if def.is_building():
		_update_building_fire(entity)
		if _building_anim != null:
			_building_anim.sync_from_sim(entity, sim)
			_building_anim.update(delta)
		if _turret != null:
			_turret.update(self, entity, delta, sim)
		return
	var desired_scale := Presentation.unit_scale(def.category == EntityDef.Category.INFANTRY)
	if absf(desired_scale - _applied_unit_scale) > 0.002:
		_apply_unit_scale(desired_scale)
	var prev_pos_w := position
	position = WorldSpace.lerp_world(entity.prev_pos, entity.pos, alpha)
	if sim != null and not def.is_air():
		position.y = BridgeView.deck_y_at(sim.map, position)
	var target := WorldSpace.yaw_for(entity.facing)
	if def.is_jet():
		_fly(entity, target, delta)
		return
	if _heli != null:
		_heli.update(self, model, _marker, entity, target, delta, sim)
		return
	for radar_bar: Node3D in _aa_radars:
		radar_bar.rotation.y += delta * 2.8
	if _turret != null:
		_turret.update(self, entity, delta, sim)
		if def.category == EntityDef.Category.VEHICLE:
			_update_vehicle_suspension(prev_pos_w, delta)
		return
	rotation.y = lerp_angle(rotation.y, target, clampf(delta * TURN_SPEED, 0.0, 1.0))
	if def.category == EntityDef.Category.VEHICLE:
		_update_vehicle_suspension(prev_pos_w, delta)
	if _ew_dish != null:
		if entity.deployed:
			_ew_dish.rotation.y += delta * 2.2
		if _ew_beacon != null:
			_ew_beacon.visible = entity.deployed
	if _pusher_prop != null:
		_pusher_prop.rotation.z += delta * 28.0
	if entity.jammed_ticks > 0:
		model.rotation.z = sin(float(entity.jammed_ticks) * 0.7) * 0.35
	elif def.is_drone():
		model.rotation.z = lerp_angle(model.rotation.z, 0.0, clampf(delta * 6.0, 0.0, 1.0))
	if _squad != null:
		_squad.update(entity, delta)
		return
	var walking := entity.prev_pos != entity.pos
	if walking != _walking:
		_walking = walking
		for player in _animators:
			_play(player, "walk" if walking else "idle")


## Triggered on sim "shot" events: recoils turret guns or plays squad fire animations.
func on_shot(from_world: Vector3, to_world: Vector3, weapon_idx: int = 0) -> void:
	if _turret != null:
		_turret.on_shot(from_world, to_world, weapon_idx)
	if def != null and def.category == EntityDef.Category.VEHICLE and weapon_idx == 0:
		# WHY: heavy cannon firing rocks the hull back slightly on its suspension.
		_chassis_pitch = clampf(_chassis_pitch + 0.055, -0.09, 0.09)
	if _squad != null:
		_squad.on_shot()


## Presentation-only suspension pitch/roll so vehicles accelerate, brake and corner with weight.
func _update_vehicle_suspension(_prev_pos_w: Vector3, delta: float) -> void:
	if model == null or delta <= 0.0001:
		return
	if not _motion_init:
		_prev_world_pos = position
		_prev_yaw = rotation.y
		_motion_init = true
		return
	var disp := position - _prev_world_pos
	var speed := Vector2(disp.x, disp.z).length() / delta
	var accel := (speed - _prev_speed) / delta
	var yaw_rate := angle_difference(_prev_yaw, rotation.y) / delta
	_prev_world_pos = position
	_prev_speed = lerpf(_prev_speed, speed, clampf(delta * 10.0, 0.0, 1.0))
	_prev_yaw = rotation.y
	# WHY: acceleration squats the rear (+pitch), braking dips the nose (-pitch), turning banks out.
	var target_pitch := clampf(accel * 0.0085, -0.075, 0.065)
	var target_roll := clampf(yaw_rate * minf(speed, 8.0) * 0.012, -0.075, 0.075)
	var k := 1.0 - exp(-delta * 8.5)
	_chassis_pitch = lerpf(_chassis_pitch, target_pitch, k)
	_chassis_roll = lerpf(_chassis_roll, target_roll, k)
	model.rotation.x = _chassis_pitch
	model.rotation.z = _chassis_roll


## Returns the world-space barrel/weapon tip for muzzle effects, or Vector3.INF if none.
func muzzle_world_pos(weapon_idx: int = 0) -> Vector3:
	if _turret != null and weapon_idx == 0:
		return _turret.muzzle_world_pos()
	if _squad != null:
		return _squad.muzzle_world_pos()
	return Vector3.INF


func turret_animator() -> TurretAnimator:
	return _turret


func squad_animator() -> SquadAnimator:
	return _squad


## Starts a pure-view staggered exit-to-formation deployment for an unloaded infantry squad.
func begin_unload_exit(
	carrier_pos: Vector3, carrier_alt: float, carrier_yaw: float, is_heli: bool
) -> void:
	if _squad != null:
		_squad.begin_unload_exit(
			position, rotation.y, carrier_pos, carrier_alt, carrier_yaw, is_heli
		)


func building_animator() -> BuildingAnimator:
	return _building_anim


func heli_animator() -> HeliAnimator:
	return _heli


## Hook for status overlays: switches building lights, fans, radars, flare, and stack smoke.
func set_powered(powered: bool) -> void:
	if _building_anim != null:
		_building_anim.set_powered(powered)


## Hook for status overlays: switches production doors, crane motion, and active bay lights.
func set_producing(producing: bool) -> void:
	if _building_anim != null:
		_building_anim.set_producing(producing)


## Jets climb off the apron, bank into turns and settle back down to park.
func _fly(entity: Entity, yaw: float, delta: float) -> void:
	var turn := angle_difference(rotation.y, yaw)
	rotation.y += turn * clampf(delta * JET_TURN_SPEED, 0.0, 1.0)
	var height := ModelLibrary.height_of(entity)
	model.position.y = move_toward(model.position.y, height, delta * CLIMB_SPEED)
	var bank := clampf(-turn * BANK, -0.9, 0.9) if model.position.y > 0.5 else 0.0
	model.rotation.z = lerp_angle(model.rotation.z, bank, clampf(delta * 4.0, 0.0, 1.0))
	# WHY: in the air the jet's shadow marks its spot; a team disc there looks detached.
	var on_ground := model.position.y < 0.5
	_marker.visible = on_ground and OverlayPolicy.selection_rings_alpha() > 0.01
	_set_gear_visible(on_ground)


func _set_gear_visible(shown: bool) -> void:
	for wheel in _wheels:
		wheel.visible = shown


func _update_building_fire(entity: Entity) -> void:
	var max_hp := maxi(entity.def.max_hp, 1)
	var ratio := float(entity.hp) / float(max_hp)
	var level := 2 if ratio < 0.25 else (1 if ratio < 0.5 else 0)
	if level == 0:
		if _fire != null:
			_fire.set_level(0)
		return
	if _fire == null and _vfx_assets != null:
		_fire = DamageFire.new()
		_fire.setup(_vfx_assets, def.footprint)
		add_child(_fire)
	if _fire != null:
		_fire.set_level(level)


func _apply_unit_scale(s: float) -> void:
	_applied_unit_scale = s
	for pair: Array in [[model, Vector3.ONE * s], [_ring, Vector3(s, 1.0, s)]]:
		if pair[0] != null:
			(pair[0] as Node3D).scale = pair[1] as Vector3
	if _marker != null and not def.is_kamikaze:
		_marker.scale = Vector3(s, 1.0, s)


static func entity_radius(entity_def: EntityDef) -> float:
	if entity_def.is_building():
		return maxi(entity_def.footprint.x, entity_def.footprint.y) * WorldSpace.CELL_SIZE * 0.5
	return float(entity_def.radius) / Fx.ONE * WorldSpace.CELL_SIZE * 1.3


func _find_animators(node: Node) -> void:
	for player in node.find_children("*", "AnimationPlayer", true, false):
		var anim := player as AnimationPlayer
		_animators.append(anim)
		for anim_name in anim.get_animation_list():
			anim.get_animation(anim_name).loop_mode = Animation.LOOP_LINEAR
		_play(anim, "idle")


func _play(player: AnimationPlayer, wanted: String) -> void:
	for anim_name in player.get_animation_list():
		if anim_name.to_lower().contains(wanted):
			player.play(anim_name)
			return
