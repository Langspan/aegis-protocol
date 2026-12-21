## Acts I-II shot choreography (0-12 s Tank Duel, 12-22.5 s Base & Oil, 22.5-28 s Commander).
## Every shot uses default High preset, shared WorldLook, real sim commands, and zero fake blasts.
extends RefCounted

const BRIDGE_SEED := 4201
const BRIDGE_CELL := Vector2i(28, 28)
const BRIDGE_WARMUP_TICKS := 8
const BRIDGE_ORDER_OFFSET_TICKS := 22
const BRIDGE_CUT_TICKS := 83


## Dispatches Acts I-II shots by ID; returns true if handled.
static func run_shot(host: SceneTree, main: Node, shot_id: String) -> bool:
	var handled := true
	match shot_id:
		"s01a_cold_establish":
			await _s01a_cold_establish(host, main)
		"s01b_cold_contact":
			await _s01b_cold_contact(host, main)
		"s02_base_pullback":
			await _s02_base_pullback(host, main)
		"s03_oil_convoy":
			await _s03_oil_convoy(host, main)
		"s04_command_ui":
			await _s04_command_ui(host, main)
		_:
			handled = false
	Engine.time_scale = 1.0
	return handled


## Builds the deterministic Crossroads bridge story shared identically by s04 and s05.
static func setup_bridge_story(host: SceneTree, sim: Sim) -> Dictionary:
	host.call("clear_sim", sim)
	sim.players[0].credits = 6400
	sim.players[1].credits = 6000
	var b0 := Vector2i(14, 78)
	host.call("place_clear", sim, "construction_yard", 0, b0)
	host.call("place_clear", sim, "power_plant", 0, b0 + Vector2i(-4, 0))
	host.call("place_clear", sim, "power_plant", 0, b0 + Vector2i(-4, -4))
	host.call("place_clear", sim, "refinery", 0, b0 + Vector2i(4, 0))
	host.call("place_clear", sim, "barracks", 0, b0 + Vector2i(0, -4))
	host.call("place_clear", sim, "war_factory", 0, b0 + Vector2i(4, -5))
	host.call("place_clear", sim, "radar", 0, b0 + Vector2i(8, -3))
	host.call("place_clear", sim, "construction_yard", 1, Vector2i(83, 12))

	var us_specs: Array[Array] = [
		["abrams", Vector2i(-1, 6)],
		["abrams", Vector2i(1, 7)],
		["ifv", Vector2i(0, 8)],
		["rifleman", Vector2i(-2, 6)],
		["rocket_soldier", Vector2i(2, 6)],
	]
	var us_entities: Array[Entity] = []
	var us_ids: Array[int] = []
	for spec: Array in us_specs:
		var c: Vector2i = host.call("walkable", sim, BRIDGE_CELL + (spec[1] as Vector2i))
		var u := sim.spawn_unit(str(spec[0]), 0, c)
		u.facing = Vector2i(0, -Fx.ONE)
		us_entities.append(u)
		us_ids.append(u.id)

	var ru_t90: Entity = sim.spawn_unit(
		"t90m", 1, host.call("walkable", sim, BRIDGE_CELL + Vector2i(0, -5))
	)
	var ru_bmp: Entity = sim.spawn_unit(
		"ifv", 1, host.call("walkable", sim, BRIDGE_CELL + Vector2i(-2, -6))
	)
	var ru_rif: Entity = sim.spawn_unit(
		"rifleman", 1, host.call("walkable", sim, BRIDGE_CELL + Vector2i(2, -5))
	)
	# WHY: realistic battle-damaged defender HP ensures real bridgehead weapons finish the kill.
	ru_t90.hp = 125
	ru_bmp.hp = 85
	for r: Entity in [ru_t90, ru_bmp, ru_rif]:
		r.facing = Vector2i(0, Fx.ONE)

	SimEconomy.refresh_owned(sim)
	for def_id: String in ["abrams", "rifleman"]:
		var q := Command.make(Command.Type.QUEUE, 0)
		q.def_id = def_id
		sim.issue(q)
	return {
		"us_entities": us_entities,
		"us_ids": us_ids,
		"ru_t90": ru_t90,
		"ru_bmp": ru_bmp,
		"ru_rif": ru_rif,
		"order_goal": BRIDGE_CELL + Vector2i(0, -5),
	}


