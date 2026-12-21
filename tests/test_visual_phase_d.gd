## Verifies Phase D production asset hold-up across the zoom range (Section 5):
## distinct 40 m building silhouettes, outward-facing Pantsir-S1 HQ/LOD1 normals,
## zero temperate conifers on road/bridge-approach cells, zero civilian pickups in live maps,
## building yellow/trim/emissive caps, dielectric armor PBR, 3D texture mipmaps, and infantry
## LOD1 shadow proxy scaling.
extends TestCase

const MAX_BUILDING_YELLOW_RATIO := 0.045
const MAX_BUILDING_TRIM_RATIO := 0.040
const MAX_BUILDING_EMIT_RATIO := 0.020


func test_building_function_silhouettes_exist_with_distinct_feature_nodes() -> void:
	ModelLibrary.clear_cache()
	var required_features: Dictionary = {
		"construction_yard": ["CraneBridge", "RadarDish"],
		"power_plant": ["ExhaustStacks", "Fan_0"],
		"refinery": ["DistillationColumn", "StorageTanks", "FlareFlame"],
		"barracks": ["WaterTower", "MusterCanopy", "CommsMast"],
		"war_factory": ["FoundryStacks", "HangarShell", "CraneBridge"],
		"bunker": ["Turret", "Gun"],
		"sam_site": ["RadarDish", "Turret", "Gun"],
		"radar": ["RadarDish", "RadarPedestal"],
		"airfield": ["AtcTower", "HasShelter", "RadarDish"],
		"helipad": ["FarpShack"],
		"tech_center": ["SatcomRadome", "RadarDish"],
	}
	var manifest := ModelLibrary.manifest()
	for role: String in required_features:
		var entry: Dictionary = manifest.get(role, {})
		var path := str(entry.get("path", ""))
		var packed := load(path) as PackedScene
		check(packed != null, "%s HQ scene must load (%s)" % [role, path])
		if packed == null:
			continue
		var inst := packed.instantiate()
		var mesh_names: Dictionary[String, bool] = {}
		for node: Node in inst.find_children("*", "MeshInstance3D", true, false):
			mesh_names[node.name] = true
		var expected: Array = required_features[role]
		for feat: Variant in expected:
			var fname := str(feat)
			check(
				mesh_names.has(fname),
				"%s must expose distinct 40 m silhouette mesh node '%s'" % [role, fname]
			)
		inst.free()
	ModelLibrary.clear_cache()


