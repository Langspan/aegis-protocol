## Headless verification of the dark industrial UI theme, 3D portrait icons,
## tabbed sidebar production/cancel refunds, selection panel, and order feedback.
extends TestCase

const MAIN_SCENE := "res://scenes/main.tscn"


func test_ui_theme_applied_to_sidebar_hud_and_spectate_controls() -> void:
	ModelLibrary.clear_cache()
	UiTheme.clear_cache()
	var base_theme := UiTheme.load_theme()
	check(base_theme != null, "UiTheme.load_theme() should load aegis_theme.tres")
	check(
		base_theme.get_stylebox("normal", "Button") is StyleBoxFlat,
		"theme should define StyleBoxFlat for Button normal"
	)
	check(
		base_theme.get_stylebox("hover", "Button") is StyleBoxFlat,
		"theme should define StyleBoxFlat for Button hover"
	)
	check(
		base_theme.get_stylebox("disabled", "Button") is StyleBoxFlat,
		"theme should define StyleBoxFlat for Button disabled"
	)
	check(
		base_theme.get_stylebox("panel", "PanelContainer") is StyleBoxFlat,
		"theme should define StyleBoxFlat for PanelContainer"
	)
	check(
		base_theme.get_stylebox("fill", "ProgressBar") is StyleBoxFlat,
		"theme should define StyleBoxFlat for ProgressBar fill"
	)

	for def_id: String in Rules.all_ids():
		var tex := UiTheme.icon_for_def(def_id, "usa")
		check(tex != null, "3D portrait icon should exist for %s" % def_id)
	for pid: String in ["tomahawk", "kinzhal", "b2_strike", "iskander"]:
		var stex := UiTheme.icon_for_strike(pid)
		check(stex != null, "3D portrait icon should exist for strike %s" % pid)

	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	tree.root.add_child(main)
	await tree.process_frame
	main.call("start", "usa", 0, 7, false)
	await tree.process_frame
	var sidebar: Sidebar = main.get_node("UI/Sidebar")
	var hud: Hud = main.get_node("UI/Hud")

	check(sidebar.theme != null, "Sidebar should have custom theme applied")
	check(hud.theme != null, "Hud should have custom theme applied")
	var shell_sb := sidebar.get_theme_stylebox("panel") as StyleBoxFlat
	check(shell_sb != null, "Sidebar should use StyleBoxFlat shell")
	if shell_sb != null:
		check(shell_sb.bg_color.v < 0.20, "Sidebar shell background should be dark gunmetal")
	check_eq(sidebar.tab_count(), 6, "Sidebar should have all 6 production tabs")
	var buttons := sidebar.production_buttons()
	check(buttons.size() >= 18, "Sidebar should populate production portrait buttons")
	for did: String in buttons:
		var tile := buttons[did] as ProductionButton
		check(tile != null, "Button %s should be a ProductionButton" % did)
		if tile != null:
			check(
				tile.get_theme_stylebox("panel") is StyleBoxFlat,
				"ProductionButton %s should have dark industrial StyleBoxFlat" % did
			)

	main.call("start", "usa", 0, 7, true)
	await tree.process_frame
	var spectate := sidebar.find_child("SpectatePanel", true, false) as SpectatePanel
	check(spectate != null and spectate.visible, "SpectatePanel should be visible in spectate mode")
	if spectate != null and spectate.get_child_count() > 0:
		var first_card := spectate.get_child(0) as PanelContainer
		check(
			first_card != null and first_card.get_theme_stylebox("panel") is StyleBoxFlat,
			"SpectatePanel cards should use dark industrial StyleBoxFlat"
		)

	main.queue_free()
	await tree.process_frame
	UiTheme.clear_cache()
	ModelLibrary.clear_cache()