## Issues the single verified Crossroads bridge attack-move order connecting s04 and s05.
static func issue_bridge_story_order(sim: Sim, story: Dictionary) -> void:
	var us_ids: Array[int] = story["us_ids"] as Array[int]
	var goal: Vector2i = story["order_goal"] as Vector2i
	sim.issue(Command.make(Command.Type.ATTACK_MOVE, 0, us_ids, goal))


static func _s01a_cold_establish(host: SceneTree, main: Node) -> void:
	# WHY: 0-6 s Tank Duel Part 1 — low front-quarter tracking near top of tracks, open room ahead.
	var ctx: Dictionary = host.call("start_match", main, "temperate", "crossroads", 101, false)
	var game: Game = ctx["game"]
	var cam: RtsCamera = ctx["cam"]
	var sim: Sim = game.sim
	host.call("clear_sim", sim)
	host.call("place_clear", sim, "construction_yard", 1, Vector2i(83, 12))

	var zone := Vector2i(21, 67)
	var ab: Entity = sim.spawn_unit("abrams", 0, host.call("walkable", sim, zone))
	var brad: Entity = sim.spawn_unit("ifv", 0, host.call("walkable", sim, zone + Vector2i(-3, 2)))
	var rif: Entity = sim.spawn_unit(
		"rifleman", 0, host.call("walkable", sim, zone + Vector2i(-2, 4))
	)
	ab.vet_rank = 1
	ab.facing = Vector2i(940, -340)
	brad.facing = Vector2i(940, -340)
	rif.facing = Vector2i(940, -340)
	sim.issue(Command.make(Command.Type.MOVE, 0, [ab.id, brad.id, rif.id], zone + Vector2i(13, -5)))
	await host.call("warmup_sim", game, 8)

	cam.set_spectator(true)
	# WHY: 34 deg vertical FOV at 16:9 equals 57 deg horizontal FOV (within section 8 50-65 deg).
	cam.camera.fov = 34.0
	var fwd := Vector3(0.94, 0.0, -0.34).normalized()
	var rgt := Vector3(0.34, 0.0, 0.94).normalized()
	var total := 360
	host.call("begin_shot", "s01a_cold_establish", total)
	for f: int in total:
		var su: float = host.call("smooth", float(f) / float(total - 1))
		var ab_p := WorldSpace.lerp_world(ab.prev_pos, ab.pos, game.alpha)
		# WHY: low front-quarter tracking matches most of tank speed with room ahead of the gun.
		var focus := ab_p + fwd * lerpf(2.2, 1.4, su) + Vector3(0.0, lerpf(1.15, 1.05, su), 0.0)
		var eye := (
			ab_p
			+ fwd * lerpf(6.6, 5.0, su)
			+ rgt * lerpf(5.4, 4.2, su)
			+ Vector3(0.0, lerpf(1.95, 1.55, su), 0.0)
		)
		cam.spectator.set_pose(cam, eye, focus)
		await host.call("tick_record_frame", "s01a_cold_establish", f, total, sim)


