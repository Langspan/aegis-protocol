## Team color identity on models (vehicles, buildings, infantry, aircraft) plus crisp
## ground rings, building frames and selection brackets driven by Presentation blend t.
class_name TeamVisuals
extends RefCounted

const RING_SEGMENTS := 32
const SELECTION_COLOR := Color(0.28, 0.96, 0.42, 0.54)

static var _ring_mats: Dictionary[int, StandardMaterial3D] = {}
static var _frame_mats: Dictionary[int, StandardMaterial3D] = {}
static var _infantry_mats: Dictionary[int, StandardMaterial3D] = {}
static var _building_tint_mats: Dictionary[String, Dictionary] = {}
static var _selection_mat: StandardMaterial3D
static var _helmet_mesh: SphereMesh
static var _ring_meshes: Dictionary[int, ArrayMesh] = {}
static var _frame_meshes: Dictionary[Vector2i, ArrayMesh] = {}


## Releases cached materials and meshes (called from ModelLibrary.clear_cache).
static func clear_cache() -> void:
	_ring_mats.clear()
	_frame_mats.clear()
	_infantry_mats.clear()
	_building_tint_mats.clear()
	_selection_mat = null
	_helmet_mesh = null
	_ring_meshes.clear()
	_frame_meshes.clear()
	VehicleSilhouettes.clear_cache()


## Syncs shared team-color and ground-ring materials with the current Presentation blend t.
static func sync_presentation() -> void:
	VehicleMaterials.sync_presentation()
	AircraftMaterials.sync_presentation()
	BuildingMaterials.sync_presentation()
	var ring_a := Presentation.ring_opacity() * OverlayPolicy.selection_rings_alpha()
	var sel_a := OverlayPolicy.selection_rings_alpha()
	var strength := Presentation.team_color_strength()
	for owner_id: int in _ring_mats:
		_ring_mats[owner_id].albedo_color.a = ring_a
	for owner_id: int in _frame_mats:
		_frame_mats[owner_id].albedo_color.a = (
			lerpf(0.04, 0.50, Presentation.tactical_ui_alpha()) * sel_a
		)
	if _selection_mat != null:
		_selection_mat.albedo_color.a = (
			Presentation.tactical_ui_alpha() * Presentation.SELECTION_ALPHA_STRATEGIC * sel_a
		)
	for owner_id: int in _infantry_mats:
		var base := _saturated_team(owner_id)
		var camo := Color(0.36, 0.35, 0.28) if owner_id == 0 else Color(0.24, 0.30, 0.21)
		_infantry_mats[owner_id].albedo_color = camo.lerp(base, clampf(strength, 0.0, 1.0))
	for key: String in _building_tint_mats:
		var info: Dictionary = _building_tint_mats[key]
		var mat := info["mat"] as StandardMaterial3D
		var orig_col: Color = info["orig"]
		var team_col: Color = info["team"]
		var weight := float(info["weight"]) * clampf(strength, 0.0, 1.0)
		mat.albedo_color = orig_col.lerp(team_col, clampf(weight, 0.0, 0.32))


## Applies team color markings to a unit or building model without breaking material sharing.
static func apply_team(model: Node3D, def: EntityDef, owner_id: int) -> void:
	var fac := def.faction if def.faction != "" else ("russia" if owner_id == 1 else "usa")
	var role := ModelLibrary.role_for_def(def.id, fac)
	if def.category == EntityDef.Category.INFANTRY:
		_apply_infantry_team(model, def.id, owner_id)
		return
	if def.is_building():
		# WHY: buildings keep real concrete/steel paint; ownership reads via frame + thin trim.
		if not BuildingMaterials.apply_to(model, role, owner_id):
			VehicleMaterials.apply_to(model, role, owner_id)
		_ensure_building_trim(model, def, owner_id)
		return
	if def.is_air():
		if not AircraftMaterials.apply_team(model, role, owner_id):
			VehicleMaterials.apply_to(model, role, owner_id)
			_apply_standard_team_tint(model, owner_id, 0.08)
	else:
		VehicleMaterials.apply_to(model, role, owner_id)


