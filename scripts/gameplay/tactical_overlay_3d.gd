## 3D in-world tactical overlays driven by Presentation.zoom_t():
## thin subtle red/blue terrain-draped sector boundaries, objective circles with vertical
## center beacon lines, and hairline selected-unit range circles (1-2 px look at 40 m).
class_name TacticalOverlay3D
extends Node3D

const COLOR_US := Color(0.20, 0.56, 1.0, 1.0)
const COLOR_RU := Color(0.95, 0.24, 0.20, 1.0)
const COLOR_NEUTRAL := Color(0.92, 0.88, 0.72, 1.0)
const COLOR_RANGE := Color(0.62, 0.86, 0.98, 1.0)
const COLOR_SUPPLY := Color(0.36, 0.90, 0.68, 1.0)
const OBJECTIVE_BEACON_HEIGHT := 6.5
const MAX_RANGE_CIRCLES := 1
## Constant world-space ring widths so circles stay a crisp 1-2 px hairline at 40 m.
const RANGE_LINE_WIDTH := 0.11
const OBJECTIVE_LINE_WIDTH := 0.11
const SECTOR_LINE_WIDTH := 0.14
const RANGE_ALPHA := 0.26
const SUPPLY_ALPHA := 0.28
const OBJECTIVE_RING_ALPHA := 0.28
const OBJECTIVE_BEACON_ALPHA := 0.38
const SECTOR_BORDER_ALPHA := 0.26
const USEFUL_WEAPON_RANGE_MIN := 5 * Fx.ONE

var _sector_root := Node3D.new()
var _range_root := Node3D.new()
var _objectives: Array[Dictionary] = []
var _sector_mats: Dictionary[String, StandardMaterial3D] = {}
var _range_rings: Array[MeshInstance3D] = []
var _ring_mesh_cache: Dictionary[String, ArrayMesh] = {}
var _range_mat: StandardMaterial3D
var _supply_mat: StandardMaterial3D
var _beacon_mesh: CylinderMesh


func _ready() -> void:
	_sector_root.name = "SectorBorders"
	_range_root.name = "RangeCircles"
	add_child(_sector_root)
	add_child(_range_root)
	_ensure_shared()


func build(map: MapData) -> void:
	_ensure_shared()
	for ch: Node in _sector_root.get_children():
		_sector_root.remove_child(ch)
		ch.queue_free()
	_objectives.clear()
	if map == null:
		return
	var map_w := float(map.width) * WorldSpace.CELL_SIZE
	var map_h := float(map.height) * WorldSpace.CELL_SIZE
	# WHY: thin subtle sector borders frame US (SW) and Russia (NE) home sectors cleanly.
	_add_sector_box(
		"Sector_US", WorldSpace.cell_center(map.starts[0]), 28.0, _sector_mat("us", COLOR_US)
	)
	_add_sector_box(
		"Sector_RU", WorldSpace.cell_center(map.starts[1]), 28.0, _sector_mat("ru", COLOR_RU)
	)
	var mid_z := map_h * 0.5
	var mid_x := map_w * 0.5
	_add_frontline_strip(Vector3(mid_x, 0.08, mid_z), minf(map_w, map_h) * 0.42)
	_add_objective_zone("Obj_Center", WorldSpace.cell_center(map.center_field_cell()), 10.5, -1)
	for i: int in map.derricks.size():
		var dc := map.derricks[i] + Vector2i(1, 1)
		_add_objective_zone("Obj_Derrick_%d" % i, WorldSpace.cell_center(dc), 7.5, i)
	sync_presentation()