func test_pantsir_normals_face_outward_in_hq_and_lod1() -> void:
	ModelLibrary.clear_cache()
	var entry: Dictionary = ModelLibrary.manifest().get("aa_vehicle", {})
	var paths: Array[String] = [str(entry.get("path", "")), str(entry.get("lod1", ""))]
	for idx: int in paths.size():
		var label := "HQ" if idx == 0 else "LOD1"
		var packed := load(paths[idx]) as PackedScene
		check(packed != null, "Pantsir %s must load (%s)" % [label, paths[idx]])
		if packed == null:
			continue
		var inst := packed.instantiate() as Node3D
		var tris: Array[Array] = []
		_collect_world_tris(inst, Transform3D.IDENTITY, tris)
		check(tris.size() > 1000, "Pantsir %s should contain visible triangles" % label)
		var min_v := Vector3(1e9, 1e9, 1e9)
		var max_v := Vector3(-1e9, -1e9, -1e9)
		for t: Array in tris:
			for k: int in 3:
				var p: Vector3 = t[k]
				min_v = min_v.min(p)
				max_v = max_v.max(p)
		var center := (min_v + max_v) * 0.5
		var size := max_v - min_v
		var span := maxf(size.x, maxf(size.y, size.z))
		var views: Array[Array] = [
			["top", Vector3(0.0, -1.0, 0.0), Vector3(1.0, 0.0, 0.0)],
			["left", Vector3(1.0, 0.0, 0.0), Vector3(0.0, 1.0, 0.0)],
			["right", Vector3(-1.0, 0.0, 0.0), Vector3(0.0, 1.0, 0.0)],
			["front", Vector3(0.0, 0.0, -1.0), Vector3(0.0, 1.0, 0.0)],
			["rear", Vector3(0.0, 0.0, 1.0), Vector3(0.0, 1.0, 0.0)],
		]
		var total_hits := 0
		var front_hits := 0
		for vspec: Array in views:
			var d: Vector3 = vspec[1]
			var up_ref: Vector3 = vspec[2]
			var t1 := d.cross(up_ref).normalized()
			var t2 := d.cross(t1).normalized()
			for iu: int in range(-4, 5):
				for iv: int in range(-4, 5):
					var orig := (
						center
						- d * (span * 1.4)
						+ t1 * (float(iu) * span * 0.09)
						+ t2 * (float(iv) * span * 0.09)
					)
					var hit := _first_ray_hit(orig, d, tris)
					if bool(hit["hit"]):
						total_hits += 1
						if bool(hit["front"]):
							front_hits += 1
		check(total_hits >= 50, "Pantsir %s should register exterior ray hits" % label)
		var ratio := float(front_hits) / float(maxi(total_hits, 1))
		check(
			ratio >= 0.94,
			(
				"Pantsir %s exterior faces must be front-facing (got %.1f%% of %d hits)"
				% [label, ratio * 100.0, total_hits]
			)
		)
		inst.free()
	ModelLibrary.clear_cache()


func _first_ray_hit(orig: Vector3, dir: Vector3, tris: Array[Array]) -> Dictionary:
	var best_t := 1e9
	var best_front := false
	for t: Array in tris:
		var hit_v: Variant = Geometry3D.ray_intersects_triangle(orig, dir, t[0], t[1], t[2])
		if hit_v == null:
			continue
		var dist := (hit_v as Vector3 - orig).dot(dir)
		if dist > 0.0 and dist < best_t:
			best_t = dist
			# WHY: Godot front faces use clockwise winding, so (v2 - v0) x (v1 - v0) faces outward.
			var wn := ((t[2] as Vector3) - (t[0] as Vector3)).cross(
				(t[1] as Vector3) - (t[0] as Vector3)
			)
			best_front = wn.dot(dir) < 0.0
	return {"hit": best_t < 1e8, "front": best_front}


func test_no_conifer_on_road_or_bridge_approach_cells() -> void:
	ModelLibrary.clear_cache()
	var maps: Array[MapData] = [
		MapLoader.load_file(MapLoader.path_for("crossroads"), 4201),
		MapData.generate(7),
	]
	for map: MapData in maps:
		var tv := TerrainView.new()
		tree.root.add_child(tv)
		tv.build(map, "temperate")
		var bad_count := 0
		var conifer_count := 0
		for node: Node in tv.find_children("*", "MultiMeshInstance3D", true, false):
			var mmi := node as MultiMeshInstance3D
			if mmi == null or mmi.multimesh == null:
				continue
			if not (mmi.name.begins_with("Conifers_") or mmi.name.begins_with("Prop_Conifers")):
				continue
			for i: int in mmi.multimesh.instance_count:
				conifer_count += 1
				var pos := mmi.multimesh.get_instance_transform(i).origin
				var cell := WorldSpace.to_cell(pos)
				if (
					map.is_bridge(cell)
					or map.surface_at(cell) != MapData.Surface.NATURAL
					or BridgeView.approach_dirt_weight(map, cell) > 0.01
				):
					bad_count += 1
		check(conifer_count > 20, "temperate map %s should populate conifers" % map.map_id)
		check_eq(
			bad_count,
			0,
			"%s must place zero conifers on roads or bridge-approach cells" % map.map_id
		)
		tv.queue_free()
		await tree.process_frame
	ModelLibrary.clear_cache()


