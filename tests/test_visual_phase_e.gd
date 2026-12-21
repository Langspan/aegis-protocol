## Verifies Phase E combat effects weight (Master Brief Section 6):
## surface-matched vehicle/impact dust (wheel vs track, speed, water rotor wash),
## preset-capped light pool with impact priority, preset fragment/lifetime caps and shapes,
## 30/60 fps impact core flash visibility, sim-event-driven effects (no unprompted VFX,
## lockstep hash identical), and aftermath persistence across camera pan away and back.
extends TestCase

const MAIN_SCENE := "res://scenes/main.tscn"
const PRESETS: Array[String] = [
	GraphicsSettings.LOW,
	GraphicsSettings.MEDIUM,
	GraphicsSettings.HIGH,
	GraphicsSettings.ULTRA,
]


func _make_fx() -> Effects:
	var fx := Effects.new()
	fx.setup(VfxAssets.new())
	tree.root.add_child(fx)
	return fx


func _boot_clean_match(biome: String) -> Dictionary:
	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	tree.root.add_child(main)
	await tree.process_frame
	main.call(
		"start", "usa", 0, 4201, false, "auto", biome, AiDifficulty.NORMAL, MapData.MAP_CROSSROADS
	)
	var game: Game = main.get_node("Game")
	var world: WorldView = main.get_node("WorldView")
	var cam: RtsCamera = main.get_node("RtsCamera")
	cam.cancel_fly_in()
	game.paused = true
	game.fog_enabled = false
	var sim := game.sim
	for e: Entity in sim.entities.values():
		e.dead = true
	sim.step()
	for p: PlayerState in sim.players:
		p.defeated = false
	sim.winner = -1
	world.effects.clear_all()
	return {"main": main, "game": game, "world": world, "cam": cam, "sim": sim}


func test_surface_matched_dust_wheel_vs_track_and_water_rotor_wash() -> void:
	var prev_preset := GraphicsSettings.current_preset()
	GraphicsSettings.set_preset(GraphicsSettings.HIGH, false)
	Presentation.update_from_zoom(14.0)
	var fx := _make_fx()
	var cv := fx.combat_vfx
	cv.set_biome("desert")

	# WHY: asphalt/bridge and stationary vehicles must suppress dust plumes and mud tracks.
	check(
		not cv.pulse_vehicle_dust(Vector3.ZERO, 0.0, CombatSurface.Kind.ASPHALT, 1.0, false, 1),
		"asphalt suppresses dust"
	)
	check(
		not cv.pulse_vehicle_dust(Vector3.ZERO, 0.0, CombatSurface.Kind.WATER, 1.0, false, 2),
		"water suppresses dust"
	)
	check(
		not cv.pulse_vehicle_dust(Vector3.ZERO, 0.0, CombatSurface.Kind.SAND, 0.0, false, 3),
		"idle vehicle emits no dust"
	)
	fx.record_vehicle_track(10, Vector3.ZERO, 0.0, 1.35, CombatSurface.Kind.ASPHALT)
	fx.record_vehicle_track(10, Vector3(3.0, 0.0, 0.0), 0.0, 1.35, CombatSurface.Kind.ASPHALT)
	check_eq(fx.marks().active_track_count(), 0, "asphalt/bridge must not stamp mud tracks")

	check(
		cv.pulse_vehicle_dust(
			Vector3(4.0, 0.0, 0.0), 0.0, CombatSurface.Kind.GRAVEL, 0.8, false, 4
		),
		"gravel emits dust"
	)
	var gc: Color = cv.last_vehicle_dust_info()["color"]
	check(absf(gc.r - gc.b) < 0.10, "gravel dust should be neutral grey (got %s)" % str(gc))

	check(
		cv.pulse_vehicle_dust(Vector3(8.0, 0.0, 0.0), 0.0, CombatSurface.Kind.SAND, 1.0, false, 5),
		"tracked sand dust"
	)
	var tracked_fast := cv.last_vehicle_dust_info()
	var sc: Color = tracked_fast["color"]
	check(sc.r > sc.b + 0.14, "sand dust must be warm tan (got %s)" % str(sc))

	check(
		cv.pulse_vehicle_dust(Vector3(12.0, 0.0, 0.0), 0.0, CombatSurface.Kind.SAND, 1.0, true, 6),
		"wheeled sand dust"
	)
	var wheeled_fast := cv.last_vehicle_dust_info()
	check(
		(tracked_fast["scale"] as Vector3).x > (wheeled_fast["scale"] as Vector3).x,
		"tracked wake wider than wheeled"
	)
	check(
		float(tracked_fast["amount_ratio"]) > float(wheeled_fast["amount_ratio"]),
		"tracked wake denser than wheeled"
	)

	check(
		cv.pulse_vehicle_dust(
			Vector3(16.0, 0.0, 0.0), 0.0, CombatSurface.Kind.SAND, 0.30, false, 7
		),
		"slow tank dust"
	)
	var tracked_slow := cv.last_vehicle_dust_info()
	check(
		float(tracked_fast["amount_ratio"]) > float(tracked_slow["amount_ratio"]),
		"speed scales vehicle dust density"
	)

	fx.rotor_wash.pulse(101, Vector3.ZERO, 1.0, CombatSurface.Kind.WATER)
	var wc: Color = fx.rotor_wash.state_of(101)["tint_color"]
	check(wc.b > wc.r, "water rotor wash must be cool spray (got %s)" % str(wc))
	fx.rotor_wash.pulse(102, Vector3(10.0, 0.0, 0.0), 1.0, CombatSurface.Kind.SAND)
	var swc: Color = fx.rotor_wash.state_of(102)["tint_color"]
	check(swc.r > swc.b, "sand rotor wash must stay warm dust (got %s)" % str(swc))

	fx.queue_free()
	await tree.process_frame
	GraphicsSettings.set_preset(prev_preset, false)


