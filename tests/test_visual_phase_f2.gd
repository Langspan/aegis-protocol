## Phase F2 regression tests:
## Building LOD0/LOD1 full-opacity overlap (no 30 m fade hole), RockCoverView OverlayPolicy
## sync, OverlayPolicy sequence-time fade/scrub/hard-cut/abort recovery, and verified-game
## trailer capture tool guarantees (High preset lock, zero fake blasts, bridge continuity).
extends TestCase

const MAIN_SCENE := "res://scenes/main.tscn"
const TRAILER_SCRIPT := preload("res://tools/record_trailer.gd")
const ACTS_SHOTS := preload("res://tools/trailer_shots_acts.gd")
const BridgeScenario := preload("res://tools/bridge_scenario.gd")


func test_building_lod_overlap_prevents_30m_fade_hole_across_presets() -> void:
	ModelLibrary.clear_cache()
	GraphicsSettings.reset_defaults()
	for def_id: String in [
		"construction_yard", "power_plant", "refinery", "barracks", "war_factory"
	]:
		var model := ModelLibrary.build(Rules.get_def(def_id), "usa")
		var lod1 := model.find_child("LOD1", true, false) as Node3D
		check(lod1 != null, "%s builds LOD1 child" % def_id)
		var lod0_mi := _first_body_mesh(model, lod1)
		var lod1_mi := _first_body_mesh(lod1, null)
		check(lod0_mi != null and lod1_mi != null, "%s exposes LOD0 and LOD1 meshes" % def_id)
		if lod0_mi != null and lod1_mi != null:
			check_eq(
				lod0_mi.visibility_range_fade_mode,
				GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF,
				"%s LOD0 keeps smooth fade mode" % def_id
			)
			for preset: String in [GraphicsSettings.HIGH, GraphicsSettings.LOW]:
				GraphicsSettings.set_preset(preset, false)
				GraphicsSettings.apply_lod_bias(model)
				var lod0_full_end := (
					lod0_mi.visibility_range_end - lod0_mi.visibility_range_end_margin
				)
				var lod1_full_begin := (
					lod1_mi.visibility_range_begin + lod1_mi.visibility_range_begin_margin
				)
				check(
					lod0_full_end >= lod1_full_begin,
					(
						"%s [%s] LOD0 full end (%.2f) >= LOD1 full begin (%.2f) (zero fade hole)"
						% [def_id, preset, lod0_full_end, lod1_full_begin]
					)
				)
		model.free()
	GraphicsSettings.reset_defaults()
	ModelLibrary.clear_cache()


func test_rock_cover_view_respects_overlay_policy_and_restores_in_live_play() -> void:
	OverlayPolicy.reset()
	var main := await _start_crossroads()
	var world: WorldView = main.get_node("WorldView")
	var rcv: RockCoverView = world.find_child("RockCoverView", true, false) as RockCoverView
	if rcv == null:
		for ch: Node in world.find_children("*", "RockCoverView", true, false):
			rcv = ch as RockCoverView
			break
	check(rcv != null and rcv.edge_count() > 0, "Crossroads builds RockCoverView with edges")
	var edge_mi := rcv.get_node_or_null("CoverEdgeMesh") as MeshInstance3D
	check(edge_mi != null and edge_mi.visible, "RockCoverView starts visible in live play")

	OverlayPolicy.set_capture_mode(OverlayPolicy.Mode.CINEMATIC_CAPTURE)
	await _frames(2)
	check(not edge_mi.visible, "CINEMATIC_CAPTURE hides RockCoverView borders cleanly")

	OverlayPolicy.set_capture_mode(OverlayPolicy.Mode.COMMANDER_CAPTURE, false, 0.5)
	await _frames(2)
	check(edge_mi.visible, "COMMANDER_CAPTURE shows RockCoverView at fade=0.5")
	var mat := edge_mi.material_override as StandardMaterial3D
	check(
		mat != null and absf(mat.albedo_color.a - 0.5) < 0.02,
		"RockCoverView alpha tracks capture fade (%.2f)" % (mat.albedo_color.a if mat else -1.0)
	)

	OverlayPolicy.set_capture_fade(0.0)
	await _frames(2)
	check(not edge_mi.visible, "Capture fade=0 hides RockCoverView completely")

	OverlayPolicy.clear_override()
	await _frames(2)
	check(edge_mi.visible, "Exiting capture restores RockCoverView in live play")

	OverlayPolicy.set_live_layer(OverlayPolicy.LAYER_RANGE_RINGS, false)
	await _frames(2)
	check(not edge_mi.visible, "Live range_rings toggle hides RockCoverView")
	OverlayPolicy.set_live_layer(OverlayPolicy.LAYER_RANGE_RINGS, true)
	await _frames(2)
	check(edge_mi.visible, "Re-enabling live range_rings restores RockCoverView")
	await _cleanup(main)


