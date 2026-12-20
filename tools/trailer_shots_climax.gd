## Dual-scale hero zoom (S13) and Tier-4 Superweapon Climax shots (S14-S15) for record_trailer.gd.
extends RefCounted


## Dispatches S13-S15 shots by ID; returns true if handled.
static func run_shot(host: SceneTree, main: Node, shot_id: String) -> bool:
	var handled := true
	match shot_id:
		"s13_dual_scale_zoom":
			await _s13_dual_scale_zoom(host, main)
		"s14_b2_carpet":
			await _s14_b2_carpet(host, main)
		"s15a_iskander_launch":
			await _s15a_iskander_launch(host, main)
		"s15b_iskander_impact":
			await _s15b_iskander_impact(host, main)
		_:
			handled = false
	Engine.time_scale = 1.0
	return handled


static func _s13_dual_scale_zoom(host: SceneTree, main: Node) -> void:
	# WHY: hero unbroken dive from 80 m Overview -> 40 m Strategic -> 5.0 m Close combat.
	var ctx: Dictionary = host.call("start_match", main, "temperate", "crossroads", 77, true)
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

	var mid := Vector2i(36, 56)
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
	cam.set_spectator(false)
	cam.focus(mid_w)
	cam.set_yaw_deg(0.0, true)
	cam.set_zoom(80.0, true)
	var keep: Array[Entity] = [hero_ab, hero_t90, ab2, brad1, rif1, t90_2]
	var total := 450
	host.call("begin_shot", "s13_dual_scale_zoom", total)
	for f: int in total:
		Engine.time_scale = 0.45 if f >= 345 and f <= 410 else 1.0
		var u := float(f) / float(total - 1)
		var su: float = host.call("smooth", clampf((u - 0.08) / 0.68, 0.0, 1.0))
		# WHY: exponential zoom keeps perceived speed smooth across 80 m -> 40 m -> 5 m.
		var zoom_m := 80.0 * pow(5.0 / 80.0, su)
		var ab_pos := WorldSpace.lerp_world(hero_ab.prev_pos, hero_ab.pos, game.alpha)
		cam.focus(mid_w.lerp(ab_pos + Vector3(1.2, 0.0, 0.2), su))
		cam.set_yaw_deg(lerpf(0.0, -28.0, su), true)
		cam.set_zoom(zoom_m, true)
		if f == 45 or f == 190:
			world.effects.blast(mid_w + Vector3(4.5, 0.0, -2.5), true, 0.0)
		elif f == 240:
			world.effects.combat_vfx.spawn_smoke_screen(ab_pos + Vector3(2.8, 0.0, -1.2), 1.1)
		elif f == 350:
			var t90_p := WorldSpace.to_world(hero_t90.pos)
			world.effects.fire_shot(
				ab_pos, t90_p, 0.9, EntityDef.Warhead.ARMOR_PIERCING, 1.3, 1.2, Vector3.INF, 0
			)
			world.effects.blast(t90_p, true, 0.0)
		host.call("keep_alive", keep)
		await host.call("tick_record_frame", "s13_dual_scale_zoom", f, total)


static func _s14_b2_carpet(host: SceneTree, main: Node) -> void:
	var ctx: Dictionary = host.call("start_match", main, "desert", "airbase", 61, false)
	var game: Game = ctx["game"]
	var world: WorldView = ctx["world"]
	var cam: RtsCamera = ctx["cam"]
	var sim: Sim = game.sim
	host.call("clear_sim", sim)
	host.call("place_clear", sim, "strategic_us", 0, Vector2i(14, 47))
	var cy: Entity = host.call("place_clear", sim, "construction_yard", 1, Vector2i(48, 46))
	host.call("place_clear", sim, "war_factory", 1, Vector2i(43, 46))
	host.call("place_clear", sim, "power_plant", 1, Vector2i(53, 45))
	host.call("place_clear", sim, "refinery", 1, Vector2i(53, 49))
	host.call("place_clear", sim, "radar", 1, Vector2i(44, 50))
	sim.spawn_unit("t90m", 1, host.call("walkable", sim, Vector2i(47, 51)))
	sim.spawn_unit("t90m", 1, host.call("walkable", sim, Vector2i(51, 51)))
	SimEconomy.refresh_owned(sim)
	sim.players[0].power_cooldowns["b2_strike"] = 0
	var cmd := Command.make(Command.Type.STRIKE, 0, [], Vector2i(48, 47))
	cmd.def_id = "b2_strike"
	sim.issue(cmd)
	var b2: Entity = null
	for e: Entity in sim.entities.values():
		if e.def.id == "b2":
			b2 = e
			break
	if b2 != null:
		var start_p := Fx.cell_center(Vector2i(34, 47))
		b2.pos = start_p
		b2.prev_pos = start_p
		b2.facing = Vector2i(Fx.ONE, 0)
	await host.call("warmup_sim", game, 2)
	var base_w := WorldSpace.to_world(cy.pos)
	cam.set_spectator(true)
	cam.camera.fov = 44.0
	var total := 270
	host.call("begin_shot", "s14_b2_carpet", total)
	for f: int in total:
		Engine.time_scale = 0.50 if f >= 80 and f <= 235 else 1.0
		var u := float(f) / float(total - 1)
		var su: float = host.call("smooth", u)
		var bp := (
			WorldSpace.lerp_world(b2.prev_pos, b2.pos, game.alpha) + Vector3(0.0, 8.8, 0.0)
			if b2 != null and sim.get_entity(b2.id) != null
			else base_w + Vector3(14.0, 8.8, 0.0)
		)
		var focus := bp.lerp(base_w + Vector3(1.5, 2.5, 0.0), smoothstep(0.18, 0.56, u))
		var eye := (
			base_w + Vector3(lerpf(-10.0, -16.0, su), lerpf(4.8, 12.5, su), lerpf(15.5, 20.5, su))
		)
		cam.spectator.set_pose(cam, eye, focus)
		if f == 102:
			world.effects.bomb(base_w + Vector3(-8.0, 0.0, 0.5))
		elif f == 124:
			world.effects.bomb(base_w + Vector3(-3.0, 0.0, -0.5))
		elif f == 146:
			world.effects.strike_impact(base_w + Vector3(2.0, 0.0, 0.4), false)
		elif f == 170:
			world.effects.bomb(base_w + Vector3(7.0, 0.0, -0.6))
		elif f == 194:
			world.effects.strike_impact(base_w + Vector3(11.0, 0.0, 0.8), false)
		await host.call("tick_record_frame", "s14_b2_carpet", f, total)