func update_from(sim: Sim, alpha: float, selected_ids: Dictionary, viewer: int = -1) -> void:
	if sim == null:
		return
	var sec_a := _range_fade(
		Presentation.SECTOR_BORDER_FADE_START, Presentation.SECTOR_BORDER_FADE_END
	)
	_sector_root.visible = sec_a > 0.01
	if _sector_root.visible:
		_update_objective_colors(sim, sec_a, viewer)
	var rng_a := _range_fade(
		Presentation.RANGE_CIRCLE_FADE_START, Presentation.RANGE_CIRCLE_FADE_END
	)
	# WHY: show one faint hairline range circle only for a single useful selected unit.
	var show_range := rng_a > 0.01 and selected_ids.size() == 1
	_range_root.visible = show_range
	if not show_range:
		for mi: MeshInstance3D in _range_rings:
			mi.visible = false
		return
	_range_mat.albedo_color.a = rng_a * RANGE_ALPHA
	_supply_mat.albedo_color.a = rng_a * SUPPLY_ALPHA
	var cursor := 0
	for id_val: Variant in selected_ids.keys():
		if cursor >= _range_rings.size():
			break
		var e := sim.get_entity(int(id_val))
		if not should_show_range_for(e, selected_ids.size()):
			continue
		var world_r := _radius_for_entity(e)
		var mi := _range_rings[cursor]
		var p := WorldSpace.lerp_world(e.prev_pos, e.pos, alpha)
		mi.position = Vector3(p.x, 0.09, p.z)
		mi.scale = Vector3.ONE
		mi.mesh = _hairline_ring_mesh(world_r, RANGE_LINE_WIDTH)
		mi.material_override = _supply_mat if _is_support_radius(e) else _range_mat
		mi.visible = true
		cursor += 1
	for i: int in range(cursor, _range_rings.size()):
		_range_rings[i].visible = false


func sync_presentation() -> void:
	var sec_a := _range_fade(
		Presentation.SECTOR_BORDER_FADE_START, Presentation.SECTOR_BORDER_FADE_END
	)
	_sector_root.visible = sec_a > 0.01
	for key: String in _sector_mats:
		var mat := _sector_mats[key]
		mat.albedo_color.a = (
			sec_a * (OBJECTIVE_BEACON_ALPHA if key.begins_with("beacon") else SECTOR_BORDER_ALPHA)
		)
	var rng_a := _range_fade(
		Presentation.RANGE_CIRCLE_FADE_START, Presentation.RANGE_CIRCLE_FADE_END
	)
	if rng_a <= 0.01:
		_range_root.visible = false
	if _range_mat != null:
		_range_mat.albedo_color.a = rng_a * RANGE_ALPHA
	if _supply_mat != null:
		_supply_mat.albedo_color.a = rng_a * SUPPLY_ALPHA


static func _range_fade(start_zt: float, end_zt: float) -> float:
	return Presentation.fade(start_zt, end_zt) * OverlayPolicy.range_rings_alpha()


## True when showing a range circle for `e` is useful (single selection, non-trivial range).
static func should_show_range_for(e: Entity, selection_count: int) -> bool:
	if e == null or e.dead or selection_count != 1:
		return false
	if _is_support_radius(e):
		return _radius_for_entity(e) > 0.5
	var skip_id := e.def.id == "transport_heli" or e.def.id == "tanker" or e.def.id == "mcv"
	var is_inf := e.def.category == EntityDef.Category.INFANTRY
	var spec_inf := e.def.id == "sniper" or e.def.id == "aa_soldier"
	if skip_id or (is_inf and not spec_inf):
		return false
	var max_r := _max_weapon_range_fx(e)
	if max_r <= 0:
		return false
	return (
		e.def.is_building() or e.def.min_range > 0 or spec_inf or max_r >= USEFUL_WEAPON_RANGE_MIN
	)


## Returns the constant world-space line width of a range circle mesh (used by regression tests).
static func range_line_width() -> float:
	return RANGE_LINE_WIDTH


static func _max_weapon_range_fx(e: Entity) -> int:
	var best_range := e.def.weapon_range
	for w: WeaponDef in e.def.weapons:
		best_range = maxi(best_range, w.weapon_range)
	return best_range


