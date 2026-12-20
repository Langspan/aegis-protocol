## Phase B regression tests:
## building ruin geometry/palette (no tall black box), nameplate declutter & hierarchy,
## unified OverlayPolicy across live HUD and capture, and camera near-plane/zoom/reversal/fade.
extends TestCase

const MAIN_SCENE := "res://scenes/main.tscn"
const BridgeScenario := preload("res://tools/bridge_scenario.gd")


func test_building_ruins_have_broken_stubs_building_palette_and_no_tall_black_box() -> void:
	BuildingRuinFx.clear_cache()
	var holder := Node3D.new()
	tree.root.add_child(holder)
	var wr := WreckageFx.new()
	holder.add_child(wr)
	wr.setup(VfxAssets.new())
	var defs: Array[String] = ["refinery", "war_factory", "power_plant"]
	var mean_colors: Array[Color] = []
	for idx: int in defs.size():
		var did := defs[idx]
		var pos := Vector3(10.0 * float(idx), 0.0, 12.0)
		wr.add_building_rubble(Rules.get_def(did), pos)
		var ruin_root: Node3D = wr.get_child(wr.get_child_count() - 1) as Node3D
		check(ruin_root != null, "Ruin root node spawned for %s" % did)
		check(
			ruin_root.get_node_or_null("CollapseShell") == null,
			"Ruin for %s must not contain tall CollapseShell placeholder box" % did
		)
		var slab: MeshInstance3D = ruin_root.get_node_or_null("FoundationSlab") as MeshInstance3D
		check(slab != null, "Ruin for %s has scorched FoundationSlab" % did)
		var slab_mat := slab.material_override as ShaderMaterial
		check(slab_mat != null, "FoundationSlab uses building_ruin ShaderMaterial")
		check(
			float(slab_mat.get_shader_parameter("is_foundation")) > 0.5,
			"FoundationSlab sets radial blast soot foundation mode"
		)
		var mm_count := 0
		var chunks: MultiMeshInstance3D = null
		for ch: Node in ruin_root.get_children():
			if ch is MultiMeshInstance3D:
				mm_count += 1
				chunks = ch as MultiMeshInstance3D
		check_eq(mm_count, 1, "Ruin for %s uses exactly one MultiMeshInstance3D" % did)
		check(chunks != null and chunks.multimesh != null, "RubbleChunks MultiMesh populated")
		var mm := chunks.multimesh
		check(mm.use_colors, "RubbleChunks uses per-instance building palette colors")
		check(mm.instance_count >= 16, "Ruin has wall stubs + interior rubble chunks")
		var instances: Array = chunks.get_meta("ruin_instances", []) as Array
		check_eq(instances.size(), mm.instance_count, "Ruin metadata matches MultiMesh count")
		var max_top_y := 0.0
		var distinct_h: Dictionary[int, bool] = {}
		var sum_c := Color(0.0, 0.0, 0.0)
		var min_lum := 9.0
		var max_lum := 0.0
		for inst_v: Variant in instances:
			var inst: Dictionary = inst_v as Dictionary
			var xf: Transform3D = inst["xf"] as Transform3D
			var sy := xf.basis.get_scale().y
			var top_y := xf.origin.y + sy * 0.5
			max_top_y = maxf(max_top_y, top_y)
			distinct_h[int(roundf(sy * 10.0))] = true
			var c: Color = inst["col"] as Color
			sum_c += c
			var lum := c.get_luminance()
			min_lum = minf(min_lum, lum)
			max_lum = maxf(max_lum, lum)
		check(
			max_top_y <= BuildingRuinFx.MAX_STUB_HEIGHT + 0.12,
			(
				"Ruin wall stubs stay low (%.2f m <= %.2f m)"
				% [max_top_y, BuildingRuinFx.MAX_STUB_HEIGHT]
			)
		)
		check(
			distinct_h.size() >= 4,
			"Ruin has varied broken wall stub and rubble heights (%d buckets)" % distinct_h.size()
		)
		var mean_c := sum_c / float(mm.instance_count)
		mean_colors.append(mean_c)
		check(
			mean_c.get_luminance() > 0.25,
			"Ruin palette is not uniform black (mean lum=%.3f)" % mean_c.get_luminance()
		)
		check(
			max_lum - min_lum > 0.08,
			"Ruin mixes wall concrete, secondary cladding, and dark girders"
		)
	var c_diff := Vector3(
		mean_colors[0].r - mean_colors[1].r,
		mean_colors[0].g - mean_colors[1].g,
		mean_colors[0].b - mean_colors[1].b
	)
	check(c_diff.length() > 0.02, "Refinery and War Factory ruins keep distinct building palettes")
	holder.queue_free()
	await tree.process_frame


