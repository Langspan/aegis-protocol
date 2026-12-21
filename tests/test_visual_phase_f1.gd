## Phase F1 acceptance regression tests:
## Low-preset shadow bias (no terrain acne), O(N) RockCoverOverlay + SquadAnimator LOD/fog pause,
## opposing-viewpoint Fog of War isolation across all visual channels, and capture/overlay toggle
## invariance on the Crossroads bridge scenario (world refs, sim state, commands, Low vs Ultra).
extends TestCase

const MAIN_SCENE := "res://scenes/main.tscn"
const BridgeScenario := preload("res://tools/bridge_scenario.gd")


func test_low_preset_shadow_bias_prevents_terrain_acne_and_keeps_high_tight() -> void:
	var main := await _start_crossroads()
	var sun: DirectionalLight3D = main.get_node("Sun")
	var cam: RtsCamera = main.get_node("RtsCamera")
	for z: float in [16.0, 40.0]:
		cam.set_zoom(z, true)
		GraphicsSettings.set_preset(GraphicsSettings.LOW, false)
		var low_b := sun.shadow_bias
		var low_nb := sun.shadow_normal_bias
		check(low_b >= 0.08, "Low %.0fm raises shadow_bias against acne (%.3f)" % [z, low_b])
		check(low_nb >= 1.30, "Low %.0fm raises shadow_normal_bias (%.2f)" % [z, low_nb])
		GraphicsSettings.set_preset(GraphicsSettings.HIGH, false)
		check(
			sun.shadow_bias <= 0.030 and sun.shadow_normal_bias <= 0.65,
			"High %.0fm keeps tight shadow contact bias" % z
		)
		check(low_nb > sun.shadow_normal_bias * 2.0, "Low normal bias scales above High")
	await _cleanup(main)


func test_rock_cover_overlay_cached_o_n_and_squad_anim_lod_and_fog_pause() -> void:
	var main := await _start_crossroads()
	var game: Game = main.get_node("Game")
	var world: WorldView = main.get_node("WorldView")
	var cam: RtsCamera = main.get_node("RtsCamera")
	var sim := game.sim
	var rock_cell := _find_rock_with_flanks(sim)
	check(rock_cell.x >= 0, "Found rock outcrop with adjacent walkable cells")
	var def_sq := sim.spawn_unit("rifleman", 0, rock_cell + Vector2i(-1, 0))
	var atk_sq := sim.spawn_unit("rifleman", 1, rock_cell + Vector2i(3, 0))
	atk_sq.order = Entity.Order.ATTACK
	atk_sq.target_id = def_sq.id
	sim.fog.refresh(sim)
	var covered := RockCoverOverlay.collect_covered_units(sim, 0)
	check(
		covered.has(def_sq.id) == SimCover.is_in_cover_vs_attackers(sim, def_sq),
		"O(N) RockCoverOverlay matches SimCover.is_in_cover_vs_attackers exactly"
	)
	check(covered.has(def_sq.id), "Defender behind rock outcrop is reported in cover")

	cam.set_zoom(40.0, true)
	await _frames(2)
	var def_view := world.view_of(def_sq.id)
	check(def_view != null and def_view.squad_animator() != null, "Infantry has SquadAnimator")
	var sq_anim := def_view.squad_animator()
	check(sq_anim.is_strategic_anim_lod(), "SquadAnimator enables manual anim LOD at 40 m")
	cam.set_zoom(14.0, true)
	await _frames(2)
	check(not sq_anim.is_strategic_anim_lod(), "SquadAnimator restores IDLE anim below 26 m")
	var first_ap := sq_anim.soldier_variation(0).get("player") as AnimationPlayer
	check(first_ap != null and first_ap.active, "Visible soldier AnimationPlayer is active")
	def_view.set_fog_visible(false)
	check(not first_ap.active, "Fog-hidden soldier pauses AnimationPlayer")
	def_view.set_fog_visible(true)
	check(first_ap.active, "Re-revealed soldier resumes AnimationPlayer immediately")
	await _cleanup(main)