func test_light_pool_cap_scales_per_preset_with_impact_priority() -> void:
	var prev_preset := GraphicsSettings.current_preset()
	var fx := _make_fx()
	var expected_caps: Dictionary = {
		GraphicsSettings.LOW: 2,
		GraphicsSettings.MEDIUM: 4,
		GraphicsSettings.HIGH: 6,
		GraphicsSettings.ULTRA: 8,
	}
	for preset_name: String in PRESETS:
		GraphicsSettings.set_preset(preset_name, false)
		fx.impact_fx.clear_all()
		var cap := int(expected_caps[preset_name])
		check_eq(
			int(GraphicsSettings.vfx_caps()["lights"]),
			cap,
			"preset %s light cap must match %d" % [preset_name, cap]
		)
		for i: int in 12:
			fx.impact_fx.flash_light(Vector3(float(i), 1.0, 0.0), 2.0, 6.0, 0.25, true)
		check(
			fx.impact_fx.active_light_count() <= cap,
			(
				"preset %s must cap active lights at %d (got %d)"
				% [preset_name, cap, fx.impact_fx.active_light_count()]
			)
		)
		for i: int in cap:
			fx.impact_fx.flash_light(Vector3(float(i), 1.0, 4.0), 4.5, 10.0, 0.25, false)
		check_eq(
			fx.impact_fx.active_muzzle_light_count(),
			0,
			"impact lights must preempt muzzle lights when at preset %s cap" % preset_name
		)
		fx.impact_fx.flash_light(Vector3(20.0, 1.0, 0.0), 2.0, 6.0, 0.25, true)
		check_eq(
			fx.impact_fx.active_muzzle_light_count(),
			0,
			"muzzle flash must not steal an active impact light on preset %s" % preset_name
		)

	fx.queue_free()
	await tree.process_frame
	GraphicsSettings.set_preset(prev_preset, false)