func test_nameplate_declutter_reduces_overlaps_and_keeps_selected_and_target_labels() -> void:
	var svp := SubViewport.new()
	svp.size = Vector2i(1600, 900)
	svp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	tree.root.add_child(svp)
	var main := await _start_crossroads(BridgeScenario.SCENARIO_SEED, svp)
	var game: Game = main.get_node("Game")
	var cam: RtsCamera = main.get_node("RtsCamera")
	var pi: PlayerInput = main.get_node("UI/PlayerInput")
	var runner := BridgeScenario.ScenarioRunner.new()
	runner.setup_sim(game.sim)
	var us_all: Array[int] = runner.ids["us_all"] as Array[int]
	pi.select(us_all)
	for t: int in 46:
		runner.apply_tick_orders(game.sim, t)
		game.step_once()
	var br_w := WorldSpace.cell_center(BridgeScenario.BRIDGE_CELL)
	cam.focus(br_w)
	cam.set_zoom(32.0, true)
	await _frames(3)
	var sel_lookup := {}
	for uid: int in us_all:
		sel_lookup[uid] = true
	var vp_rect := Rect2(Vector2.ZERO, Vector2(1600.0, 900.0))
	var entries := NameplateLayout.compute(
		game.sim, 1.0, 0, cam.camera, vp_rect, sel_lookup, -1, false
	)
	check(entries.size() >= 8, "Bridge crossing produces active unit nameplates")
	var after_overlaps := NameplateLayout.count_overlaps(entries, 0.0)
	check_eq(after_overlaps, 0, "Decluttered nameplate layout has zero overlapping labels")
	var raw_rects: Array[Rect2] = []
	for item: Dictionary in entries:
		var scr: Vector2 = item["screen"]
		var r := Rect2(Vector2(roundf(scr.x - 41.0), roundf(scr.y - 46.0)), Vector2(82.0, 24.0))
		raw_rects.append(r)
	var raw_overlaps := 0
	for i: int in raw_rects.size():
		for j: int in range(i + 1, raw_rects.size()):
			if raw_rects[i].intersects(raw_rects[j]):
				raw_overlaps += 1
	check(
		raw_overlaps > 0,
		"Dense bridge crossing would overlap without declutter (%d)" % raw_overlaps
	)
	var full_ids := {}
	var compact_count := 0
	var area_after := 0.0
	for item: Dictionary in entries:
		var rect: Rect2 = item["rect"]
		area_after += rect.size.x * rect.size.y
		if bool(item["full"]):
			full_ids[int(item["id"])] = true
		else:
			compact_count += 1
	for uid: int in us_all:
		var e := game.sim.get_entity(uid)
		if e != null and not e.dead:
			check(full_ids.has(uid), "Selected unit %d keeps full nameplate" % uid)
			if e.order == Entity.Order.ATTACK and e.target_id >= 0:
				var te := game.sim.get_entity(e.target_id)
				if te != null and not te.dead:
					check(
						full_ids.has(e.target_id),
						"Active target %d keeps full nameplate" % e.target_id
					)
	check(compact_count > 0, "Unselected background enemies demote to compact bars")
	check(
		area_after < float(entries.size()) * 82.0 * 24.0,
		"Decluttered layout reduces total screen area occupied by labels"
	)
	for t: int in range(46, BridgeScenario.TOTAL_TICKS):
		runner.apply_tick_orders(game.sim, t)
		game.step_once()
	check_eq(
		game.sim.state_hash(),
		12405951,
		"Phase B HUD/layout changes preserve exact Crossroads bridge lockstep hash"
	)
	svp.queue_free()
	await _frames(2)