func _update_objective_colors(sim: Sim, sec_a: float, viewer: int = -1) -> void:
	for obj: Dictionary in _objectives:
		var center: Vector3 = obj["pos"]
		var owner_id := _zone_owner(sim, center, float(obj["radius"]), viewer)
		var col := COLOR_US if owner_id == 0 else (COLOR_RU if owner_id == 1 else COLOR_NEUTRAL)
		var ring_mat := obj["ring_mat"] as StandardMaterial3D
		var line_mat := obj["line_mat"] as StandardMaterial3D
		ring_mat.albedo_color = Color(col.r, col.g, col.b, sec_a * OBJECTIVE_RING_ALPHA)
		line_mat.albedo_color = Color(col.r, col.g, col.b, sec_a * OBJECTIVE_BEACON_ALPHA)


func _zone_owner(sim: Sim, center: Vector3, radius_m: float, viewer: int = -1) -> int:
	var us := 0
	var ru := 0
	var r_sq := radius_m * radius_m
	for e: Entity in sim.entities.values():
		if e.dead or e.owner < 0:
			continue
		if viewer >= 0 and not sim.fog.is_entity_visible(viewer, e, sim):
			continue
		var p := WorldSpace.to_world(e.pos)
		var dx := p.x - center.x
		var dz := p.z - center.z
		if dx * dx + dz * dz <= r_sq:
			var w := 3 if e.def.id == "oil_derrick" else 1
			if e.owner == 0:
				us += w
			elif e.owner == 1:
				ru += w
	if us > 0 and ru == 0:
		return 0
	if ru > 0 and us == 0:
		return 1
	return -1


