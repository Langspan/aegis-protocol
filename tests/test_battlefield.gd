## Verifies wreckage and craters, seeded MultiMesh map props and ground cover,
## neutral oil derricks (mirror, capture, passive income, AI capture), and
## upgraded guard_turret, repair_depot, and point_defense models with turret aiming.
extends TestCase


func test_destroyed_vehicles_leave_smoking_wreckage_and_blast_craters() -> void:
	ModelLibrary.clear_cache()
	var effects := Effects.new()
	var vfx := VfxAssets.new()
	tree.root.add_child(effects)
	effects.setup(vfx)
	var wr := effects.wreckage()
	check(wr != null, "Effects should expose WreckageFx")
	check(vfx.scorch_tex != null and vfx.scorch_normal_tex != null, "crater albedo and normal maps")

	var abrams := Rules.get_def("abrams")
	var t90 := Rules.get_def("t90m")
	effects.wreck(abrams, Vector3(20.0, 0.0, 20.0), 0.4)
	effects.wreck(t90, Vector3(28.0, 0.0, 22.0), -0.7)
	effects.bomb(Vector3(36.0, 0.0, 24.0))
	check_eq(wr.wreck_count(), 2, "two destroyed vehicles leave two wrecks")
	check(wr.active_crater_count() >= 3, "wrecks and bomb stamp crater decals")

	var wreck_node := wr.get_node_or_null("Wreck_abrams_1") as Node3D
	check(wreck_node != null, "wreck node exists for destroyed Abrams")
	if wreck_node != null:
		var lod1s := wreck_node.find_children("LOD1", "Node3D", true, false)
		check(lod1s.is_empty(), "wreck strips LOD1 duplicates so charred hull renders cleanly")
		var meshes := wreck_node.find_children("*", "MeshInstance3D", true, false)
		check(not meshes.is_empty(), "wreck keeps vehicle model geometry")
		var first_mi := meshes[0] as MeshInstance3D
		var mat := first_mi.material_override as StandardMaterial3D
		check(
			mat != null and mat.albedo_color.v < 0.25,
			"wreck applies darkened charred material override"
		)
		var particles := wreck_node.find_children("*", "GPUParticles3D", true, false)
		check(particles.size() >= 2, "wreck emits fire glow and lingering smoke")
		check((particles[0] as GPUParticles3D).emitting, "wreck smoke emits initially")

	wr.step_fx(8.0)
	check_eq(wr.wreck_count(), 2, "wrecks stay visible while smoking")
	wr.step_fx(WreckageFx.WRECK_SMOKE_TIME)
	wr.step_fx(WreckageFx.WRECK_FADE_TIME + 0.5)
	check_eq(wr.wreck_count(), 0, "wrecks sink and clean up after smoke and fade times")
	check(wr.active_crater_count() >= 3, "crater decals remain after wrecks fade")

	effects.queue_free()
	await tree.process_frame
	ModelLibrary.clear_cache()