func test_sidebar_queue_cancel_refunds_and_selection_panel_updates() -> void:
	ModelLibrary.clear_cache()
	UiTheme.clear_cache()
	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	tree.root.add_child(main)
	await tree.process_frame
	main.call("start", "usa", 0, 7, false)
	await tree.process_frame
	var game: Game = main.get_node("Game")
	var sidebar: Sidebar = main.get_node("UI/Sidebar")
	var input: PlayerInput = main.get_node("UI/PlayerInput")
	game.paused = true
	var sim := game.sim
	sim.spawn_building("construction_yard", 0, Vector2i(14, 14))
	sim.spawn_building("power_plant", 0, Vector2i(18, 14))
	sim.spawn_building("refinery", 0, Vector2i(14, 18))
	sim.spawn_building("radar", 0, Vector2i(22, 14))
	var wf := sim.spawn_building("war_factory", 0, Vector2i(18, 18))
	SimEconomy.refresh_owned(sim)
	var p0: PlayerState = sim.players[0]
	p0.credits = 3000
	var start_credits := p0.credits
	sidebar.set("_refresh", 0.0)
	sidebar.call("_process", 0.2)

	sidebar.select_tab(3)
	check_eq(sidebar.active_tab_index(), 3, "select_tab(3) should activate Vehicles tab")
	sidebar.call("_on_build_clicked", "abrams")
	for i: int in 45:
		game.step_once()
	check(p0.credits < start_credits, "queuing Abrams should deduct credits as production advances")
	check(p0.progress_percent(EntityDef.Category.VEHICLE) > 0, "Abrams progress should be > 0%")
	sidebar.set("_refresh", 0.0)
	sidebar.call("_process", 0.2)
	check(sidebar.is_queue_strip_visible(), "active queue strip should be visible while building")

	sidebar.call("_on_cancel_clicked", "abrams")
	game.step_once()
	check_eq(p0.credits, start_credits, "cancelling production must refund all paid credits")
	check(p0.queue(EntityDef.Category.VEHICLE).is_empty(), "cancelled queue should be empty")

	var abrams := sim.spawn_unit("abrams", 0, Vector2i(22, 22))
	abrams.vet_rank = 2
	abrams.xp = 2200
	var ifv := sim.spawn_unit("ifv", 0, Vector2i(23, 22))
	input.select([abrams.id])
	check(sidebar.info_text().contains("M1A2 Abrams"), "selection panel should show selected unit")
	check(sidebar.info_text().contains("Hardened"), "selection panel should show veterancy rank")
	var sel_panel := sidebar.selection_panel()
	check(not sel_panel.is_collapsed(), "selection panel should start expanded")
	sel_panel.set_collapsed(true)
	check(sel_panel.is_collapsed(), "selection panel should support collapsing")
	sel_panel.set_collapsed(false)

	input.select([abrams.id, ifv.id])
	check(sidebar.info_text().contains("2 selected"), "multi-selection should report unit count")
	sidebar.call("_on_filter_def_clicked", "abrams")
	check_eq(input.selected.size(), 1, "clicking unit type in task force should filter selection")
	check_eq(input.selected[0], abrams.id, "filtered selection should keep only Abrams")

	sim.spawn_building("airfield", 0, Vector2i(24, 14))
	sim.spawn_building("tech_center", 0, Vector2i(24, 19))
	SimEconomy.refresh_owned(sim)
	check(p0.low_power(), "extra buildings should push player into low power")
	input.select([wf.id])
	sidebar.set("_refresh", 0.0)
	sidebar.call("_process", 0.2)
	check(
		sidebar.is_low_power_banner_visible(),
		"low power banner should show when power is insufficient"
	)

	main.queue_free()
	await tree.process_frame
	UiTheme.clear_cache()
	ModelLibrary.clear_cache()


func test_order_feedback_shift_preview_and_attack_lines() -> void:
	var sim := Sim.new()
	sim.setup(7, ["usa", "russia"], [false, true])
	var tank := sim.spawn_unit("abrams", 0, Vector2i(16, 16))
	var fb := OrderFeedback.new()
	fb.record_order("move", [tank.id], Vector3(40.0, 0.0, 40.0))
	fb.record_order("attack", [tank.id], Vector3(50.0, 0.0, 50.0), 99)
	check_eq(fb.active_line_count(), 2, "OrderFeedback should track recorded move and attack lines")
	fb.step(OrderFeedback.ORDER_LINE_DURATION + 0.1)
	check_eq(fb.active_line_count(), 0, "OrderFeedback lines should expire after duration")

	tank.order = Entity.Order.MOVE
	tank.goal = Vector2i(20, 20)
	var segs := OrderFeedback.compute_preview_segments(sim, [tank.id], Vector3(56.0, 0.0, 56.0))
	check_eq(segs.size(), 1, "shift preview should produce one segment per selected unit")
	if not segs.is_empty():
		var from_pt: Vector3 = segs[0]["from"]
		var expected_goal := WorldSpace.cell_center(Vector2i(20, 20))
		check(
			absf(from_pt.x - expected_goal.x) < 0.05 and absf(from_pt.z - expected_goal.z) < 0.05,
			"moving unit shift preview should chain from its current move goal"
		)

	var cam := RtsCamera.new()
	tree.root.add_child(cam)
	cam.zoom = 40.0
	check(absf(Hud.zoom_t_for(cam) - 1.0) < 0.01, "Hud.zoom_t_for should be 1.0 at 40 m")
	cam.zoom = 12.0
	check(absf(Hud.zoom_t_for(cam)) < 0.01, "Hud.zoom_t_for should be 0.0 at close zoom <= 14 m")
	cam.queue_free()
	await tree.process_frame


