## Verifies new-player fairness and readability: deterministic AI difficulty gates,
## HUD consecutive toast merging & building-ready text, and muted Russian EMR cloth.
extends TestCase

const MAIN_SCENE := "res://scenes/main.tscn"
const SIX_MIN_TICKS := 6 * 60 * Rules.TICKS_PER_SECOND
const EIGHT_MIN_TICKS := 8 * 60 * Rules.TICKS_PER_SECOND


func test_difficulty_gates_normal_and_easy_attacks_and_strikes_while_hard_keeps_pressure() -> void:
	check_eq(
		AiDifficulty.attack_start_ticks(AiDifficulty.HARD),
		0,
		"Hard keeps immediate attack eligibility"
	)
	check_eq(
		AiDifficulty.strike_start_ticks(AiDifficulty.HARD),
		0,
		"Hard keeps immediate support-strike eligibility"
	)
	check(
		AiDifficulty.attack_start_ticks(AiDifficulty.NORMAL) >= SIX_MIN_TICKS,
		"Normal gates attacks in force until at least 6:00"
	)
	check(
		AiDifficulty.strike_start_ticks(AiDifficulty.NORMAL) >= EIGHT_MIN_TICKS,
		"Normal gates support strikes until at least 8:00"
	)
	check(
		(
			AiDifficulty.attack_start_ticks(AiDifficulty.EASY)
			>= AiDifficulty.attack_start_ticks(AiDifficulty.NORMAL)
		),
		"Easy gates attacks at least as late as Normal"
	)
	check(
		(
			AiDifficulty.strike_start_ticks(AiDifficulty.EASY)
			>= AiDifficulty.strike_start_ticks(AiDifficulty.NORMAL)
		),
		"Easy gates support strikes at least as late as Normal"
	)

	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	tree.root.add_child(main)
	await tree.process_frame
	var menu: StartMenu = main.get_node("UI/StartMenu")
	check_eq(menu.selected_difficulty(), AiDifficulty.NORMAL, "StartMenu defaults to Normal")
	main.call("start", "usa", 5, 7, false, "auto", "desert", AiDifficulty.NORMAL)
	var game: Game = main.get_node("Game")
	check_eq(game.sim.tuning.ai_difficulty, AiDifficulty.NORMAL, "main.start sets sim difficulty")
	main.queue_free()
	await tree.process_frame
	ModelLibrary.clear_cache()

	# WHY: verify a passive bot-like base survives past 8:00 on Normal across all 4 AI styles.
	for map_seed: int in [1, 3, 5, 7]:
		var sim := Sim.new()
		sim.tuning.ai_difficulty = AiDifficulty.NORMAL
		sim.tuning.ai_aggression = 5
		sim.setup(map_seed, ["usa", "russia"], [false, true])
		_build_basic_human_base(sim, 0)
		var early_strikes := 0
		var early_attacking := false
		while sim.tick < EIGHT_MIN_TICKS + 15 and sim.winner < 0:
			sim.step()
			if sim.tick < SIX_MIN_TICKS and sim.ais[1].attacking:
				early_attacking = true
			for ev: Dictionary in sim.events:
				if (
					sim.tick < EIGHT_MIN_TICKS
					and str(ev["type"]) == "strike_launched"
					and int(ev.get("player", -1)) == 1
				):
					early_strikes += 1
		check(
			not early_attacking, "seed %d Normal AI must not attack in force before 6:00" % map_seed
		)
		check_eq(
			early_strikes,
			0,
			"seed %d Normal AI must not launch support strikes before 8:00" % map_seed
		)
		check(
			not sim.players[0].defeated and sim.winner < 0,
			(
				"seed %d passive human with basic base survives past 8:00 on Normal (tick %d)"
				% [map_seed, sim.tick]
			)
		)
		check(
			SimHelpers.first_building(sim, 0, "construction_yard") != null,
			"seed %d human Construction Yard still stands past 8:00 on Normal" % map_seed
		)

	var det_a := Sim.new()
	var det_b := Sim.new()
	det_a.tuning.ai_difficulty = AiDifficulty.NORMAL
	det_b.tuning.ai_difficulty = AiDifficulty.NORMAL
	det_a.setup(7, ["usa", "russia"], [false, true])
	det_b.setup(7, ["usa", "russia"], [false, true])
	SimHelpers.run(det_a, 1800)
	SimHelpers.run(det_b, 1800)
	check_eq(
		det_a.state_hash(), det_b.state_hash(), "Normal difficulty stays lockstep deterministic"
	)


