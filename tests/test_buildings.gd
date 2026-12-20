## Verifies priority buildings meet Game Bible LOD0/LOD1 budgets, footprint fill <= 85%,
## CC0 industrial PBR materials + baked COLOR_0, thin Presentation-driven team trim,
## and powered/unpowered/producing 3D status hooks readable from 40 m.
extends TestCase

const UPGRADED_BUILDINGS: Array[String] = [
	"construction_yard",
	"power_plant",
	"refinery",
	"barracks",
	"war_factory",
	"bunker",
	"sam_site",
	"radar",
	"airfield",
	"helipad",
	"tech_center",
]
const MAX_LOD0_TRIS := 30000
const MIN_LOD1_RATIO := 0.35
const MAX_LOD1_RATIO := 0.55
const MAX_FOOTPRINT_FILL := 0.85


func test_priority_buildings_meet_lod_budget_and_footprint_fill() -> void:
	ModelLibrary.clear_cache()
	var manifest := ModelLibrary.manifest()
	for def_id: String in UPGRADED_BUILDINGS:
		var def := Rules.get_def(def_id)
		check(def != null, "Rules def should exist for %s" % def_id)
		var role: String = ModelLibrary.ROLE_BY_DEF.get(def_id, def_id)
		var entry: Dictionary = manifest.get(role, {})
		check(
			BuildingMaterials.uses_building_pbr(entry),
			"%s manifest entry should enable building_pbr" % def_id
		)
		var hq_path := str(entry.get("path", ""))
		var lod1_path := str(entry.get("lod1", ""))
		check(ResourceLoader.exists(hq_path), "%s HQ GLB should exist: %s" % [def_id, hq_path])
		check(
			ResourceLoader.exists(lod1_path), "%s LOD1 GLB should exist: %s" % [def_id, lod1_path]
		)
		var hq_tris := _scene_triangles(hq_path)
		var lod1_tris := _scene_triangles(lod1_path)
		check(
			hq_tris >= 1000 and hq_tris <= MAX_LOD0_TRIS,
			"%s LOD0 tris %d must be in [1000, %d]" % [def_id, hq_tris, MAX_LOD0_TRIS]
		)
		var ratio := float(lod1_tris) / maxf(float(hq_tris), 1.0)
		check(
			ratio >= MIN_LOD1_RATIO and ratio <= MAX_LOD1_RATIO,
			(
				"%s LOD1 ratio %.2f (%d/%d) must be in [%.2f, %.2f]"
				% [def_id, ratio, lod1_tris, hq_tris, MIN_LOD1_RATIO, MAX_LOD1_RATIO]
			)
		)

		var model := ModelLibrary.build(def, "usa")
		var lod1 := model.find_child("LOD1", true, false) as Node3D
		check(lod1 != null, "%s should attach LOD1 child node" % def_id)
		var fade_ok := _check_lod_fade(model, lod1)
		check(fade_ok, "%s LOD0 and LOD1 should use VISIBILITY_RANGE_FADE_SELF" % def_id)

		var box := _measure_lod0_aabb(model)
		var fp_span := Vector2(def.footprint) * WorldSpace.CELL_SIZE
		var fill_x := box.size.x / maxf(fp_span.x, 0.01)
		var fill_z := box.size.z / maxf(fp_span.y, 0.01)
		check(
			fill_x <= MAX_FOOTPRINT_FILL + 0.015 and fill_z <= MAX_FOOTPRINT_FILL + 0.015,
			(
				"%s XZ fill (%.3f, %.3f) must be <= %.2f of footprint"
				% [def_id, fill_x, fill_z, MAX_FOOTPRINT_FILL]
			)
		)
		var pbr_info := _inspect_pbr_and_colors(model)
		check(
			int(pbr_info["shader_surfaces"]) >= 3,
			"%s should bind BuildingMaterials PBR shader on architectural surfaces" % def_id
		)
		check(
			bool(pbr_info["has_color0"]),
			"%s meshes should carry Blender-baked COLOR_0 AO/wear/height" % def_id
		)
		model.free()
	ModelLibrary.clear_cache()


