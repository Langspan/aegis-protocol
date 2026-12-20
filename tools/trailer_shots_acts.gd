## Acts I-III shot choreography (Cold Open, Campaign Fronts, Base/Oil/UI Build-up & Sweep).
extends RefCounted


## Dispatches Acts I-III shots by ID; returns true if handled.
static func run_shot(host: SceneTree, main: Node, shot_id: String) -> bool:
	var handled := true
	match shot_id:
		"s01_cold_open":
			await _s01_cold_open(host, main)
		"s02_campaign_europe":
			await _s02_campaign_europe(host, main)
		"s03_campaign_global":
			await _s03_campaign_global(host, main)
		"s04_base_unfold":
			await _s04_base_unfold(host, main)
		"s05_oil_economy":
			await _s05_oil_economy(host, main)
		_:
			handled = false
	Engine.time_scale = 1.0
	return handled


static func _s01_cold_open(host: SceneTree, main: Node) -> void:
	# WHY: 0:00-0:07.5 cold open — lone Abrams in smoke on desert airbase runway, then AT missile.
	var ctx: Dictionary = host.call("start_match", main, "desert", "airbase", 7, false)
	var game: Game = ctx["game"]
	var world: WorldView = ctx["world"]
	var cam: RtsCamera = ctx["cam"]
	var sim: Sim = game.sim
	host.call("clear_sim", sim)

	var abrams: Entity = sim.spawn_unit("abrams", 0, host.call("walkable", sim, Vector2i(39, 44)))
	abrams.facing = Vector2i(920, 390)
	abrams.vet_rank = 1
	var bunker: Entity = host.call("place_clear", sim, "bunker", 1, Vector2i(46, 40))
	var ru_t90: Entity = sim.spawn_unit("t90m", 1, host.call("walkable", sim, Vector2i(50, 41)))
	ru_t90.facing = Vector2i(-920, 380)
	var ab_w := WorldSpace.to_world(abrams.pos)
	var bk_w := WorldSpace.to_world(bunker.pos)
	await host.call("warmup_sim", game, 6)
	world.effects.combat_vfx.spawn_smoke_screen(ab_w + Vector3(3.4, 0.0, -2.8), 1.35)
	world.effects.combat_vfx.spawn_smoke_screen(ab_w + Vector3(-2.6, 0.0, -3.5), 1.15)
	await host.call("step_frames", 12)

	cam.set_spectator(true)
	cam.camera.fov = 36.0
	var total := 450
	host.call("begin_shot", "s01_cold_open", total)
	for f: int in total:
		Engine.time_scale = 0.35 if f >= 335 and f <= 415 else 1.0
		var su: float = host.call("smooth", float(f) / float(total - 1))
		var ang := lerpf(0.68, -0.18, su)
		var dist := lerpf(5.8, 4.5, su)
		var focus := ab_w + Vector3(lerpf(0.2, 1.1, su), 1.15, lerpf(0.0, -0.4, su))
		var eye := focus + Vector3(sin(ang) * dist, lerpf(0.62, 0.92, su), cos(ang) * dist)
		cam.spectator.set_pose(cam, eye, focus)
		if f == 120 or f == 240:
			world.effects.combat_vfx.spawn_smoke_screen(ab_w + Vector3(4.0, 0.0, -3.2), 1.2)
		elif f == 250:
			var aim_cmd := Command.make(Command.Type.ATTACK, 0, [abrams.id])
			aim_cmd.target_id = bunker.id
			sim.issue(aim_cmd)
		elif f == 330:
			var from_a := ab_w + Vector3(-11.0, 1.8, 7.5)
			world.effects.fire_shot(
				from_a,
				bk_w + Vector3(-1.5, 1.2, 1.0),
				1.2,
				EntityDef.Warhead.MISSILE,
				0.2,
				1.8,
				from_a,
				1
			)
		elif f == 348:
			var from_b := ab_w + Vector3(16.0, 1.6, -9.5)
			world.effects.fire_shot(
				from_b,
				ab_w + Vector3(-3.0, 1.4, 1.8),
				1.4,
				EntityDef.Warhead.MISSILE,
				0.2,
				1.6,
				from_b,
				1
			)
		elif f == 404:
			world.effects.bomb(ab_w + Vector3(3.4, 0.0, -3.2))
			world.effects.blast(ab_w + Vector3(1.8, 0.0, -4.6), true, 0.0)
			sim.damage(bunker, 900)
		host.call("keep_alive", [abrams] as Array[Entity])
		await host.call("tick_record_frame", "s01_cold_open", f, total)


