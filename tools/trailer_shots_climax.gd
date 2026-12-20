## Dual-Scale Hero Dive (65.5-75 s) and Act V Climax (75-83.5 s) shot choreography.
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
	# WHY: Dual-Scale Move #2 (62 m Overview -> 40 m Strategic -> 5.0 m Close) via live zoom_t.
	var ctx: Dictionary = host.call("start_match", main, "temperate", "crossroads", 115, true)
	var game: Game = ctx["game"]
	var world: WorldView = ctx["world"]
	var cam: RtsCamera = ctx["cam"]
	var sidebar: Sidebar = ctx["sidebar"]
	var hud: Hud = ctx["hud"]
	var pi: PlayerInput = ctx["pi"]
	var sim: Sim = game.sim
	sidebar.visible = false
	hud.visible = false
	pi.visible = true
	host.call("clear_sim", sim)
	host.call("place_clear", sim, "construction_yard", 1, Vector2i(83, 12))

	# WHY: eastern meadow (62, 46) has zero oil wells and stays clear of central-ruin civilian cars.
	var mid := Vector2i(62, 46)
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
		"t90m", 1, host.call("walkable", sim, mid + Vector2i(4, 0))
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

	await host.call("warmup_sim", game, 18)
	var mid_w := WorldSpace.cell_center(mid)
	(
		host
		. call(
			"seed_battle_scars",
			world,
			[
				[mid_w + Vector3(-2.5, 0.0, -5.0), 5.6],
				[mid_w + Vector3(5.2, 0.0, 4.5), 5.0],
				[mid_w + Vector3(1.8, 0.0, -3.5), 4.4],
				[mid_w + Vector3(-6.0, 0.0, 6.2), 4.6],
			],
			[
				["t90m", mid_w + Vector3(4.8, 0.0, 4.2), 2.4],
				["ifv", mid_w + Vector3(-3.2, 0.0, -5.4), 0.8],
				["t90m", mid_w + Vector3(8.0, 0.0, -6.0), 1.9],
			],
			[[mid_w + Vector3(5.0, 0.0, 4.0), 1.3], [mid_w + Vector3(-3.0, 0.0, -5.0), 1.15]]
		)
	)

	cam.set_spectator(false)
	cam.focus(mid_w)
	cam.set_yaw_deg(8.0, true)
	cam.set_zoom(62.0, true)
	var keep: Array[Entity] = [hero_ab, ab2, brad1, rif1, t90_2, bmp1]
	var total := 570
	host.call("begin_shot", "s15_dual_scale_dive", total)
	for f: int in total:
		Engine.time_scale = 0.45 if f >= 430 and f <= 525 else 1.0
		var u := float(f) / float(total - 1)
		var su: float = host.call("smooth", clampf((u - 0.06) / 0.72, 0.0, 1.0))
		# WHY: exponential zoom keeps angular dive speed smooth across 62 m -> 40 m -> 5.0 m.
		var zoom_m := 62.0 * pow(5.0 / 62.0, su)
		var ab_pos := WorldSpace.lerp_world(hero_ab.prev_pos, hero_ab.pos, game.alpha)
		cam.focus(mid_w.lerp(ab_pos + Vector3(1.2, 0.0, 0.2), su))
		cam.set_yaw_deg(lerpf(8.0, -28.0, su), true)
		cam.set_zoom(zoom_m, true)
		if f == 60 or f == 220:
			host.call("grounded_impact", world, mid_w + Vector3(4.5, 0.0, -2.5), false)
		elif f == 310:
			world.effects.combat_vfx.spawn_smoke_screen(ab_pos + Vector3(3.2, 0.0, -1.6), 1.15)
		elif f == 436:
			var t90_p := WorldSpace.to_world(hero_t90.pos)
			world.effects.fire_shot(
				ab_pos, t90_p, 0.9, EntityDef.Warhead.ARMOR_PIERCING, 1.4, 1.25, Vector3.INF, 0
			)
		elif f == 446:
			var t90_p := WorldSpace.to_world(hero_t90.pos)
			host.call("grounded_impact", world, t90_p, true)
			if not hero_t90.dead:
				sim.damage(hero_t90, 9999)
		host.call("keep_alive", keep)
		await host.call("tick_record_frame", "s15_dual_scale_dive", f, total)