func test_building_team_trim_is_thin_and_driven_by_presentation() -> void:
	ModelLibrary.clear_cache()
	var pres: GDScript = (
		load("res://scripts/gameplay/presentation.gd") as GDScript
		if ResourceLoader.exists("res://scripts/gameplay/presentation.gd")
		else null
	)
	var tv: GDScript = (
		load("res://scripts/gameplay/team_visuals.gd") as GDScript
		if ResourceLoader.exists("res://scripts/gameplay/team_visuals.gd")
		else null
	)
	if pres != null:
		pres.call("reset")
	var sim := SimHelpers.new_match(7, [false, false])
	for def_id: String in ["power_plant", "war_factory", "refinery"]:
		var e0 := sim.spawn_building(def_id, 0, Vector2i(20, 20))
		var e1 := sim.spawn_building(def_id, 1, Vector2i(26, 20))
		var v0 := EntityView.new()
		var v1 := EntityView.new()
		v0.setup(e0, null, "usa")
		v1.setup(e1, null, "russia")
		var trims0 := _find_building_shaders(v0.model, true)
		var trims1 := _find_building_shaders(v1.model, true)
		var arch0 := _find_building_shaders(v0.model, false)
		check(not trims0.is_empty() and not trims1.is_empty(), "%s needs Team_Trim shader" % def_id)
		check(
			arch0.size() > trims0.size(),
			(
				"%s should keep most surfaces untinted concrete/steel (arch=%d, trim=%d)"
				% [def_id, arch0.size(), trims0.size()]
			)
		)
		if not trims0.is_empty() and not trims1.is_empty():
			var c0: Color = trims0[0].get_shader_parameter("team_color")
			var c1: Color = trims1[0].get_shader_parameter("team_color")
			check(c0 != c1, "%s team 0 and team 1 trim colors must differ" % def_id)
			check(c0.b > c0.r and c1.r > c1.b, "%s trim should be blue (US) / red (RU)" % def_id)
			if pres != null:
				pres.call("update_from_zoom", 14.0)
				if tv != null:
					tv.call("sync_presentation")
				else:
					BuildingMaterials.sync_presentation()
				var close_t := float(trims0[0].get_shader_parameter("team_blend_t"))
				pres.call("update_from_zoom", 40.0)
				if tv != null:
					tv.call("sync_presentation")
				else:
					BuildingMaterials.sync_presentation()
				var strat_t := float(trims0[0].get_shader_parameter("team_blend_t"))
				check(is_equal_approx(close_t, 0.0), "%s close trim blend_t == 0" % def_id)
				check(strat_t >= 0.85, "%s strategic trim blend_t >= 0.85" % def_id)
		v0.free()
		v1.free()
	if pres != null:
		pres.call("reset")
	ModelLibrary.clear_cache()


func test_building_status_hooks_drive_power_and_production_visuals() -> void:
	ModelLibrary.clear_cache()
	var sim := SimHelpers.new_match(7, [false, false])
	for e: Entity in sim.entities.values():
		if e.def.id != "oil_derrick":
			e.dead = true
	sim.step()
	var cy := sim.spawn_building("construction_yard", 0, Vector2i(16, 16))
	var pp := sim.spawn_building("power_plant", 0, Vector2i(20, 16))
	var ref := sim.spawn_building("refinery", 0, Vector2i(24, 16))
	var bar := sim.spawn_building("barracks", 0, Vector2i(16, 20))
	var wf := sim.spawn_building("war_factory", 0, Vector2i(20, 20))
	var rad := sim.spawn_building("radar", 0, Vector2i(24, 20))
	SimEconomy.refresh_owned(sim)

	var views: Dictionary[String, EntityView] = {}
	for pair: Array in [
		["construction_yard", cy],
		["power_plant", pp],
		["refinery", ref],
		["barracks", bar],
		["war_factory", wf],
		["radar", rad],
	]:
		var ev := EntityView.new()
		ev.setup(pair[1] as Entity, null, "usa")
		views[str(pair[0])] = ev

	var wf_v := views["war_factory"]
	var cy_v := views["construction_yard"]
	var pp_v := views["power_plant"]
	var ref_v := views["refinery"]
	var rad_v := views["radar"]
	var bar_v := views["barracks"]

	var wf_door_l := wf_v.model.find_child("Door_L", true, false) as Node3D
	var wf_door_base_x := wf_door_l.position.x if wf_door_l != null else 0.0
	var pp_fan := pp_v.model.find_child("Fan_0", true, false) as Node3D
	var rad_dish := rad_v.model.find_child("RadarDish", true, false) as Node3D
	var ref_flame := ref_v.model.find_child("FlareFlame", true, false) as Node3D
	check(wf_door_l != null, "war_factory should expose animated Door_L")
	check(pp_fan != null, "power_plant should expose spinning Fan_0")
	check(rad_dish != null, "radar should expose spinning RadarDish")
	check(ref_flame != null, "refinery should expose FlareFlame")

	for v: EntityView in views.values():
		v.set_powered(true)
		v.set_producing(true)
	for _step: int in 12:
		for v: EntityView in views.values():
			v.building_animator().update(0.1)

	check(
		wf_v.building_animator().door_open_amount() > 0.8 and wf_door_l.position.x < wf_door_base_x,
		"war_factory sliding doors should open when producing"
	)
	check(
		bar_v.building_animator().door_open_amount() > 0.8,
		"barracks muster bay doors should open when producing"
	)
	check(
		absf(cy_v.building_animator().crane_offset()) > 0.1,
		"construction_yard crane bridge should traverse when producing"
	)
	check(absf(pp_fan.rotation.y) > 1.0, "power_plant cooling fan should spin when powered")
	check(absf(rad_dish.rotation.y) > 0.5, "radar dish should spin when powered")
	check(ref_flame.visible, "refinery flare flame should burn when powered")
	check(
		_count_lit_surfaces(wf_v.model) >= 2,
		"powered producing war_factory should have active emissive light surfaces"
	)

	for v: EntityView in views.values():
		v.set_powered(false)
		v.set_producing(false)
	for _step: int in 15:
		for v: EntityView in views.values():
			v.building_animator().update(0.1)

	check_eq(
		_count_lit_surfaces(wf_v.model), 0, "unpowered war_factory lights must go completely dark"
	)
	check_eq(
		_count_lit_surfaces(pp_v.model), 0, "unpowered power_plant lights must go completely dark"
	)
	check(not ref_flame.visible, "unpowered refinery flare flame must extinguish")
	check(
		wf_v.building_animator().door_open_amount() < 0.05,
		"unpowered idle war_factory doors must close"
	)
	var fan_before := pp_fan.rotation.y
	var dish_before := rad_dish.rotation.y
	pp_v.building_animator().update(0.25)
	rad_v.building_animator().update(0.25)
	check(
		is_equal_approx(pp_fan.rotation.y, fan_before),
		"unpowered power_plant fan must stop spinning"
	)
	check(
		is_equal_approx(rad_dish.rotation.y, dish_before), "unpowered radar dish must stop spinning"
	)

	for v: EntityView in views.values():
		v.free()
	ModelLibrary.clear_cache()


