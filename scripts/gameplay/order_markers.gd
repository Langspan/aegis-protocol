## Animated 3D order confirmation markers on the ground and targets:
## green pulse on move, amber crosshair on attack-move, red lock flash on attack target.
class_name OrderMarkers
extends Node3D

const MOVE_DURATION := 0.72
const ATTACK_MOVE_DURATION := 0.85
const ATTACK_TARGET_DURATION := 0.78
const HARVEST_DURATION := 0.72
const MAX_MARKERS := 16

const COLOR_MOVE := Color(0.26, 0.96, 0.44, 0.76)
const COLOR_ATTACK_MOVE := Color(1.0, 0.58, 0.16, 0.78)
const COLOR_ATTACK := Color(1.0, 0.24, 0.18, 0.80)
const COLOR_HARVEST := Color(1.0, 0.82, 0.22, 0.76)

var _active: Array[Dictionary] = []
var _last_kind: String = ""
var _move_mesh: ArrayMesh
var _attack_move_mesh: ArrayMesh
var _attack_mesh: ArrayMesh


func _ready() -> void:
	_ensure_meshes()


## Number of currently visible order markers (used by tests).
func active_count() -> int:
	return _active.size()


## Kind string of the most recently spawned marker ("move", "attack_move", "attack", "harvest").
func last_kind() -> String:
	return _last_kind


func clear_all() -> void:
	for entry: Dictionary in _active:
		var node := entry["node"] as Node3D
		if is_instance_valid(node):
			node.queue_free()
	_active.clear()
	_last_kind = ""


## Spawns a green contracting ring + chevron on the ground for a move order.
func show_move(world_pos: Vector3) -> void:
	_spawn("move", world_pos, 1.15, MOVE_DURATION, COLOR_MOVE, -1)


## Spawns an amber crosshair + pulsing ring on the ground for an attack-move order.
func show_attack_move(world_pos: Vector3) -> void:
	_spawn("attack_move", world_pos, 1.35, ATTACK_MOVE_DURATION, COLOR_ATTACK_MOVE, -1)


## Spawns a red target-lock flash around an attacked entity or ground point.
func show_attack_target(world_pos: Vector3, radius: float = 1.2, target_id: int = -1) -> void:
	_spawn("attack", world_pos, maxf(radius, 0.95), ATTACK_TARGET_DURATION, COLOR_ATTACK, target_id)


## Spawns a gold oil-ring flash on a harvest order.
func show_harvest(world_pos: Vector3) -> void:
	_spawn("harvest", world_pos, 1.2, HARVEST_DURATION, COLOR_HARVEST, -1)


func update_from(sim: Sim, alpha: float, delta: float) -> void:
	var pol_a := OverlayPolicy.order_lines_alpha()
	visible = pol_a > 0.01
	if _active.is_empty():
		return
	var kept: Array[Dictionary] = []
	for entry: Dictionary in _active:
		var node := entry["node"] as MeshInstance3D
		if not is_instance_valid(node):
			continue
		var age := float(entry["age"]) + delta
		var dur := float(entry["duration"])
		if age >= dur:
			node.queue_free()
			continue
		entry["age"] = age
		var tid := int(entry["target_id"])
		if tid >= 0 and sim != null:
			var ent := sim.get_entity(tid)
			if ent != null and not ent.dead:
				var p := WorldSpace.lerp_world(ent.prev_pos, ent.pos, alpha)
				node.position = Vector3(p.x, 0.12, p.z)
		var u := clampf(age / dur, 0.0, 1.0)
		var base_s := float(entry["scale"])
		var kind := str(entry["kind"])
		var s := base_s * lerpf(1.25, 0.48, u)
		if kind == "attack":
			s = base_s * (1.28 - 0.34 * u + sin(u * PI * 4.0) * 0.06)
		elif kind == "attack_move":
			s = base_s * lerpf(1.35, 0.65, u)
			node.rotation.y += delta * 1.6
		node.scale = Vector3(s, 1.0, s)
		var mat := entry["mat"] as StandardMaterial3D
		if mat != null:
			var line_a := Presentation.fade(
				Presentation.ORDER_LINE_FADE_START, Presentation.ORDER_LINE_FADE_END
			)
			var base_a := float(entry["alpha"]) * lerpf(0.15, 1.0, line_a) * pol_a
			var flash := 1.0 if kind != "attack" else (0.72 + 0.28 * absf(sin(u * PI * 4.0)))
			mat.albedo_color.a = base_a * (1.0 - u * u) * flash
		kept.append(entry)
	_active = kept


func _spawn(
	kind: String, world_pos: Vector3, radius: float, duration: float, col: Color, target_id: int
) -> void:
	_ensure_meshes()
	_last_kind = kind
	while _active.size() >= MAX_MARKERS:
		var old: Dictionary = _active.pop_front()
		var old_node := old["node"] as Node3D
		if is_instance_valid(old_node):
			old_node.queue_free()
	var mi := MeshInstance3D.new()
	mi.name = "OrderMarker_%s" % kind
	if kind == "attack":
		mi.mesh = _attack_mesh
	elif kind == "attack_move":
		mi.mesh = _attack_move_mesh
	else:
		mi.mesh = _move_mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = Vector3(world_pos.x, 0.12, world_pos.z)
	mi.scale = Vector3(radius * 1.25, 1.0, radius * 1.25)
	add_child(mi)
	(
		_active
		. append(
			{
				"node": mi,
				"mat": mat,
				"kind": kind,
				"age": 0.0,
				"duration": duration,
				"scale": radius,
				"alpha": col.a,
				"target_id": target_id,
			}
		)
	)


func _ensure_meshes() -> void:
	if _move_mesh != null:
		return
	_move_mesh = _build_ring_with_ticks(0.84, 0.96, 4, false)
	_attack_move_mesh = _build_ring_with_ticks(0.85, 0.97, 4, true)
	_attack_mesh = _build_ring_with_ticks(0.86, 0.98, 4, true)


static func _build_ring_with_ticks(
	inner: float, outer: float, ticks: int, inward_cross: bool
) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	var segs := 28
	for i: int in segs:
		var a0 := TAU * float(i) / float(segs)
		var a1 := TAU * float(i + 1) / float(segs)
		_quad(
			st,
			Vector3(cos(a0) * inner, 0.0, sin(a0) * inner),
			Vector3(cos(a0) * outer, 0.0, sin(a0) * outer),
			Vector3(cos(a1) * outer, 0.0, sin(a1) * outer),
			Vector3(cos(a1) * inner, 0.0, sin(a1) * inner)
		)
	var tick_w := 0.068
	var r0 := 0.42 if inward_cross else outer
	var r1 := 1.18 if inward_cross else outer + 0.28
	for t: int in ticks:
		var ang := TAU * float(t) / float(ticks)
		var dir := Vector3(cos(ang), 0.0, sin(ang))
		var perp := Vector3(-dir.z, 0.0, dir.x) * tick_w
		_quad(st, dir * r0 - perp, dir * r1 - perp, dir * r1 + perp, dir * r0 + perp)
	return st.commit()


static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)
	st.add_vertex(a)
	st.add_vertex(c)
	st.add_vertex(d)