## Shared crisp ground ring material for an owner (opacity driven by Presentation).
static func ring_material(owner_id: int) -> StandardMaterial3D:
	if not _ring_mats.has(owner_id):
		var col := _saturated_team(owner_id)
		col.a = Presentation.ring_opacity() * OverlayPolicy.selection_rings_alpha()
		var mat := StandardMaterial3D.new()
		mat.albedo_color = col
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		_ring_mats[owner_id] = mat
	return _ring_mats[owner_id]


## Shared thin perimeter trim material for buildings.
static func frame_material(owner_id: int) -> StandardMaterial3D:
	if not _frame_mats.has(owner_id):
		var col := _saturated_team(owner_id)
		col.a = lerpf(0.18, 0.50, Presentation.blend_t()) * OverlayPolicy.selection_rings_alpha()
		var mat := StandardMaterial3D.new()
		mat.albedo_color = col
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		_frame_mats[owner_id] = mat
	return _frame_mats[owner_id]


## Shared vivid green unshaded material for selection brackets and rings.
static func selection_material() -> StandardMaterial3D:
	if _selection_mat == null:
		var mat := StandardMaterial3D.new()
		var col := SELECTION_COLOR
		col.a = (
			Presentation.tactical_ui_alpha()
			* Presentation.SELECTION_ALPHA_STRATEGIC
			* OverlayPolicy.selection_rings_alpha()
		)
		mat.albedo_color = col
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		_selection_mat = mat
	return _selection_mat


## Builds a subtle thin annulus ground ring (cached by quantized radius).
static func ground_ring_mesh(radius: float) -> ArrayMesh:
	var key := roundi(radius * 20.0)
	if _ring_meshes.has(key):
		return _ring_meshes[key]
	var r := float(key) / 20.0
	var inner := r * 0.89
	var outer := r * 0.94
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	for i: int in RING_SEGMENTS:
		var a0 := TAU * float(i) / float(RING_SEGMENTS)
		var a1 := TAU * float(i + 1) / float(RING_SEGMENTS)
		_quad(
			st,
			Vector3(cos(a0) * inner, 0.0, sin(a0) * inner),
			Vector3(cos(a0) * outer, 0.0, sin(a0) * outer),
			Vector3(cos(a1) * outer, 0.0, sin(a1) * outer),
			Vector3(cos(a1) * inner, 0.0, sin(a1) * inner)
		)
	var mesh := st.commit()
	_ring_meshes[key] = mesh
	return mesh


## Builds a thin subtle perimeter trim line hugging a building's concrete pad.
static func building_frame_mesh(footprint: Vector2i) -> ArrayMesh:
	if _frame_meshes.has(footprint):
		return _frame_meshes[footprint]
	var span := Vector2(footprint) * WorldSpace.CELL_SIZE
	var hx := span.x * 0.5 - 0.14
	var hz := span.y * 0.5 - 0.14
	var w := 0.09
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	_rect_strip(st, -hx, -hz, hx, -hz + w)
	_rect_strip(st, -hx, hz - w, hx, hz)
	_rect_strip(st, -hx, -hz + w, -hx + w, hz - w)
	_rect_strip(st, hx - w, -hz + w, hx, hz - w)
	var mesh := st.commit()
	_frame_meshes[footprint] = mesh
	return mesh


