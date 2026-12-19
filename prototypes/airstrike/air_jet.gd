## A strike jet that steers toward goals with a limited turn rate, banking into
## turns, and can drop bombs on a target from a run-in.
class_name AirJet
extends Node3D

signal bombs_away
signal goal_reached

const TURN_RATE := 1.1
const CRUISE_ALT := 8.0
const LENGTH := 4.5
const BANK_PER_TURN := 0.9
const MANIFEST_ROLE := "stealth_fighter"

var sandbox: AirSandbox
var heading := 0.0
var speed := AirSandbox.JET_SPEED
var altitude := CRUISE_ALT
var goal := Vector3.ZERO
var has_goal := false
var bomb_target := Vector3.ZERO
var bombs := 0
var stealthy := true
var dead := false
var _model: Node3D
var _bank := 0.0
var _fall_speed := 0.0


func _ready() -> void:
	_model = _build_model()
	add_child(_model)


func set_stealth(on: bool) -> void:
	stealthy = on


func fly_to(point: Vector3) -> void:
	goal = Vector3(point.x, 0, point.z)
	has_goal = true


func attack(point: Vector3, bomb_count: int) -> void:
	bomb_target = Vector3(point.x, 0, point.z)
	bombs = bomb_count
	fly_to(bomb_target)


func velocity() -> Vector3:
	return Vector3(-sin(heading), 0, -cos(heading)) * speed


func pop_flares() -> void:
	for i in 6:
		var flare := MeshInstance3D.new()
		var sphere := SphereMesh.new()
		sphere.radius = 0.25
		sphere.height = 0.5
		flare.mesh = sphere
		var mat := ModelLibrary.flat(Color(1, 0.9, 0.5))
		mat.emission_enabled = true
		mat.emission = Color(1, 0.7, 0.3)
		mat.emission_energy_multiplier = 4.0
		flare.material_override = mat
		get_parent().add_child(flare)
		flare.global_position = global_position
		var side := Vector3(randf_range(-6, 6), -4, randf_range(-6, 6))
		var tween := flare.create_tween()
		tween.tween_property(flare, "global_position", global_position + side, 1.2)
		tween.tween_callback(flare.queue_free)


func shot_down() -> void:
	if dead:
		return
	dead = true
	has_goal = false
	sandbox.effects.blast(global_position, true)


func _process(delta: float) -> void:
	if dead:
		_fall(delta)
		return
	var turn := 0.0
	if has_goal:
		var to_goal := goal - Vector3(global_position.x, 0, global_position.z)
		var wanted := atan2(-to_goal.x, -to_goal.z)
		turn = clampf(wrapf(wanted - heading, -PI, PI), -TURN_RATE * delta, TURN_RATE * delta)
		heading += turn
		if bombs > 0 and _release_point_reached():
			_release()
		elif to_goal.length() < 3.0 and bombs == 0:
			has_goal = false
			goal_reached.emit()
	global_position += velocity() * delta
	global_position.y = move_toward(global_position.y, altitude, 6.0 * delta)
	_bank = lerpf(_bank, -turn / maxf(delta, 0.001) * BANK_PER_TURN, clampf(delta * 3.0, 0, 1))
	rotation = Vector3(0, heading, _bank)


func _release_point_reached() -> bool:
	var fall := sqrt(2.0 * global_position.y / 9.8)
	var lead := Vector3(global_position.x, 0, global_position.z) + velocity() * fall
	return lead.distance_to(bomb_target) < 3.0


func _release() -> void:
	for i in bombs:
		var spread := velocity() * (0.04 * i)
		sandbox.drop_bomb(global_position - spread, velocity())
	bombs = 0
	bombs_away.emit()
	fly_to(global_position + velocity().normalized() * 40.0)


func _fall(delta: float) -> void:
	_fall_speed += 9.8 * delta
	global_position += velocity() * delta * 0.6 + Vector3.DOWN * _fall_speed * delta
	rotation.z += delta * 3.0
	if global_position.y <= 0.0:
		sandbox.effects.blast(global_position, true)
		visible = false
		set_process(false)


func _build_model() -> Node3D:
	var entry: Dictionary = ModelLibrary.manifest().get(MANIFEST_ROLE, {})
	var path := str(entry.get("path", ""))
	if path != "" and ResourceLoader.exists(path):
		var model: Node3D = (load(path) as PackedScene).instantiate()
		var size: Array = entry.get("size_m", [1.0, 1.0, LENGTH])
		model.scale = Vector3.ONE * (LENGTH / maxf(float(size[2]), 0.01))
		if str(entry.get("forward", "")) == "+z":
			model.rotation.y = PI
		return model
	return _placeholder()


func _placeholder() -> Node3D:
	var root := Node3D.new()
	var grey := ModelLibrary.flat(Color(0.45, 0.48, 0.5))
	var body := MeshInstance3D.new()
	var fuselage := CapsuleMesh.new()
	fuselage.radius = 0.35
	fuselage.height = LENGTH
	body.mesh = fuselage
	body.rotation.x = PI / 2.0
	body.material_override = grey
	root.add_child(body)
	var wing := MeshInstance3D.new()
	var prism := PrismMesh.new()
	prism.size = Vector3(4.0, 2.2, 0.12)
	wing.mesh = prism
	wing.rotation.x = -PI / 2.0
	wing.position.z = 0.6
	wing.material_override = grey
	root.add_child(wing)
	return root
