## Draws a faint readable ground edge along ROCK cells bordering walkable ground
## so players can tell at strategic zoom where rock outcrops provide cover.
## Pure view layer: reads MapData only, never touches the Sim.
class_name RockCoverView
extends Node3D

const EDGE_Y := 0.055
const EDGE_WIDTH := 0.24
const EDGE_EXTEND := 0.08
const DESERT_EDGE_COL := Color(0.56, 0.82, 0.76, 0.34)
const TEMPERATE_EDGE_COL := Color(0.58, 0.88, 0.80, 0.36)
const VIS_END := 180.0
const VIS_MARGIN := 18.0

const DIRS_4: Array[Vector2i] = [
	Vector2i(0, -1),
	Vector2i(0, 1),
	Vector2i(-1, 0),
	Vector2i(1, 0),
]

var _edge_count := 0
var _mesh_node: MeshInstance3D
var _mat: StandardMaterial3D
var _policy_rev := -1


func _process(_delta: float) -> void:
	if _mesh_node != null and OverlayPolicy.revision() != _policy_rev:
		sync_overlay_policy()


## Syncs rock-cover tactical border visibility and fade to OverlayPolicy range-ring layer.
func sync_overlay_policy() -> void:
	_policy_rev = OverlayPolicy.revision()
	if _mesh_node == null:
		return
	var a := OverlayPolicy.range_rings_alpha()
	_mesh_node.visible = a > 0.005
	if _mat != null:
		_mat.albedo_color.a = a


## Rebuilds the batched rock-cover rim mesh for `map` and `biome`.
func build(map: MapData, biome: String = "desert") -> void:
	for child: Node in get_children():
		remove_child(child)
		child.queue_free()
	_mesh_node = null
	_mat = null
	_edge_count = 0
	if map == null:
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half := WorldSpace.CELL_SIZE * 0.5
	var col := TEMPERATE_EDGE_COL if biome == "temperate" else DESERT_EDGE_COL
	for y: int in range(1, map.height - 1):
		for x: int in range(1, map.width - 1):
			var c := Vector2i(x, y)
			if map.terrain_at(c) != MapData.Terrain.ROCK:
				continue
			var center := WorldSpace.cell_center(c)
			for d: Vector2i in DIRS_4:
				var neighbor := c + d
				if not map.is_passable(neighbor):
					continue
				_append_edge_strip(st, center, d, half, col)
				_edge_count += 1
	if _edge_count == 0:
		return
	_mat = StandardMaterial3D.new()
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mat.vertex_color_use_as_albedo = true
	_mat.no_depth_test = false
	_mat.albedo_color = Color.WHITE
	_mesh_node = MeshInstance3D.new()
	_mesh_node.name = "CoverEdgeMesh"
	_mesh_node.mesh = st.commit()
	_mesh_node.material_override = _mat
	_mesh_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mesh_node.visibility_range_end = VIS_END
	_mesh_node.visibility_range_end_margin = VIS_MARGIN
	_mesh_node.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	add_child(_mesh_node)
	sync_overlay_policy()


## Number of rock-to-walkable cover border segments generated on the current map.
func edge_count() -> int:
	return _edge_count


func _append_edge_strip(
	st: SurfaceTool, center: Vector3, dir: Vector2i, half: float, col: Color
) -> void:
	var n := Vector3(float(dir.x), 0.0, float(dir.y))
	var t := Vector3(-n.z, 0.0, n.x)
	# WHY: place the strip on the walkable side of the rock boundary so rock meshes do not bury it.
	var inner := center + n * (half + 0.02)
	var outer := center + n * (half + 0.02 + EDGE_WIDTH)
	var span := half + EDGE_EXTEND
	var p0 := inner - t * span + Vector3(0.0, EDGE_Y, 0.0)
	var p1 := inner + t * span + Vector3(0.0, EDGE_Y, 0.0)
	var p2 := outer + t * span + Vector3(0.0, EDGE_Y, 0.0)
	var p3 := outer - t * span + Vector3(0.0, EDGE_Y, 0.0)
	var fade := Color(col.r, col.g, col.b, 0.0)
	_tri(st, p0, p1, p2, col, col, fade)
	_tri(st, p0, p2, p3, col, fade, fade)


static func _tri(
	st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, ca: Color, cb: Color, cc: Color
) -> void:
	st.set_color(ca)
	st.add_vertex(a)
	st.set_color(cb)
	st.add_vertex(b)
	st.set_color(cc)
	st.add_vertex(c)