func test_hud_merges_consecutive_toasts_and_names_ready_building() -> void:
	ModelLibrary.clear_cache()
	UiTheme.clear_cache()
	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	tree.root.add_child(main)
	await tree.process_frame
	main.call("start", "usa", 0, 7, false)
	await tree.process_frame
	var game: Game = main.get_node("Game")
	var hud: Hud = main.get_node("UI/Hud")
	game.paused = true

	hud.say("Unit ready.", UiTheme.COL_READY)
	hud.say("Unit ready.", UiTheme.COL_READY)
	hud.say("Unit ready.", UiTheme.COL_READY)
	var after_merge := hud.active_toast_texts()
	check_eq(after_merge.size(), 1, "3 identical consecutive toasts merge into 1 line")
	check_eq(after_merge[0], "Unit ready. (x3)", "merged toast appends (x3) count")

	hud.say("Low power! Build a Power Plant.", UiTheme.COL_ALERT)
	hud.say("Unit ready.", UiTheme.COL_READY)
	var after_diff := hud.active_toast_texts()
	check_eq(after_diff.size(), 3, "non-consecutive identical toast starts a fresh line")
	check_eq(after_diff[2], "Unit ready.", "new non-consecutive toast resets count")

	var ev_pp: Array[Dictionary] = [{"type": "ready", "player": 0, "def": "power_plant"}]
	var ev_ref: Array[Dictionary] = [{"type": "ready", "player": 0, "def": "refinery"}]
	hud.call("_on_events", ev_pp)
	hud.call("_on_events", ev_ref)
	var after_ready := hud.active_toast_texts()
	check(
		after_ready.has(
			"Power Plant ready - click it in the sidebar, then click the map to place it."
		),
		"Power Plant ready toast names the building and explains sidebar + map placement"
	)
	check(
		after_ready.has(
			"Refinery ready - click it in the sidebar, then click the map to place it."
		),
		"Refinery ready toast names the building and explains sidebar + map placement"
	)

	main.queue_free()
	await tree.process_frame
	UiTheme.clear_cache()
	ModelLibrary.clear_cache()