func test_overlay_policy_shared_by_hud_and_capture_with_independent_toggles() -> void:
	var main := await _start_crossroads(4305)
	var game: Game = main.get_node("Game")
	var world: WorldView = main.get_node("WorldView")
	var cam: RtsCamera = main.get_node("RtsCamera")
	var sidebar: Sidebar = main.get_node("UI/Sidebar")
	var hud: Hud = main.get_node("UI/Hud")
	var pi: PlayerInput = main.get_node("UI/PlayerInput")
	cam.set_zoom(40.0, true)
	var tank := game.sim.spawn_unit("abrams", 0, Vector2i(30, 30))
	var ew_own := game.sim.spawn_unit("ew_truck", 0, Vector2i(31, 30))
	ew_own.deployed = true
	var ew_hidden := game.sim.spawn_unit("ew_truck", 1, Vector2i(84, 14))
	ew_hidden.deployed = true
	ew_hidden.order = Entity.Order.IDLE
	game.sim.fog.refresh(game.sim)
	pi.select([tank.id, ew_own.id])
	game.sim.issue(Command.make(Command.Type.MOVE, 0, [tank.id], Vector2i(36, 30)))
	game.step_once()
	world.strike_fx.update_from(game.sim, 1.0, 0.05, 0)
	await _frames(2)
	var hash_before := game.sim.state_hash()
	check_eq(
		world.strike_fx.active_ew_ring_count(),
		1,
		"Visible friendly Krasukha shows EW dome while hidden enemy Krasukha stays fog-culled"
	)

	var help_panel: Control = hud.get_child(2) as Control
	OverlayPolicy.set_live_layer(OverlayPolicy.LAYER_SCREEN_WIDGETS, false)
	await _frames(2)
	check(
		not sidebar.visible and not help_panel.visible,
		"Screen widgets toggle hides Sidebar and Hud panels"
	)
	check(
		OverlayPolicy.world_labels_alpha() > 0.5, "Other layers remain on when screen widgets off"
	)
	OverlayPolicy.set_live_layer(OverlayPolicy.LAYER_SCREEN_WIDGETS, true)
	await _frames(2)
	check(sidebar.visible and help_panel.visible, "Screen widgets toggle restores Sidebar and Hud")

	OverlayPolicy.set_live_layer(OverlayPolicy.LAYER_WORLD_LABELS, false)
	check_eq(OverlayPolicy.world_labels_alpha(), 0.0, "World labels toggle zeros label alpha")
	OverlayPolicy.set_live_layer(OverlayPolicy.LAYER_WORLD_LABELS, true)

	OverlayPolicy.set_live_layer(OverlayPolicy.LAYER_ORDER_LINES, false)
	check_eq(OverlayPolicy.order_lines_alpha(), 0.0, "Order lines toggle zeros order-line alpha")
	OverlayPolicy.set_live_layer(OverlayPolicy.LAYER_ORDER_LINES, true)

	OverlayPolicy.set_live_layer(OverlayPolicy.LAYER_SELECTION_RINGS, false)
	check_eq(OverlayPolicy.selection_rings_alpha(), 0.0, "Selection rings toggle zeros ring alpha")
	OverlayPolicy.set_live_layer(OverlayPolicy.LAYER_SELECTION_RINGS, true)

	OverlayPolicy.set_live_layer(OverlayPolicy.LAYER_RANGE_RINGS, false)
	check_eq(OverlayPolicy.range_rings_alpha(), 0.0, "Range rings toggle zeros range alpha")

	OverlayPolicy.set_live_layer(OverlayPolicy.LAYER_THREAT_RINGS, false)
	world.strike_fx.sync_overlay_policy()
	check_eq(OverlayPolicy.threat_rings_alpha(), 0.0, "Threat rings toggle zeros EW/warning alpha")
	OverlayPolicy.set_live_layer(OverlayPolicy.LAYER_THREAT_RINGS, true)

	OverlayPolicy.set_capture_mode(OverlayPolicy.Mode.CINEMATIC_CAPTURE)
	await _frames(2)
	check(not sidebar.visible and not help_panel.visible, "Cinematic capture hides screen widgets")
	check_eq(OverlayPolicy.world_labels_alpha(), 0.0, "Cinematic capture hides world labels")
	check_eq(OverlayPolicy.order_lines_alpha(), 0.0, "Cinematic capture hides order lines")
	check_eq(OverlayPolicy.selection_rings_alpha(), 0.0, "Cinematic capture hides selection rings")
	check_eq(OverlayPolicy.range_rings_alpha(), 0.0, "Cinematic capture hides range rings")
	check_eq(OverlayPolicy.threat_rings_alpha(), 0.0, "Cinematic capture hides threat rings")
	check_eq(pi.selected.size(), 2, "Capture mode leaves player selection untouched")
	check_eq(game.sim.state_hash(), hash_before, "Overlay mode changes never touch sim state")

	OverlayPolicy.clear_override()
	await _frames(2)
	check(sidebar.visible and help_panel.visible, "Clearing capture override restores live HUD")
	check(
		not OverlayPolicy.is_live_layer_enabled(OverlayPolicy.LAYER_RANGE_RINGS),
		"Clearing capture override preserves player's authoritative live toggle preferences"
	)
	OverlayPolicy.reset()
	main.queue_free()
	await _frames(2)