func test_map_props_and_ground_cover_are_seeded_multimeshed_and_off_paths() -> void:
	ModelLibrary.clear_cache()
	var map := MapData.generate(7)
	var props_a := MapProps.new()
	var props_b := MapProps.new()
	tree.root.add_child(props_a)
	tree.root.add_child(props_b)
	props_a.build(map)
	props_b.build(map)

	check_eq(props_a.counts, props_b.counts, "map props are deterministic for the same map seed")
	var required: Array[String] = [
		"grass",
		"scrub",
		"boulders",
		"sandbags",
		"hedgehogs",
		"razor_wire",
		"fences",
		"supply_drums",
		"supply_crates",
		"barriers",
		"lamp_posts",
		"ruins",
	]
	for cat: String in required:
		check(
			int(props_a.counts.get(cat, 0)) > 0,
			"map props should populate %s (got %d)" % [cat, int(props_a.counts.get(cat, 0))]
		)
	check(props_a.multimeshes.size() >= 10, "props are batched into MultiMeshInstance3D nodes")
	for mm: MultiMeshInstance3D in props_a.multimeshes:
		check(
			mm.visibility_range_end > 0.0 and mm.visibility_range_end <= 260.0,
			"%s should configure visibility_range_end" % mm.name
		)
		if mm.name.begins_with("Cover_Grass"):
			check_eq(
				mm.cast_shadow,
				GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
				"grass cover skips shadows for frame-time budget"
			)

	var main_path := {}
	for c: Vector2i in MapPropAssets.bfs_path(map, map.starts[0], map.starts[1]):
		main_path[c] = true
	var derrick_cells := {}
	for d: Vector2i in map.derricks:
		for dy in 2:
			for dx in 2:
				derrick_cells[d + Vector2i(dx, dy)] = true
	for cat: String in props_a.placed_cells:
		for c_val: Variant in props_a.placed_cells[cat]:
			var c := c_val as Vector2i
			check(not main_path.has(c), "%s prop at %s must not sit on main path" % [cat, c])
			check(not map.is_well(c), "%s prop at %s must not sit on oil well" % [cat, c])
			check(not derrick_cells.has(c), "%s prop at %s must not sit on derrick" % [cat, c])
			for start: Vector2i in map.starts:
				check(
					(c - start).length_squared() > 100,
					"%s prop at %s must stay outside start base clearance" % [cat, c]
				)

	props_a.queue_free()
	props_b.queue_free()
	await tree.process_frame
	ModelLibrary.clear_cache()


func test_neutral_oil_derricks_mirror_yield_income_and_ai_captures_them() -> void:
	for map_seed: int in [1, 7, 13]:
		var map := MapData.generate(map_seed)
		check_eq(map.derricks.size(), 2, "map %d places two oil derricks" % map_seed)
		var d0 := map.derricks[0]
		var d1 := map.derricks[1]
		var mirrored := Vector2i(map.width - 2 - d0.x, map.height - 2 - d0.y)
		check_eq(d1, mirrored, "map %d oil derricks are point-symmetric" % map_seed)

	var sim := SimHelpers.new_match(7, [false, false])
	var derricks := _find_derricks(sim)
	check_eq(derricks.size(), 2, "sim spawns two neutral oil derricks")
	var d: Entity = derricks[0]
	check_eq(d.owner, SimDerricks.NEUTRAL, "derrick starts neutral")
	check(not sim.are_enemies(0, d.owner), "neutral derrick is not an enemy")
	check_eq(WorldSpace.player_color(d.owner), WorldSpace.NEUTRAL_COLOR, "neutral color")

	var start_credits := sim.players[0].credits
	SimHelpers.run(sim, 90)
	check_eq(sim.players[0].credits, start_credits, "unowned derrick gives no passive income")

	var eng := sim.spawn_unit("engineer", 0, d.cell + Vector2i(0, 3))
	var cap := Command.make(Command.Type.ATTACK, 0, [eng.id])
	cap.target_id = d.id
	SimHelpers.issue(sim, cap)
	SimHelpers.run(sim, 200)
	check_eq(d.owner, 0, "engineer captured neutral oil derrick")
	check(eng.dead, "engineer consumed on capture")

	var before_income := sim.players[0].credits
	SimHelpers.run(sim, SimDerricks.INCOME_TICKS * 3)
	check_eq(
		sim.players[0].credits,
		before_income + SimDerricks.INCOME_AMOUNT * 3,
		"captured derrick grants steady passive income"
	)

	SimHelpers.issue(sim, Command.make(Command.Type.SELL, 0, [d.id]))
	sim.step()
	check(not d.dead, "oil derrick cannot be sold")
	check(
		not sim.pathing.can_place(Rules.get_def("power_plant"), d.cell + Vector2i(3, 0), [d]),
		"oil derrick does not grant remote build radius"
	)

	var eng2 := sim.spawn_unit("engineer", 1, d.cell + Vector2i(0, 3))
	var recap := Command.make(Command.Type.ATTACK, 1, [eng2.id])
	recap.target_id = d.id
	SimHelpers.issue(sim, recap)
	SimHelpers.run(sim, 200)
	check_eq(d.owner, 1, "enemy engineer can recapture oil derrick")

	var ai_sim := SimHelpers.new_match(7, [false, true])
	SimHelpers.deploy_mcv(ai_sim, 1)
	var ai := AiController.new(1)
	for b_id: String in ["power_plant", "refinery", "barracks"]:
		ai_sim.spawn_building(b_id, 1, ai.find_spot(ai_sim, Rules.get_def(b_id)))
		SimEconomy.refresh_owned(ai_sim)
	ai_sim.players[1].credits = 4000
	SimHelpers.run(ai_sim, 2200)
	var ai_owned := 0
	for der: Entity in _find_derricks(ai_sim):
		if der.owner == 1:
			ai_owned += 1
	check(ai_owned >= 1, "AI trains an engineer and captures a neutral oil derrick")