static func _s16_climax_b2(host: SceneTree, main: Node) -> void:
	# WHY: 75-79 s low dramatic Temperate crossroads B-2 Spirit carpet run over a scarred Russian base.
	var ctx: Dictionary = host.call("start_match", main, "temperate", "crossroads", 116, false)
	var game: Game = ctx["game"]
	var world: WorldView = ctx["world"]
	var cam: RtsCamera = ctx["cam"]
	var sim: Sim = game.sim
	host.call("clear_sim", sim)
	host.call("place_clear", sim, "strategic_us", 0, Vector2i(14, 72))

	var zone := Vector2i(60, 56)
	var cy: Entity = host.call("place_clear", sim, "construction_yard", 1, zone)
	var wf: Entity = host.call("place_clear", sim, "war_factory", 1, zone + Vector2i(-4, 0))
	var pp: Entity = host.call("place_clear", sim, "power_plant", 1, zone + Vector2i(4, -1))
	var rad: Entity = host.call("place_clear", sim, "radar", 1, zone + Vector2i(-2, 3))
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
		var start_p := Fx.cell_center(zone + Vector2i(-8, 1))
		b2.pos = start_p
		b2.prev_pos = start_p
		b2.facing = Vector2i(Fx.ONE, 0)
	await host.call("step_frames", 3)

	var base_w := WorldSpace.to_world(cy.pos)
	# WHY: seed burning foreground T-90M wreck & dark smoke plumes for Pass 3 B-2 reveal.
	var b2_c := [[base_w + Vector3(-5.8, 0.0, 4.6), 5.6], [base_w + Vector3(4.5, 0.0, 3.8), 5.2]]
	var b2_w := [["t90m", base_w + Vector3(-6.2, 0.0, 5.2), 1.7]]
	var b2_s := [[base_w + Vector3(-5.8, 0.0, 4.8), 1.4], [base_w + Vector3(4.2, 0.0, 3.4), 1.2]]
	host.call("seed_battle_scars", world, b2_c, b2_w, b2_s)
	await host.call("step_frames", 8)

	cam.set_spectator(true)
	cam.camera.fov = 38.0
	var total := 240
	host.call("begin_shot", "s16_climax_b2", total)
	for f: int in total:
		Engine.time_scale = 0.36 if f < 82 else (0.55 if f <= 205 else 1.0)
		var u := float(f) / float(total - 1)
		var su: float = host.call("smooth", u)
		var bp := (
			WorldSpace.lerp_world(b2.prev_pos, b2.pos, game.alpha) + Vector3(0.0, 7.6, 0.0)
			if b2 != null and sim.get_entity(b2.id) != null
			else base_w + Vector3(12.0, 7.6, 0.0)
		)
		var focus := bp.lerp(base_w + Vector3(0.5, 2.2, 0.0), smoothstep(0.24, 0.58, u))
		var eye := (
			base_w + Vector3(lerpf(-10.8, -12.6, su), lerpf(2.3, 4.6, su), lerpf(11.6, 13.6, su))
		)
		cam.spectator.set_pose(cam, eye, focus)
		if f == 84:
			host.call("grounded_impact", world, base_w + Vector3(-6.6, 0.0, 0.4), true)
			world.effects.combat_vfx.spawn_smoke_screen(base_w + Vector3(-6.6, 2.6, 0.4), 1.55)
			if not wf.dead:
				sim.damage(wf, 9999)
		elif f == 108:
			host.call("grounded_impact", world, base_w + Vector3(-2.0, 0.0, -0.4), true)
			world.effects.combat_vfx.spawn_smoke_screen(base_w + Vector3(-2.0, 3.2, -0.4), 1.65)
			if not rad.dead:
				sim.damage(rad, 9999)
		elif f == 134:
			host.call("grounded_impact", world, base_w + Vector3(1.8, 0.0, 0.4), true)
			world.effects.combat_vfx.spawn_smoke_screen(base_w + Vector3(1.8, 3.8, 0.4), 1.75)
			if not cy.dead:
				sim.damage(cy, 9999)
		elif f == 162:
			host.call("grounded_impact", world, base_w + Vector3(6.6, 0.0, -0.6), true)
			world.effects.combat_vfx.spawn_smoke_screen(base_w + Vector3(6.6, 3.0, -0.6), 1.6)
			if not pp.dead:
				sim.damage(pp, 9999)
		await host.call("tick_record_frame", "s16_climax_b2", f, total)


