## Animates a vehicle or turret structure's independent turret yaw and main-gun recoil.
class_name TurretAnimator
extends RefCounted

const HULL_TURN_SPEED := 8.0
const TURRET_TURN_SPEED := 7.5
const RECOIL_RECOVERY := 3.2
const AIM_HOLD_TIME := 2.4

var _turrets: Array[Node3D] = []
var _guns: Array[Dictionary] = []
var _muzzle: Node3D
var _turret_yaw := 0.0
var _aim_world_yaw := 0.0
var _has_aim := false
var _aim_hold := 0.0
var _recoil := 0.0


func setup(model: Node3D) -> void:
	_turrets.clear()
	_guns.clear()
	_muzzle = null
	for node: Node in model.find_children("Turret", "Node3D", true, false):
		var turret := node as Node3D
		if turret == null:
			continue
		_turrets.append(turret)
		var gun := turret.get_node_or_null("Gun") as Node3D
		var muzzle := _find_muzzle(gun if gun != null else turret)
		if _muzzle == null and muzzle != null and not _is_inside_lod1(muzzle):
			_muzzle = muzzle
		if gun != null:
			(
				_guns
				. append(
					{
						"node": gun,
						"rest": gun.position,
						"recoil": _recoil_vector(gun, muzzle),
					}
				)
			)


func has_turret() -> bool:
	return not _turrets.is_empty()


func turret_yaw() -> float:
	return _turret_yaw


func recoil_amount() -> float:
	return _recoil


func primary_turret() -> Node3D:
	return _turrets[0] if not _turrets.is_empty() else null


func primary_gun() -> Node3D:
	return _guns[0]["node"] as Node3D if not _guns.is_empty() else null


## World-space barrel tip for muzzle flashes and tracers, or Vector3.INF if unavailable.
func muzzle_world_pos() -> Vector3:
	if _muzzle != null and _muzzle.is_inside_tree():
		return _muzzle.global_position
	return Vector3.INF


## Updates hull heading (while moving), turret aim toward sim target, and gun recoil.
func update(view: Node3D, entity: Entity, delta: float, sim: Sim) -> void:
	var moving := entity.prev_pos != entity.pos
	if moving and not entity.def.is_building():
		var travel := entity.pos - entity.prev_pos
		var hull_yaw := WorldSpace.yaw_for(travel)
		view.rotation.y = lerp_angle(
			view.rotation.y, hull_yaw, clampf(delta * HULL_TURN_SPEED, 0.0, 1.0)
		)
	_refresh_aim(entity, delta, sim)
	var desired := angle_difference(view.rotation.y, _aim_world_yaw) if _has_aim else 0.0
	var step := clampf(delta * TURRET_TURN_SPEED, 0.0, 1.0)
	_turret_yaw = lerp_angle(_turret_yaw, desired, step)
	for turret: Node3D in _turrets:
		turret.rotation.y = _turret_yaw
	if _recoil > 0.0:
		_recoil = maxf(_recoil - delta * RECOIL_RECOVERY, 0.0)
		_apply_recoil()


## Records a fired shot: updates turret aim and triggers main-gun recoil.
func on_shot(from_world: Vector3, to_world: Vector3, weapon_idx: int) -> void:
	if weapon_idx != 0:
		return
	var diff := to_world - from_world
	if Vector2(diff.x, diff.z).length_squared() > 0.001:
		_aim_world_yaw = atan2(-diff.x, -diff.z)
		_has_aim = true
		_aim_hold = AIM_HOLD_TIME
	_recoil = 1.0
	_apply_recoil()


func _refresh_aim(entity: Entity, delta: float, sim: Sim) -> void:
	var target := _find_target(entity, sim)
	if target != null:
		var aim := target.pos - entity.pos
		if aim != Vector2i.ZERO:
			_aim_world_yaw = WorldSpace.yaw_for(aim)
			_has_aim = true
			_aim_hold = AIM_HOLD_TIME
			return
	if _aim_hold > 0.0:
		_aim_hold = maxf(_aim_hold - delta, 0.0)
		if _aim_hold <= 0.0:
			_has_aim = false


func _find_target(entity: Entity, sim: Sim) -> Entity:
	if sim == null:
		return null
	if not entity.weapon_states.is_empty() and entity.weapon_states[0].target_id >= 0:
		var primary := sim.get_entity(entity.weapon_states[0].target_id)
		if primary != null and not primary.dead:
			return primary
	if entity.target_id >= 0:
		var forced := sim.get_entity(entity.target_id)
		if forced != null and not forced.dead:
			return forced
	for ws: WeaponState in entity.weapon_states:
		if ws.target_id >= 0:
			var secondary := sim.get_entity(ws.target_id)
			if secondary != null and not secondary.dead:
				return secondary
	return null


func _apply_recoil() -> void:
	var kick := _recoil * _recoil
	for entry: Dictionary in _guns:
		var gun := entry["node"] as Node3D
		var rest: Vector3 = entry["rest"]
		var recoil: Vector3 = entry["recoil"]
		gun.position = rest + recoil * kick


static func _find_muzzle(node: Node3D) -> Node3D:
	if node == null:
		return null
	return node.find_child("Muzzle", true, false) as Node3D


static func _is_inside_lod1(node: Node) -> bool:
	var cur: Node = node
	while cur != null:
		if cur.name == "LOD1":
			return true
		cur = cur.get_parent()
	return false


static func _recoil_vector(gun: Node3D, muzzle: Node3D) -> Vector3:
	if muzzle != null and muzzle.get_parent() == gun:
		var span := muzzle.position
		var length := span.length()
		if length > 0.05:
			var dist := clampf(length * 0.14, 0.18, 0.65)
			return -span.normalized() * dist
	# WHY: fallback for procedural turrets (like guard_turret) whose barrel points along -Z.
	var dir := -1.0 if gun.position.z >= 0.0 else 1.0
	return Vector3(0.0, 0.0, dir * 0.25)
