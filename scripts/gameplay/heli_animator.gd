## Animates a helicopter's rotors, hover bob, turn banking and forward pitch.
class_name HeliAnimator
extends RefCounted

const TURN_SPEED := 5.0
const CLIMB_SPEED := 3.0
const MAIN_ROTOR_SPEED := 22.0
const TAIL_ROTOR_SPEED := 32.0
const HOVER_BOB_SPEED := 2.6
const HOVER_BOB_AMP := 0.18

var _main_rotor: Node3D
var _tail_rotor: Node3D
var _altitude := 0.0
var _bob_phase := 0.0


func setup(entity: Entity, model: Node3D) -> void:
	_altitude = ModelLibrary.height_of(entity)
	_bob_phase = float(entity.id) * 1.7
	model.position.y = _altitude
	_main_rotor = model.find_child("Main_Rotor", true, false) as Node3D
	_tail_rotor = model.find_child("Tail_Rotor", true, false) as Node3D
	if _main_rotor == null:
		for child in model.find_children("*rotor*", "Node3D", true, false):
			if not child.name.to_lower().contains("tail"):
				_main_rotor = child as Node3D
				break


func update(
	view: Node3D, model: Node3D, marker: Node3D, entity: Entity, yaw: float, delta: float
) -> void:
	var turn := angle_difference(view.rotation.y, yaw)
	view.rotation.y += turn * clampf(delta * TURN_SPEED, 0.0, 1.0)
	_altitude = move_toward(_altitude, ModelLibrary.height_of(entity), delta * CLIMB_SPEED)
	var airborne := _altitude > 0.5
	var spinning := airborne or entity.air_state != Entity.AirState.DOCKED
	_bob_phase += delta * HOVER_BOB_SPEED
	var bob := sin(_bob_phase) * HOVER_BOB_AMP if airborne else 0.0
	model.position.y = _altitude + bob
	var main_speed := MAIN_ROTOR_SPEED if spinning else 3.0
	var tail_speed := TAIL_ROTOR_SPEED if spinning else 5.0
	if _main_rotor != null:
		_main_rotor.rotate_y(delta * main_speed)
	if _tail_rotor != null:
		_tail_rotor.rotate_x(delta * tail_speed)
	var bank := clampf(-turn * 0.85, -0.5, 0.5) if airborne else 0.0
	var moving := entity.prev_pos != entity.pos
	var pitch := -0.14 if (airborne and moving) else 0.0
	model.rotation.z = lerp_angle(model.rotation.z, bank, clampf(delta * 5.0, 0.0, 1.0))
	model.rotation.x = lerp_angle(model.rotation.x, pitch, clampf(delta * 5.0, 0.0, 1.0))
	marker.visible = not airborne