func test_upgraded_defense_and_repair_depot_models_and_turret_aim() -> void:
	ModelLibrary.clear_cache()
	var sim := SimHelpers.new_match(7, [false, false])

	var depot := sim.spawn_building("repair_depot", 0, Vector2i(20, 20))
	var depot_view := EntityView.new()
	depot_view.setup(depot, null, "usa")
	check(
		depot_view.model.find_child("LOD1", true, false) != null,
		"repair_depot should attach LOD1 child"
	)
	check(
		_overridden_surfaces(depot_view.model) >= 2,
		"repair_depot should apply VehicleMaterials PBR overrides"
	)
	depot_view.free()

	var turret_cases := [
		["guard_turret", "usa"],
		["point_defense", "usa"],
		["point_defense", "russia"],
	]
	for pair: Array in turret_cases:
		var def_id := str(pair[0])
		var side := str(pair[1])
		var b := sim.spawn_building(def_id, 0, Vector2i(24, 24))
		var view := EntityView.new()
		view.setup(b, null, side)
		tree.root.add_child(view)
		var ta := view.turret_animator()
		check(ta != null and ta.has_turret(), "%s (%s) exposes Turret node" % [def_id, side])
		check(ta != null and ta.primary_gun() != null, "%s (%s) exposes Gun node" % [def_id, side])
		check(
			view.model.find_child("Muzzle", true, false) != null,
			"%s (%s) exposes Muzzle node" % [def_id, side]
		)
		check(
			view.model.find_child("LOD1", true, false) != null,
			"%s (%s) attaches LOD1 child" % [def_id, side]
		)
		var enemy := sim.spawn_unit(
			"reaper" if def_id == "point_defense" else "t90m", 1, Vector2i(28, 24)
		)
		b.target_id = enemy.id
		var turret := ta.primary_turret()
		var gun := ta.primary_gun()
		var rest := gun.position
		for i: int in 35:
			view.update_from(b, 0.0, 0.05, sim)
		var wanted := angle_difference(view.rotation.y, WorldSpace.yaw_for(enemy.pos - b.pos))
		check(
			absf(angle_difference(turret.rotation.y, wanted)) < 0.1,
			"%s (%s) TurretAnimator aims toward target" % [def_id, side]
		)
		view.on_shot(WorldSpace.to_world(b.pos), WorldSpace.to_world(enemy.pos), 0)
		check(gun.position.distance_to(rest) > 0.05, "%s (%s) Gun recoils on shot" % [def_id, side])
		enemy.dead = true
		b.dead = true
		sim.step()
		view.free()
	ModelLibrary.clear_cache()


func _find_derricks(sim: Sim) -> Array[Entity]:
	var out: Array[Entity] = []
	for e: Entity in sim.entities.values():
		if not e.dead and e.def.id == "oil_derrick":
			out.append(e)
	return out


func _overridden_surfaces(node: Node) -> int:
	var count := 0
	for ch: Node in node.find_children("*", "MeshInstance3D", true, false):
		var mi := ch as MeshInstance3D
		if mi != null and mi.mesh != null and mi.mesh.get_surface_count() > 0:
			if mi.get_surface_override_material(0) != null:
				count += 1
	return count
