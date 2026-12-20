## 200-unit 1080p rendered battle performance probe over 20 seconds on the 96x96 map.
## Usage: godot --path . -s res://tools/perf_probe.gd -- [duration_sec]
extends SceneTree

const MAIN_SCENE := "res://scenes/main.tscn"
const VIEWPORT_SIZE := Vector2i(1920, 1080)
const WARMUP_FRAMES := 24
const UNITS_PER_SIDE := 100
const P0_ROSTER: Array[String] = [
	"abrams",
	"abrams",
	"ifv",
	"mshorad",
	"rocket_artillery",
	"scout_car",
	"rifleman",
	"rifleman",
	"rocket_soldier",
	"attack_heli",
]
const P1_ROSTER: Array[String] = [
	"t90m",
	"t90m",
	"ifv",
	"pantsir",
	"howitzer",
	"tos1",
	"rifleman",
	"rifleman",
	"rocket_soldier",
	"attack_heli",
]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var duration_sec := float(args[0]) if args.size() > 0 else 20.0
	root.size = VIEWPORT_SIZE
	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	root.add_child(main)
	await _frames(4)

	main.call("start", "usa", 0, 7, true)
	var game: Game = main.get_node("Game")
	var cam: RtsCamera = main.get_node("RtsCamera")
	var sidebar: Control = main.get_node("UI/Sidebar")
	var hud: Control = main.get_node("UI/Hud")
	game.fog_enabled = false
	cam.cancel_fly_in()
	cam.zoom = RtsCamera.DEFAULT_ZOOM
	cam.call("_apply_zoom")
	sidebar.visible = false
	hud.visible = false

	var sim: Sim = game.sim
	_clear_initial(sim)
	var center := _find_battle_patch(sim.map, 28, 22)
	var p0_ids := _spawn_army(sim, 0, P0_ROSTER, center + Vector2i(1, 2), UNITS_PER_SIDE)
	var p1_ids := _spawn_army(sim, 1, P1_ROSTER, center + Vector2i(15, 2), UNITS_PER_SIDE)
	var mid := center + Vector2i(13, 10)
	sim.issue(Command.make(Command.Type.ATTACK_MOVE, 0, p0_ids, mid))
	sim.issue(Command.make(Command.Type.ATTACK_MOVE, 1, p1_ids, mid))
	cam.focus(WorldSpace.cell_center(mid))

	var initial_units := sim.entities.size()
	await _frames(WARMUP_FRAMES)

	var frame_times_ms: Array[float] = []
	var start_us := Time.get_ticks_usec()
	var prev_us := start_us
	var elapsed_sec := 0.0
	var reinforcer_timer := 0.0
	var peak_entities := sim.entities.size()
	while elapsed_sec < duration_sec:
		await process_frame
		var now_us := Time.get_ticks_usec()
		var dt_ms := float(now_us - prev_us) / 1000.0
		prev_us = now_us
		elapsed_sec = float(now_us - start_us) / 1000000.0
		frame_times_ms.append(dt_ms)
		peak_entities = maxi(peak_entities, sim.entities.size())
		reinforcer_timer += dt_ms / 1000.0
		if reinforcer_timer >= 2.5 and sim.entities.size() < 185:
			reinforcer_timer = 0.0
			_reinforce(sim, center, mid)

	_print_report(frame_times_ms, elapsed_sec, initial_units, peak_entities, sim.entities.size())
	main.queue_free()
	await _frames(2)
	ModelLibrary.clear_cache()
	quit()


func _spawn_army(
	sim: Sim, owner_id: int, roster: Array[String], origin: Vector2i, count: int
) -> Array[int]:
	var ids: Array[int] = []
	var cols := 10
	for i: int in count:
		var def_id := roster[i % roster.size()]
		var cell := origin + Vector2i(i % cols, Fx.div(i, cols) * 2)
		var u := sim.spawn_unit(def_id, owner_id, cell)
		u.facing = Vector2i(Fx.ONE if owner_id == 0 else -Fx.ONE, 0)
		ids.append(u.id)
	return ids


