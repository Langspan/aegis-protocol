## A SAM missile that chases a jet with a limited turn rate and a short fuel life.
class_name AirMissile
extends Node3D

const SPEED := 48.0
const TURN_RATE := 2.6
const LIFE := 4.0
const FUSE := 2.0

var target: AirJet
var sandbox: AirSandbox
var _dir := Vector3.UP
var _life := LIFE
var _trail_timer := 0.0


func _ready() -> void:
	var body := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.08
	mesh.bottom_radius = 0.12
	mesh.height = 1.2
	body.mesh = mesh
	body.rotation.x = PI / 2.0
	var mat := ModelLibrary.flat(Color(0.9, 0.9, 0.9))
	body.material_override = mat
	add_child(body)


func _process(delta: float) -> void:
	_life -= delta
	if target == null or not is_instance_valid(target) or target.dead or _life <= 0.0:
		sandbox.effects.blast(global_position, false)
		queue_free()
		return
	var wanted := (target.global_position - global_position).normalized()
	var angle := _dir.angle_to(wanted)
	if angle > 0.0001:
		_dir = _dir.slerp(wanted, minf(TURN_RATE * delta / angle, 1.0)).normalized()
	global_position += _dir * SPEED * delta
	look_at(global_position + _dir, Vector3.UP if absf(_dir.y) < 0.99 else Vector3.FORWARD)
	_trail(delta)
	if global_position.distance_to(target.global_position) < FUSE:
		sandbox.missile_hit(self, target)
		queue_free()


func _trail(delta: float) -> void:
	_trail_timer -= delta
	if _trail_timer > 0.0:
		return
	_trail_timer = 0.03
	var puff := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.25
	sphere.height = 0.5
	sphere.radial_segments = 8
	sphere.rings = 4
	puff.mesh = sphere
	puff.material_override = ModelLibrary.flat(Color(0.85, 0.85, 0.85, 0.5))
	get_parent().add_child(puff)
	puff.global_position = global_position
	var tween := puff.create_tween().set_parallel()
	tween.tween_property(puff, "scale", Vector3.ONE * 3.0, 1.5)
	tween.chain().tween_callback(puff.queue_free)
