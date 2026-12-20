## Verifies realistic infantry hero heads (MakeHuman CC0 + Grab3D 800k-tri Cycles bake):
## LOD0/LOD1 triangle budgets, facial blend-shape variants, SSS skin & normal shaders,
## faded visibility-range LOD transitions, and per-soldier variation within a single squad.
extends TestCase

const MIN_HEAD_TRIS := 6000
const MAX_HEAD_TRIS := 10000
const MAX_LOD0_TRIS := 25000
const MAX_LOD1_TRIS := 4000
const MIN_FACE_VARIANTS := 4


func test_infantry_heads_meet_lod_budgets_and_have_facial_variants() -> void:
	ModelLibrary.clear_cache()
	var manifest := ModelLibrary.manifest()
	for role: String in ["soldier_us", "soldier_ru"]:
		var entry: Dictionary = manifest.get(role, {})
		var hq_packed := load(str(entry.get("path", ""))) as PackedScene
		var lod1_packed := load(str(entry.get("lod1", ""))) as PackedScene
		check(hq_packed != null, "%s HQ PackedScene should load" % role)
		check(lod1_packed != null, "%s LOD1 PackedScene should load" % role)
		if hq_packed == null or lod1_packed == null:
			continue

		var hq := hq_packed.instantiate()
		var lod1 := lod1_packed.instantiate()
		var head_tris := 0
		var total_tris := 0
		var head_mi: MeshInstance3D = null
		var eyes_mi: MeshInstance3D = null
		var brows_mi: MeshInstance3D = null
		for n: Node in hq.find_children("*", "MeshInstance3D", true, false):
			var mi := n as MeshInstance3D
			if mi == null or mi.mesh == null:
				continue
			var t := _mesh_tris(mi.mesh)
			total_tris += t
			if mi.name.ends_with("_Head"):
				head_mi = mi
				head_tris += t
			elif mi.name.ends_with("_Eyes"):
				eyes_mi = mi
				head_tris += t
			elif mi.name.ends_with("_Eyebrows"):
				brows_mi = mi
				head_tris += t

		var lod1_tris := 0
		for n: Node in lod1.find_children("*", "MeshInstance3D", true, false):
			var mi := n as MeshInstance3D
			if mi != null and mi.mesh != null:
				lod1_tris += _mesh_tris(mi.mesh)

		check(head_mi != null, "%s should include dedicated *_Head mesh" % role)
		check(eyes_mi != null, "%s should include dedicated *_Eyes mesh" % role)
		check(brows_mi != null, "%s should include dedicated *_Eyebrows mesh" % role)
		check(
			head_tris >= MIN_HEAD_TRIS and head_tris <= MAX_HEAD_TRIS,
			(
				"%s head+eyes+brows tris %d should be in [%d, %d]"
				% [role, head_tris, MIN_HEAD_TRIS, MAX_HEAD_TRIS]
			)
		)
		check(
			total_tris <= MAX_LOD0_TRIS,
			"%s whole soldier LOD0 tris %d should be <= %d" % [role, total_tris, MAX_LOD0_TRIS]
		)
		check(
			lod1_tris > 1000 and lod1_tris <= MAX_LOD1_TRIS,
			"%s LOD1 tris %d should be in (1000, %d]" % [role, lod1_tris, MAX_LOD1_TRIS]
		)
		if head_mi != null:
			check(
				head_mi.get_blend_shape_count() >= MIN_FACE_VARIANTS,
				(
					"%s head should provide >= %d facial morph variants, got %d"
					% [role, MIN_FACE_VARIANTS, head_mi.get_blend_shape_count()]
				)
			)
		if eyes_mi != null:
			check(
				eyes_mi.get_blend_shape_count() >= MIN_FACE_VARIANTS,
				"%s eyes should match facial morph variants" % role
			)
		hq.free()
		lod1.free()
	ModelLibrary.clear_cache()