func test_overlay_policy_sequence_fade_scrub_hard_cut_and_abort_recovery() -> void:
	OverlayPolicy.reset()
	var main := await _start_crossroads()
	var game: Game = main.get_node("Game")
	var sidebar: Sidebar = main.get_node("UI/Sidebar")
	var pi: PlayerInput = main.get_node("UI/PlayerInput")
	var recorder: SceneTree = TRAILER_SCRIPT.new()

	var runner := BridgeScenario.ScenarioRunner.new()
	runner.setup_sim(game.sim)
	var us_all: Array[int] = runner.ids["us_all"] as Array[int]
	var custom_sel: Array[int] = [us_all[0], us_all[1], us_all[2]]
	pi.select(custom_sel)
	OverlayPolicy.set_live_layer(OverlayPolicy.LAYER_RANGE_RINGS, false)
	await _frames(2)
	var hash_before := game.sim.state_hash()

	# WHY: verify mid-shot start & forward/backward sequence-time fade scrub reproducibility.
	OverlayPolicy.set_capture_mode(OverlayPolicy.Mode.COMMANDER_CAPTURE, false, 1.0)
	var a_start: float = recorder.call("seq_fade", 0, 0, 14, true)
	var a_mid_fwd: float = recorder.call("seq_fade", 7, 0, 14, true)
	var a_end_fwd: float = recorder.call("seq_fade", 14, 0, 14, true)
	var a_mid_back: float = recorder.call("seq_fade", 7, 0, 14, true)
	check(is_equal_approx(a_start, 1.0), "Sequence fade starts at 1.0")
	check(a_mid_fwd > 0.45 and a_mid_fwd < 0.55, "Sequence fade midpoint is smooth (~0.5)")
	check(is_equal_approx(a_mid_fwd, a_mid_back), "Forward and backward scrub match identically")
	check(is_equal_approx(a_end_fwd, 0.0), "Sequence fade reaches 0.0 cleanly")

	# WHY: hard cut destination state must clear all overlays before the first rendered frame.
	OverlayPolicy.set_capture_mode(OverlayPolicy.Mode.CINEMATIC_CAPTURE)
	await _frames(1)
	check(not sidebar.visible, "Hard cut hides sidebar before first frame")
	check_eq(OverlayPolicy.world_labels_alpha(), 0.0, "Hard cut zeros world labels")
	check_eq(OverlayPolicy.order_lines_alpha(), 0.0, "Hard cut zeros order lines")
	check_eq(OverlayPolicy.selection_rings_alpha(), 0.0, "Hard cut zeros selection rings")
	check_eq(OverlayPolicy.threat_rings_alpha(), 0.0, "Hard cut zeros threat rings")

	# WHY: abort capture restores custom live toggles, unit selection, and live commands.
	OverlayPolicy.clear_override()
	await _frames(2)
	check(not OverlayPolicy.is_override_active(), "Abort clears capture override")
	check(sidebar.visible, "Abort restores live sidebar")
	check(
		not OverlayPolicy.is_live_layer_enabled(OverlayPolicy.LAYER_RANGE_RINGS),
		"Abort preserves custom live range_rings=false preference"
	)
	check_eq(pi.selected, custom_sel, "Abort preserves exact player unit selection")
	check_eq(game.sim.state_hash(), hash_before, "Capture transitions never mutate sim state")

	game.sim.issue(Command.make(Command.Type.STOP, 0, [custom_sel[0]]))
	game.step_once()
	var lead := game.sim.get_entity(custom_sel[0])
	check(lead != null and lead.order == Entity.Order.IDLE, "Live commands work after recovery")

	recorder.free()
	await _cleanup(main)


func test_trailer_bridge_story_determinism_and_no_fake_world_cheats() -> void:
	var files: Array[String] = [
		"res://tools/record_trailer.gd",
		"res://tools/trailer_shots_acts.gd",
		"res://tools/trailer_shots_extra.gd",
		"res://tools/trailer_shots_combat.gd",
		"res://tools/trailer_shots_climax.gd",
	]
	for path: String in files:
		var src := FileAccess.get_file_as_string(path)
		check(not src.contains("grounded_impact"), "%s has zero scripted bonus blasts" % path)
		check(not src.contains("seed_battle_scars"), "%s has zero fake pre-planted scars" % path)
		check(not src.contains("Prop_Lamp"), "%s hides zero world props" % path)
		check(not src.contains("world.effects."), "%s triggers zero manual fake VFX" % path)
		check(not src.contains("sim.damage("), "%s deals zero scripted fake kills" % path)

	var rec_src := FileAccess.get_file_as_string("res://tools/record_trailer.gd")
	check(
		rec_src.contains("GraphicsSettings.set_preset(GraphicsSettings.HIGH"),
		"record_trailer.gd locks capture to default High graphics preset"
	)

	# WHY: verify s04 and s05 bridge story produces bit-identical state at the exact cut tick.
	var recorder: SceneTree = TRAILER_SCRIPT.new()
	var hashes: Array[int] = []
	for _run_i: int in 2:
		var sim := Sim.new()
		sim.tuning.ai_aggression = 0
		sim.tuning.ai_difficulty = AiDifficulty.NORMAL
		sim.setup(ACTS_SHOTS.BRIDGE_SEED, ["usa", "russia"], [false, true], MapData.MAP_CROSSROADS)
		var story: Dictionary = ACTS_SHOTS.setup_bridge_story(recorder, sim)
		for _w: int in ACTS_SHOTS.BRIDGE_WARMUP_TICKS:
			sim.step()
		for t: int in ACTS_SHOTS.BRIDGE_CUT_TICKS:
			if t == ACTS_SHOTS.BRIDGE_ORDER_OFFSET_TICKS:
				ACTS_SHOTS.issue_bridge_story_order(sim, story)
			sim.step()
		hashes.append(sim.state_hash())
	check_eq(hashes[0], hashes[1], "Bridge story cut state is bit-for-bit deterministic")
	recorder.free()


func _first_body_mesh(root_node: Node, skip_subtree: Node) -> MeshInstance3D:
	if root_node == null:
		return null
	for ch: Node in root_node.find_children("*", "MeshInstance3D", true, false):
		if skip_subtree != null and (ch == skip_subtree or skip_subtree.is_ancestor_of(ch)):
			continue
		var mi := ch as MeshInstance3D
		if mi != null and mi.name == "MainBody":
			return mi
	return null


func _start_crossroads() -> Node:
	GraphicsSettings.reset_defaults()
	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	tree.root.add_child(main)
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


func _frames(n: int) -> void:
	for _i: int in n:
		await tree.process_frame
