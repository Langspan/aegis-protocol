## Deterministic scripted-input Crossroads bridge encounter for matched before/after comparisons.
## Uses normal game lighting, auto-exposure, streaming and HUD (zero trailer/capture overrides).
## Usage:
##   godot --path . --fixed-fps 30 -s res://tools/bridge_scenario.gd -- <out_dir> [biome] [shots]
## Also imported by tests/test_visual_phase_a.gd to assert bit-for-bit lockstep determinism.
extends SceneTree

const MAIN_SCENE := "res://scenes/main.tscn"
const VIEWPORT_SIZE := Vector2i(1600, 900)
const SCENARIO_SEED := 4201
const BRIDGE_CELL := Vector2i(28, 28)
const TOTAL_TICKS := 165


class ScenarioRunner:
	extends RefCounted
	var ids: Dictionary = {}

	## Configures the Crossroads crossing scenario deterministically on `sim`.
	func setup_sim(sim: Sim) -> void:
		for e: Entity in sim.entities.values():
			e.dead = true
		sim.step()
		for p: PlayerState in sim.players:
			p.defeated = false
		sim.winner = -1
		sim.players[0].credits = 6000
		sim.players[1].credits = 6000

		var b0 := Vector2i(14, 78)
		_place(sim, "construction_yard", 0, b0)
		_place(sim, "power_plant", 0, b0 + Vector2i(-4, 0))
		_place(sim, "power_plant", 0, b0 + Vector2i(-4, -4))
		_place(sim, "refinery", 0, b0 + Vector2i(4, 0))
		_place(sim, "barracks", 0, b0 + Vector2i(0, -4))
		_place(sim, "war_factory", 0, b0 + Vector2i(4, -5))
		_place(sim, "radar", 0, b0 + Vector2i(8, -3))

		var b1 := Vector2i(80, 14)
		_place(sim, "construction_yard", 1, b1)
		_place(sim, "power_plant", 1, b1 + Vector2i(-4, 0))
		_place(sim, "barracks", 1, b1 + Vector2i(0, 4))
		_place(sim, "war_factory", 1, b1 + Vector2i(-4, 4))

		var us_armor: Array[int] = []
		var us_inf: Array[int] = []
		var us_all: Array[int] = []
		for spec: Array in [
			["abrams", Vector2i(-5, 6), true],
			["abrams", Vector2i(-2, 7), true],
			["ifv", Vector2i(-4, 4), true],
			["mshorad", Vector2i(-7, 7), true],
			["rifleman", Vector2i(-1, 5), false],
			["rifleman", Vector2i(-3, 6), false],
			["rocket_soldier", Vector2i(-5, 4), false],
			["attack_heli", Vector2i(-8, 3), true],
		]:
			var def_id := str(spec[0])
			var c := BRIDGE_CELL + (spec[1] as Vector2i)
			var u := _spawn_unit(sim, def_id, 0, c)
			u.facing = Vector2i(700, -700)
			us_all.append(u.id)
			if bool(spec[2]):
				us_armor.append(u.id)
			else:
				us_inf.append(u.id)

		var heli := _spawn_unit(sim, "transport_heli", 0, BRIDGE_CELL + Vector2i(-9, 6))
		heli.facing = Vector2i(750, -650)
		var cargo := _spawn_unit(sim, "rifleman", 0, BRIDGE_CELL + Vector2i(-9, 6))
		heli.passengers.append(cargo)
		sim.entities.erase(cargo.id)

		var ru_all: Array[int] = []
		for spec: Array in [
			["t90m", Vector2i(4, -5)],
			["t90m", Vector2i(6, -3)],
			["ifv", Vector2i(3, -6)],
			["pantsir", Vector2i(7, -6)],
			["rifleman", Vector2i(2, -4)],
			["rifleman", Vector2i(5, -4)],
			["rocket_soldier", Vector2i(4, -3)],
		]:
			var u := _spawn_unit(sim, str(spec[0]), 1, BRIDGE_CELL + (spec[1] as Vector2i))
			u.facing = Vector2i(-700, 700)
			ru_all.append(u.id)
		_place(sim, "guard_turret", 1, BRIDGE_CELL + Vector2i(6, -7))

		SimEconomy.refresh_owned(sim)
		sim.fog.refresh(sim)
		ids = {
			"us_all": us_all,
			"us_armor": us_armor,
			"us_inf": us_inf,
			"ru_all": ru_all,
			"heli": heli.id,
			"cargo": cargo.id,
			"start_units": sim.units_of(0).size() + sim.units_of(1).size(),
		}

	## Issues scripted deterministic commands at fixed scenario tick offsets.
	func apply_tick_orders(sim: Sim, rel_tick: int) -> void:
		var us_all: Array[int] = ids["us_all"]
		var us_armor: Array[int] = ids["us_armor"]
		var us_inf: Array[int] = ids["us_inf"]
		var ru_all: Array[int] = ids["ru_all"]
		var heli_id: int = int(ids["heli"])
		match rel_tick:
			0:
				sim.issue(
					Command.make(Command.Type.ATTACK_MOVE, 0, us_all, BRIDGE_CELL + Vector2i(1, -3))
				)
				sim.issue(
					Command.make(Command.Type.ATTACK_MOVE, 1, ru_all, BRIDGE_CELL + Vector2i(-1, 2))
				)
			20:
				sim.issue(
					Command.make(Command.Type.MOVE, 0, us_inf, BRIDGE_CELL + Vector2i(-1, 1))
				)
			25:
				var q_inf := Command.make(Command.Type.QUEUE, 0)
				q_inf.def_id = "rifleman"
				sim.issue(q_inf)
				var q_tank := Command.make(Command.Type.QUEUE, 0)
				q_tank.def_id = "abrams"
				sim.issue(q_tank)
			45:
				sim.issue(
					Command.make(Command.Type.HOT_DROP, 0, [heli_id], BRIDGE_CELL + Vector2i(3, -5))
				)
			60:
				sim.issue(
					Command.make(Command.Type.ATTACK_MOVE, 0, us_inf, BRIDGE_CELL + Vector2i(2, -4))
				)
			95:
				sim.issue(
					Command.make(
						Command.Type.ATTACK_MOVE, 0, us_armor, BRIDGE_CELL + Vector2i(5, -6)
					)
				)

	## Runs the scenario completely headlessly and returns deterministic summary metrics.
	static func run_headless(total_ticks: int = TOTAL_TICKS) -> Dictionary:
		var sim := Sim.new()
		sim.tuning.ai_aggression = 0
		sim.setup(SCENARIO_SEED, ["usa", "russia"], [false, true], MapData.MAP_CROSSROADS)
		var runner := ScenarioRunner.new()
		runner.setup_sim(sim)
		var base_tick := sim.tick
		var hashes: Dictionary = {}
		var shot_events := 0
		var destroy_events := 0
		var unload_events := 0
		for t: int in total_ticks:
			runner.apply_tick_orders(sim, t)
			sim.step()
			for ev: Dictionary in sim.events:
				var kind := str(ev.get("type", ""))
				if kind == "shot":
					shot_events += 1
				elif kind == "destroyed":
					destroy_events += 1
				elif kind == "unloaded":
					unload_events += 1
			if t in [0, 30, 60, 90, 120, total_ticks - 1]:
				hashes[t] = sim.state_hash()
		return {
			"seed": SCENARIO_SEED,
			"map": MapData.MAP_CROSSROADS,
			"ticks": total_ticks,
			"sim_tick": sim.tick - base_tick,
			"final_hash": sim.state_hash(),
			"hashes": hashes,
			"start_units": int(runner.ids["start_units"]),
			"end_units_p0": sim.units_of(0).size(),
			"end_units_p1": sim.units_of(1).size(),
			"shots": shot_events,
			"destroyed": destroy_events,
			"unloaded": unload_events,
		}

	static func _spawn_unit(sim: Sim, def_id: String, owner: int, cell: Vector2i) -> Entity:
		var def := Rules.get_def(def_id)
		var c := cell if def.is_air() else sim.pathing.nearest_walkable(cell)
		return sim.spawn_unit(def_id, owner, c if c != Pathing.NO_CELL else cell)

	static func _place(sim: Sim, def_id: String, owner: int, cell: Vector2i) -> Entity:
		var sz := Rules.get_def(def_id).footprint
		if _clear(sim, cell, sz):
			return sim.spawn_building(def_id, owner, cell)
		for r: int in range(1, 8):
			for dy: int in range(-r, r + 1):
				for dx: int in range(-r, r + 1):
					var c := cell + Vector2i(dx, dy)
					if _clear(sim, c, sz):
						return sim.spawn_building(def_id, owner, c)
		return sim.spawn_building(def_id, owner, cell)

	static func _clear(sim: Sim, origin: Vector2i, sz: Vector2i) -> bool:
		for dy: int in sz.y:
			for dx: int in sz.x:
				var c := origin + Vector2i(dx, dy)
				if not sim.map.is_passable(c) or sim.pathing.building_at.has(c):
					return false
		return true


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir := args[0] if args.size() > 0 else OS.get_user_data_dir().path_join("bridge_scen")
	var biome := args[1] if args.size() > 1 else "temperate"
	var capture_mode := args[2] if args.size() > 2 else "shots"
	DirAccess.make_dir_recursive_absolute(out_dir)

	root.size = VIEWPORT_SIZE
	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	root.add_child(main)
	await _frames(3)

	main.call(
		"start",
		"usa",
		0,
		SCENARIO_SEED,
		false,
		"auto",
		biome,
		AiDifficulty.NORMAL,
		MapData.MAP_CROSSROADS
	)
	var game: Game = main.get_node("Game")
	var cam: RtsCamera = main.get_node("RtsCamera")
	var pi: PlayerInput = main.get_node("UI/PlayerInput")
	cam.cancel_fly_in()
	cam.edge_scroll = false
	game.paused = true

	var runner := ScenarioRunner.new()
	runner.setup_sim(game.sim)
	var br_w := WorldSpace.cell_center(BRIDGE_CELL)
	cam.focus(br_w + Vector3(-2.0, 0.0, 2.0))
	cam.set_zoom(RtsCamera.DEFAULT_ZOOM, true)
	pi.select(runner.ids["us_all"] as Array[int])
	await _frames(3)

	var checkpoints: Array[Dictionary] = [
		{"tick": 15, "name": "01_approach_40m", "focus": br_w + Vector3(-2.0, 0.0, 2.0), "zoom": 40.0},
		{"tick": 45, "name": "02_crossing_32m", "focus": br_w, "zoom": 32.0},
		{"tick": 75, "name": "03_close_fight_12m", "focus": br_w + Vector3(1.0, 0.0, -1.0), "zoom": 12.0},
		{"tick": 105, "name": "04_far_bank_40m", "focus": br_w + Vector3(6.0, 0.0, -6.0), "zoom": 40.0},
		{"tick": 145, "name": "05_aftermath_40m", "focus": br_w, "zoom": 40.0},
	]
	var shot_records: Array[Dictionary] = []
	for t: int in TOTAL_TICKS:
		runner.apply_tick_orders(game.sim, t)
		game.step_once()
		if capture_mode == "frames":
			await _frames(2)
		else:
			await _frames(1)
		for cp: Dictionary in checkpoints:
			if int(cp["tick"]) == t:
				cam.focus(cp["focus"] as Vector3)
				cam.set_zoom(float(cp["zoom"]), true)
				await _frames(3)
				await RenderingServer.frame_post_draw
				var fname := "%s_%s.png" % [biome, str(cp["name"])]
				root.get_texture().get_image().save_png(out_dir.path_join(fname))
				shot_records.append(
					{
						"file": fname,
						"tick": t,
						"zoom_m": float(cp["zoom"]),
						"hash": game.sim.state_hash(),
						"p0_units": game.sim.units_of(0).size(),
						"p1_units": game.sim.units_of(1).size(),
					}
				)

	var summary := {
		"seed": SCENARIO_SEED,
		"map": MapData.MAP_CROSSROADS,
		"biome": biome,
		"ticks": TOTAL_TICKS,
		"final_hash": game.sim.state_hash(),
		"viewport": [VIEWPORT_SIZE.x, VIEWPORT_SIZE.y],
		"shots": shot_records,
	}
	var sf := FileAccess.open(out_dir.path_join("scenario_summary.json"), FileAccess.WRITE)
	if sf != null:
		sf.store_string(JSON.stringify(summary, "  ") + "\n")
		sf.close()
	print("bridge_scenario: done (%s, hash=%d)" % [biome, game.sim.state_hash()])

	main.queue_free()
	await _frames(2)
	UiTheme.clear_cache()
	WorldLook.clear_refs()
	ModelLibrary.clear_cache()
	quit()


func _frames(n: int) -> void:
	for i: int in n:
		await process_frame
