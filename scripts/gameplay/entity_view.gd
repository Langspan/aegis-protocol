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
var _ring: MeshInstance3D
var _fire: DamageFire
var _vfx_assets: VfxAssets
var _animators: Array[AnimationPlayer] = []
var _wheels: Array[Node3D] = []
var _walking := false
var _heli: HeliAnimator
var _turret: TurretAnimator
var _squad: SquadAnimator
var _ew_dish: Node3D
var _ew_beacon: Node3D
var _pusher_prop: Node3D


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
	_ring.mesh = _ring_mesh()
	_ring.material_override = ModelLibrary.flat(Color(0.4, 1.0, 0.4))
	_ring.visible = false
	add_child(_ring)
	add_child(_marker)
	if def.category == EntityDef.Category.INFANTRY:
		_squad = SquadAnimator.new()
		_squad.setup(entity, model, _vfx_assets)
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
	if def.is_kamikaze:
		_pusher_prop = model.find_child("PusherProp", true, false) as Node3D
	set_owner_id(entity.owner)
	if def.category == EntityDef.Category.VEHICLE:
		VehicleMaterials.apply_variation(model, entity.id)
	if def.is_super_bomber:
		_marker.visible = false
	elif def.is_kamikaze:
		_marker.scale = Vector3(0.5, 1.0, 0.5)
	rotation.y = WorldSpace.yaw_for(entity.facing) if not def.is_building() else 0.0


func set_owner_id(player: int) -> void:
	if player == owner_id:
		return
	owner_id = player
	var color := WorldSpace.player_color(player)
	if def.is_building():
		var span := Vector2(def.footprint) * WorldSpace.CELL_SIZE
		var plate := BoxMesh.new()
		plate.size = Vector3(span.x - 0.1, 0.06, span.y - 0.1)
		_marker.mesh = plate
		color = color.darkened(0.2)
		_add_slab(span)
	else:
		var disc := CylinderMesh.new()
		disc.top_radius = _radius()
		disc.bottom_radius = _radius()
		disc.height = 0.03
		_marker.mesh = disc
		color.a = 0.6
	_marker.position.y = 0.03
	_marker.material_override = ModelLibrary.flat(color)


func _add_slab(span: Vector2) -> void:
	if _slab != null:
		return
	var slab := BoxMesh.new()
	slab.size = Vector3(span.x - 0.5, 0.1, span.y - 0.5)
	_slab = MeshInstance3D.new()
	_slab.mesh = slab
	_slab.position.y = 0.05
	_slab.material_override = ModelLibrary.flat(Color(0.48, 0.48, 0.45))
	add_child(_slab)


func set_selected(selected: bool) -> void:
	_ring.visible = selected


func update_from(entity: Entity, alpha: float, delta: float, sim: Sim = null) -> void:
	set_owner_id(entity.owner)
	if def.is_building():
		_update_building_fire(entity)
		if _turret != null:
			_turret.update(self, entity, delta, sim)
		return
	position = WorldSpace.lerp_world(entity.prev_pos, entity.pos, alpha)
	var target := WorldSpace.yaw_for(entity.facing)
	if def.is_jet():
		_fly(entity, target, delta)
		return
	if _heli != null:
		_heli.update(self, model, _marker, entity, target, delta)
		return
	if _turret != null:
		_turret.update(self, entity, delta, sim)
		return
	rotation.y = lerp_angle(rotation.y, target, clampf(delta * TURN_SPEED, 0.0, 1.0))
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
	if _squad != null:
		_squad.on_shot()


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
	_marker.visible = on_ground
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


func _radius() -> float:
	return entity_radius(def)


static func entity_radius(entity_def: EntityDef) -> float:
	if entity_def.is_building():
		return maxi(entity_def.footprint.x, entity_def.footprint.y) * WorldSpace.CELL_SIZE * 0.5
	return float(entity_def.radius) / Fx.ONE * WorldSpace.CELL_SIZE * 1.3


func _ring_mesh() -> TorusMesh:
	var torus := TorusMesh.new()
	var r := _radius()
	torus.inner_radius = r * 0.92
	torus.outer_radius = r
	return torus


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