func test_russian_emr_uniform_is_desaturated_olive_and_distinct_from_us_ocp() -> void:
	ModelLibrary.clear_cache()
	var ru_hq := load("res://assets/models/infantry/soldier_ru_hq_Soldier_RU_Gear_albedo.jpg")
	var ru_lod1 := load(
		"res://assets/models/infantry/soldier_ru_lod1_Soldier_RU_LOD1_Atlas_albedo.jpg"
	)
	var us_hq := load("res://assets/models/infantry/soldier_us_hq_Soldier_US_Gear_albedo.jpg")
	check(ru_hq is Texture2D and ru_lod1 is Texture2D and us_hq is Texture2D, "albedos load")
	if not (ru_hq is Texture2D and ru_lod1 is Texture2D and us_hq is Texture2D):
		return

	var ru_stats := _cloth_stats((ru_hq as Texture2D).get_image(), false)
	var ru_lod_stats := _cloth_stats((ru_lod1 as Texture2D).get_image(), true)
	var us_stats := _cloth_stats((us_hq as Texture2D).get_image(), false)

	check(
		float(ru_stats["mean_sat"]) < 0.34,
		"Russian HQ EMR cloth should be desaturated (<0.34, got %.3f)" % float(ru_stats["mean_sat"])
	)
	check(
		float(ru_lod_stats["mean_sat"]) < 0.36,
		(
			"Russian LOD1 EMR cloth should be desaturated (<0.36, got %.3f)"
			% float(ru_lod_stats["mean_sat"])
		)
	)
	check(
		float(ru_stats["g"]) <= float(ru_stats["r"]) * 1.18,
		(
			"Russian EMR should avoid neon green bias (r=%.3f g=%.3f)"
			% [float(ru_stats["r"]), float(ru_stats["g"])]
		)
	)
	check(
		float(us_stats["r"]) > float(us_stats["g"]) + 0.06,
		(
			"US OCP stays warm desert tan (r=%.3f g=%.3f)"
			% [float(us_stats["r"]), float(us_stats["g"])]
		)
	)
	check(
		float(us_stats["r"]) - float(ru_stats["r"]) > 0.12,
		"US OCP and Russian EMR remain visually distinct in tone"
	)

	var sim := SimHelpers.new_match(7, [false, false])
	var ru_sq := sim.spawn_unit("rifleman", 1, Vector2i(24, 20))
	var ru_view := EntityView.new()
	ru_view.setup(ru_sq, null, "russia")
	var helmets := ru_view.model.find_children("TeamHelmetCover", "MeshInstance3D", true, false)
	check_eq(helmets.size(), 6, "Russian rifle squad retains 40 m team-trim helmet covers")
	ru_view.free()
	ModelLibrary.clear_cache()


func _build_basic_human_base(sim: Sim, player: int) -> void:
	SimHelpers.deploy_mcv(sim, player)
	for def_id: String in ["power_plant", "refinery", "barracks"]:
		SimHelpers.build(sim, player, def_id)
	for i: int in 2:
		var cmd := Command.make(Command.Type.QUEUE, player)
		cmd.def_id = "rifleman"
		SimHelpers.issue(sim, cmd)


func _cloth_stats(img: Image, skip_skin: bool) -> Dictionary:
	var w := img.get_width()
	var h := img.get_height()
	var sum_r := 0.0
	var sum_g := 0.0
	var sum_b := 0.0
	var sum_sat := 0.0
	var count := 0
	for y: int in range(0, h, 8):
		for x: int in range(0, w, 8):
			var c := img.get_pixel(x, y)
			var mx := maxf(c.r, maxf(c.g, c.b))
			if mx <= 0.05:
				continue
			# WHY: skip pale skin patches present on the LOD1 combined atlas.
			if skip_skin and c.r > c.g + 0.04 and c.r > c.b + 0.06 and c.r > 0.35:
				continue
			var mn := minf(c.r, minf(c.g, c.b))
			sum_r += c.r
			sum_g += c.g
			sum_b += c.b
			sum_sat += (mx - mn) / mx
			count += 1
	var inv := 1.0 / float(maxi(count, 1))
	return {"r": sum_r * inv, "g": sum_g * inv, "b": sum_b * inv, "mean_sat": sum_sat * inv}


func test_normal_ai_engineers_leave_player_derricks_alone_before_attacks_open() -> void:
	var sim := SimHelpers.new_match(7, [false, true])
	sim.tuning.ai_difficulty = AiDifficulty.NORMAL
	for e: Entity in sim.entities.values():
		if e.def.id == "oil_derrick":
			e.owner = 0
	var eng := sim.spawn_unit("engineer", 1, Vector2i(48, 48))
	var cmds: Array[Command] = []
	SimDerricks.ai_command_engineers(sim, 1, cmds)
	check(cmds.is_empty(), "Normal AI engineer must not target a player derrick before 6:00")
	sim.tick = AiDifficulty.attack_start_ticks(AiDifficulty.NORMAL)
	SimDerricks.ai_command_engineers(sim, 1, cmds)
	check_eq(cmds.size(), 1, "after 6:00 the engineer may go for the player's derrick")
	check_eq(
		cmds[0].unit_ids[0] if not cmds.is_empty() else -1, eng.id, "the order is for the engineer"
	)