func test_infantry_skin_shader_has_sss_normals_and_faded_lod() -> void:
	ModelLibrary.clear_cache()
	var sim := SimHelpers.new_match(7, [false, false])
	for pair: Array in [[0, "usa"], [1, "russia"]]:
		var owner := int(pair[0])
		var fac := str(pair[1])
		var squad := sim.spawn_unit("rifleman", owner, Vector2i(20 + owner * 4, 20))
		var view := EntityView.new()
		view.setup(squad, null, fac)

		var soldier0 := view.model.get_node_or_null("Soldier_0") as Node3D
		check(soldier0 != null, "%s squad should build Soldier_0" % fac)
		if soldier0 != null:
			var head := _find_mesh_suffix(soldier0, "_Head")
			var eyes := _find_mesh_suffix(soldier0, "_Eyes")
			var body := _find_mesh_suffix(soldier0, "_Body")
			var lod1 := soldier0.find_child("LOD1", true, false) as MeshInstance3D
			check(
				head != null and eyes != null and body != null and lod1 != null,
				"%s Soldier_0 should have Head, Eyes, Body, and LOD1 meshes" % fac
			)

			if head != null:
				var skin_mat := head.get_surface_override_material(0) as ShaderMaterial
				check(
					skin_mat != null and skin_mat.shader != null,
					"%s head should use custom SSS skin ShaderMaterial" % fac
				)
				if skin_mat != null and skin_mat.shader != null:
					var code := skin_mat.shader.code
					check(
						code.contains("sss_mode_skin"),
						"%s skin shader must enable sss_mode_skin" % fac
					)
					check(
						code.contains("SSS_STRENGTH"),
						"%s skin shader must output SSS_STRENGTH" % fac
					)
					var alb := skin_mat.get_shader_parameter("albedo_tex") as Texture2D
					var nrm := skin_mat.get_shader_parameter("normal_tex") as Texture2D
					var orm := skin_mat.get_shader_parameter("orm_mask_tex") as Texture2D
					var pore := skin_mat.get_shader_parameter("pore_normal_tex") as Texture2D
					check(
						alb != null and alb.get_width() >= 2048,
						"%s face albedo must be 2K (>= 2048px)" % fac
					)
					check(
						nrm != null and nrm.get_width() >= 2048,
						"%s face normal map must be 2K (>= 2048px)" % fac
					)
					check(
						orm != null and orm.get_width() >= 2048,
						"%s face ORM/stubble/AO mask must be 2K" % fac
					)
					check(
						pore != null and pore.get_width() >= 512,
						"%s skin pore micro-normal must be bound" % fac
					)
				check(
					head.visibility_range_end > 0.0 and head.visibility_range_end <= 24.0,
					(
						"%s hero head should stay within close/tactical band (got %.1f)"
						% [fac, head.visibility_range_end]
					)
				)
				check(
					(
						head.visibility_range_fade_mode
						== GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
					),
					"%s hero head should use smooth visibility range fade" % fac
				)

			if eyes != null:
				var eye_mat := eyes.get_surface_override_material(0) as ShaderMaterial
				check(eye_mat != null, "%s eyes should use custom eye ShaderMaterial" % fac)
				if eye_mat != null:
					check(
						float(eye_mat.get_shader_parameter("clearcoat_amount")) >= 0.9,
						"%s eye shader should enable wet clearcoat highlight" % fac
					)
				check(
					eyes.visibility_range_end <= 16.0,
					(
						"%s eyes should hide beyond close band (got %.1f)"
						% [fac, eyes.visibility_range_end]
					)
				)

			if body != null:
				var gear_mat := body.get_surface_override_material(0) as ShaderMaterial
				check(gear_mat != null, "%s body should use woven gear ShaderMaterial" % fac)
				if gear_mat != null:
					check(
						(
							gear_mat.get_shader_parameter("normal_tex") != null
							and gear_mat.get_shader_parameter("weave_normal_tex") != null
						),
						(
							"%s gear shader should bind baked normal and fabric weave micro-normal"
							% fac
						)
					)

			if lod1 != null:
				check(
					lod1.visibility_range_begin >= 18.0 and lod1.visibility_range_begin <= 22.0,
					(
						"%s LOD1 should engage around 19 m (got %.1f)"
						% [fac, lod1.visibility_range_begin]
					)
				)
				check(
					(
						lod1.visibility_range_fade_mode
						== GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
					),
					"%s LOD1 should use smooth visibility range fade" % fac
				)
				check(
					lod1.get_surface_override_material(0) == null,
					"%s LOD1 should use its own baked 1K atlas, not LOD0 gear override" % fac
				)
		view.free()
	ModelLibrary.clear_cache()


func test_infantry_squad_produces_varied_faces_and_skin_within_one_squad() -> void:
	ModelLibrary.clear_cache()
	var sim := SimHelpers.new_match(7, [false, false])
	for pair: Array in [[0, "usa"], [1, "russia"]]:
		var owner := int(pair[0])
		var fac := str(pair[1])
		var squad := sim.spawn_unit("rifleman", owner, Vector2i(22 + owner * 4, 24))
		var view := EntityView.new()
		view.setup(squad, null, fac)

		var shape_sigs: Dictionary[String, bool] = {}
		var skin_sigs: Dictionary[String, bool] = {}
		var mat_ids: Dictionary[int, bool] = {}
		for i: int in 6:
			var soldier := view.model.get_node_or_null("Soldier_%d" % i) as Node3D
			var head := _find_mesh_suffix(soldier, "_Head") if soldier != null else null
			check(head != null, "%s Soldier_%d should have Head mesh" % [fac, i])
			if head == null:
				continue
			var mat := head.get_surface_override_material(0)
			if mat != null:
				mat_ids[mat.get_instance_id()] = true
			var parts: Array[String] = []
			for b: int in head.get_blend_shape_count():
				parts.append("%.2f" % head.get_blend_shape_value(b))
			shape_sigs[",".join(parts)] = true
			var sv: Variant = head.get_instance_shader_parameter("skin_variation")
			var wv: Variant = head.get_instance_shader_parameter("weather_variation")
			skin_sigs["%s|%s" % [str(sv), str(wv)]] = true

		check(
			shape_sigs.size() >= 5,
			(
				"%s 6-soldier squad should show distinct facial shapes (>=5, got %d)"
				% [fac, shape_sigs.size()]
			)
		)
		check(
			skin_sigs.size() >= 5,
			(
				"%s 6-soldier squad should show distinct skin/stubble/dirt params (>=5, got %d)"
				% [fac, skin_sigs.size()]
			)
		)
		check(
			mat_ids.size() == 1,
			(
				"%s squad should share 1 skin ShaderMaterial via instance uniforms, got %d"
				% [fac, mat_ids.size()]
			)
		)
		view.free()
	ModelLibrary.clear_cache()


func _find_mesh_suffix(root_node: Node, suffix: String) -> MeshInstance3D:
	for n: Node in root_node.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi != null and mi.name.ends_with(suffix):
			return mi
	return null


func _mesh_tris(mesh: Mesh) -> int:
	var am := mesh as ArrayMesh
	if am == null:
		return 0
	var total := 0
	for s: int in am.get_surface_count():
		var il := am.surface_get_array_index_len(s)
		var cnt := il if il > 0 else am.surface_get_array_len(s)
		total += int(floor(float(cnt) / 3.0))
	return total
