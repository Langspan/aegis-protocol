## Smooth 3D fog-of-war and shroud overlay driven by SimFog.
## Projects a temporally smoothed visibility texture onto world XZ via depth reconstruction.
class_name FogView
extends Node3D

const SHADER_PATH := "res://scripts/gameplay/fog.gdshader"
const SMOOTH_SPEED := 9.0

var _mesh: MeshInstance3D
var _mat: ShaderMaterial
var _img: Image
var _tex: ImageTexture
var _smooth: PackedFloat32Array = PackedFloat32Array()
var _width: int = 0
var _height: int = 0
var _last_viewer: int = -99


func setup(map: MapData) -> void:
	_width = map.width
	_height = map.height
	_last_viewer = -99
	_smooth.resize(_width * _height)
	_smooth.fill(0.0)
	_img = Image.create(_width, _height, false, Image.FORMAT_R8)
	_img.fill(Color(0.0, 0.0, 0.0, 1.0))
	_tex = ImageTexture.create_from_image(_img)
	if _mesh == null:
		_mesh = MeshInstance3D.new()
		_mesh.name = "FogOverlay"
		_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_mesh)
	var world_w := float(_width) * WorldSpace.CELL_SIZE
	var world_h := float(_height) * WorldSpace.CELL_SIZE
	var box := BoxMesh.new()
	box.size = Vector3(world_w + 260.0, 140.0, world_h + 260.0)
	_mesh.mesh = box
	_mesh.position = Vector3(world_w * 0.5, 58.0, world_h * 0.5)
	_mat = ShaderMaterial.new()
	_mat.shader = load(SHADER_PATH)
	_mat.render_priority = 50
	_mat.set_shader_parameter("fog_tex", _tex)
	_mat.set_shader_parameter("map_world_size", Vector2(world_w, world_h))
	_mat.set_shader_parameter("map_cells", Vector2(float(_width), float(_height)))
	_mesh.material_override = _mat
	_mesh.visible = false


func update_from(sim: Sim, viewer: int, delta: float) -> void:
	if _mesh == null or _width <= 0:
		return
	if viewer < 0 or viewer >= sim.fog.grids.size():
		_mesh.visible = false
		_last_viewer = viewer
		return
	_mesh.visible = true
	var grid: PackedByteArray = sim.fog.grids[viewer]
	var snap := viewer != _last_viewer or delta <= 0.0
	_last_viewer = viewer
	var rate := clampf(delta * SMOOTH_SPEED, 0.0, 1.0)
	var changed := false
	for i: int in grid.size():
		var target := 0.0
		var state := grid[i]
		if state == SimFog.VISIBLE:
			target = 1.0
		elif state == SimFog.SEEN:
			target = 0.5
		var cur := _smooth[i]
		var next_val := target if snap else move_toward(cur, target, rate)
		if snap or absf(next_val - cur) > 0.002:
			_smooth[i] = next_val
			changed = true
	if changed:
		_upload()


func _upload() -> void:
	var bytes := PackedByteArray()
	bytes.resize(_smooth.size())
	for i: int in _smooth.size():
		bytes[i] = clampi(int(roundf(_smooth[i] * 255.0)), 0, 255)
	_img.set_data(_width, _height, false, Image.FORMAT_R8, bytes)
	_tex.update(_img)
