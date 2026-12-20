## An oil pumpjack on a well: the walking beam nods and counterweights turn
## while the well has oil, and stops once it runs dry.
class_name PumpjackView
extends Node3D

const NOD_SPEED := 2.2
const NOD_ANGLE := 0.24
const MANIFEST_ROLE := "pumpjack"
const FOOTPRINT := 1.8

var running := true
var _beams: Array[Node3D] = []
var _cranks: Array[Node3D] = []
var _phase := 0.0


func _ready() -> void:
	_phase = float(hash(global_position) % 100) / 16.0
	var entry: Dictionary = ModelLibrary.manifest().get(MANIFEST_ROLE, {})
	var path := str(entry.get("path", ""))
	if path != "" and ResourceLoader.exists(path):
		var model: Node3D = (load(path) as PackedScene).instantiate()
		var size: Array = entry.get("size_m", [FOOTPRINT, 1.0, FOOTPRINT])
		model.scale = Vector3.ONE * (FOOTPRINT * 1.65 / maxf(float(size[2]), 0.01))
		VehicleMaterials.enhance_imported(model, MANIFEST_ROLE, entry)
		add_child(model)
		_bind_animated_parts(model)
		_apply_phase()
		return
	_build()
	_apply_phase()


func _process(delta: float) -> void:
	if not running:
		return
	_phase += delta * NOD_SPEED
	_apply_phase()


## Current beam pitch angle in radians (used by tests to verify animation).
func beam_angle() -> float:
	if _beams.is_empty():
		return 0.0
	return _beams[0].rotation.x


func _apply_phase() -> void:
	var pitch := sin(_phase) * NOD_ANGLE
	for beam: Node3D in _beams:
		beam.rotation.x = pitch
	for crank: Node3D in _cranks:
		crank.rotation.x = _phase


func _bind_animated_parts(root: Node3D) -> void:
	_beams.clear()
	_cranks.clear()
	for node: Node in root.find_children("WalkingBeam", "Node3D", true, false):
		_beams.append(node as Node3D)
	for node: Node in root.find_children("CrankArm", "Node3D", true, false):
		_cranks.append(node as Node3D)


func _build() -> void:
	var steel := ModelLibrary.flat(Color(0.25, 0.27, 0.28))
	var yellow := ModelLibrary.flat(Color(0.85, 0.65, 0.15))
	var dark := ModelLibrary.flat(Color(0.08, 0.07, 0.06))
	_part(
		BoxMesh.new(),
		Vector3(1.0, 0.08, 2.4),
		Vector3(0, 0.04, 0),
		ModelLibrary.flat(Color(0.5, 0.5, 0.47))
	)
	_part(CylinderMesh.new(), Vector3(0.35, 0.02, 0.35), Vector3(0, 0.09, -0.95), dark)
	for side: float in [-0.25, 0.25]:
		var leg := _part(BoxMesh.new(), Vector3(0.07, 1.3, 0.07), Vector3(side, 0.62, 0.1), steel)
		leg.rotation.z = -side * 0.35
	_part(BoxMesh.new(), Vector3(0.35, 0.35, 0.5), Vector3(0, 0.3, 0.85), steel)
	var beam_pivot := Node3D.new()
	beam_pivot.position = Vector3(0, 1.25, 0.1)
	add_child(beam_pivot)
	_beams.append(beam_pivot)
	var beam_size := Vector3(0.12, 0.12, 2.0)
	var beam := _part(BoxMesh.new(), beam_size, Vector3(0, 0, -0.2), yellow, beam_pivot)
	beam.name = "WalkingBeam"
	_part(BoxMesh.new(), Vector3(0.22, 0.55, 0.18), Vector3(0, -0.12, -1.25), yellow, beam_pivot)
	_part(BoxMesh.new(), Vector3(0.3, 0.3, 0.12), Vector3(0, -0.15, 0.75), steel, beam_pivot)


func _part(
	mesh: PrimitiveMesh, size: Vector3, at: Vector3, mat: Material, parent: Node3D = self
) -> MeshInstance3D:
	if mesh is BoxMesh:
		(mesh as BoxMesh).size = size
	elif mesh is CylinderMesh:
		(mesh as CylinderMesh).top_radius = size.x
		(mesh as CylinderMesh).bottom_radius = size.x
		(mesh as CylinderMesh).height = size.y
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = mat
	node.position = at
	parent.add_child(node)
	return node