## Builds small, thin, semi-transparent selection ring and corner ticks.
static func selection_brackets_mesh(
	radius: float, is_building: bool, footprint: Vector2i
) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	var hx := radius * 1.00
	var hz := radius * 1.00
	var arm := clampf(radius * 0.22, 0.18, 0.34)
	var thick := 0.045
	if is_building:
		var span := Vector2(footprint) * WorldSpace.CELL_SIZE
		hx = span.x * 0.5 + 0.08
		hz = span.y * 0.5 + 0.08
		arm = clampf(minf(span.x, span.y) * 0.16, 0.35, 0.72)
		thick = 0.08
	else:
		var inner := radius * 0.90
		var outer := radius * 0.95
		for i: int in RING_SEGMENTS:
			var a0 := TAU * float(i) / float(RING_SEGMENTS)
			var a1 := TAU * float(i + 1) / float(RING_SEGMENTS)
			_quad(
				st,
				Vector3(cos(a0) * inner, 0.0, sin(a0) * inner),
				Vector3(cos(a0) * outer, 0.0, sin(a0) * outer),
				Vector3(cos(a1) * outer, 0.0, sin(a1) * outer),
				Vector3(cos(a1) * inner, 0.0, sin(a1) * inner)
			)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			var cx := sx * hx
			var cz := sz * hz
			_rect_strip(
				st,
				minf(cx, cx - sx * arm),
				minf(cz, cz - sz * thick),
				maxf(cx, cx - sx * arm),
				maxf(cz, cz - sz * thick)
			)
			_rect_strip(
				st,
				minf(cx, cx - sx * thick),
				minf(cz, cz - sz * arm),
				maxf(cx, cx - sx * thick),
				maxf(cz, cz - sz * arm)
			)
	return st.commit()


static func _apply_infantry_team(model: Node3D, def_id: String, owner_id: int) -> void:
	var mat := _infantry_material(owner_id)
	var mesh := _helmet_cover_mesh()
	for child: Node in model.get_children():
		var soldier := child as Node3D
		if soldier == null:
			continue
		var existing := soldier.find_child("TeamHelmetCover", true, false) as MeshInstance3D
		if existing != null:
			existing.material_override = mat
			continue
		var cap := MeshInstance3D.new()
		cap.name = "TeamHelmetCover"
		cap.mesh = mesh
		cap.material_override = mat
		cap.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# WHY: hide strategic helmet cover below 22 m so close-up hero faces/helmets show cleanly.
		cap.visibility_range_begin = 22.0
		cap.visibility_range_end = 220.0
		var skels := soldier.find_children("*", "Skeleton3D", true, false)
		if not skels.is_empty():
			var skel := skels[0] as Skeleton3D
			var head_bone := _find_head_bone(skel)
			if head_bone != "":
				var att := BoneAttachment3D.new()
				att.name = "TeamHelmetAttachment"
				att.bone_name = head_bone
				var inv := 1.0 / maxf(_ancestor_scale(skel, soldier), 0.001)
				cap.scale = Vector3(1.12, 0.56, 1.14) * inv
				cap.position = Vector3(0.0, 0.175 * inv, -0.01 * inv)
				att.add_child(cap)
				skel.add_child(att)
				VehicleSilhouettes.attach_infantry_role(soldier, def_id)
				continue
		cap.scale = Vector3(1.15, 0.62, 1.18)
		cap.position = Vector3(0.0, 1.65, 0.0)
		soldier.add_child(cap)
		VehicleSilhouettes.attach_infantry_role(soldier, def_id)


static func _ensure_building_trim(model: Node3D, def: EntityDef, owner_id: int) -> void:
	var mat := _infantry_material(owner_id)
	var existing := model.get_node_or_null("TeamTrim") as Node3D
	if existing != null:
		for ch: Node in existing.find_children("*", "MeshInstance3D", true, false):
			var mi := ch as MeshInstance3D
			if mi != null and mi.name.begins_with("TeamFlag"):
				mi.material_override = mat
		return
	if def.id == "wall":
		return
	var span := Vector2(def.footprint) * WorldSpace.CELL_SIZE
	var trim := Node3D.new()
	trim.name = "TeamTrim"
	var post_mat := ModelLibrary.flat(Color(0.24, 0.25, 0.26))
	var hx := span.x * 0.5 - 0.32
	var hz := span.y * 0.5 - 0.32
	var pole := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = 0.032
	pm.bottom_radius = 0.042
	pm.height = 1.45
	pole.mesh = pm
	pole.position = Vector3(-hx, 0.78, hz)
	pole.material_override = post_mat
	pole.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	trim.add_child(pole)
	var banner := MeshInstance3D.new()
	banner.name = "TeamFlagBanner"
	var bm := BoxMesh.new()
	bm.size = Vector3(0.62, 0.34, 0.04)
	banner.mesh = bm
	banner.position = Vector3(-hx + 0.32, 1.32, hz)
	banner.material_override = mat
	banner.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	trim.add_child(banner)
	model.add_child(trim)