func test_fog_of_war_isolates_units_shadows_lights_trails_nameplates_ruins_and_ew_domes() -> void:
	var svp := SubViewport.new()
	svp.size = Vector2i(1600, 900)
	svp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	tree.root.add_child(svp)
	var main := await _start_crossroads(svp)
	var game: Game = main.get_node("Game")
	var world: WorldView = main.get_node("WorldView")
	var cam: RtsCamera = main.get_node("RtsCamera")
	game.fog_enabled = true
	var sim := game.sim
	for e: Entity in sim.entities.values():
		e.dead = true
	sim.step()

	var p0_tank := sim.spawn_unit("abrams", 0, Vector2i(16, 78))
	var p1_inf := sim.spawn_unit("rifleman", 1, Vector2i(78, 16))
	var p1_ew := sim.spawn_unit("ew_truck", 1, Vector2i(76, 18))
	p1_ew.deployed = true
	var p1_bldg := sim.spawn_building("power_plant", 1, Vector2i(74, 14))
	var center_cell := sim.map.center_field_cell()
	var p1_center := sim.spawn_unit("t90m", 1, sim.pathing.nearest_walkable(center_cell))
	sim.fog.refresh(sim)
	cam.focus(WorldSpace.cell_center(Vector2i(78, 16)))
	cam.set_zoom(26.0, true)
	await _frames(3)

	# WHY: opposing viewpoint 0 hides enemy units, LOD1ShadowProxy, EW domes, and nameplates.
	var inf_view := world.view_of(p1_inf.id)
	check(inf_view != null and not inf_view.visible, "Hidden enemy squad view is invisible")
	var proxies := inf_view.find_children("LOD1ShadowProxy", "MeshInstance3D", true, false)
	check(proxies.size() >= 1, "Infantry squad has LOD1ShadowProxy children")
	for sp: Node in proxies:
		check(
			not (sp as MeshInstance3D).is_visible_in_tree(),
			"Hidden enemy LOD1ShadowProxy is invisible in tree"
		)
	check_eq(world.entity_at(WorldSpace.to_world(p1_inf.pos)), -1, "Hidden enemy unpickable")
	check_eq(world.strike_fx.active_ew_ring_count(), 0, "Hidden enemy EW dome invisible in fog")
	var vp_rect := Rect2(Vector2.ZERO, Vector2(1600.0, 900.0))
	for item: Dictionary in TacticalNameplates.layout_plates(
		sim, 1.0, 0, cam.camera, vp_rect, {}, -1
	):
		check(
			int(item["id"]) != p1_inf.id and int(item["id"]) != p1_ew.id,
			"Hidden enemy has no nameplate"
		)

	# WHY: hidden-vs-hidden fire emits zero lights/cores; hidden shooter emits zero muzzle light.
	world.effects.clear_all()
	(
		ImpactFx
		. dispatch_shot_event(
			world,
			{
				"type": "shot",
				"from": p1_ew.id,
				"to": p1_inf.id,
				"from_pos": p1_ew.pos,
				"to_pos": p1_inf.pos,
				"warhead": EntityDef.Warhead.MISSILE,
				"weapon_idx": 0,
			},
			0,
			0
		)
	)
	check_eq(world.effects.impact_fx.active_light_count(), 0, "Hidden shot emits 0 lights")
	check_eq(world.effects.impact_fx.active_core_count(), 0, "Hidden shot emits 0 cores")
	cam.set_zoom(8.0, true)
	await _frames(1)
	(
		ImpactFx
		. dispatch_shot_event(
			world,
			{
				"type": "shot",
				"from": p1_center.id,
				"to": p0_tank.id,
				"from_pos": p1_center.pos,
				"to_pos": p0_tank.pos,
				"warhead": EntityDef.Warhead.ARMOR_PIERCING,
				"weapon_idx": 0,
			},
			0,
			0
		)
	)
	check_eq(world.effects.active_muzzle_light_count(), 0, "Hidden shooter leaks 0 muzzle lights")

	# WHY: hidden building destruction, non-super strike, and center objective stay fog-honest.
	BuildingRuinFx.on_destroyed(
		world,
		{
			"type": "destroyed",
			"id": p1_bldg.id,
			"def": "power_plant",
			"pos": p1_bldg.pos,
			"owner": 1
		},
		0,
		0
	)
	check_eq(world.effects.wreckage().building_ruin_count(), 0, "Hidden death creates 0 ruins")
	(
		sim
		. strikes
		. append(
			{
				"id": 999,
				"power": "kinzhal",
				"owner": 1,
				"superweapon": false,
				"origin": Fx.cell_center(Vector2i(86, 10)),
				"pos": Fx.cell_center(Vector2i(80, 14)),
				"prev_pos": Fx.cell_center(Vector2i(82, 12)),
				"target": Fx.cell_center(Vector2i(76, 16)),
				"speed": 1000,
				"elapsed": 2,
				"total_ticks": 10,
			}
		)
	)
	world.strike_fx.update_from(sim, 1.0, 0.05, 0)
	check_eq(world.strike_fx.active_missile_count(), 0, "Enemy non-super strike hidden in fog")
	var ctr_p0: int = world.tactical_overlay.call(
		"_zone_owner", sim, WorldSpace.cell_center(center_cell), 10.5, 0
	)
	check_eq(ctr_p0, -1, "Hidden enemy on objective does not leak zone control")

	# WHY: opposing viewpoint 1 sees its own assets; switching back to P0 hides UNSEEN ruins.
	game.local_player = 1
	await _frames(3)
	check(inf_view.visible, "Russia viewpoint sees its own squad")
	check_eq(world.strike_fx.active_ew_ring_count(), 1, "Russia viewpoint sees its own EW dome")
	check_eq(world.strike_fx.active_missile_count(), 1, "Russia viewpoint sees its own strike")
	var ctr_p1: int = world.tactical_overlay.call(
		"_zone_owner", sim, WorldSpace.cell_center(center_cell), 10.5, 1
	)
	check_eq(ctr_p1, 1, "Russia viewpoint sees its own objective control")
	world.effects.wreckage().add_building_rubble(
		Rules.get_def("power_plant"), WorldSpace.to_world(p1_bldg.pos)
	)
	world.effects.wreckage().sync_fog(sim, 0)
	var ruin_hidden := false
	for ch: Node in world.effects.wreckage().get_children():
		if ch.name.begins_with("Rubble_"):
			ruin_hidden = not (ch as Node3D).visible
	check(ruin_hidden, "Ruin in UNSEEN shroud hides from opposing viewer")
	await _cleanup(svp)