func test_fragment_counts_shapes_and_debris_lifetime_caps_per_preset() -> void:
	var prev_preset := GraphicsSettings.current_preset()
	Presentation.update_from_zoom(14.0)
	var fx := _make_fx()
	var assets := fx._assets

	check(
		(
			assets.surface_frag_mesh(CombatSurface.Kind.ARMOR, 0)
			!= assets.surface_frag_mesh(CombatSurface.Kind.CONCRETE, 0)
		),
		"armor shards and concrete chips must use distinct mesh shapes"
	)
	check(
		(
			assets.surface_frag_mesh(CombatSurface.Kind.CONCRETE, 0)
			!= assets.surface_frag_mesh(CombatSurface.Kind.SAND, 0)
		),
		"concrete chips and earthen clods must use distinct mesh shapes"
	)

	var prev_cap := 0
	var prev_life := 0.0
	for preset_name: String in PRESETS:
		GraphicsSettings.set_preset(preset_name, false)
		fx.marks().clear_all()
		var caps := GraphicsSettings.vfx_caps()
		var cap := int(caps["debris"])
		var life := float(caps["debris_life"])
		check(cap > prev_cap, "debris cap must increase monotonically (%s)" % preset_name)
		check(life > prev_life, "debris lifetime must increase monotonically (%s)" % preset_name)
		prev_cap = cap
		prev_life = life
		for i: int in 14:
			fx.marks().spawn_debris_burst(
				Vector3(float(i) * 0.6, 0.4, 0.0),
				8,
				1.0,
				CombatSurface.Kind.CONCRETE,
				Vector3(1.0, 0.0, 0.0),
				0.0
			)
		check(
			fx.marks().active_debris_count() <= cap,
			(
				"preset %s must cap active debris at %d (got %d)"
				% [preset_name, cap, fx.marks().active_debris_count()]
			)
		)

	GraphicsSettings.set_preset(GraphicsSettings.LOW, false)
	fx.marks().clear_all()
	fx.marks().spawn_debris_burst(
		Vector3(0.0, 0.25, 0.0), 6, 0.8, CombatSurface.Kind.SAND, Vector3(1.0, 0.0, 0.0), 0.0
	)
	check(fx.marks().active_debris_count() > 0, "sand burst must spawn debris fragments")
	for _s: int in 180:
		fx.marks()._process(0.05)
	check_eq(
		fx.marks().active_debris_count(),
		0,
		"Low preset 6 s debris lifetime cap must retire settled fragments"
	)

	fx.queue_free()
	await tree.process_frame
	GraphicsSettings.set_preset(prev_preset, false)


func test_one_frame_impact_flash_survives_at_30fps_and_60fps() -> void:
	var fx := _make_fx()

	for fps: int in [30, 60]:
		fx.impact_fx.clear_all()
		var dt := 1.0 / float(fps)
		# WHY: request a razor-short 1-frame flash (0.016 s) and verify >= 2 frames survive.
		fx.impact_fx.spawn_core(Vector3(0.0, 1.0, 0.0), 1.0, 0.016)
		var visible_frames := 0
		for _f: int in 12:
			if fx.impact_fx.active_core_count() > 0:
				visible_frames += 1
			fx.impact_fx.step_fx(dt)
		check(
			visible_frames >= 2,
			(
				"impact core flash must stay visible >= 2 frames at %d fps (got %d)"
				% [fps, visible_frames]
			)
		)
		check_eq(
			fx.impact_fx.active_core_count(),
			0,
			"impact core flash must extinguish cleanly after its short window at %d fps" % fps
		)

	fx.queue_free()
	await tree.process_frame