func test_sidebar_progressive_disclosure_detail_card_via_real_input() -> void:
	ModelLibrary.clear_cache()
	UiTheme.clear_cache()
	var vp := tree.root
	vp.size = Vector2i(1920, 1080)
	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	vp.add_child(main)
	await tree.process_frame
	main.call("start", "usa", 0, 7, false)
	await tree.process_frame
	await tree.process_frame
	var game: Game = main.get_node("Game")
	var sidebar: Sidebar = main.get_node("UI/Sidebar")
	game.paused = true
	var sim := game.sim
	sim.spawn_building("construction_yard", 0, Vector2i(14, 14))
	SimEconomy.refresh_owned(sim)
	var p0: PlayerState = sim.players[0]
	p0.credits = 2000
	sidebar.set("_refresh", 0.0)
	sidebar.call("_process", 0.2)
	await tree.process_frame

	var card := sidebar.detail_card()
	check(not card.visible, "detail card should stay hidden before hovering or clicking an item")

	await _push_click(vp, sidebar.tab_button(0), MOUSE_BUTTON_LEFT)
	check_eq(sidebar.active_tab_index(), 0, "real click on Structures tab should activate tab 0")

	var buttons := sidebar.production_buttons()
	var pp_def := Rules.get_def("power_plant")
	var pp_secs := Fx.div(pp_def.build_ticks + Rules.TICKS_PER_SECOND - 1, Rules.TICKS_PER_SECOND)
	var pp_tile: ProductionButton = buttons["power_plant"]
	await _push_hover(vp, pp_tile)
	check(card.visible, "hovering Power Plant tile via real input should open detail card")
	var pp_txt := card.summary_text()
	check(
		pp_txt.contains(pp_def.description),
		"detail card should show Rules description for Power Plant"
	)
	check(pp_txt.contains("+100 power"), "Power Plant detail card should show +100 power grant")
	check(pp_txt.contains("Unlocks:"), "Power Plant detail card should list what it unlocks")
	check(pp_txt.contains("Refinery"), "Power Plant unlocks should include Refinery")
	check(
		pp_txt.contains("$%d" % pp_def.cost) and pp_txt.contains("Build %ds" % pp_secs),
		"detail card shows cost & time"
	)
	check(pp_txt.contains("Requires:"), "detail card should show prerequisites")

	var wf_tile: ProductionButton = buttons["war_factory"]
	await _push_click(vp, wf_tile, MOUSE_BUTTON_LEFT)
	check_eq(card.current_item_id(), "war_factory", "clicking locked War Factory pins its card")
	check(card.summary_text().contains("MISSING"), "locked War Factory card marks MISSING prereq")
	check(
		p0.queue(EntityDef.Category.STRUCTURE).is_empty(),
		"clicking locked War Factory should not queue production"
	)

	var before_credits := p0.credits
	await _push_click(vp, pp_tile, MOUSE_BUTTON_LEFT)
	for i: int in 20:
		game.step_once()
	check(p0.credits < before_credits, "real left-click on Power Plant should queue & spend")
	await _push_click(vp, pp_tile, MOUSE_BUTTON_RIGHT)
	game.step_once()
	check_eq(p0.credits, before_credits, "real right-click on Power Plant should cancel & refund")

	await _push_click(vp, sidebar.tab_button(2), MOUSE_BUTTON_LEFT)
	check_eq(sidebar.active_tab_index(), 2, "real click on Infantry tab should activate tab 2")
	check(not card.visible, "switching tabs via real click should clear previous detail card")

	var rifle_tile: ProductionButton = buttons["rifleman"]
	await _push_hover(vp, rifle_tile)
	check(card.visible, "hovering Rifle Squad tile via real input should open detail card")
	var rifle_txt := card.summary_text()
	check(
		rifle_txt.contains(Rules.get_def("rifleman").description),
		"Rifle Squad detail card should show Rules description"
	)
	check(
		rifle_txt.contains("Strong vs:") and rifle_txt.contains("Weak vs:"),
		"combat unit detail card should list Strong vs and Weak vs matchups"
	)

	main.queue_free()
	await tree.process_frame
	UiTheme.clear_cache()
	ModelLibrary.clear_cache()


func _push_hover(vp: Viewport, ctrl: Control) -> void:
	var pos := ctrl.get_global_rect().get_center()
	var mm := InputEventMouseMotion.new()
	mm.position = pos
	mm.global_position = pos
	vp.push_input(mm)
	await tree.process_frame


func _push_click(vp: Viewport, ctrl: Control, button: MouseButton) -> void:
	var pos := ctrl.get_global_rect().get_center()
	var mm := InputEventMouseMotion.new()
	mm.position = pos
	mm.global_position = pos
	vp.push_input(mm)
	var down := InputEventMouseButton.new()
	down.button_index = button
	down.pressed = true
	down.position = pos
	down.global_position = pos
	vp.push_input(down)
	var up := InputEventMouseButton.new()
	up.button_index = button
	up.pressed = false
	up.position = pos
	up.global_position = pos
	vp.push_input(up)
	await tree.process_frame