func _scene_triangles(path: String) -> int:
	var packed := load(path) as PackedScene
	if packed == null:
		return 0
	var inst := packed.instantiate()
	var total := 0
	for child: Node in inst.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		for s: int in mi.mesh.get_surface_count():
			var arrays := mi.mesh.surface_get_arrays(s)
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			if not indices.is_empty():
				total += Fx.div(indices.size(), 3)
			else:
				var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
				total += Fx.div(verts.size(), 3)
	inst.free()
	return total


func _check_lod_fade(model: Node3D, lod1: Node3D) -> bool:
	if lod1 == null:
		return false
	var saw_lod0 := false
	var saw_lod1 := false
	for child: Node in model.find_children("*", "GeometryInstance3D", true, false):
		var gi := child as GeometryInstance3D
		if gi == null:
			continue
		if gi.visibility_range_fade_mode != GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF:
			return false
		if _is_descendant(gi, lod1):
			saw_lod1 = true
			if gi.visibility_range_begin <= 0.0:
				return false
		else:
			saw_lod0 = true
			if gi.visibility_range_end <= 0.0:
				return false
	return saw_lod0 and saw_lod1


func _measure_lod0_aabb(root_node: Node3D) -> AABB:
	var lod1 := root_node.find_child("LOD1", true, false)
	var has_box := false
	var out := AABB()
	var stack: Array = [[root_node, Transform3D.IDENTITY]]
	while not stack.is_empty():
		var pair: Array = stack.pop_back()
		var node := pair[0] as Node
		if node == lod1:
			continue
		var xf: Transform3D = pair[1]
		if node is Node3D:
			xf = xf * (node as Node3D).transform
		if node is MeshInstance3D:
			var mi := node as MeshInstance3D
			if mi.mesh != null:
				var lb := mi.mesh.get_aabb()
				var wb := AABB(xf * lb.get_endpoint(0), Vector3.ZERO)
				for i: int in range(1, 8):
					wb = wb.expand(xf * lb.get_endpoint(i))
				out = wb if not has_box else out.merge(wb)
				has_box = true
		for ch: Node in node.get_children():
			stack.append([ch, xf])
	return out


func _inspect_pbr_and_colors(root_node: Node3D) -> Dictionary:
	var shader_surfaces := 0
	var has_color0 := false
	for child: Node in root_node.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		for s: int in mi.mesh.get_surface_count():
			var arrays := mi.mesh.surface_get_arrays(s)
			var cols: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
			if not cols.is_empty():
				has_color0 = true
			var sm := mi.get_surface_override_material(s) as ShaderMaterial
			if sm != null and sm.shader != null:
				if sm.get_shader_parameter("albedo_tex") != null:
					shader_surfaces += 1
	return {"shader_surfaces": shader_surfaces, "has_color0": has_color0}


func _find_building_shaders(root_node: Node3D, trim_only: bool) -> Array[ShaderMaterial]:
	var out: Array[ShaderMaterial] = []
	var seen: Dictionary[int, bool] = {}
	for child: Node in root_node.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		for s: int in mi.mesh.get_surface_count():
			var sm := mi.get_surface_override_material(s) as ShaderMaterial
			if sm == null or seen.has(sm.get_instance_id()):
				continue
			var raw_mode: Variant = sm.get_shader_parameter("team_trim_mode")
			var is_trim := raw_mode != null and float(raw_mode) > 0.5
			if is_trim == trim_only:
				seen[sm.get_instance_id()] = true
				out.append(sm)
	return out


func _count_lit_surfaces(root_node: Node3D) -> int:
	var lit := 0
	for child: Node in root_node.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		for s: int in mi.mesh.get_surface_count():
			var mat := mi.get_surface_override_material(s) as StandardMaterial3D
			if mat != null and mat.emission_enabled:
				lit += 1
	return lit


static func _is_descendant(node: Node, ancestor: Node) -> bool:
	var cur := node
	while cur != null:
		if cur == ancestor:
			return true
		cur = cur.get_parent()
	return false