static func _s02_campaign_europe(host: SceneTree, main: Node) -> void:
	main.call("open_new_campaign", 303)
	var cs: CampaignScreen = main.get("campaign_screen")
	var canvas := cs.map_canvas
	var csim := cs.sim
	canvas.set_camera(Vector2(68.0, 35.0), 0.96)
	cs.refresh_ui()
	await host.call("step_frames", 6)
	var total := 450
	host.call("begin_shot", "s02_campaign_europe", total)
	for f: int in total:
		var u := float(f) / float(total - 1)
		var su: float = host.call("smooth", clampf((u - 0.14) / 0.72, 0.0, 1.0))
		canvas.set_camera(Vector2(68.0, 35.0).lerp(Vector2(31.0, 50.8), su), lerpf(0.96, 3.65, su))
		if f == 170:
			_flash_theater_fronts(csim, canvas, "europe", "CONTESTED")
		elif f == 275:
			_push_first_front(csim, canvas, "europe")
		elif f == 350:
			_interdict_theater_link(csim, canvas, "europe")
		cs.refresh_ui()
		await host.call("tick_record_frame", "s02_campaign_europe", f, total)


static func _s03_campaign_global(host: SceneTree, main: Node) -> void:
	main.call("open_new_campaign", 303)
	var cs: CampaignScreen = main.get("campaign_screen")
	var canvas := cs.map_canvas
	var csim := cs.sim
	_push_first_front(csim, canvas, "europe")
	canvas.set_camera(Vector2(49.0, 31.8), 3.7)
	cs.refresh_ui()
	await host.call("step_frames", 6)
	var total := 450
	host.call("begin_shot", "s03_campaign_global", total)
	for f: int in total:
		if f < 180:
			var u: float = host.call("smooth", float(f) / 179.0)
			canvas.set_camera(Vector2(47.0, 31.0).lerp(Vector2(50.5, 32.5), u), lerpf(3.4, 4.0, u))
			if f == 24:
				_flash_theater_fronts(csim, canvas, "mideast", "FLASHPOINT")
			elif f == 92:
				_push_first_front(csim, canvas, "mideast")
		elif f < 360:
			var u: float = host.call("smooth", float(f - 180) / 179.0)
			canvas.set_camera(
				Vector2(126.0, 32.5).lerp(Vector2(132.0, 34.5), u), lerpf(2.9, 3.4, u)
			)
			if f == 196:
				_flash_theater_fronts(csim, canvas, "asia", "ENGAGED")
			elif f == 265:
				_push_first_front(csim, canvas, "asia")
		else:
			var u: float = host.call("smooth", float(f - 360) / 89.0)
			canvas.set_camera(
				Vector2(88.0, 36.0).lerp(Vector2(74.0, 37.5), u), lerpf(1.65, 1.18, u)
			)
			if f == 372:
				_flash_all_fronts(csim, canvas)
		cs.refresh_ui()
		await host.call("tick_record_frame", "s03_campaign_global", f, total)