func _reinforce(sim: Sim, center: Vector2i, mid: Vector2i) -> void:
	var need := clampi(200 - sim.entities.size(), 0, 30)
	var per_side := Fx.div(need, 2)
	if per_side <= 0:
		return
	var p0 := _spawn_army(sim, 0, P0_ROSTER, center + Vector2i(0, 2), per_side)
	var p1 := _spawn_army(sim, 1, P1_ROSTER, center + Vector2i(16, 2), per_side)
	sim.issue(Command.make(Command.Type.ATTACK_MOVE, 0, p0, mid))
	sim.issue(Command.make(Command.Type.ATTACK_MOVE, 1, p1, mid))


func _print_report(
	samples: Array[float], elapsed_sec: float, initial: int, peak: int, ending: int
) -> void:
	if samples.is_empty():
		print("perf_probe: no frames captured")
		return
	var total := 0.0
	var worst := 0.0
	var best := INF
	for ms: float in samples:
		total += ms
		worst = maxf(worst, ms)
		best = minf(best, ms)
	var sorted: Array[float] = samples.duplicate()
	sorted.sort()
	var n := sorted.size()
	var avg := total / float(n)
	var p50: float = sorted[Fx.div(n, 2)]
	var p95: float = sorted[mini(Fx.div(n * 95, 100), n - 1)]
	var p99: float = sorted[mini(Fx.div(n * 99, 100), n - 1)]
	var fps := 1000.0 / maxf(avg, 0.001)
	print("=== PERF PROBE (1920x1080 rendered, 96x96 map, default 40m camera) ===")
	print("  duration         : %.2f s (%d frames)" % [elapsed_sec, n])
	print("  units            : start=%d  peak=%d  end=%d" % [initial, peak, ending])
	print("  avg frame time   : %.2f ms (%.1f fps)" % [avg, fps])
	print("  best / p50       : %.2f ms / %.2f ms" % [best, p50])
	print("  p95 / p99        : %.2f ms / %.2f ms" % [p95, p99])
	print("  worst frame time : %.2f ms (%.1f fps)" % [worst, 1000.0 / maxf(worst, 0.001)])
	print(
		(
			"  render stats     : draw_calls=%d  primitives=%d"
			% [
				int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
				int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
			]
		)
	)
	print("  60 fps target    : %s" % ["PASS (>= 60 fps)" if fps >= 60.0 else "BELOW 60 FPS"])


func _clear_initial(sim: Sim) -> void:
	for e: Entity in sim.entities.values():
		if e.def.id != "oil_derrick":
			e.dead = true
	sim.step()


func _find_battle_patch(map: MapData, w: int, h: int) -> Vector2i:
	var mid_x := Fx.div(map.width - w, 2)
	var mid_y := Fx.div(map.height - h, 2)
	for radius: int in range(0, 24, 2):
		for dy: int in range(-radius, radius + 1, 2):
			for dx: int in range(-radius, radius + 1, 2):
				var origin := Vector2i(mid_x + dx, mid_y + dy)
				if _is_open(map, origin, w, h):
					return origin
	return Vector2i(mid_x, mid_y)


func _is_open(map: MapData, origin: Vector2i, w: int, h: int) -> bool:
	if (
		origin.x < 4
		or origin.y < 4
		or origin.x + w >= map.width - 4
		or origin.y + h >= map.height - 4
	):
		return false
	var blocked := 0
	for y: int in range(origin.y, origin.y + h, 2):
		for x: int in range(origin.x, origin.x + w, 2):
			if map.terrain_at(Vector2i(x, y)) != MapData.Terrain.GROUND:
				blocked += 1
	return blocked <= 6


func _frames(n: int) -> void:
	for i: int in n:
		await process_frame