static func _s01b_cold_contact(host: SceneTree, main: Node) -> void:
	# WHY: 6-12 s Tank Duel Part 2 — turret traverse, real 120mm recoil, tracer & causal T-90M kill.
	var ctx: Dictionary = host.call("start_match", main, "temperate", "crossroads", 101, false)
	var game: Game = ctx["game"]
	var cam: RtsCamera = ctx["cam"]
	var sim: Sim = game.sim
	host.call("clear_sim", sim)
	host.call("place_clear", sim, "construction_yard", 1, Vector2i(83, 12))

	var zone := Vector2i(20, 68)
	var ab: Entity = sim.spawn_unit("abrams", 0, host.call("walkable", sim, zone + Vector2i(-2, 1)))
	var brad: Entity = sim.spawn_unit("ifv", 0, host.call("walkable", sim, zone + Vector2i(-5, 2)))
	var ru_t90: Entity = sim.spawn_unit(
		"t90m", 1, host.call("walkable", sim, zone + Vector2i(5, -1))
	)
	ab.vet_rank = 1
	# WHY: start hull slightly off-axis so the turret visibly traverses onto the T-90M before fire.
	ab.facing = Vector2i(650, 760)
	brad.facing = Vector2i(940, -340)
	ru_t90.facing = Vector2i(-940, 340)
	# WHY: damaged T-90M ensures the single real 120mm AP impact destroys it cleanly in frame.
	ru_t90.hp = 55
	sim.issue(Command.make(Command.Type.MOVE, 0, [ab.id], zone + Vector2i(1, 0)))
	sim.issue(Command.make(Command.Type.MOVE, 0, [brad.id], zone + Vector2i(-2, 1)))
	await host.call("warmup_sim", game, 6)

	var t90_w := WorldSpace.to_world(ru_t90.pos)
	cam.set_spectator(true)
	cam.camera.fov = 35.0
	var total := 360
	var ordered := false
	var stopped_after_kill := false
	host.call("begin_shot", "s01b_cold_contact", total)
	for f: int in total:
		var su: float = host.call("smooth", float(f) / float(total - 1))
		var cur_ab := WorldSpace.lerp_world(ab.prev_pos, ab.pos, game.alpha)
		# WHY: low front-quarter side framing keeps full Abrams hull/barrel left and T-90M right.
		var mid_p := cur_ab.lerp(t90_w, lerpf(0.30, 0.48, su))
		var focus := mid_p + Vector3(0.0, lerpf(1.15, 1.05, su), 0.0)
		var eye := (
			mid_p + Vector3(lerpf(-2.6, -1.0, su), lerpf(1.95, 1.75, su), lerpf(10.8, 9.8, su))
		)
		cam.spectator.set_pose(cam, eye, focus)
		if not ordered and f == 56:
			ordered = true
			var aim_cmd := Command.make(Command.Type.ATTACK, 0, [ab.id])
			aim_cmd.target_id = ru_t90.id
			sim.issue(aim_cmd)
		elif not stopped_after_kill and ru_t90.dead:
			stopped_after_kill = true
			sim.issue(Command.make(Command.Type.STOP, 0, [ab.id, brad.id]))
		host.call("keep_alive", [ab, brad] as Array[Entity])
		await host.call("tick_record_frame", "s01b_cold_contact", f, total, sim)


