## An oil pumpjack on a well: the walking beam nods while the well has oil
## and stops once it runs dry.
class_name PumpjackView
extends Node3D

const NOD_SPEED := 2.2
const NOD_ANGLE := 0.32
const MANIFEST_ROLE := "pumpjack"
const FOOTPRINT := 1.8

var running := true
var _beam := Node3D.new()
var _phase := 0.0


func _ready() -> void:
	_phase = float(hash(global_position) % 100) / 16.0
	var entry: Dictionary = ModelLibrary.manifest().get(MANIFEST_ROLE, {})
	var path := str(entry.get("path", ""))
	if path != "" and ResourceLoader.exists(path):
		var model: Node3D = (load(path) as PackedScene).instantiate()
		var size: Array = entry.get("size_m", [FOOTPRINT, 1.0, FOOTPRINT])
		model.scale = Vector3.ONE * (FOOTPRINT * 1.6 / maxf(float(size[2]), 0.01))
		add_child(model)
		return
	_build()


func _process(delta: float) -> void:
	if not running:
		return
	_phase += delta * NOD_SPEED
	_beam.rotation.x = sin(_phase) * NOD_ANGLE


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
	_beam.position = Vector3(0, 1.25, 0.1)
	add_child(_beam)
	var beam := _part(BoxMesh.new(), Vector3(0.12, 0.12, 2.0), Vector3(0, 0, -0.2), yellow, _beam)
	beam.name = "WalkingBeam"
	_part(BoxMesh.new(), Vector3(0.22, 0.55, 0.18), Vector3(0, -0.12, -1.25), yellow, _beam)
	_part(BoxMesh.new(), Vector3(0.3, 0.3, 0.12), Vector3(0, -0.15, 0.75), steel, _beam)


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
