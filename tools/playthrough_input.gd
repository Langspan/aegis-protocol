## Low-level real-input helpers, world queries, and Godot error logger for the playthrough bot.
extends RefCounted

const VIEWPORT_SIZE := Vector2i(1920, 1080)


class ErrorSpy:
	extends Logger
	var errors: Array[String] = []

	func _log_error(
		function: String,
		file: String,
		line: int,
		code: String,
		rationale: String,
		_editor_notify: bool,
		error_type: int,
		_script_backtraces: Array[ScriptBacktrace]
	) -> void:
		if error_type != ERROR_TYPE_WARNING:
			errors.append("%s:%d %s (%s) %s" % [file, line, function, code, rationale])

	static func write_summary(out_dir: String, res: Dictionary) -> bool:
		var lines: Array[String] = ["AEGIS PROTOCOL END-TO-END PLAYTHROUGH SUMMARY"]
		var failed := 0
		for s: Dictionary in res["steps"]:
			var ok := bool(s["ok"])
			if not ok:
				failed += 1
			var tag := "PASS" if ok else "FAIL"
			var entry := (
				"%s  Step %d: %s — %s" % [tag, int(s["num"]), str(s["title"]), str(s["detail"])]
			)
			lines.append(entry)
		var errs: Array = res["errors"]
		lines.append("Errors logged: %d" % errs.size())
		for e: Variant in errs:
			lines.append("  ERROR: %s" % str(e))
		var passed := failed == 0 and errs.is_empty()
		lines.append("RESULT: %s" % ("PASS" if passed else "FAIL"))
		var summary := "\n".join(lines) + "\n"
		var f := FileAccess.open(out_dir.path_join("summary.txt"), FileAccess.WRITE)
		if f != null:
			f.store_string(summary)
			f.close()
		print("\n" + summary)
		return passed


var tree: SceneTree
var out_dir: String = ""
var headless: bool = true
var game: Game
var world: WorldView
var cam: RtsCamera


func _init(scene_tree: SceneTree, capture_dir: String, is_headless: bool) -> void:
	tree = scene_tree
	out_dir = capture_dir
	headless = is_headless


func bind(game_node: Game, world_view: WorldView, rts_cam: RtsCamera) -> void:
	game = game_node
	world = world_view
	cam = rts_cam


func _vp() -> Viewport:
	return tree.root.get_viewport()


func frames(count: int) -> void:
	for _i: int in count:
		await tree.process_frame


func shot(name: String) -> void:
	if out_dir == "" or headless:
		return
	await RenderingServer.frame_post_draw
	tree.root.get_texture().get_image().save_png(out_dir.path_join(name + ".png"))


func push_motion(pos: Vector2) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = pos
	mm.global_position = pos
	_vp().push_input(mm)
	await frames(2)


func push_click(pos: Vector2, btn: MouseButton = MOUSE_BUTTON_LEFT, shift := false) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = pos
	mm.global_position = pos
	_vp().push_input(mm)
	for pressed: bool in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = btn
		ev.pressed = pressed
		ev.shift_pressed = shift
		ev.position = pos
		ev.global_position = pos
		_vp().push_input(ev)
	await frames(2)


func push_drag(from: Vector2, to: Vector2) -> void:
	var mm0 := InputEventMouseMotion.new()
	mm0.position = from
	mm0.global_position = from
	_vp().push_input(mm0)
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.position = from
	down.global_position = from
	_vp().push_input(down)
	var mm1 := InputEventMouseMotion.new()
	mm1.position = to
	mm1.global_position = to
	mm1.relative = to - from
	mm1.button_mask = MOUSE_BUTTON_MASK_LEFT
	_vp().push_input(mm1)
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = false
	up.position = to
	up.global_position = to
	_vp().push_input(up)
	await frames(2)


func push_key(code: Key, ctrl := false) -> void:
	for pressed: bool in [true, false]:
		var k := InputEventKey.new()
		k.keycode = code
		k.physical_keycode = code
		k.ctrl_pressed = ctrl
		k.pressed = pressed
		_vp().push_input(k)
	await frames(2)