func test_no_civilian_pickup_spawns_in_live_maps() -> void:
	ModelLibrary.clear_cache()
	var maps: Array[MapData] = [
		MapLoader.load_file(MapLoader.path_for("crossroads"), 4201),
		MapData.generate(7),
	]
	for map: MapData in maps:
		for biome: String in ["desert", "temperate"]:
			var props := MapProps.new()
			tree.root.add_child(props)
			props.build(map, biome)
			var car_nodes := props.find_children("Prop_Cars*", "MultiMeshInstance3D", true, false)
			check(
				car_nodes.is_empty(),
				"%s (%s) must not spawn Prop_Cars* civilian pickups" % [map.map_id, biome]
			)
			check_eq(
				int(props.counts.get("cars", 0)),
				0,
				"%s (%s) civilian car prop count must be 0" % [map.map_id, biome]
			)
			check(
				int(props.counts.get("supply_drums", 0)) > 0,
				"%s (%s) should spawn military fuel drum clusters" % [map.map_id, biome]
			)
			check(
				int(props.counts.get("supply_crates", 0)) > 0,
				"%s (%s) should spawn military supply crate stacks" % [map.map_id, biome]
			)
			check(
				int(props.counts.get("barriers", 0)) > 0,
				"%s (%s) should spawn concrete checkpoint barriers" % [map.map_id, biome]
			)
			props.queue_free()
			await tree.process_frame
	ModelLibrary.clear_cache()


func test_building_emissive_trim_yellow_caps_pbr_mips_and_infantry_shadow_proxy() -> void:
	ModelLibrary.clear_cache()
	var roles: Array[String] = [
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
		"repair_depot",
	]
	var manifest := ModelLibrary.manifest()
	for role: String in roles:
		var packed := (
			load(str((manifest.get(role, {}) as Dictionary).get("path", ""))) as PackedScene
		)
		if packed == null:
			continue
		var inst := packed.instantiate()
		var stats := {"total": 0.0, "yellow": 0.0, "trim": 0.0, "emit": 0.0}
		_measure_material_areas(inst, stats)
		var tot := maxf(float(stats["total"]), 0.001)
		var y_ratio := float(stats["yellow"]) / tot
		var t_ratio := float(stats["trim"]) / tot
		var e_ratio := float(stats["emit"]) / tot
		check(
			y_ratio <= MAX_BUILDING_YELLOW_RATIO,
			"%s yellow ratio %.3f must stay <= %.3f" % [role, y_ratio, MAX_BUILDING_YELLOW_RATIO]
		)
		check(
			t_ratio <= MAX_BUILDING_TRIM_RATIO,
			"%s trim ratio %.3f must stay <= %.3f" % [role, t_ratio, MAX_BUILDING_TRIM_RATIO]
		)
		check(
			e_ratio <= MAX_BUILDING_EMIT_RATIO,
			"%s emissive ratio %.3f must stay <= %.3f" % [role, e_ratio, MAX_BUILDING_EMIT_RATIO]
		)
		inst.free()

	var recipes := VehicleLod1Materials.pbr_recipes()
	for slot: String in ["Paint_Tan", "Paint_Olive", "Paint_Green", "Rubber"]:
		var spec: Dictionary = recipes[slot]
		check_eq(float(spec["metallic_base"]), 0.0, "%s must be dielectric (metallic=0)" % slot)
		check_eq(
			float(spec["metallic_tex_weight"]), 0.0, "%s must ignore bare-metal metallic tex" % slot
		)

	var mip_paths: Array[String] = [
		"res://assets/textures/terrain/sand_albedo.jpg",
		"res://assets/textures/terrain/temperate_grass_albedo.jpg",
		"res://assets/textures/materials/armor_weathered_2k_albedo.jpg",
		"res://assets/textures/materials/dark_steel_1k_albedo.jpg",
		"res://assets/textures/materials/canvas_1k_arm.jpg",
	]
	for tpath: String in mip_paths:
		var tex := load(tpath) as Texture2D
		check(tex != null and tex.get_image().has_mipmaps(), "%s must carry mipmaps" % tpath)

	GraphicsSettings.reset_defaults()
	var sim := SimHelpers.new_match(7, [false, false])
	var squad := sim.spawn_unit("rifleman", 0, Vector2i(20, 20))
	var view := EntityView.new()
	view.setup(squad, null, "usa")
	var soldier0 := view.model.get_node_or_null("Soldier_0") as Node3D
	var proxy := soldier0.get_node_or_null("LOD1ShadowProxy") as MeshInstance3D
	check(proxy != null, "infantry Soldier_0 should attach cheap LOD1ShadowProxy")
	if proxy != null:
		check_eq(
			proxy.cast_shadow,
			GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY,
			"infantry LOD1ShadowProxy must cast shadows only"
		)
		check(proxy.visible, "infantry LOD1ShadowProxy must be enabled on High preset")
		GraphicsSettings.set_preset(GraphicsSettings.LOW, false)
		GraphicsSettings.apply_lod_bias(view)
		check(not proxy.visible, "infantry LOD1ShadowProxy must disable on Low preset")
		GraphicsSettings.set_preset(GraphicsSettings.HIGH, false)
		GraphicsSettings.apply_lod_bias(view)
		check(proxy.visible, "infantry LOD1ShadowProxy must re-enable on High preset")
	view.free()
	GraphicsSettings.reset_defaults()
	ModelLibrary.clear_cache()