static func _s15a_iskander_launch(host: SceneTree, main: Node) -> void:
	var ctx: Dictionary = host.call("start_match", main, "desert", "oil_terminal", 71, false)
	var game: Game = ctx["game"]
	var world: WorldView = ctx["world"]
	var cam: RtsCamera = ctx["cam"]
	var sim: Sim = game.sim
	host.call("clear_sim", sim)
	var site: Entity = host.call("place_clear", sim, "strategic_ru", 1, Vector2i(56, 36))
	host.call("place_clear", sim, "radar", 1, Vector2i(52, 36))
	host.call("place_clear", sim, "sam_site", 1, Vector2i(56, 40))
	sim.spawn_unit("pantsir", 1, host.call("walkable", sim, Vector2i(53, 40)))
	SimEconomy.refresh_owned(sim)
	sim.players[1].power_cooldowns["iskander"] = 0
	var cmd := Command.make(Command.Type.STRIKE, 1, [], Vector2i(36, 56))
	cmd.def_id = "iskander"
	sim.issue(cmd)
	await host.call("warmup_sim", game, 1)
	var site_w := WorldSpace.to_world(site.pos)
	cam.set_spectator(true)
	cam.camera.fov = 44.0
	var total := 120
	host.call("begin_shot", "s15a_iskander_launch", total)
	for f: int in total:
		Engine.time_scale = 0.42
		var su: float = host.call("smooth", float(f) / float(total - 1))
		var eye := (
			site_w + Vector3(lerpf(-10.5, -14.0, su), lerpf(2.6, 4.4, su), lerpf(12.5, 15.0, su))
		)
		var look := site_w + Vector3(lerpf(0.0, -3.2, su), lerpf(2.5, 8.8, su), lerpf(0.0, 2.5, su))
		cam.spectator.set_pose(cam, eye, look)
		if f == 6:
			world.effects.blast(site_w + Vector3(0.0, 1.4, 0.0), true, 0.0)
		await host.call("tick_record_frame", "s15a_iskander_launch", f, total)


static func _s15b_iskander_impact(host: SceneTree, main: Node) -> void:
	var ctx: Dictionary = host.call("start_match", main, "desert", "oil_terminal", 71, false)
	var game: Game = ctx["game"]
	var world: WorldView = ctx["world"]
	var cam: RtsCamera = ctx["cam"]
	var sim: Sim = game.sim
	host.call("clear_sim", sim)
	host.call("place_clear", sim, "strategic_ru", 1, Vector2i(62, 32))
	var target_cell := Vector2i(40, 56)
	host.call("place_clear", sim, "refinery", 0, target_cell + Vector2i(-2, -1))
	host.call("place_clear", sim, "war_factory", 0, target_cell + Vector2i(2, -1))
	host.call("place_clear", sim, "power_plant", 0, target_cell + Vector2i(-2, 3))
	host.call("place_clear", sim, "guard_turret", 0, target_cell + Vector2i(3, 3))
	sim.spawn_unit("abrams", 0, host.call("walkable", sim, target_cell + Vector2i(0, 3)))
	sim.spawn_unit("ifv", 0, host.call("walkable", sim, target_cell + Vector2i(4, 1)))
	SimEconomy.refresh_owned(sim)
	sim.players[1].power_cooldowns["iskander"] = 0
	var cmd := Command.make(Command.Type.STRIKE, 1, [], target_cell)
	cmd.def_id = "iskander"
	sim.issue(cmd)
	# WHY: advance flight to t=39/60 ticks so missile plunges into frame and hits at f=86.
	await host.call("warmup_sim", game, 39)
	var tgt_w := WorldSpace.cell_center(target_cell)
	cam.set_spectator(true)
	cam.camera.fov = 44.0
	var total := 150
	host.call("begin_shot", "s15b_iskander_impact", total)
	for f: int in total:
		Engine.time_scale = 0.38 if f >= 82 else 0.85
		var u := float(f) / float(total - 1)
		var su: float = host.call("smooth", u)
		var eye := (
			tgt_w + Vector3(lerpf(-15.5, -18.5, su), lerpf(9.5, 13.5, su), lerpf(18.5, 22.0, su))
		)
		var focus := tgt_w + Vector3(0.0, lerpf(6.5, 2.2, smoothstep(0.0, 0.58, u)), 0.0)
		cam.spectator.set_pose(cam, eye, focus)
		if f == 92:
			world.effects.strike_impact(tgt_w + Vector3(1.5, 0.0, -1.0), true)
		await host.call("tick_record_frame", "s15b_iskander_impact", f, total)