func hold_key(code: Key, hold_frames: int) -> void:
	# WHY: Input.get_axis/is_physical_key_pressed read Input state; parse_input_event updates it.
	var down := InputEventKey.new()
	down.keycode = code
	down.physical_keycode = code
	down.pressed = true
	Input.parse_input_event(down)
	Input.flush_buffered_events()
	await frames(hold_frames)
	var up := InputEventKey.new()
	up.keycode = code
	up.physical_keycode = code
	up.pressed = false
	Input.parse_input_event(up)
	Input.flush_buffered_events()
	await frames(2)


func push_wheel(pos: Vector2, btn: MouseButton, count: int) -> void:
	for _i: int in count:
		for pressed: bool in [true, false]:
			var w := InputEventMouseButton.new()
			w.button_index = btn
			w.pressed = pressed
			w.position = pos
			w.global_position = pos
			_vp().push_input(w)
	await frames(6)


func push_gestures(pos: Vector2, factor: float, pan_dy: float) -> Vector2:
	var pinch := InputEventMagnifyGesture.new()
	pinch.factor = factor
	pinch.position = pos
	_vp().push_input(pinch)
	await frames(6)
	var z_pinch := cam.zoom
	var pan := InputEventPanGesture.new()
	pan.delta = Vector2(0.0, pan_dy)
	pan.position = pos
	_vp().push_input(pan)
	await frames(6)
	return Vector2(z_pinch, cam.zoom)


func wait_ticks(ticks: int, fast_speed := 60.0) -> void:
	var target := game.sim.tick + ticks
	var old_speed := game.speed
	game.speed = fast_speed
	var guard := 0
	while game.sim.tick < target and guard < 2000:
		await frames(1)
		guard += 1
	game.speed = old_speed
	await frames(1)


func wait_ready(def_id: String) -> bool:
	var limit := game.sim.tick + Rules.get_def(def_id).build_ticks * 3 + 60
	var old_speed := game.speed
	game.speed = 60.0
	while game.local_state().ready_structure != def_id and game.sim.tick < limit:
		await frames(1)
	game.speed = old_speed
	return game.local_state().ready_structure == def_id


## Waits for two real sidebar refreshes, so the UI shows every state change made before the call.
## WHY: guessing elapsed time per frame broke headless, where frames run faster than 60 fps.
func wait_sidebar_refresh() -> void:
	var target := Sidebar.refresh_count + 2
	var guard := 0
	while Sidebar.refresh_count < target and guard < 600:
		await frames(1)
		guard += 1


func _bf_rect() -> Rect2:
	return Rect2(48.0, 48.0, float(VIEWPORT_SIZE.x) - Sidebar.WIDTH - 96.0, 984.0)


func screen_of(w: Vector3) -> Vector2:
	return cam.camera.unproject_position(w)


func _on_bf(w: Vector3) -> bool:
	return not cam.camera.is_position_behind(w) and _bf_rect().has_point(screen_of(w))


func entities(is_bldg: bool, def_id := "", on_screen_only := false) -> Array[Entity]:
	var out: Array[Entity] = []
	var src: Array[Entity] = (
		game.sim.buildings_of(game.local_player)
		if is_bldg
		else game.sim.units_of(game.local_player)
	)
	for e: Entity in src:
		if e.dead or (def_id != "" and e.def.id != def_id):
			continue
		if not on_screen_only or _on_bf(WorldSpace.to_world(e.pos)):
			out.append(e)
	return out


func open_cell(origin: Vector2i, r0: int, r1: int, avoid := Vector2i(-1, -1)) -> Vector2i:
	for r: int in range(r0, r1 + 1):
		for c: Vector2i in Pathing.ring(origin, r):
			if c == avoid or not game.sim.pathing.is_walkable(c) or game.sim.map.oil_at(c) > 0:
				continue
			var w := WorldSpace.cell_center(c)
			if _on_bf(w) and world.entity_at(w) == -1:
				return c
	return Pathing.NO_CELL