static func _s17_climax_iskander_launch(host: SceneTree, main: Node) -> void:
	# WHY: 79-81.2 s Temperate Iskander-M launch framed beside giant storage tanks (no pumpjacks).
	var ctx: Dictionary = host.call("start_match", main, "temperate", "oil_terminal", 117, false)
	var game: Game = ctx["game"]
	var world: WorldView = ctx["world"]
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
	cam.camera.fov = 42.0
	var total := 132
	host.call("begin_shot", "s17_climax_iskander_launch", total)
	for f: int in total:
		Engine.time_scale = 0.42
		var su: float = host.call("smooth", float(f) / float(total - 1))
		var eye := (
			site_w + Vector3(lerpf(-9.2, -13.0, su), lerpf(2.2, 3.8, su), lerpf(10.8, 13.6, su))
		)
		var look := site_w + Vector3(lerpf(0.0, -2.0, su), lerpf(2.2, 6.2, su), lerpf(0.0, 1.8, su))
		cam.spectator.set_pose(cam, eye, look)
		if f == 6:
			host.call("grounded_impact", world, site_w + Vector3(0.0, 0.8, 0.0), false)
		await host.call("tick_record_frame", "s17_climax_iskander_launch", f, total)


static func _s18_climax_impact(host: SceneTree, main: Node) -> void:
	# WHY: 81.2-83.5 s huge low-angle Temperate climax blast with foreground wrecks & dark smoke.
	var ctx: Dictionary = host.call("start_match", main, "temperate", "crossroads", 118, false)
	var game: Game = ctx["game"]
	var world: WorldView = ctx["world"]
	var cam: RtsCamera = ctx["cam"]
	var sim: Sim = game.sim
	host.call("clear_sim", sim)
	host.call("place_clear", sim, "strategic_ru", 1, Vector2i(78, 18))

	var target_cell := Vector2i(62, 54)
	var b1: Entity = host.call("place_clear", sim, "refinery", 0, target_cell + Vector2i(-2, -1))
	var b2: Entity = host.call("place_clear", sim, "war_factory", 0, target_cell + Vector2i(2, -1))
	var b3: Entity = host.call("place_clear", sim, "power_plant", 0, target_cell + Vector2i(-3, 2))
	host.call("place_clear", sim, "guard_turret", 0, target_cell + Vector2i(3, 2))
	var ab: Entity = sim.spawn_unit(
		"abrams", 0, host.call("walkable", sim, target_cell + Vector2i(0, 3))
	)
	var brad: Entity = sim.spawn_unit(
		"ifv", 0, host.call("walkable", sim, target_cell + Vector2i(4, 1))
	)
	# WHY: hide stray roadside lamp posts so the climax composition stays pure battlefield.
	for lm: Node in world.terrain.find_children("Prop_Lamp*", "MultiMeshInstance3D", true, false):
		(lm as Node3D).visible = false
	SimEconomy.refresh_owned(sim)
	sim.players[1].power_cooldowns["iskander"] = 0
	var cmd := Command.make(Command.Type.STRIKE, 1, [], target_cell)
	cmd.def_id = "iskander"
	sim.issue(cmd)
	# WHY: advance flight so missile plunges steeply into frame and detonates cleanly at f=60.
	await host.call("warmup_sim", game, 40)

	var tgt_w := WorldSpace.cell_center(target_cell)
	# WHY: foreground burning T-90M & IFV wrecks anchor the ultra-low climax detonation.
	var cr := [
		[tgt_w + Vector3(-4.0, 0.0, 5.2), 5.6],
		[tgt_w + Vector3(4.8, 0.0, -3.5), 5.0],
		[tgt_w + Vector3(-1.4, 0.0, 3.8), 4.6],
	]
	var wr := [
		["t90m", tgt_w + Vector3(-3.6, 0.0, 5.4), 1.65],
		["ifv", tgt_w + Vector3(3.2, 0.0, 4.6), 0.7],
	]
	var sm := [[tgt_w + Vector3(-3.5, 0.2, 5.2), 1.45], [tgt_w + Vector3(0.5, 0.5, -1.0), 1.4]]
	host.call("seed_battle_scars", world, cr, wr, sm)
	await host.call("step_frames", 10)

	cam.set_spectator(true)
	cam.camera.fov = 38.0
	var total := 138
	host.call("begin_shot", "s18_climax_impact", total)
	for f: int in total:
		Engine.time_scale = 0.42 if f >= 58 else 0.85
		# WHY: hide flat red tactical warning torus in close-up cinema shot so the blast reads grounded.
		for ch: Node in world.strike_fx.get_children():
			var mi := ch as MeshInstance3D
			if mi != null and mi.mesh is TorusMesh:
				mi.visible = false
		var u := float(f) / float(total - 1)
		var su: float = host.call("smooth", u)
		var eye := (
			tgt_w + Vector3(lerpf(-7.6, -11.4, su), lerpf(2.35, 3.25, su), lerpf(11.6, 14.4, su))
		)
		var focus := tgt_w + Vector3(-0.3, lerpf(4.6, 3.2, smoothstep(0.0, 0.50, u)), 0.8)
		cam.spectator.set_pose(cam, eye, focus)
		if f == 60:
			host.call("grounded_impact", world, tgt_w + Vector3(0.0, 0.0, 0.0), true)
			host.call("grounded_impact", world, tgt_w + Vector3(2.8, 0.4, -1.4), true)
			host.call("grounded_impact", world, tgt_w + Vector3(-2.6, 0.4, 1.2), true)
			world.effects.blast(tgt_w + Vector3(0.0, 2.0, 0.0), false, 0.0)
			world.effects.blast(tgt_w + Vector3(0.8, 3.8, -0.5), false, 0.0)
			world.effects.blast(tgt_w + Vector3(-1.0, 5.4, 0.4), false, 0.0)
			world.effects.marks().spawn_debris_burst(tgt_w + Vector3(0.0, 0.6, 0.0), 40, 2.1)
			world.effects.combat_vfx.spawn_smoke_screen(tgt_w + Vector3(0.0, 1.6, 0.0), 2.1)
			world.effects.combat_vfx.spawn_smoke_screen(tgt_w + Vector3(-0.6, 4.2, -0.4), 2.3)
			world.effects.combat_vfx.spawn_smoke_screen(tgt_w + Vector3(0.5, 6.8, 0.3), 2.1)
			for ent: Entity in [b1, b2, b3]:
				if not ent.dead:
					world.effects.wreckage().add_building_rubble(
						ent.def, WorldSpace.to_world(ent.pos)
					)
					ent.dead = true
			for ent: Entity in [ab, brad]:
				if not ent.dead:
					world.effects.wreck(ent.def, WorldSpace.to_world(ent.pos), 1.4)
					ent.dead = true
		elif f == 76:
			host.call("grounded_impact", world, tgt_w + Vector3(-1.2, 0.3, -1.4), true)
			world.effects.blast(tgt_w + Vector3(0.2, 4.8, -0.2), false, 0.0)
			world.effects.blast(tgt_w + Vector3(-0.6, 6.6, 0.2), false, 0.0)
			world.effects.marks().spawn_debris_burst(tgt_w + Vector3(0.0, 2.2, 0.0), 32, 2.3)
			world.effects.combat_vfx.spawn_smoke_screen(tgt_w + Vector3(0.0, 5.4, 0.0), 2.3)
			world.effects.combat_vfx.spawn_smoke_screen(tgt_w + Vector3(0.8, 8.2, -0.4), 2.1)
		elif f == 94:
			world.effects.blast(tgt_w + Vector3(1.4, 3.8, 0.6), false, 0.0)
			world.effects.blast(tgt_w + Vector3(-0.5, 7.6, -0.3), false, 0.0)
			world.effects.combat_vfx.spawn_smoke_screen(tgt_w + Vector3(-0.4, 7.2, 0.4), 2.4)
		await host.call("tick_record_frame", "s18_climax_impact", f, total)