func test_capture_overlay_toggle_leaves_world_state_and_commands_intact_on_bridge() -> void:
	OverlayPolicy.reset()
	var main := await _start_crossroads()
	var game: Game = main.get_node("Game")
	var world: WorldView = main.get_node("WorldView")
	var cam: RtsCamera = main.get_node("RtsCamera")
	var pi: PlayerInput = main.get_node("UI/PlayerInput")
	var env: Environment = (main.get_node("WorldEnvironment") as WorldEnvironment).environment
	var sun: DirectionalLight3D = main.get_node("Sun")

	var runner := BridgeScenario.ScenarioRunner.new()
	runner.setup_sim(game.sim)
	var us_all: Array[int] = runner.ids["us_all"] as Array[int]
	pi.select(us_all)
	for t: int in 45:
		runner.apply_tick_orders(game.sim, t)
		game.step_once()
	cam.focus(WorldSpace.cell_center(BridgeScenario.BRIDGE_CELL))
	cam.set_zoom(32.0, true)
	await _frames(3)

	var snap_live := _world_snapshot(game, world, env, sun, pi)
	OverlayPolicy.set_capture_mode(OverlayPolicy.Mode.CINEMATIC_CAPTURE)
	await _frames(2)
	var snap_cine := _world_snapshot(game, world, env, sun, pi)
	OverlayPolicy.set_capture_mode(OverlayPolicy.Mode.COMMANDER_CAPTURE, false, 0.75)
	await _frames(2)
	var snap_cmd := _world_snapshot(game, world, env, sun, pi)
	OverlayPolicy.clear_override()
	await _frames(2)
	var snap_restored := _world_snapshot(game, world, env, sun, pi)

	for pair: Array in [
		["CINEMATIC_CAPTURE", snap_cine],
		["COMMANDER_CAPTURE", snap_cmd],
		["restored LIVE", snap_restored],
	]:
		var s: Dictionary = pair[1] as Dictionary
		for key: String in snap_live:
			check(
				snap_live[key] == s[key],
				"%s preserves %s (%s vs %s)" % [str(pair[0]), key, str(snap_live[key]), str(s[key])]
			)

	# WHY: toggling overlays off must leave player command execution intact.
	OverlayPolicy.set_capture_mode(OverlayPolicy.Mode.CINEMATIC_CAPTURE)
	var test_unit := int(us_all[0])
	var e0 := game.sim.get_entity(test_unit)
	check(e0 != null and not e0.dead, "Lead bridge unit is alive for command test")
	game.sim.issue(Command.make(Command.Type.STOP, 0, [test_unit]))
	game.step_once()
	check_eq(e0.order, Entity.Order.IDLE, "Commands remain executable during capture override")
	OverlayPolicy.clear_override()

	# WHY: Low vs Ultra presets must yield bit-identical Crossroads bridge lockstep hashes.
	GraphicsSettings.set_preset(GraphicsSettings.LOW, false)
	var low_res := BridgeScenario.ScenarioRunner.run_headless(BridgeScenario.TOTAL_TICKS)
	GraphicsSettings.set_preset(GraphicsSettings.ULTRA, false)
	var ultra_res := BridgeScenario.ScenarioRunner.run_headless(BridgeScenario.TOTAL_TICKS)
	check_eq(low_res["final_hash"], ultra_res["final_hash"], "Bridge Low == Ultra final hash")
	check_eq(low_res["hashes"], ultra_res["hashes"], "All checkpoint hashes match Low vs Ultra")

	# WHY: verify live main.start() bridge run matches golden hash 12405951 identically.
	var sim_chk := Sim.new()
	sim_chk.tuning.ai_aggression = 0
	sim_chk.tuning.ai_difficulty = AiDifficulty.NORMAL
	sim_chk.setup(
		BridgeScenario.SCENARIO_SEED, ["usa", "russia"], [false, true], MapData.MAP_CROSSROADS
	)
	var r_chk := BridgeScenario.ScenarioRunner.new()
	r_chk.setup_sim(sim_chk)
	for t: int in BridgeScenario.TOTAL_TICKS:
		r_chk.apply_tick_orders(sim_chk, t)
		sim_chk.step()
	check_eq(sim_chk.state_hash(), 12405951, "Crossroads bridge scenario matches golden 12405951")
	await _cleanup(main)