func build_cell(def_id: String, around: Vector2i) -> Vector2i:
	var def := Rules.get_def(def_id)
	var blds := game.sim.buildings_of(game.local_player)
	for r: int in range(2, 14):
		for c: Vector2i in Pathing.ring(around, r):
			if not game.sim.pathing.can_place(def, c, blds, game.sim.fog, game.local_player):
				continue
			var half := Vector3(def.footprint.x, 0.0, def.footprint.y) * WorldSpace.CELL_SIZE * 0.5
			if _on_bf(Vector3(c.x, 0.0, c.y) * WorldSpace.CELL_SIZE + half):
				return c
	return Pathing.NO_CELL


func sample_fps(sample_frames: int) -> Dictionary:
	game.speed = 1.0
	var ms_list: Array[float] = []
	var prev := Time.get_ticks_usec()
	for _i: int in sample_frames:
		await frames(1)
		var now := Time.get_ticks_usec()
		ms_list.append(float(now - prev) / 1000.0)
		prev = now
	var sum_ms := 0.0
	for ms: float in ms_list:
		sum_ms += ms
	var avg_fps := 1000.0 / maxf(sum_ms / float(ms_list.size()), 0.001)
	ms_list.sort()
	var p95 := ms_list[mini(Fx.div(ms_list.size() * 95, 100), ms_list.size() - 1)]
	return {"avg_fps": avg_fps, "p95_ms": p95}


class Query:
	extends RefCounted

	static func two_distinct_units(io: RefCounted) -> Array[Entity]:
		var list: Array[Entity] = []
		for u: Entity in io.entities(false, "", true):
			if io.world.entity_at(WorldSpace.to_world(u.pos)) == u.id:
				list.append(u)
		for i: int in list.size():
			for j: int in range(i + 1, list.size()):
				var p1 := WorldSpace.to_world(list[i].pos)
				var p2 := WorldSpace.to_world(list[j].pos)
				if p1.distance_to(p2) >= 2.2:
					return [list[i], list[j]]
		return []

	static func box_for_units(io: RefCounted, squads: Array[Entity]) -> Rect2:
		var lo := Vector2(INF, INF)
		var hi := Vector2(-INF, -INF)
		for u: Entity in squads:
			var g := WorldSpace.to_world(u.pos)
			var h := Vector3(g.x, ModelLibrary.height_of(u), g.z)
			for pt: Vector2 in [io.screen_of(g), io.screen_of(h)]:
				lo = lo.min(pt)
				hi = hi.max(pt)
		var bf: Rect2 = io._bf_rect()
		var p0 := (lo - Vector2(28, 28)).clamp(bf.position, bf.end)
		var p1 := (hi + Vector2(28, 28)).clamp(bf.position, bf.end)
		return Rect2(p0, p1 - p0)

	static func clickable_building_pos(io: RefCounted, b: Entity) -> Vector2:
		for dy: int in b.def.footprint.y:
			for dx: int in b.def.footprint.x:
				var w := WorldSpace.cell_center(b.cell + Vector2i(dx, dy))
				if io._on_bf(w) and io.world.entity_at(w) == b.id:
					return io.screen_of(w)
		return Vector2(-1.0, -1.0)

	static func centroid(list: Array[Entity]) -> Vector2i:
		var sum := Vector2i.ZERO
		for u: Entity in list:
			sum += u.center_cell()
		var n := maxi(list.size(), 1)
		return Vector2i(Fx.div(sum.x, n), Fx.div(sum.y, n))

	static func count_moved(list: Array[Entity], starts: Dictionary[int, Vector2i]) -> int:
		var n := 0
		for u: Entity in list:
			if not u.dead and u.pos.distance_to(starts[u.id]) > Fx.ONE:
				n += 1
		return n

	static func count_order(list: Array[Entity], order: Entity.Order) -> int:
		var n := 0
		for u: Entity in list:
			if not u.dead and u.order == order:
				n += 1
		return n