static func _s02_base_pullback(host: SceneTree, main: Node) -> void:
	# WHY: Dual-Scale Move #1 (11 m -> 38 m) clean oblique base reveal connecting pads, units & roads.
	var ctx: Dictionary = host.call("start_match", main, "temperate", "crossroads", 102, false)
	var game: Game = ctx["game"]
	var cam: RtsCamera = ctx["cam"]
	var sim: Sim = game.sim
	host.call("clear_sim", sim)
	host.call("place_clear", sim, "construction_yard", 1, Vector2i(83, 12))

	var origin := Vector2i(20, 66)
	var mcv: Entity = sim.spawn_unit("mcv", 0, host.call("walkable", sim, origin + Vector2i(-1, 1)))
	mcv.facing = Vector2i(Fx.ONE, -200)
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
			["guard_turret", 9, -3],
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

	var mcv_start_w := WorldSpace.to_world(mcv.pos)
	var base_w := WorldSpace.cell_center(origin + Vector2i(2, 0))
	# WHY: pure facility reveal stays clean (no commander graphics until a decision in s04).
	OverlayPolicy.set_capture_mode(OverlayPolicy.Mode.CINEMATIC_CAPTURE, false)
	cam.set_spectator(false)
	cam.focus(mcv_start_w + Vector3(2.2, 0.0, 1.5))
	cam.set_zoom(10.5, true)
	cam.set_yaw_deg(-24.0, true)
	var total := 360
	host.call("begin_shot", "s02_base_pullback", total)
	for f: int in total:
		var u := float(f) / float(total - 1)
		var su: float = host.call("smooth", u)
		if f == 44 and not mcv.dead:
			sim.issue(Command.make(Command.Type.DEPLOY, 0, [mcv.id]))
		elif f == 82 and not mcv.dead:
			sim.issue(Command.make(Command.Type.DEPLOY, 0, [mcv.id]))
		elif f == 118:
			sim.issue(
				Command.make(
					Command.Type.MOVE, 0, [ab.id, brad.id, rif.id], origin + Vector2i(13, -7)
				)
			)
			var t0: Entity = sim.spawn_unit(
				"tanker", 0, host.call("walkable", sim, ref.cell + Vector2i(2, -2))
			)
			sim.issue(Command.make(Command.Type.HARVEST, 0, [t0.id], Vector2i(22, 82)))
		var zoom_m := (
			10.5 * pow(38.0 / 10.5, host.call("smooth", clampf((u - 0.10) / 0.86, 0.0, 1.0)))
		)
		cam.focus((mcv_start_w + Vector3(2.2, 0.0, 1.5)).lerp(base_w, su))
		cam.set_yaw_deg(lerpf(-24.0, 6.0, su), true)
		cam.set_zoom(zoom_m, true)
		await host.call("tick_record_frame", "s02_base_pullback", f, total, sim)


static func _s03_oil_convoy(host: SceneTree, main: Node) -> void:
	# WHY: 18-22.5 s sweeps past oil_pipeline into an oblique view of tanks, refinery & road.
	var ctx: Dictionary = host.call("start_match", main, "temperate", "oil_terminal", 103, false)
	var game: Game = ctx["game"]
	var cam: RtsCamera = ctx["cam"]
	var sim: Sim = game.sim
	host.call("clear_sim", sim)
	host.call("place_clear", sim, "construction_yard", 1, Vector2i(83, 12))

	# WHY: refinery sits between oil_tank_large, flare_stack & asphalt avenue y=46..49.
	var ref: Entity = host.call("place_clear", sim, "refinery", 0, Vector2i(41, 40))
	host.call("place_clear", sim, "power_plant", 0, Vector2i(35, 41))
	host.call("place_clear", sim, "guard_turret", 0, Vector2i(45, 43))
	var t0: Entity = sim.spawn_unit("tanker", 0, host.call("walkable", sim, Vector2i(34, 47)))
	var t1: Entity = sim.spawn_unit("tanker", 0, host.call("walkable", sim, Vector2i(38, 47)))
	var t2: Entity = sim.spawn_unit("tanker", 0, host.call("walkable", sim, Vector2i(42, 47)))
	var esc: Entity = sim.spawn_unit("scout_car", 0, host.call("walkable", sim, Vector2i(45, 47)))
	var brad: Entity = sim.spawn_unit("ifv", 0, host.call("walkable", sim, Vector2i(31, 47)))
	for u: Entity in [t0, t1, t2, esc, brad]:
		u.facing = Vector2i(Fx.ONE, 0)
	sim.issue(
		Command.make(Command.Type.MOVE, 0, [t0.id, t1.id, t2.id, esc.id, brad.id], Vector2i(62, 47))
	)
	await host.call("warmup_sim", game, 8)

	var ref_w := WorldSpace.to_world(ref.pos)
	var pipe_w := WorldSpace.cell_center(Vector2i(32, 42))
	cam.set_spectator(true)
	cam.camera.fov = 36.0
	var total := 270
	host.call("begin_shot", "s03_oil_convoy", total)
	for f: int in total:
		var su: float = host.call("smooth", float(f) / float(total - 1))
		var lead_p := WorldSpace.lerp_world(t1.prev_pos, t1.pos, game.alpha)
		# WHY: start beside foreground oil_pipeline support, gliding past into wide oblique view.
		var eye_a := pipe_w + Vector3(-2.4, 3.0, 8.4)
		var eye_b := lead_p + Vector3(-2.5, 9.0, 16.5)
		var focus := ref_w.lerp(lead_p + Vector3(4.0, 0.0, -4.0), lerpf(0.25, 0.55, su))
		focus.y = lerpf(2.4, 1.8, su)
		cam.spectator.set_pose(cam, eye_a.lerp(eye_b, su), focus)
		await host.call("tick_record_frame", "s03_oil_convoy", f, total, sim)