func _collect_world_tris(node: Node, parent_xf: Transform3D, out: Array[Array]) -> void:
	var xf := parent_xf * (node as Node3D).transform if node is Node3D else parent_xf
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if (
			mi.mesh != null
			and not mi.name.begins_with("ShadowProxy")
			and not mi.name.begins_with("TurretShadowProxy")
		):
			for s: int in mi.mesh.get_surface_count():
				var arrays := mi.mesh.surface_get_arrays(s)
				if arrays.is_empty():
					continue
				var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
				var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
				if idx.size() >= 3:
					var i := 0
					while i + 2 < idx.size():
						out.append(
							[xf * verts[idx[i]], xf * verts[idx[i + 1]], xf * verts[idx[i + 2]]]
						)
						i += 3
				else:
					var i := 0
					while i + 2 < verts.size():
						out.append([xf * verts[i], xf * verts[i + 1], xf * verts[i + 2]])
						i += 3
	for ch: Node in node.get_children():
		_collect_world_tris(ch, xf, out)


func _measure_material_areas(node: Node, stats: Dictionary) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			for s: int in mi.mesh.get_surface_count():
				var mat := mi.get_active_material(s)
				if mat == null:
					mat = mi.mesh.surface_get_material(s)
				var mname := mat.resource_name.to_lower() if mat != null else ""
				var arrays := mi.mesh.surface_get_arrays(s)
				if arrays.is_empty():
					continue
				var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
				var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
				var area := 0.0
				if idx.size() >= 3:
					var i := 0
					while i + 2 < idx.size():
						var v0 := verts[idx[i]]
						area += (
							0.5 * (verts[idx[i + 1]] - v0).cross(verts[idx[i + 2]] - v0).length()
						)
						i += 3
				else:
					var i := 0
					while i + 2 < verts.size():
						var v0 := verts[i]
						area += 0.5 * (verts[i + 1] - v0).cross(verts[i + 2] - v0).length()
						i += 3
				stats["total"] = float(stats["total"]) + area
				if mname.contains("yellow") or mname.contains("hazard"):
					stats["yellow"] = float(stats["yellow"]) + area
				if mname.contains("team_trim") or mname.contains("trim"):
					stats["trim"] = float(stats["trim"]) + area
				if mname.contains("light_") or mname.contains("beacon") or mname.contains("flare"):
					stats["emit"] = float(stats["emit"]) + area
	for ch: Node in node.get_children():
		_measure_material_areas(ch, stats)
