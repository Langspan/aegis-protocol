## End-to-end human-like playthrough bot using real input events only.
## Windowed: godot --path . -s res://tools/playthrough_bot.gd -- <out_dir>
## Also invoked headlessly by tests/test_playthrough.gd via BotRunner.
extends SceneTree

const MAIN_SCENE := "res://scenes/main.tscn"
const THREE_MIN_TICKS := 2700
const MIN_WINDOWED_FPS := 20.0
const SAFE_POS := Vector2(600.0, 540.0)
const InputLib := preload("res://tools/playthrough_input.gd")


class BotRunner:
	extends RefCounted
	var io: RefCounted
	var main: Node
	var game: Game
	var world: WorldView
	var cam: RtsCamera
	var input: PlayerInput
	var sidebar: Sidebar
	var hud: Hud
	var start_menu: StartMenu
	var steps: Array[Dictionary] = []
	var fps_info: Dictionary = {}
	var _spy := InputLib.ErrorSpy.new()

	func _init(scene_tree: SceneTree, capture_dir: String, is_headless: bool) -> void:
		io = InputLib.new(scene_tree, capture_dir, is_headless)

	func run_all() -> Dictionary:
		var old_size: Vector2i = io.tree.root.size
		io.tree.root.size = InputLib.VIEWPORT_SIZE
		OS.add_logger(_spy)
		main = (load(MAIN_SCENE) as PackedScene).instantiate()
		io.tree.root.add_child(main)
		await io.frames(4)
		game = main.get_node("Game")
		world = main.get_node("WorldView")
		cam = main.get_node("RtsCamera")
		input = main.get_node("UI/PlayerInput")
		sidebar = main.get_node("UI/Sidebar")
		hud = main.get_node("UI/Hud")
		start_menu = main.get_node("UI/StartMenu")
		io.bind(game, world, cam)
		await _step_1_start_menu()
		await _step_2_camera()
		await _step_3_deploy_mcv()
		await _step_4_build_base()
		await _step_5_infantry_queue()
		await _step_6_box_select_move_attack_move()
		await _step_7_groups_shift_stop()
		await _step_8_building_rally()
		await _step_9_spectator_and_cinematic()
		await _step_10_three_min_sim_and_perf()
		OS.remove_logger(_spy)
		main.queue_free()
		await io.frames(2)
		io.tree.root.size = old_size
		UiTheme.clear_cache()
		ModelLibrary.clear_cache()
		return {"steps": steps, "errors": _spy.errors, "fps": fps_info}

	func _rec(num: int, title: String, bad: Array[String], ok_msg: String) -> void:
		var ok := bad.is_empty()
		var detail := ok_msg if ok else "; ".join(bad)
		steps.append({"num": num, "title": title, "ok": ok, "detail": detail})
		print("[%s] Step %d: %s — %s" % ["PASS" if ok else "FAIL", num, title, detail])

	func _step_1_start_menu() -> void:
		var bad: Array[String] = []
		if hud.visible:
			bad.append("HUD visible on StartMenu")
		await io.shot("01_start_menu")
		var btn: Button = null
		for n: Node in start_menu.find_children("*", "Button", true, false):
			if (n as Button).text == "Start skirmish":
				btn = n as Button
				break
		if btn == null:
			bad.append("Start skirmish button not found")
		else:
			await io.push_click(btn.get_global_rect().get_center())
			if cam.is_flying_in():
				await io.push_key(KEY_ESCAPE)
			await io.push_motion(SAFE_POS)
			if (
				not game.is_running()
				or start_menu.visible
				or not sidebar.visible
				or not hud.visible
			):
				bad.append("match UI did not activate")
			elif game.sim.players[0].is_ai or not game.sim.players[1].is_ai:
				bad.append("expected human vs AI match")
			elif io.entities(false, "mcv").is_empty():
				bad.append("no starting MCV")
		await io.shot("01b_match_started")
		_rec(1, "Start menu", bad, "running=true menu_vis=false")

	func _step_2_camera() -> void:
		await io.push_motion(SAFE_POS)
		var z0 := cam.zoom
		await io.push_wheel(SAFE_POS, MOUSE_BUTTON_WHEEL_UP, 3)
		var z_in := cam.zoom
		await io.push_wheel(SAFE_POS, MOUSE_BUTTON_WHEEL_DOWN, 5)
		var z_out := cam.zoom
		var g_zoom: Vector2 = await io.push_gestures(SAFE_POS, 1.4, 5.0)
		var z_pinch := g_zoom.x
		var z_pan := g_zoom.y
		var p_arr := cam.position
		await io.hold_key(KEY_RIGHT, 10)
		var arr_dx := cam.position.x - p_arr.x
		var p_edge := cam.position
		await io.push_motion(Vector2(3.0, 540.0))
		await io.frames(10)
		var edge_dx := cam.position.x - p_edge.x
		await io.push_motion(SAFE_POS)
		await io.push_key(KEY_H)
		if cam.zoom > 44.0:
			await io.push_wheel(SAFE_POS, MOUSE_BUTTON_WHEEL_UP, 2)
		elif cam.zoom < 34.0:
			await io.push_wheel(SAFE_POS, MOUSE_BUTTON_WHEEL_DOWN, 2)
		await io.shot("02_camera")
		var bad: Array[String] = []
		if not (z_in < z0 - 0.5 and z_out > z_in + 0.5):
			bad.append("wheel zoom %.1f->%.1f->%.1f" % [z0, z_in, z_out])
		if not (z_pinch < z_out - 0.5 and z_pan > z_pinch + 0.5):
			bad.append("trackpad %.1f->%.1f->%.1f" % [z_out, z_pinch, z_pan])
		if not (arr_dx > 0.5 and edge_dx < -0.5):
			bad.append("pan arrow=%.1f edge=%.1f" % [arr_dx, edge_dx])
		var msg := (
			"zoom %.1f->%.1f->%.1f->%.1f->%.1f arrow=%.1f edge=%.1f"
			% [z0, z_in, z_out, z_pinch, z_pan, arr_dx, edge_dx]
		)
		_rec(2, "Camera controls", bad, msg)

	func _step_3_deploy_mcv() -> void:
		var bad: Array[String] = []
		await io.push_key(KEY_H)
		var mcvs: Array[Entity] = io.entities(false, "mcv")
		if mcvs.is_empty():
			bad.append("no MCV found")
		else:
			var mcv := mcvs[0]
			await io.push_click(io.screen_of(WorldSpace.to_world(mcv.pos)))
			if input.selected != [mcv.id]:
				bad.append("MCV click did not select")
			await io.push_key(KEY_D)
			await io.wait_ticks(3)
			await io.wait_sidebar_refresh()
			if io.entities(true, "construction_yard").is_empty():
				bad.append("Construction Yard did not appear")
		await io.shot("03_deploy_mcv")
		var msg := "selected_mcv=true yards=%d" % io.entities(true, "construction_yard").size()
		_rec(3, "MCV deploy", bad, msg)

	func _step_4_build_base() -> void:
		var bad: Array[String] = []
		await io.push_click(sidebar.tab_button(0).get_global_rect().get_center())
		if sidebar.active_tab_index() != 0:
			bad.append("Structures tab not active")
		var pp: ProductionButton = sidebar.production_buttons()["power_plant"]
		await io.push_motion(pp.get_global_rect().get_center())
		var card := sidebar.detail_card()
		if not card.visible or card.current_item_id() != "power_plant":
			bad.append("detail card did not open on hover")
		await io.shot("04a_hover_power_plant")
		for def_id: String in ["power_plant", "refinery", "barracks"]:
			var err := await _build_and_place(def_id)
			if err != "":
				bad.append(err)
		await io.wait_sidebar_refresh()
		await io.push_motion(SAFE_POS)
		await io.shot("04b_base_built")
		_rec(4, "Build base structures", bad, "Power Plant, Refinery, Barracks placed")

	func _build_and_place(def_id: String) -> String:
		await io.wait_sidebar_refresh()
		var tile: ProductionButton = sidebar.production_buttons()[def_id]
		if tile.is_disabled:
			return "%s locked" % def_id
		await io.push_click(tile.get_global_rect().get_center())
		if not await io.wait_ready(def_id):
			return "%s not READY" % def_id
		await io.wait_sidebar_refresh()
		await io.push_click(tile.get_global_rect().get_center())
		if input.placing != def_id:
			return "%s not placing" % def_id
		var cy: Entity = io.entities(true, "construction_yard")[0]
		var cell: Vector2i = io.build_cell(def_id, cy.cell)
		if cell == Pathing.NO_CELL:
			return "no cell for %s" % def_id
		var def := Rules.get_def(def_id)
		var half := Vector3(def.footprint.x, 0.0, def.footprint.y) * WorldSpace.CELL_SIZE * 0.5
		await io.push_click(
			io.screen_of(Vector3(cell.x, 0.0, cell.y) * WorldSpace.CELL_SIZE + half)
		)
		await io.wait_ticks(3)
		return "" if not io.entities(true, def_id).is_empty() else "%s not placed" % def_id

	func _step_5_infantry_queue() -> void:
		var bad: Array[String] = []
		await io.push_click(sidebar.tab_button(2).get_global_rect().get_center())
		await io.wait_sidebar_refresh()
		if sidebar.active_tab_index() != 2:
			bad.append("Infantry tab not active")
		var pos := sidebar.production_buttons()["rifleman"].get_global_rect().get_center()
		var p := game.local_state()
		var cat := EntityDef.Category.INFANTRY
		await io.push_click(pos)
		await io.wait_ticks(20)
		var paid := int(p.paid.get(cat, 0))
		var cr0 := p.credits
		if paid <= 0:
			bad.append("no credits spent")
		await io.push_click(pos, MOUSE_BUTTON_RIGHT)
		await io.wait_ticks(2)
		if not p.queue(cat).is_empty() or p.credits < cr0 + paid:
			bad.append("cancel refund failed")
		var sq0: int = io.entities(false, "rifleman").size()
		await io.push_click(pos)
		await io.wait_sidebar_refresh()
		await io.push_click(pos)
		await io.wait_ticks(2)
		await io.wait_sidebar_refresh()
		await io.shot("05_infantry_queue")
		if p.queue(cat).size() != 2:
			bad.append("expected 2 queued, got %d" % p.queue(cat).size())
		await io.push_click(pos, MOUSE_BUTTON_RIGHT)
		await io.wait_ticks(2)
		if p.queue(cat).size() != 1:
			bad.append("right-click did not cancel second")
		await io.wait_ticks(Rules.get_def("rifleman").build_ticks + 20)
		if io.entities(false, "rifleman").size() <= sq0:
			bad.append("trained rifleman did not spawn")
		await io.push_motion(SAFE_POS)
		var msg := "refunded $%d, queue 2->1, trained squad" % paid
		_rec(5, "Infantry queue & cancel refund", bad, msg)

	func _step_6_box_select_move_attack_move() -> void:
		var bad: Array[String] = []
		var squads: Array[Entity] = io.entities(false, "rifleman", true)
		if squads.size() < 2:
			_rec(6, "Box select / move / attack-move", ["need >=2 squads"], "")
			return
		var box: Rect2 = InputLib.Query.box_for_units(io, squads)
		await io.push_drag(box.position, box.end)
		var sel: Array[Entity] = []
		for id: int in input.selected:
			var e := game.sim.get_entity(id)
			if e != null and e.def.id == "rifleman":
				sel.append(e)
		if sel.size() < 2:
			bad.append("box selected %d" % sel.size())
		await io.shot("06a_box_select")
		var starts: Dictionary[int, Vector2i] = {}
		for u: Entity in sel:
			starts[u.id] = u.pos
		var cen: Vector2i = InputLib.Query.centroid(sel)
		var mc: Vector2i = io.open_cell(cen, 5, 10)
		if mc == Pathing.NO_CELL:
			bad.append("no move cell")
		else:
			await io.push_click(io.screen_of(WorldSpace.cell_center(mc)), MOUSE_BUTTON_RIGHT)
			await io.wait_ticks(35)
			if InputLib.Query.count_moved(sel, starts) == 0:
				bad.append("squads did not move")
		await io.push_key(KEY_A)
		var am: Vector2i = io.open_cell(cen, 6, 12, mc)
		if not input.attack_move_armed or am == Pathing.NO_CELL:
			bad.append("A attack-move arm/cell failed")
		else:
			await io.push_click(io.screen_of(WorldSpace.cell_center(am)))
			await io.wait_ticks(2)
			if InputLib.Query.count_order(sel, Entity.Order.ATTACK_MOVE) == 0:
				bad.append("A+click did not issue ATTACK_MOVE")
		await io.shot("06b_move_attack_move")
		var msg := "selected=%d moved & attack-moved" % sel.size()
		_rec(6, "Box select / move / attack-move", bad, msg)

	func _step_7_groups_shift_stop() -> void:
		var bad: Array[String] = []
		var group_ids := input.selected.duplicate()
		if group_ids.is_empty():
			_rec(7, "Control groups / Shift+click / Stop", ["no units selected"], "")
			return
		await io.push_key(KEY_1, true)
		var cy: Entity = io.entities(true, "construction_yard")[0]
		var empty: Vector2i = io.open_cell(cy.cell, 4, 12)
		if empty != Pathing.NO_CELL:
			await io.push_click(io.screen_of(WorldSpace.cell_center(empty)))
		if not input.selected.is_empty():
			bad.append("empty click did not clear")
		await io.push_key(KEY_1)
		if input.selected != group_ids:
			bad.append("1 did not recall Ctrl+1")
		var pair: Array[Entity] = InputLib.Query.two_distinct_units(io)
		if pair.size() < 2:
			bad.append("need 2 clickable units")
		else:
			await io.push_click(io.screen_of(WorldSpace.to_world(pair[0].pos)))
			var p1_s: Vector2 = io.screen_of(WorldSpace.to_world(pair[1].pos))
			await io.push_click(p1_s, MOUSE_BUTTON_LEFT, true)
			if not (input.selected.has(pair[0].id) and input.selected.has(pair[1].id)):
				bad.append("Shift+click failed")
		await io.push_key(KEY_1)
		var far: Vector2i = io.open_cell(cy.cell, 8, 14)
		if far != Pathing.NO_CELL:
			await io.push_click(io.screen_of(WorldSpace.cell_center(far)), MOUSE_BUTTON_RIGHT)
			await io.wait_ticks(2)
		await io.push_key(KEY_S)
		await io.wait_ticks(2)
		for id: int in input.selected:
			var u := game.sim.get_entity(id)
			if u != null and not u.dead and u.order != Entity.Order.IDLE:
				bad.append("unit %d not stopped" % id)
				break
		await io.shot("07_groups_shift_stop")
		_rec(7, "Control groups / Shift+click / Stop", bad, "Ctrl+1/1, Shift+click, S verified")

	func _step_8_building_rally() -> void:
		var bad: Array[String] = []
		var bars: Array[Entity] = io.entities(true, "barracks")
		if bars.is_empty():
			_rec(8, "Building rally point", ["no Barracks"], "")
			return
		var bar := bars[0]
		var click_pos: Vector2 = InputLib.Query.clickable_building_pos(io, bar)
		if click_pos.x < 0.0:
			bad.append("no clickable Barracks cell")
		else:
			await io.push_click(click_pos)
			var rally: Vector2i = io.open_cell(bar.cell, 4, 9, bar.rally)
			if input.selected != [bar.id] or rally == Pathing.NO_CELL:
				bad.append("Barracks select/rally cell failed")
			else:
				await io.push_click(io.screen_of(WorldSpace.cell_center(rally)), MOUSE_BUTTON_RIGHT)
				await io.wait_ticks(2)
				if bar.rally != rally:
					bad.append("rally mismatch")
		await io.shot("08_rally_point")
		_rec(8, "Building rally point", bad, "Barracks rally=%s" % bar.rally)

	func _step_9_spectator_and_cinematic() -> void:
		var bad: Array[String] = []
		await io.push_key(KEY_V)
		var p0 := cam.spectator.pos
		await io.hold_key(KEY_W, 10)
		await io.hold_key(KEY_D, 6)
		var dist := cam.spectator.pos.distance_to(p0)
		if not cam.is_spectator() or dist < 0.5:
			bad.append("spectator V/WASD failed (dist=%.2f)" % dist)
		await io.shot("09a_spectator")
		await io.push_key(KEY_V)
		if cam.is_spectator():
			bad.append("V did not exit spectator")
		await io.push_key(KEY_C)
		await io.frames(4)
		if not cam.is_cinematic():
			bad.append("C did not enter cinematic")
		await io.shot("09b_cinematic")
		await io.push_key(KEY_C)
		if cam.is_cinematic():
			bad.append("C did not exit cinematic")
		_rec(9, "Spectator WASD & cinematic toggle", bad, "spectator flew %.1fm, V/C OK" % dist)

	func _step_10_three_min_sim_and_perf() -> void:
		var bad: Array[String] = []
		var t0 := game.sim.tick
		await io.wait_ticks(THREE_MIN_TICKS, 60.0)
		var dt := game.sim.tick - t0
		if dt < THREE_MIN_TICKS:
			bad.append("only %d ticks" % dt)
		if not io.headless:
			fps_info = await io.sample_fps(90)
			if float(fps_info["avg_fps"]) < MIN_WINDOWED_FPS:
				bad.append("low FPS %.1f" % float(fps_info["avg_fps"]))
		await io.shot("10_after_3min")
		if not _spy.errors.is_empty():
			bad.append("%d error(s): %s" % [_spy.errors.size(), _spy.errors[0]])
		var secs := float(dt) / float(Rules.TICKS_PER_SECOND)
		var msg := "advanced %d ticks (%.1fs), 0 errors" % [dt, secs]
		if not fps_info.is_empty():
			msg += ", %.1f fps (p95 %.1fms)" % [fps_info["avg_fps"], fps_info["p95_ms"]]
		_rec(10, "3-min sim, zero errors, FPS", bad, msg)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir := args[0] if args.size() > 0 else "."
	DirAccess.make_dir_recursive_absolute(out_dir)
	var runner := BotRunner.new(self, out_dir, DisplayServer.get_name() == "headless")
	var res := await runner.run_all()
	var passed: bool = InputLib.ErrorSpy.write_summary(out_dir, res)
	quit(0 if passed else 1)