static func _s04_command_ui(host: SceneTree, main: Node) -> void:
	# WHY: Commander-to-Bridge Beats 1-2 (Establish -> Order) using one real command on Crossroads.
	var ctx: Dictionary = host.call(
		"start_match", main, "temperate", "crossroads", BRIDGE_SEED, true
	)
	var game: Game = ctx["game"]
	var cam: RtsCamera = ctx["cam"]
	var sidebar: Sidebar = ctx["sidebar"]
	var hud: Hud = ctx["hud"]
	var pi: PlayerInput = ctx["pi"]
	var sim: Sim = game.sim
	var story := setup_bridge_story(host, sim)
	var us_ids: Array[int] = story["us_ids"] as Array[int]
	await host.call("warmup_sim", game, BRIDGE_WARMUP_TICKS)

	var br_w := WorldSpace.cell_center(BRIDGE_CELL)
	cam.set_spectator(false)
	# WHY: yaw +32 deg puts SW approach bottom-left, bridge center, far bank top-right (L->R flow).
	cam.focus(br_w + Vector3(1.5, 0.0, 2.5))
	cam.set_zoom(38.0, true)
	cam.set_yaw_deg(32.0, true)
	OverlayPolicy.set_capture_mode(OverlayPolicy.Mode.COMMANDER_CAPTURE, true, 1.0)
	sidebar.select_tab(3)
	pi.select(us_ids)
	hud.say("Task force staged at river crossing.")

	var start_tick := sim.tick
	var order_sent := false
	var total := 330
	host.call("begin_shot", "s04_command_ui", total)
	for f: int in total:
		var u := float(f) / float(total - 1)
		var su: float = host.call("smooth", u)
		cam.focus((br_w + Vector3(1.5, 0.0, 2.5)).lerp(br_w + Vector3(1.0, 0.0, 0.5), su))
		cam.set_zoom(lerpf(38.0, 34.0, su), true)
		cam.set_yaw_deg(lerpf(32.0, 34.0, su), true)
		if not order_sent and sim.tick - start_tick >= BRIDGE_ORDER_OFFSET_TICKS:
			order_sent = true
			issue_bridge_story_order(sim, story)
			hud.say("Assault order confirmed: seize bridgehead.")
		# WHY: sequence-time 0.23 s overlay fade reaches 0 cleanly before the cut to s05.
		if f >= 315:
			var a: float = host.call("seq_fade", f, 315, 329, true)
			OverlayPolicy.set_capture_fade(a)
		await host.call("tick_record_frame", "s04_command_ui", f, total, sim)
	print("BRIDGE_STORY_S04_END tick=%d elapsed=%d" % [sim.tick, sim.tick - start_tick])


static func _place_batch(host: SceneTree, sim: Sim, origin: Vector2i, specs: Array) -> void:
	for s: Array in specs:
		host.call("place_clear", sim, str(s[0]), 0, origin + Vector2i(int(s[1]), int(s[2])))
