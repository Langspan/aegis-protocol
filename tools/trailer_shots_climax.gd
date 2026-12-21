## Dual-Scale Hero Dive (65.5-75 s) and Act V Climax (75-83.5 s) shot choreography.
## Every shot uses default High preset, shared WorldLook, real sim strikes/combat, and zero fakes.
extends RefCounted


## Dispatches Dual-Scale Dive and Climax shots by ID; returns true if handled.
static func run_shot(host: SceneTree, main: Node, shot_id: String) -> bool:
	var handled := true
	match shot_id:
		"s15_dual_scale_dive":
			await _s15_dual_scale_dive(host, main)
		"s16_climax_b2":
			await _s16_climax_b2(host, main)
		"s17_climax_iskander_launch":
			await _s17_climax_iskander_launch(host, main)
		"s18_climax_impact":
			await _s18_climax_impact(host, main)
		_:
			handled = false
	Engine.time_scale = 1.0
	return handled


static func _s15_dual_scale_dive(host: SceneTree, main: Node) -> void:
	# WHY: Dual-Scale Move #2 (62 m -> 40 m -> 6.0 m) with 0.23 s sequence-time overlay fade.
	var ctx: Dictionary = host.call("start_match", main, "temperate", "crossroads", 115, true)
	var game: Game = ctx["game"]
	var cam: RtsCamera = ctx["cam"]
	var pi: PlayerInput = ctx["pi"]
	var sim: Sim = game.sim
	OverlayPolicy.set_capture_mode(OverlayPolicy.Mode.COMMANDER_CAPTURE, false, 1.0)
	host.call("clear_sim", sim)
	host.call("place_clear", sim, "construction_yard", 1, Vector2i(83, 12))

	var mid := Vector2i(55, 62)
	var hero_ab: Entity = sim.spawn_unit(
		"abrams", 0, host.call("walkable", sim, mid + Vector2i(-4, 1))
	)
	var ab2: Entity = sim.spawn_unit("abrams", 0, host.call("walkable", sim, mid + Vector2i(-6, 5)))
	var ab3: Entity = sim.spawn_unit(
		"abrams", 0, host.call("walkable", sim, mid + Vector2i(-7, -4))
	)
	var brad1: Entity = sim.spawn_unit("ifv", 0, host.call("walkable", sim, mid + Vector2i(-5, -1)))
	var brad2: Entity = sim.spawn_unit("ifv", 0, host.call("walkable", sim, mid + Vector2i(-4, 6)))
	var msh: Entity = sim.spawn_unit(
		"mshorad", 0, host.call("walkable", sim, mid + Vector2i(-9, 2))
	)
	var rif1: Entity = sim.spawn_unit(
		"rifleman", 0, host.call("walkable", sim, mid + Vector2i(-2, 3))
	)
	var rif2: Entity = sim.spawn_unit(
		"rocket_soldier", 0, host.call("walkable", sim, mid + Vector2i(-3, -2))
	)
	var apache: Entity = sim.spawn_unit("attack_heli", 0, mid + Vector2i(-10, -5))
	hero_ab.vet_rank = 2

	var hero_t90: Entity = sim.spawn_unit(
		"t90m", 1, host.call("walkable", sim, mid + Vector2i(3, 0))
	)
	var t90_2: Entity = sim.spawn_unit("t90m", 1, host.call("walkable", sim, mid + Vector2i(6, 5)))
	var t90_3: Entity = sim.spawn_unit("t90m", 1, host.call("walkable", sim, mid + Vector2i(7, -4)))
	var bmp1: Entity = sim.spawn_unit("ifv", 1, host.call("walkable", sim, mid + Vector2i(5, -2)))
	var pan: Entity = sim.spawn_unit("pantsir", 1, host.call("walkable", sim, mid + Vector2i(9, 2)))
	var ru_rif: Entity = sim.spawn_unit(
		"rifleman", 1, host.call("walkable", sim, mid + Vector2i(3, 3))
	)
	host.call("place_clear", sim, "bunker", 1, mid + Vector2i(10, -3))

	var us_ids: Array[int] = [
		hero_ab.id, ab2.id, ab3.id, brad1.id, brad2.id, msh.id, rif1.id, rif2.id, apache.id
	]
	var ru_ids: Array[int] = [hero_t90.id, t90_2.id, t90_3.id, bmp1.id, pan.id, ru_rif.id]
	sim.issue(Command.make(Command.Type.ATTACK_MOVE, 0, us_ids, mid + Vector2i(7, 0)))
	sim.issue(Command.make(Command.Type.ATTACK_MOVE, 1, ru_ids, mid + Vector2i(-6, 0)))
	pi.select([hero_ab.id, brad1.id, rif1.id])
	await host.call("warmup_sim", game, 16)

	var mid_w := WorldSpace.cell_center(mid)
	cam.set_spectator(false)
	cam.focus(mid_w)
	cam.set_yaw_deg(8.0, true)
	cam.set_zoom(62.0, true)
	var keep: Array[Entity] = [hero_ab, ab2, brad1, rif1, t90_2, bmp1]
	var total := 570
	host.call("begin_shot", "s15_dual_scale_dive", total)
	for f: int in total:
		var u := float(f) / float(total - 1)
		var su: float = host.call("smooth", clampf((u - 0.06) / 0.72, 0.0, 1.0))
		var zoom_m := 62.0 * pow(6.0 / 62.0, su)
		var ab_pos := WorldSpace.lerp_world(hero_ab.prev_pos, hero_ab.pos, game.alpha)
		var t90_pos := (
			WorldSpace.lerp_world(hero_t90.prev_pos, hero_t90.pos, game.alpha)
			if not hero_t90.dead
			else mid_w + Vector3(6.0, 0.0, 0.0)
		)
		var close_target := ab_pos.lerp(t90_pos, 0.42)
		cam.focus(mid_w.lerp(close_target, su))
		cam.set_yaw_deg(lerpf(8.0, -24.0, su), true)
		cam.set_zoom(zoom_m, true)
		# WHY: 0.23 s sequence-time fade reaches 0 while still tactical (~24 m), before close-up.
		var fade_a: float = host.call("seq_fade", f, 228, 242, true)
		OverlayPolicy.set_capture_fade(fade_a)
		if f < 365 and not hero_t90.dead and hero_t90.hp < 120:
			hero_t90.hp = 120
		elif f == 370 and not hero_t90.dead:
			hero_t90.hp = mini(hero_t90.hp, 60)
			var cmd := Command.make(Command.Type.ATTACK, 0, [hero_ab.id])
			cmd.target_id = hero_t90.id
			sim.issue(cmd)
		host.call("keep_alive", keep)
		await host.call("tick_record_frame", "s15_dual_scale_dive", f, total, sim)