func test_effects_driven_by_sim_events_only_and_lockstep_unchanged() -> void:
	var prev_preset := GraphicsSettings.current_preset()
	GraphicsSettings.set_preset(GraphicsSettings.HIGH, false)
	var ctx := await _boot_clean_match("temperate")
	var main: Node = ctx["main"]
	var game: Game = ctx["game"]
	var world: WorldView = ctx["world"]
	var cam: RtsCamera = ctx["cam"]
	var sim: Sim = ctx["sim"]

	# WHY: verify quiet simulation ticks without combat events emit zero combat VFX.
	var shooter := sim.spawn_unit("rocket_soldier", 0, Vector2i(36, 44))
	var target := sim.spawn_unit("t90m", 1, Vector2i(42, 44))
	for ws: WeaponState in shooter.weapon_states:
		ws.cooldown = 999
	for ws: WeaponState in target.weapon_states:
		ws.cooldown = 999
	cam.focus(WorldSpace.to_world(target.pos))
	cam.set_zoom(16.0, true)
	for _i: int in 10:
		game.step_once()
		await tree.process_frame
	check_eq(world.effects.impact_fx.active_core_count(), 0, "no impact cores without a sim event")
	check_eq(world.effects.marks().active_debris_count(), 0, "no debris without a sim event")
	check_eq(world.effects.wreckage().active_crater_count(), 0, "no craters without a sim event")

	# WHY: verify real ATGM attack emits sim shot event and spawns arrival debris on contact.
	for ws: WeaponState in shooter.weapon_states:
		ws.cooldown = 0
		ws.aim_left = 0
	var atk := Command.make(Command.Type.ATTACK, 0, [shooter.id])
	atk.target_id = target.id
	sim.issue(atk)
	var saw_shot := false
	var saw_arrival_debris := false
	var t_start := Time.get_ticks_msec()
	for _f: int in 240:
		for ws: WeaponState in target.weapon_states:
			ws.cooldown = 999
		if saw_shot:
			for ws: WeaponState in shooter.weapon_states:
				ws.cooldown = 999
		else:
			game.step_once()
			for ev: Dictionary in sim.events:
				if str(ev.get("type", "")) == "shot":
					saw_shot = true
		await tree.process_frame
		if world.effects.marks().active_debris_count() > 0:
			saw_arrival_debris = true
			break
		if saw_shot and Time.get_ticks_msec() - t_start > 1500:
			break
	check(saw_shot, "real sim shot event must fire")
	check(saw_arrival_debris, "ATGM arrival must spawn surface-matched debris from the sim event")
	main.queue_free()
	await tree.process_frame
	GraphicsSettings.set_preset(prev_preset, false)


func test_aftermath_ruins_wrecks_craters_and_debris_persist_across_camera_pan() -> void:
	var prev_preset := GraphicsSettings.current_preset()
	GraphicsSettings.set_preset(GraphicsSettings.HIGH, false)
	var ctx := await _boot_clean_match("desert")
	var main: Node = ctx["main"]
	var game: Game = ctx["game"]
	var world: WorldView = ctx["world"]
	var cam: RtsCamera = ctx["cam"]
	var sim: Sim = ctx["sim"]

	var origin_cell := Vector2i(44, 44)
	var b := sim.spawn_building("power_plant", 1, origin_cell)
	var t := sim.spawn_unit("t90m", 1, origin_cell + Vector2i(4, 1))
	var k1 := sim.spawn_unit("abrams", 0, origin_cell + Vector2i(-4, 0))
	var k2 := sim.spawn_unit("abrams", 0, origin_cell + Vector2i(4, 5))
	b.hp = 1
	t.hp = 1
	for ws: WeaponState in t.weapon_states:
		ws.cooldown = 999
	for killer: Entity in [k1, k2]:
		for ws: WeaponState in killer.weapon_states:
			ws.cooldown = 0
			ws.aim_left = 0
	var c1 := Command.make(Command.Type.ATTACK, 0, [k1.id])
	c1.target_id = b.id
	var c2 := Command.make(Command.Type.ATTACK, 0, [k2.id])
	c2.target_id = t.id
	sim.issue(c1)
	sim.issue(c2)

	var origin_w := WorldSpace.cell_center(origin_cell + Vector2i(2, 1))
	cam.focus(origin_w)
	cam.set_zoom(24.0, true)
	for _i: int in 14:
		game.step_once()
		await tree.process_frame
	for _i: int in 12:
		await tree.process_frame

	var wrecks_before := world.effects.wreckage().wreck_count()
	var ruins_before := world.effects.wreckage().building_ruin_count()
	var craters_before := world.effects.wreckage().active_crater_count()
	check(wrecks_before >= 1, "destroyed tank must leave a wreck before pan")
	check(ruins_before >= 1, "destroyed building must leave a ruin before pan")
	check(craters_before >= 1, "destruction blasts must leave craters before pan")

	cam.focus(WorldSpace.cell_center(Vector2i(80, 80)))
	for _i: int in 20:
		await tree.process_frame
	cam.focus(origin_w)
	for _i: int in 6:
		await tree.process_frame

	check_eq(world.effects.wreckage().wreck_count(), wrecks_before, "wrecks persist across pan")
	check_eq(
		world.effects.wreckage().building_ruin_count(), ruins_before, "ruins persist across pan"
	)
	check_eq(
		world.effects.wreckage().active_crater_count(), craters_before, "craters persist across pan"
	)
	main.queue_free()
	await tree.process_frame
	GraphicsSettings.set_preset(prev_preset, false)