func _add_sector_box(node_name: String, center: Vector3, half_span: float, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = _build_frame_mesh(half_span, SECTOR_LINE_WIDTH)
	mi.material_override = mat
	mi.position = Vector3(center.x, 0.08, center.z)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_sector_root.add_child(mi)


func _add_frontline_strip(center: Vector3, half_len: float) -> void:
	for side_idx: int in 2:
		var sign_v := -1.0 if side_idx == 0 else 1.0
		var mat := _sector_mat("front_%d" % side_idx, COLOR_US if side_idx == 0 else COLOR_RU)
		var mi := MeshInstance3D.new()
		mi.name = "Frontline_%d" % side_idx
		mi.mesh = _build_dashed_line_mesh(half_len * 2.0, SECTOR_LINE_WIDTH, 3.5, 2.2)
		mi.material_override = mat
		mi.position = center + Vector3(sign_v * 0.55, 0.0, sign_v * 0.55)
		mi.rotation.y = PI * 0.25
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_sector_root.add_child(mi)


func _add_objective_zone(node_name: String, center: Vector3, radius: float, idx: int) -> void:
	var holder := Node3D.new()
	holder.name = node_name
	holder.position = Vector3(center.x, 0.08, center.z)
	var ring_mat := _make_glow_mat(COLOR_NEUTRAL, OBJECTIVE_RING_ALPHA)
	var ring := MeshInstance3D.new()
	ring.mesh = _hairline_ring_mesh(radius, OBJECTIVE_LINE_WIDTH)
	ring.material_override = ring_mat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(ring)
	var line_mat := _make_glow_mat(COLOR_NEUTRAL, OBJECTIVE_BEACON_ALPHA)
	var beacon := MeshInstance3D.new()
	beacon.name = "VerticalBeacon"
	beacon.mesh = _beacon_mesh
	beacon.position = Vector3(0.0, OBJECTIVE_BEACON_HEIGHT * 0.5, 0.0)
	beacon.material_override = line_mat
	beacon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(beacon)
	_sector_root.add_child(holder)
	var rec := {
		"idx": idx,
		"pos": center,
		"radius": radius,
		"ring_mat": ring_mat,
		"line_mat": line_mat,
	}
	_objectives.append(rec)


func _ensure_shared() -> void:
	if _beacon_mesh != null:
		return
	_beacon_mesh = CylinderMesh.new()
	_beacon_mesh.top_radius = 0.04
	_beacon_mesh.bottom_radius = 0.06
	_beacon_mesh.height = OBJECTIVE_BEACON_HEIGHT
	_beacon_mesh.radial_segments = 8
	_range_mat = _make_glow_mat(COLOR_RANGE, RANGE_ALPHA)
	_supply_mat = _make_glow_mat(COLOR_SUPPLY, SUPPLY_ALPHA)
	for i: int in MAX_RANGE_CIRCLES:
		var mi := MeshInstance3D.new()
		mi.name = "RangeCircle_%d" % i
		mi.mesh = _hairline_ring_mesh(10.0, RANGE_LINE_WIDTH)
		mi.material_override = _range_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		_range_root.add_child(mi)
		_range_rings.append(mi)


func _hairline_ring_mesh(radius: float, line_width: float) -> ArrayMesh:
	var rq := roundi(maxf(radius, 0.5) * 4.0)
	var wq := roundi(maxf(line_width, 0.02) * 200.0)
	var key := "%d:%d" % [rq, wq]
	if not _ring_mesh_cache.has(key):
		var r := float(rq) / 4.0
		var w := float(wq) / 200.0
		var segs := clampi(int(roundf(r * 5.0)), 48, 96)
		_ring_mesh_cache[key] = _build_circle_mesh(maxf(r - w * 0.5, 0.1), r + w * 0.5, segs)
	return _ring_mesh_cache[key]


func _sector_mat(key: String, col: Color) -> StandardMaterial3D:
	if not _sector_mats.has(key):
		_sector_mats[key] = _make_glow_mat(col, SECTOR_BORDER_ALPHA)
	return _sector_mats[key]


static func _make_glow_mat(col: Color, alpha: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(col.r, col.g, col.b, alpha)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.render_priority = 4
	return mat


static func _is_support_radius(e: Entity) -> bool:
	return (
		e.def.ew_radius > 0
		or e.def.is_repair_depot
		or e.def.id == "helipad"
		or e.def.id == "refinery"
	)


static func _radius_for_entity(e: Entity) -> float:
	if e.def.ew_radius > 0:
		return float(e.def.ew_radius) / float(Fx.ONE) * WorldSpace.CELL_SIZE
	if e.def.is_repair_depot or e.def.id == "helipad" or e.def.id == "refinery":
		return 7.5
	var max_range := e.def.weapon_range
	for w: WeaponDef in e.def.weapons:
		max_range = maxi(max_range, w.weapon_range)
	if max_range > 0:
		return float(max_range) / float(Fx.ONE) * WorldSpace.CELL_SIZE
	return 0.0


static func _build_circle_mesh(inner: float, outer: float, segs: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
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
	return st.commit()


static func _build_frame_mesh(half: float, width: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	var rects := [
		[-half, -half, half, -half + width],
		[-half, half - width, half, half],
		[-half, -half, -half + width, half],
		[half - width, -half, half, half],
	]
	for r: Array in rects:
		var x0 := float(r[0])
		var z0 := float(r[1])
		var x1 := float(r[2])
		var z1 := float(r[3])
		_quad(st, Vector3(x0, 0, z0), Vector3(x1, 0, z0), Vector3(x1, 0, z1), Vector3(x0, 0, z1))
	return st.commit()


static func _build_dashed_line_mesh(
	total_len: float, width: float, dash: float, gap: float
) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	var hw := width * 0.5
	var x := -total_len * 0.5
	var end_x := total_len * 0.5
	while x < end_x:
		var x1 := minf(x + dash, end_x)
		_quad(st, Vector3(x, 0, -hw), Vector3(x1, 0, -hw), Vector3(x1, 0, hw), Vector3(x, 0, hw))
		x += dash + gap
	return st.commit()


static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	for v: Vector3 in [a, b, c, a, c, d]:
		st.add_vertex(v)