func _start_crossroads(parent: Node = null) -> Node:
	GraphicsSettings.reset_defaults()
	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	(parent if parent != null else tree.root).add_child(main)
	await _frames(2)
	main.call(
		"start",
		"usa",
		0,
		BridgeScenario.SCENARIO_SEED,
		false,
		"auto",
		"temperate",
		AiDifficulty.NORMAL,
		MapData.MAP_CROSSROADS
	)
	(main.get_node("Game") as Game).paused = true
	(main.get_node("RtsCamera") as RtsCamera).cancel_fly_in()
	return main


func _cleanup(node: Node) -> void:
	node.queue_free()
	await _frames(2)
	OverlayPolicy.reset()
	GraphicsSettings.reset_defaults()
	WorldLook.clear_refs()
	ModelLibrary.clear_cache()


func _find_rock_with_flanks(sim: Sim) -> Vector2i:
	for y: int in range(10, sim.map.height - 10):
		for x: int in range(10, sim.map.width - 10):
			var rc := Vector2i(x, y)
			if (
				sim.map.terrain_at(rc) == MapData.Terrain.ROCK
				and sim.pathing.is_walkable(rc + Vector2i(-1, 0))
				and sim.pathing.is_walkable(rc + Vector2i(3, 0))
			):
				return rc
	return Vector2i(-1, -1)


func _world_snapshot(
	game: Game, world: WorldView, env: Environment, sun: DirectionalLight3D, pi: PlayerInput
) -> Dictionary:
	var mesh_ids: Array[int] = []
	for id: int in pi.selected:
		var v := world.view_of(id)
		if v != null and v.model != null:
			mesh_ids.append(v.model.get_instance_id())
	return {
		"tick": game.sim.tick,
		"hash": game.sim.state_hash(),
		"selected": pi.selected.duplicate(),
		"model_ids": mesh_ids,
		"terrain_children": world.terrain.get_child_count(),
		"sun_rot": sun.rotation,
		"sun_energy": sun.light_energy,
		"sun_bias": sun.shadow_bias,
		"sun_nbias": sun.shadow_normal_bias,
		"exposure": env.tonemap_exposure,
		"fog_density": env.fog_density,
		"sat": env.adjustment_saturation,
		"contrast": env.adjustment_contrast,
		"preset": GraphicsSettings.current_preset(),
	}


func _frames(n: int) -> void:
	for _i: int in n:
		await tree.process_frame