static func _apply_standard_team_tint(model: Node3D, owner_id: int, weight: float) -> void:
	var team_col := _saturated_team(owner_id)
	for child: Node in model.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi == null or mi.mesh == null or mi.name == "TeamStripe":
			continue
		if mi.name.begins_with("ShadowProxy"):
			continue
		for s: int in mi.mesh.get_surface_count():
			var active := mi.get_surface_override_material(s)
			if active is ShaderMaterial:
				continue
			var raw: Material = active if active != null else mi.mesh.surface_get_material(s)
			var src := raw as StandardMaterial3D
			if src == null or src.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
				continue
			if src.emission_enabled or src.albedo_color.v < 0.14:
				continue
			var key := "%d:%d:%.2f" % [owner_id, src.get_instance_id(), weight]
			if not _building_tint_mats.has(key):
				var dup := src.duplicate() as StandardMaterial3D
				var eff := weight * lerpf(0.35, 1.0, Presentation.blend_t())
				dup.albedo_color = src.albedo_color.lerp(team_col, clampf(eff, 0.0, 0.65))
				_building_tint_mats[key] = {
					"mat": dup,
					"orig": src.albedo_color,
					"team": team_col,
					"weight": weight,
				}
			mi.set_surface_override_material(
				s, _building_tint_mats[key]["mat"] as StandardMaterial3D
			)


static func _infantry_material(owner_id: int) -> StandardMaterial3D:
	if not _infantry_mats.has(owner_id):
		var mat := StandardMaterial3D.new()
		var base := _saturated_team(owner_id)
		mat.albedo_color = base.lerp(Color(0.32, 0.34, 0.30), 0.35).lerp(
			base, clampf(Presentation.team_color_strength(), 0.0, 1.0)
		)
		mat.roughness = 0.76
		mat.metallic = 0.04
		_infantry_mats[owner_id] = mat
	return _infantry_mats[owner_id]


static func _helmet_cover_mesh() -> SphereMesh:
	if _helmet_mesh == null:
		_helmet_mesh = SphereMesh.new()
		_helmet_mesh.radius = 0.155
		_helmet_mesh.height = 0.24
		_helmet_mesh.radial_segments = 10
		_helmet_mesh.rings = 5
	return _helmet_mesh


static func _saturated_team(owner_id: int) -> Color:
	if owner_id == 0:
		return Color(0.14, 0.46, 0.96)
	if owner_id == 1:
		return Color(0.88, 0.17, 0.14)
	var c := WorldSpace.player_color(owner_id)
	return Color.from_hsv(c.h, clampf(c.s * 1.15, 0.0, 1.0), clampf(c.v * 0.95, 0.0, 1.0))


static func _find_head_bone(skel: Skeleton3D) -> String:
	for name_try: String in ["Head", "head", "neck"]:
		if skel.find_bone(name_try) >= 0:
			return name_try
	return ""


static func _ancestor_scale(node: Node3D, stop_at: Node3D) -> float:
	var total := 1.0
	var cur: Node = node
	while cur != null and cur != stop_at:
		if cur is Node3D:
			total *= (cur as Node3D).scale.x
		cur = cur.get_parent()
	return total


static func _rect_strip(st: SurfaceTool, x0: float, z0: float, x1: float, z1: float) -> void:
	_quad(st, Vector3(x0, 0, z0), Vector3(x1, 0, z0), Vector3(x1, 0, z1), Vector3(x0, 0, z1))


static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	for v: Vector3 in [a, b, c, a, c, d]:
		st.add_vertex(v)