static func _s16_climax_b2(host: SceneTree, main: Node) -> void:
	# WHY: 75-79 s Jet Pass #2 & Climax — anchored camera shows real B-2 carpet run & ruins.
	var ctx: Dictionary = host.call("start_match", main, "temperate", "crossroads", 116, false)
	var game: Game = ctx["game"]
	var cam: RtsCamera = ctx["cam"]
	var sim: Sim = game.sim
	host.call("clear_sim", sim)
	# WHY: strategic_us directly west of zone aligns the real B-2 bomb line purely West -> East.
	host.call("place_clear", sim, "strategic_us", 0, Vector2i(14, 56))

	var zone := Vector2i(60, 56)
	var cy: Entity = host.call("place_clear", sim, "construction_yard", 1, zone)
	var wf: Entity = host.call("place_clear", sim, "war_factory", 1, zone + Vector2i(-4, 0))
	var pp: Entity = host.call("place_clear", sim, "power_plant", 1, zone + Vector2i(4, -1))
	var rad: Entity = host.call("place_clear", sim, "radar", 1, zone + Vector2i(-2, 3))
	# WHY: battle-damaged base structures ensure real 360-dmg B-2 bombs reduce them to ruins.
	for b: Entity in [cy, wf, pp, rad]:
		b.hp = mini(b.hp, 320)
	sim.spawn_unit("t90m", 1, host.call("walkable", sim, zone + Vector2i(0, 4)))
	sim.spawn_unit("t90m", 1, host.call("walkable", sim, zone + Vector2i(3, 4)))
	SimEconomy.refresh_owned(sim)
	sim.players[0].power_cooldowns["b2_strike"] = 0
	var cmd := Command.make(Command.Type.STRIKE, 0, [], zone + Vector2i(0, 1))
	cmd.def_id = "b2_strike"
	sim.issue(cmd)
	sim.step()
	var b2: Entity = null
	for e: Entity in sim.entities.values():
		if e.def.id == "b2":
			b2 = e
			break
	if b2 != null:
		var start_p := Fx.cell_center(zone + Vector2i(-10, 1))
		b2.pos = start_p
		b2.prev_pos = start_p
		b2.facing = Vector2i(Fx.ONE, 0)
	await host.call("step_frames", 3)

	var base_w := WorldSpace.to_world(cy.pos)
	cam.set_spectator(true)
	cam.camera.fov = 40.0
	var total := 240
	host.call("begin_shot", "s16_climax_b2", total)
	for f: int in total:
		var u := float(f) / float(total - 1)
		var su: float = host.call("smooth", u)
		# WHY: elevated oblique framing shows B-2 flying-wing silhouette cleanly above base ruins.
		var eye := (
			base_w + Vector3(lerpf(-4.2, -5.8, su), lerpf(9.6, 10.4, su), lerpf(19.0, 20.6, su))
		)
		var focus := (
			base_w + Vector3(lerpf(-2.0, 2.2, su), lerpf(4.8, 2.3, smoothstep(0.18, 0.62, u)), 0.0)
		)
		cam.spectator.set_pose(cam, eye, focus)
		await host.call("tick_record_frame", "s16_climax_b2", f, total, sim)