static func _s04_base_unfold(host: SceneTree, main: Node) -> void:
	var ctx: Dictionary = host.call("start_match", main, "desert", "oil_terminal", 12, false)
	var game: Game = ctx["game"]
	var cam: RtsCamera = ctx["cam"]
	var sim: Sim = game.sim
	host.call("clear_sim", sim)
	host.call("place_clear", sim, "construction_yard", 1, Vector2i(83, 12))
	var origin := Vector2i(18, 74)
	var mcv: Entity = sim.spawn_unit("mcv", 0, host.call("walkable", sim, origin + Vector2i(-3, 2)))
	mcv.facing = Vector2i(Fx.ONE, -250)
	sim.issue(Command.make(Command.Type.MOVE, 0, [mcv.id], origin))
	_place_batch(
		host,
		sim,
		origin,
		[
			["power_plant", -5, -2],
			["power_plant", -5, 2],
			["radar", -1, -5],
			["barracks", -1, 5],
			["guard_turret", 9, -3]
		]
	)
	var ref: Entity = host.call("place_clear", sim, "refinery", 0, origin + Vector2i(4, -2))
	var wf: Entity = host.call("place_clear", sim, "war_factory", 0, origin + Vector2i(4, 3))
	var ab: Entity = sim.spawn_unit(
		"abrams", 0, host.call("walkable", sim, wf.cell + Vector2i(1, 3))
	)
	var brad: Entity = sim.spawn_unit(
		"ifv", 0, host.call("walkable", sim, wf.cell + Vector2i(4, 2))
	)
	var rif: Entity = sim.spawn_unit(
		"rifleman", 0, host.call("walkable", sim, origin + Vector2i(2, 6))
	)
	sim.players[0].credits = 6500
	SimEconomy.refresh_owned(sim)
	for def_id: String in ["abrams", "rifleman"]:
		var q := Command.make(Command.Type.QUEUE, 0)
		q.def_id = def_id
		sim.issue(q)
	await host.call("warmup_sim", game, 6)

	var base_w := WorldSpace.cell_center(origin + Vector2i(1, 0))
	cam.set_spectator(true)
	cam.camera.fov = 40.0
	var total := 360
	host.call("begin_shot", "s04_base_unfold", total)
	for f: int in total:
		var su: float = host.call("smooth", float(f) / float(total - 1))
		if f == 56 and not mcv.dead:
			sim.issue(Command.make(Command.Type.DEPLOY, 0, [mcv.id]))
		elif f == 120:
			sim.issue(
				Command.make(
					Command.Type.MOVE, 0, [ab.id, brad.id, rif.id], origin + Vector2i(13, -6)
				)
			)
			var t0: Entity = sim.spawn_unit(
				"tanker", 0, host.call("walkable", sim, ref.cell + Vector2i(2, -2))
			)
			sim.issue(Command.make(Command.Type.HARVEST, 0, [t0.id], Vector2i(22, 82)))
		var ang := lerpf(0.45, -0.32, su)
		var dist := lerpf(13.0, 23.0, su)
		var focus := base_w + Vector3(lerpf(-1.5, 2.5, su), 1.6, lerpf(0.5, -1.0, su))
		var eye := focus + Vector3(sin(ang) * dist, lerpf(5.2, 12.0, su), cos(ang) * dist)
		cam.spectator.set_pose(cam, eye, focus)
		await host.call("tick_record_frame", "s04_base_unfold", f, total)


static func _s05_oil_economy(host: SceneTree, main: Node) -> void:
	var ctx: Dictionary = host.call("start_match", main, "desert", "oil_terminal", 13, false)
	var game: Game = ctx["game"]
	var cam: RtsCamera = ctx["cam"]
	var sim: Sim = game.sim
	host.call("clear_sim", sim)
	var ref: Entity = host.call("place_clear", sim, "refinery", 0, Vector2i(41, 48))
	host.call("place_clear", sim, "power_plant", 0, Vector2i(37, 48))
	host.call("place_clear", sim, "guard_turret", 0, Vector2i(42, 43))
	host.call("place_clear", sim, "oil_derrick", 0, Vector2i(46, 43))
	var wells: Array[Vector2i] = host.call("wells_near", sim.map, Vector2i(47, 47), 6)
	var w0 := wells[0] if wells.size() > 0 else Vector2i(47, 47)
	var w1 := wells[1] if wells.size() > 1 else Vector2i(49, 48)
	var w2 := wells[2] if wells.size() > 2 else Vector2i(46, 49)
	var t0: Entity = sim.spawn_unit("tanker", 0, host.call("walkable", sim, w0 + Vector2i(-1, 0)))
	var t1: Entity = sim.spawn_unit(
		"tanker", 0, host.call("walkable", sim, ref.cell + Vector2i(3, 1))
	)
	var t2: Entity = sim.spawn_unit("tanker", 0, host.call("walkable", sim, w2 + Vector2i(-2, 1)))
	var esc: Entity = sim.spawn_unit("scout_car", 0, host.call("walkable", sim, Vector2i(44, 51)))
	esc.facing = Vector2i(Fx.ONE, -250)
	sim.issue(Command.make(Command.Type.HARVEST, 0, [t0.id], w0))
	sim.issue(Command.make(Command.Type.HARVEST, 0, [t1.id], w1))
	sim.issue(Command.make(Command.Type.HARVEST, 0, [t2.id], w2))
	await host.call("warmup_sim", game, 24)

	var mid_w := WorldSpace.cell_center(Vector2i(45, 47))
	cam.set_spectator(true)
	cam.camera.fov = 38.0
	var total := 360
	host.call("begin_shot", "s05_oil_economy", total)
	for f: int in total:
		var su: float = host.call("smooth", float(f) / float(total - 1))
		var focus := mid_w + Vector3(lerpf(3.0, -3.0, su), 1.6, lerpf(-1.0, 1.0, su))
		var eye := (
			focus + Vector3(lerpf(-9.0, -12.5, su), lerpf(2.8, 4.8, su), lerpf(10.5, 11.5, su))
		)
		cam.spectator.set_pose(cam, eye, focus)
		await host.call("tick_record_frame", "s05_oil_economy", f, total)