func test_camera_near_plane_zoom_limits_reversal_tree_fade_and_bridge_picking() -> void:
	check(
		absf(CameraMotion.near_plane_for_zoom(4.0) - CameraMotion.NEAR_CLOSE) < 0.01,
		"Near plane tightens to %.2f m at 4 m close zoom" % CameraMotion.NEAR_CLOSE
	)
	check(
		CameraMotion.near_plane_for_zoom(40.0) >= 0.60,
		"Near plane expands cleanly at 40 m strategic zoom"
	)
	check(
		CameraMotion.near_plane_for_zoom(80.0) < RtsCamera.MIN_CAM_HEIGHT,
		"Near plane stays strictly below minimum camera clearance height"
	)

	var vel := Vector2.ZERO
	for _i: int in 10:
		vel = CameraMotion.step_pan_velocity(vel, Vector2(1.0, 0.0), 40.0, 0.033)
	check(vel.x > 10.0, "Rapid pan builds positive X velocity")
	vel = CameraMotion.step_pan_velocity(vel, Vector2(-1.0, 0.0), 40.0, 0.033)
	check(vel.x <= 0.0, "Instant pan reversal zeros opposing momentum with zero overshoot")
	for _i: int in 15:
		vel = CameraMotion.step_pan_velocity(vel, Vector2.ZERO, 40.0, 0.033)
	check(vel.length() < 0.05, "Releasing pan keys settles rapidly without drift")

	var z := 40.0
	var prev_z := z
	for _i: int in 25:
		z = CameraMotion.step_log_zoom(z, RtsCamera.MIN_ZOOM, RtsCamera.ZOOM_DAMP, 0.033)
		check(z <= prev_z and z >= RtsCamera.MIN_ZOOM, "Log zoom converges monotonically inward")
		prev_z = z
	check(z < 6.0, "Log zoom reaches close band smoothly")

	var lift := CameraMotion.step_safe_lift(0.0, 2.0, 0.05, false)
	var drop := CameraMotion.step_safe_lift(2.0, 0.0, 0.05, false)
	check(lift > 0.5 and (2.0 - drop) < lift, "Obstacle lift rises faster than release")

	var tc := Camera3D.new()
	CameraMotion.shake_enabled = false
	CameraMotion.apply_shake(tc, 1.0, 1.2, 0.85, 0.03)
	check_eq(tc.position, Vector3.ZERO, "Shake toggle suppresses offset")
	CameraMotion.shake_enabled = true
	CameraMotion.reduced_motion = true
	CameraMotion.apply_shake(tc, 1.0, 1.2, 0.85, 0.03)
	check_eq(tc.position, Vector3.ZERO, "Reduced motion suppresses shake")
	CameraMotion.reduced_motion = false
	CameraMotion.apply_shake(tc, 1.0, 1.2, 0.85, 0.03)
	check(tc.position.length() > 0.01, "Shake applies bounded offset when enabled")
	tc.free()

	var main := await _start_crossroads(4201)
	var world: WorldView = main.get_node("WorldView")
	var cam: RtsCamera = main.get_node("RtsCamera")
	await _frames(2)

	cam.set_zoom(0.5, true)
	check(cam.zoom >= RtsCamera.MIN_ZOOM, "RtsCamera clamps zoom above MIN_ZOOM")
	cam.set_zoom(250.0, true)
	check(cam.zoom <= RtsCamera.MAX_ZOOM, "RtsCamera clamps zoom below MAX_ZOOM")

	var br_w := WorldSpace.cell_center(BridgeScenario.BRIDGE_CELL)
	cam.focus(br_w)
	cam.set_zoom(32.0, true)
	await _frames(2)
	var deck_pt := Vector3(br_w.x, BridgeView.DECK_TOP_Y, br_w.z)
	var deck_scr := cam.camera.unproject_position(deck_pt)
	var picked := cam.ground_point(deck_scr)
	check(
		Vector2(picked.x - br_w.x, picked.z - br_w.z).length() < 0.35,
		(
			"Bridge-aware cursor picking hits bridge deck accurately (err=%.2f)"
			% Vector2(picked.x - br_w.x, picked.z - br_w.z).length()
		)
	)

	var found_mp: Array[Node] = world.find_children("*", "MapProps", true, false)
	check(not found_mp.is_empty(), "Temperate Crossroads builds MapProps")
	var dither_mats := 0
	if not found_mp.is_empty():
		var mp: MapProps = found_mp[0] as MapProps
		for mm_node: MultiMeshInstance3D in mp.multimeshes:
			if not mm_node.name.begins_with("Prop_Conifers") or mm_node.multimesh == null:
				continue
			var mesh := mm_node.multimesh.mesh
			for si: int in mesh.get_surface_count():
				var m := mesh.surface_get_material(si) as BaseMaterial3D
				if m != null and m.distance_fade_mode == BaseMaterial3D.DISTANCE_FADE_PIXEL_DITHER:
					dither_mats += 1
	check(dither_mats > 0, "Temperate conifer crowns use pixel-dither camera proximity fade")
	main.queue_free()
	await _frames(2)


func _start_crossroads(seed_val: int, parent: Node = null) -> Node:
	ModelLibrary.clear_cache()
	UiTheme.clear_cache()
	OverlayPolicy.reset()
	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	var host := parent if parent != null else tree.root
	host.add_child(main)
	await _frames(2)
	main.call(
		"start",
		"usa",
		0,
		seed_val,
		false,
		"auto",
		"temperate",
		AiDifficulty.NORMAL,
		MapData.MAP_CROSSROADS
	)
	var cam: RtsCamera = main.get_node("RtsCamera")
	var game: Game = main.get_node("Game")
	cam.cancel_fly_in()
	cam.edge_scroll = false
	game.paused = true
	return main


func _frames(n: int) -> void:
	for _i: int in n:
		await tree.process_frame