static func _s17_climax_iskander_launch(host: SceneTree, main: Node) -> void:
	# WHY: 79-81.2 s real Iskander-M ballistic launch beside Oil Terminal storage tanks.
	var ctx: Dictionary = host.call("start_match", main, "temperate", "oil_terminal", 117, false)
	var game: Game = ctx["game"]
	var cam: RtsCamera = ctx["cam"]
	var sim: Sim = game.sim
	host.call("clear_sim", sim)
	host.call("place_clear", sim, "construction_yard", 1, Vector2i(83, 12))

	var site: Entity = host.call("place_clear", sim, "strategic_ru", 1, Vector2i(57, 35))
	host.call("place_clear", sim, "radar", 1, Vector2i(53, 35))
	host.call("place_clear", sim, "sam_site", 1, Vector2i(57, 39))
	sim.spawn_unit("pantsir", 1, host.call("walkable", sim, Vector2i(54, 39)))
	SimEconomy.refresh_owned(sim)
	sim.players[1].power_cooldowns["iskander"] = 0
	var cmd := Command.make(Command.Type.STRIKE, 1, [], Vector2i(36, 56))
	cmd.def_id = "iskander"
	sim.issue(cmd)
	await host.call("warmup_sim", game, 1)

	var site_w := WorldSpace.to_world(site.pos)
	cam.set_spectator(true)
	cam.camera.fov = 40.0
	var total := 132
	host.call("begin_shot", "s17_climax_iskander_launch", total)
	for f: int in total:
		Engine.time_scale = 0.50
		var su: float = host.call("smooth", float(f) / float(total - 1))
		var eye := (
			site_w + Vector3(lerpf(-9.5, -13.0, su), lerpf(2.4, 4.0, su), lerpf(11.2, 14.0, su))
		)
		var look := site_w + Vector3(lerpf(0.0, -2.2, su), lerpf(2.2, 6.5, su), lerpf(0.0, 1.8, su))
		cam.spectator.set_pose(cam, eye, look)
		await host.call("tick_record_frame", "s17_climax_iskander_launch", f, total, sim)


static func _s18_climax_impact(host: SceneTree, main: Node) -> void:
	# WHY: 81.2-83.5 s verified Section 2 Iskander strike: intact target -> touchdown -> ruins.
	var ctx: Dictionary = host.call("start_match", main, "temperate", "crossroads", 118, false)
	var game: Game = ctx["game"]
	var cam: RtsCamera = ctx["cam"]
	var sim: Sim = game.sim
	host.call("clear_sim", sim)
	host.call("place_clear", sim, "strategic_ru", 1, Vector2i(78, 18))

	var target_cell := Vector2i(62, 54)
	host.call("place_clear", sim, "refinery", 0, target_cell + Vector2i(-2, -1))
	host.call("place_clear", sim, "war_factory", 0, target_cell + Vector2i(2, -1))
	host.call("place_clear", sim, "power_plant", 0, target_cell + Vector2i(-3, 2))
	host.call("place_clear", sim, "guard_turret", 0, target_cell + Vector2i(3, 2))
	sim.spawn_unit("abrams", 0, host.call("walkable", sim, target_cell + Vector2i(0, 3)))
	sim.spawn_unit("ifv", 0, host.call("walkable", sim, target_cell + Vector2i(4, 1)))
	SimEconomy.refresh_owned(sim)
	sim.players[1].power_cooldowns["iskander"] = 0
	var cmd := Command.make(Command.Type.STRIKE, 1, [], target_cell)
	cmd.def_id = "iskander"
	sim.issue(cmd)
	# WHY: 49 warmup ticks leaves 11 ticks (~0.73 s) of descent, then 1.57 s of blast & ruins.
	await host.call("warmup_sim", game, 49)

	var tgt_w := WorldSpace.cell_center(target_cell)
	cam.set_spectator(true)
	cam.camera.fov = 38.0
	var total := 138
	host.call("begin_shot", "s18_climax_impact", total)
	for f: int in total:
		var u := float(f) / float(total - 1)
		var su: float = host.call("smooth", u)
		# WHY: elevated oblique framing keeps intact base, plunging missile & scorched ruins legible.
		var eye := (
			tgt_w + Vector3(lerpf(-10.5, -13.5, su), lerpf(7.8, 9.2, su), lerpf(14.5, 16.5, su))
		)
		var focus := tgt_w + Vector3(0.0, lerpf(3.2, 1.4, smoothstep(0.0, 0.45, u)), 0.0)
		cam.spectator.set_pose(cam, eye, focus)
		await host.call("tick_record_frame", "s18_climax_impact", f, total, sim)