static func _place_batch(host: SceneTree, sim: Sim, origin: Vector2i, specs: Array) -> void:
	for s: Array in specs:
		host.call("place_clear", sim, str(s[0]), 0, origin + Vector2i(int(s[1]), int(s[2])))


static func _front_theater(csim: CampaignSim, f: Dictionary) -> String:
	var ra: Dictionary = csim.regions_by_id.get(str(f["a"]), {})
	var c: Vector2i = ra.get("center_mdeg", Vector2i.ZERO)
	var lon := float(c.x) / 1000.0
	if lon < 42.0 and float(c.y) / 1000.0 > 42.0:
		return "europe"
	return "mideast" if lon >= 32.0 and lon < 72.0 else "asia"


static func _front_mid_mdeg(csim: CampaignSim, f: Dictionary) -> Vector2i:
	var a: Vector2i = (csim.regions_by_id[str(f["a"])] as Dictionary)["center_mdeg"]
	var b: Vector2i = (csim.regions_by_id[str(f["b"])] as Dictionary)["center_mdeg"]
	return Vector2i(Fx.div(a.x + b.x, 2), Fx.div(a.y + b.y, 2))


static func _flash_theater_fronts(
	csim: CampaignSim, canvas: CampaignMapCanvas, theater: String, label: String
) -> void:
	canvas.battle_flashes.clear()
	for f: Dictionary in csim.fronts:
		if _front_theater(csim, f) == theater:
			canvas.selected_front_id = str(f["id"])
			canvas.battle_flashes.append({"mid_mdeg": _front_mid_mdeg(csim, f), "label": label})


static func _flash_all_fronts(csim: CampaignSim, canvas: CampaignMapCanvas) -> void:
	canvas.battle_flashes.clear()
	for f: Dictionary in csim.fronts:
		canvas.battle_flashes.append({"mid_mdeg": _front_mid_mdeg(csim, f), "label": "ACTIVE"})


static func _push_first_front(
	csim: CampaignSim, canvas: CampaignMapCanvas, theater: String
) -> void:
	for f: Dictionary in csim.fronts:
		if _front_theater(csim, f) == theater and not bool(f["pushed_this_turn"]):
			var res := csim.issue(CampaignCommand.push_front(csim.player_nation, str(f["id"])))
			if bool(res.get("ok", false)) and res.has("mid_mdeg"):
				var lbl := (
					"CAPTURED!"
					if bool(res.get("captured", false))
					else "PUSH %+d" % int(res.get("delta", 0))
				)
				canvas.battle_flashes.append({"mid_mdeg": res["mid_mdeg"], "label": lbl})
			return


static func _interdict_theater_link(
	csim: CampaignSim, canvas: CampaignMapCanvas, theater: String
) -> void:
	for pair: Array in csim.region_links:
		var lid := CampaignLogistics.link_id(str(pair[0]), str(pair[1]))
		if not CampaignLogistics.can_interdict(csim, csim.player_nation, lid):
			continue
		var ra: Dictionary = csim.regions_by_id[str(pair[0])]
		if theater == "europe" and float((ra["center_mdeg"] as Vector2i).x) / 1000.0 > 45.0:
			continue
		var res := csim.issue(CampaignCommand.interdict_rail(csim.player_nation, lid))
		if bool(res.get("ok", false)) and res.has("mid_mdeg"):
			canvas.battle_flashes.append({"mid_mdeg": res["mid_mdeg"], "label": "RAIL CUT!"})
		return
