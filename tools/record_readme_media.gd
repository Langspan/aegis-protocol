## Records README showcase media at 1920x1080:
##   stills: base_oil, sidebar_detail, strategic, close_hotdrop (4 PNGs)
##   movie:  scripted 28 s sequence (base/oil -> combined-arms fight -> zoom to 5 m UH-60 hot drop
##           -> zoom back out to 40 m strategic view).
## Usage:
##   godot --path . -s res://tools/record_readme_media.gd -- stills <out_dir> [biome]
##   godot --path . --fixed-fps 30 -s res://tools/record_readme_media.gd -- movie <out_dir> [biome]
extends SceneTree

const MAIN_SCENE := "res://scenes/main.tscn"
const VIEWPORT_SIZE := Vector2i(1920, 1080)
const FIXED_SEED := 7
const CLOSE_ZOOM := 5.1
const HUD_FADE_LOW := 11.0
const HUD_FADE_HIGH := 18.0

var _movie_out_dir := ""
var _movie_frame := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var mode := args[0] if args.size() > 0 else "stills"
	var out_dir := OS.get_user_data_dir().path_join("readme_media")
	var biome := "temperate"
	if args.size() > 1 and args[1] != "-":
		out_dir = args[1]
	if args.size() > 2:
		biome = args[2]
	if mode == "stills" or (args.size() > 1 and args[1] != "-"):
		DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = VIEWPORT_SIZE
	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	root.add_child(main)
	await _frames(2)
	if mode == "movie":
		_movie_out_dir = out_dir if args.size() > 1 and args[1] != "-" else ""
		_movie_frame = 0
		await _record_movie(main, biome)
	else:
		await _capture_stills(main, out_dir, biome)
	main.queue_free()
	await _frames(2)
	UiTheme.clear_cache()
	WorldLook.clear_refs()
	ModelLibrary.clear_cache()
	print("record_readme_media: done (%s, %s)" % [mode, biome])
	quit()


func _start_clean(main: Node, biome: String) -> Dictionary:
	main.call("start", "usa", 0, FIXED_SEED, false, "auto", biome, AiDifficulty.NORMAL)
	var game: Game = main.get_node("Game")
	var cam: RtsCamera = main.get_node("RtsCamera")
	var sidebar: Sidebar = main.get_node("UI/Sidebar")
	var hud: Hud = main.get_node("UI/Hud")
	var pi: PlayerInput = main.get_node("UI/PlayerInput")
	game.fog_enabled = false
	game.spectating = false
	game.local_player = 0
	game.speed = 1.0
	game.paused = false
	cam.cancel_fly_in()
	cam.edge_scroll = false
	cam.set_spectator(false)
	cam.set_cinematic(false)
	cam.set_yaw_deg(0.0, true)
	cam.set_zoom(RtsCamera.DEFAULT_ZOOM, true)
	_sync_hud_alpha(sidebar, hud, RtsCamera.DEFAULT_ZOOM)
	pi.select([])
	return {
		"game": game,
		"world": main.get_node("WorldView") as WorldView,
		"cam": cam,
		"sidebar": sidebar,
		"hud": hud,
		"pi": pi,
	}


func _clear_entities(sim: Sim) -> void:
	for e: Entity in sim.entities.values():
		e.dead = true
	sim.step()
	for p: PlayerState in sim.players:
		p.defeated = false
	sim.winner = -1


func _place_clear(sim: Sim, def_id: String, owner: int, cell: Vector2i) -> Entity:
	var def: EntityDef = Rules.get_def(def_id)
	var sz: Vector2i = def.footprint
	if _footprint_clear(sim, cell, sz):
		return sim.spawn_building(def_id, owner, cell)
	for r: int in range(1, 7):
		for dy: int in range(-r, r + 1):
			for dx: int in range(-r, r + 1):
				var c := cell + Vector2i(dx, dy)
				if _footprint_clear(sim, c, sz):
					return sim.spawn_building(def_id, owner, c)
	return sim.spawn_building(def_id, owner, cell)


func _footprint_clear(sim: Sim, origin: Vector2i, sz: Vector2i) -> bool:
	for dy: int in sz.y:
		for dx: int in sz.x:
			var c := origin + Vector2i(dx, dy)
			if not sim.map.is_passable(c) or sim.pathing.building_at.has(c):
				return false
	return true


func _build_us_base_and_oil(sim: Sim) -> Dictionary:
	var base := sim.players[0].start_cell
	var cy := _place_clear(sim, "construction_yard", 0, base + Vector2i(-2, -1))
	var ref := _place_clear(sim, "refinery", 0, base + Vector2i(3, -1))
	var bar := _place_clear(sim, "barracks", 0, base + Vector2i(2, 3))
	var pad := _place_clear(sim, "helipad", 0, base + Vector2i(6, 3))
	var extras := [
		["power_plant", Vector2i(-5, -2)],
		["power_plant", Vector2i(-5, 1)],
		["power_plant", Vector2i(-2, 3)],
		["war_factory", Vector2i(-2, -5)],
		["radar", Vector2i(2, -5)],
		["guard_turret", Vector2i(6, -5)],
	]
	for item: Array in extras:
		_place_clear(sim, str(item[0]), 0, base + (item[1] as Vector2i))
	var eb := sim.players[1].start_cell
	_place_clear(sim, "construction_yard", 1, eb + Vector2i(-1, -1))
	_place_clear(sim, "power_plant", 1, eb + Vector2i(-4, -1))

	var wells := _wells_near(sim.map, base + Vector2i(9, -2), 5)
	var w0 := wells[0] if wells.size() > 0 else base + Vector2i(9, -2)
	var w1 := wells[1] if wells.size() > 1 else base + Vector2i(12, -2)
	var t0 := sim.spawn_unit("tanker", 0, _walkable(sim, w0 + Vector2i(-1, 0)))
	var t1 := sim.spawn_unit("tanker", 0, _walkable(sim, ref.cell + Vector2i(2, 2)))
	sim.issue(Command.make(Command.Type.HARVEST, 0, [t0.id], w0))
	sim.issue(Command.make(Command.Type.HARVEST, 0, [t1.id], w1))

	var tank := sim.spawn_unit("abrams", 0, _walkable(sim, base + Vector2i(0, -7)))
	tank.facing = Vector2i(Fx.ONE, -333)
	tank.vet_rank = 1
	sim.spawn_unit("ifv", 0, _walkable(sim, base + Vector2i(4, -7)))
	sim.spawn_unit("transport_heli", 0, pad.cell + Vector2i(1, 1))
	sim.spawn_unit("rifleman", 0, _walkable(sim, bar.cell + Vector2i(0, 3)))
	sim.players[0].credits = 4250
	SimEconomy.refresh_owned(sim)
	var base_w := WorldSpace.to_world(cy.pos).lerp(WorldSpace.to_world(ref.pos), 0.55)
	return {
		"tanker_a": t0, "guard_tank": tank, "base_w": base_w, "oil_w": WorldSpace.cell_center(w0)
	}


func _stage_battle(sim: Sim, patch: Vector2i, launch: bool) -> Dictionary:
	var lz_us := patch + Vector2i(9, 6)
	var lz_ru := patch + Vector2i(14, 5)
	var hawk_off := Vector2i(-4, 3) if launch else Vector2i(-10, 5)
	var mi8_off := Vector2i(5, -2) if launch else Vector2i(10, -4)
	var hawk := _spawn_loaded_heli(sim, 0, lz_us + hawk_off, Vector2i(Fx.ONE, -333))
	var mi8 := _spawn_loaded_heli(sim, 1, lz_ru + mi8_off, Vector2i(-Fx.ONE, 250))

	var us_specs := [
		["abrams", Vector2i(2, 8)],
		["abrams", Vector2i(3, 12)],
		["ifv", Vector2i(4, 3)],
		["mshorad", Vector2i(1, 10)],
		["rifleman", Vector2i(5, 11)],
		["rocket_soldier", Vector2i(5, 4)],
		["attack_heli", Vector2i(3, 1)],
	]
	var ru_specs := [
		["t90m", Vector2i(16, 7)],
		["t90m", Vector2i(17, 11)],
		["ifv", Vector2i(15, 3)],
		["pantsir", Vector2i(18, 9)],
		["rifleman", Vector2i(14, 10)],
		["rocket_soldier", Vector2i(14, 6)],
	]
	var us_units := _spawn_force(sim, 0, patch, us_specs, Vector2i(Fx.ONE, 0))
	var ru_units := _spawn_force(sim, 1, patch, ru_specs, Vector2i(-Fx.ONE, 0))
	us_units[0].vet_rank = 2
	_place_clear(sim, "bunker", 1, patch + Vector2i(17, 2))
	var b := {
		"patch": patch,
		"lz_us": lz_us,
		"lz_ru": lz_ru,
		"lz_world": WorldSpace.cell_center(lz_us),
		"mid_world": WorldSpace.cell_center(patch + Vector2i(10, 8)),
		"hawk": hawk[0],
		"sq_drop": hawk[1],
		"mi8": mi8[0],
		"abrams_1": us_units[0],
		"bradley": us_units[2],
		"t90_1": ru_units[0],
		"pantsir": ru_units[3],
		"us_ids":
		[
			us_units[0].id,
			us_units[1].id,
			us_units[2].id,
			us_units[4].id,
			us_units[5].id,
			us_units[6].id,
		],
		"ru_ids": [ru_units[0].id, ru_units[1].id, ru_units[2].id, ru_units[4].id, ru_units[5].id],
	}
	if launch:
		_launch_ground_clash(sim, b)
		_launch_hot_drops(sim, b)
	return b


func _spawn_force(
	sim: Sim, owner: int, patch: Vector2i, specs: Array, facing: Vector2i
) -> Array[Entity]:
	var out: Array[Entity] = []
	for s: Array in specs:
		var def_id := str(s[0])
		var cell := patch + (s[1] as Vector2i)
		var def: EntityDef = Rules.get_def(def_id)
		var pos_cell := cell if def.is_air() else _walkable(sim, cell)
		var u := sim.spawn_unit(def_id, owner, pos_cell)
		u.facing = facing
		out.append(u)
	return out


func _spawn_loaded_heli(sim: Sim, owner: int, cell: Vector2i, facing: Vector2i) -> Array[Entity]:
	var heli := sim.spawn_unit("transport_heli", owner, cell)
	heli.facing = facing
	var sq := sim.spawn_unit("rifleman", owner, cell)
	sq.facing = Vector2i(Fx.ONE if owner == 0 else -Fx.ONE, 0)
	heli.passengers.append(sq)
	sim.entities.erase(sq.id)
	return [heli, sq]


func _launch_ground_clash(sim: Sim, b: Dictionary) -> void:
	var patch: Vector2i = b["patch"]
	var us_ids: Array[int] = []
	var ru_ids: Array[int] = []
	us_ids.assign(b["us_ids"])
	ru_ids.assign(b["ru_ids"])
	sim.issue(Command.make(Command.Type.ATTACK_MOVE, 0, us_ids, patch + Vector2i(16, 8)))
	sim.issue(Command.make(Command.Type.ATTACK_MOVE, 1, ru_ids, patch + Vector2i(6, 8)))


func _launch_hot_drops(sim: Sim, b: Dictionary) -> void:
	var hawk: Entity = b["hawk"]
	var mi8: Entity = b["mi8"]
	var pan: Entity = b["pantsir"]
	if not hawk.dead:
		sim.issue(Command.make(Command.Type.HOT_DROP, 0, [hawk.id], b["lz_us"] as Vector2i))
	if not mi8.dead:
		sim.issue(Command.make(Command.Type.HOT_DROP, 1, [mi8.id], b["lz_ru"] as Vector2i))
	if not pan.dead and not hawk.dead:
		var aa := Command.make(Command.Type.ATTACK, 1, [pan.id])
		aa.target_id = hawk.id
		sim.issue(aa)


func _queue_demo_items(sim: Sim) -> void:
	for def_id: String in ["abrams", "ifv", "rifleman"]:
		var q := Command.make(Command.Type.QUEUE, 0)
		q.def_id = def_id
		sim.issue(q)


func _capture_stills(main: Node, out_dir: String, biome: String) -> void:
	var ctx := _start_clean(main, biome)
	var game: Game = ctx["game"]
	var world: WorldView = ctx["world"]
	var cam: RtsCamera = ctx["cam"]
	var sidebar: Sidebar = ctx["sidebar"]
	var hud: Hud = ctx["hud"]
	var pi: PlayerInput = ctx["pi"]
	_clear_entities(game.sim)
	var base := _build_us_base_and_oil(game.sim)
	_queue_demo_items(game.sim)
	game.paused = true
	for i: int in 75:
		game.step_once()
		await _frames(1)

	cam.focus(
		(base["base_w"] as Vector3).lerp(base["oil_w"] as Vector3, 0.42) + Vector3(0.0, 0.0, 1.5)
	)
	cam.set_zoom(40.0, true)
	pi.select([(base["tanker_a"] as Entity).id])
	sidebar.select_tab(0)
	await _sync_and_save(world, sidebar, pi, out_dir.path_join("base_oil.png"))

	pi.select([(base["guard_tank"] as Entity).id])
	sidebar.select_tab(3)
	var card: BuildDetailCard = sidebar.detail_card()
	card.on_item_hovered("rocket_artillery", false, game.local_state())
	hud.say("War Factory online — M1A2 Abrams in production.")
	cam.focus((base["base_w"] as Vector3) + Vector3(-2.0, 0.0, -2.0))
	await _sync_and_save(world, sidebar, pi, out_dir.path_join("sidebar_detail.png"))
	card.clear_card()

	ctx = _start_clean(main, biome)
	game = ctx["game"]
	world = ctx["world"]
	cam = ctx["cam"]
	sidebar = ctx["sidebar"]
	hud = ctx["hud"]
	pi = ctx["pi"]
	_clear_entities(game.sim)
	_build_us_base_and_oil(game.sim)
	var b := _stage_battle(game.sim, _find_open_patch(game.sim.map, 20, 14), true)
	var hawk: Entity = b["hawk"]
	var sq_drop: Entity = b["sq_drop"]
	var lz_w: Vector3 = b["lz_world"]
	var mid_w: Vector3 = b["mid_world"]
	game.paused = true
	for i: int in 38:
		game.step_once()
		_keep_actors_alive(b)
		if i == 26:
			world.effects.rotor_wash.pulse(hawk.id, WorldSpace.to_world(hawk.pos), 1.25)
			world.effects.combat_vfx.spawn_smoke_screen(mid_w + Vector3(1.2, 0.0, 0.8), 1.15)
		await _frames(1)

	var hp := WorldSpace.to_world(hawk.pos)
	var sp := (
		WorldSpace.to_world(sq_drop.pos)
		if game.sim.get_entity(sq_drop.id) != null
		else lz_w + Vector3(0.5, 0.0, 0.8)
	)
	_stage_still_vfx(world, b, sp)
	for k: int in 18:
		world.effects.rotor_wash.pulse(hawk.id, hp, 1.25)
		await process_frame
	game.paused = true

	pi.select([(b["abrams_1"] as Entity).id, hawk.id])
	sidebar.select_tab(3)
	cam.focus(mid_w + Vector3(1.5, 0.0, 0.0))
	cam.set_zoom(40.0, true)
	await _sync_and_save(world, sidebar, pi, out_dir.path_join("strategic.png"))

	sidebar.visible = false
	hud.visible = false
	var hv := world.view_of(hawk.id)
	var hy := hv.model.position.y if hv != null and hv.model != null else 1.4
	var focus_pt := hp.lerp(sp, 0.34) + Vector3(0.4, hy * 0.52 + 0.45, 0.0)
	cam.set_spectator(true)
	cam.spectator.set_pose(cam, focus_pt + Vector3(-2.3, 1.85, 4.7), focus_pt)
	await _sync_and_save(world, sidebar, pi, out_dir.path_join("close_hotdrop.png"))


func _stage_still_vfx(world: WorldView, b: Dictionary, sp: Vector3) -> void:
	var hawk: Entity = b["hawk"]
	var mi8: Entity = b["mi8"]
	var hp := WorldSpace.to_world(hawk.pos)
	var mp := WorldSpace.to_world(mi8.pos)
	var ep := WorldSpace.to_world((b["t90_1"] as Entity).pos)
	var fx := world.effects
	fx.rotor_wash.pulse(hawk.id, hp, 1.25)
	fx.rotor_wash.pulse(mi8.id, mp, 1.0)
	fx.combat_vfx.spawn_flares(hp + Vector3(0.0, 2.2, 0.0), Vector3(1.0, 0.0, -0.2))
	fx.combat_vfx.spawn_flares(mp + Vector3(0.0, 2.4, 0.0), Vector3(-0.9, 0.0, 0.3))
	fx.fire_shot(
		WorldSpace.to_world((b["pantsir"] as Entity).pos),
		hp + Vector3(0.0, 2.1, 0.0),
		2.1,
		EntityDef.Warhead.MISSILE,
		0.6,
		1.4,
		Vector3.INF,
		1
	)
	fx.fire_shot(
		WorldSpace.to_world((b["abrams_1"] as Entity).pos),
		ep,
		0.7,
		EntityDef.Warhead.ARMOR_PIERCING,
		1.2,
		1.2,
		Vector3.INF,
		0
	)
	fx.fire_shot(sp, ep, 0.7, EntityDef.Warhead.BULLET, 0.4, 0.9, Vector3.INF, 0)
	fx.blast((b["mid_world"] as Vector3) + Vector3(3.4, 0.0, -1.6), true, 0.0)
	fx.blast((b["lz_world"] as Vector3) + Vector3(4.5, 0.0, 2.2), false, 0.0)


func _record_movie(main: Node, biome: String) -> void:
	var ctx := _start_clean(main, biome)
	var game: Game = ctx["game"]
	var world: WorldView = ctx["world"]
	var cam: RtsCamera = ctx["cam"]
	var sidebar: Sidebar = ctx["sidebar"]
	var hud: Hud = ctx["hud"]
	var pi: PlayerInput = ctx["pi"]
	var sim: Sim = game.sim
	_clear_entities(sim)
	var base := _build_us_base_and_oil(sim)
	_queue_demo_items(sim)
	for i: int in 25:
		game.step_once()
	sidebar.select_tab(3)
	var base_view: Vector3 = (
		(base["base_w"] as Vector3).lerp(base["oil_w"] as Vector3, 0.42) + Vector3(0.0, 0.0, 1.5)
	)
	cam.focus(base_view)
	pi.select([(base["tanker_a"] as Entity).id])
	await _frames(3)
	# WHY: Act 1 (0.0-5.0 s = 150 f) - locked 40 m strategic view of US base & active oil field.
	for f: int in 150:
		await _step_movie_frame()

	var b := _stage_battle(sim, _find_open_patch(sim.map, 20, 14), false)
	var hawk: Entity = b["hawk"]
	var mi8: Entity = b["mi8"]
	var pan: Entity = b["pantsir"]
	var lz_w: Vector3 = b["lz_world"]
	var mid_w: Vector3 = b["mid_world"]
	_launch_ground_clash(sim, b)
	cam.focus(mid_w + Vector3(1.0, 0.0, 0.0))
	pi.select([(b["abrams_1"] as Entity).id, (b["bradley"] as Entity).id])
	# WHY: Act 2 (5.0-12.0 s = 210 f) - locked 40 m combined-arms fight with tactical nameplates.
	for f: int in 210:
		if f == 140:
			_launch_hot_drops(sim, b)
		elif f == 95:
			world.effects.combat_vfx.spawn_smoke_screen(mid_w + Vector3(1.5, 0.0, 0.6), 1.15)
		elif f == 150:
			world.effects.blast(mid_w + Vector3(4.0, 0.0, -1.8), true, 0.0)
		elif f == 185 and not hawk.dead:
			world.effects.combat_vfx.spawn_flares(
				WorldSpace.to_world(hawk.pos) + Vector3(0.0, 3.0, 0.0), Vector3(1.0, 0.0, 0.0)
			)
		_keep_actors_alive(b)
		await _step_movie_frame()

	# WHY: Act 3 (12.0-13.8 s = 54 f) - smooth dual-scale zoom 40 m -> 5.1 m into UH-60 LZ.
	var start_f := mid_w + Vector3(1.0, 0.0, 0.0)
	var close_f := lz_w + Vector3(0.3, 0.0, 0.2)
	for f: int in 54:
		var u := _smooth(float(f) / 53.0)
		var z := lerpf(40.0, CLOSE_ZOOM, u)
		cam.focus(start_f.lerp(close_f, u))
		cam.set_yaw_deg(lerpf(0.0, -26.0, u), true)
		cam.set_zoom(z, true)
		_sync_hud_alpha(sidebar, hud, z)
		if f >= 34 and not hawk.dead:
			world.effects.rotor_wash.pulse(hawk.id, WorldSpace.to_world(hawk.pos), 1.25)
		_keep_actors_alive(b)
		await _step_movie_frame()

	# WHY: Act 4 (13.8-21.8 s = 240 f) - locked 5.1 m close-band tripod during UH-60 hot drop.
	cam.focus(close_f)
	cam.set_yaw_deg(-26.0, true)
	cam.set_zoom(CLOSE_ZOOM, true)
	_sync_hud_alpha(sidebar, hud, CLOSE_ZOOM)
	for f: int in 240:
		game.speed = 0.45 if f < 130 else 0.9
		var hp := WorldSpace.to_world(hawk.pos) if not hawk.dead else lz_w
		if f < 165 and not hawk.dead:
			world.effects.rotor_wash.pulse(hawk.id, hp, 1.25)
		if f == 12 or f == 88:
			world.effects.combat_vfx.spawn_flares(hp + Vector3(0.0, 2.3, 0.0), Vector3(1, 0, -0.25))
		elif f == 28 and not pan.dead:
			world.effects.fire_shot(
				WorldSpace.to_world(pan.pos),
				hp + Vector3(0.0, 2.0, 0.0),
				2.0,
				EntityDef.Warhead.MISSILE,
				0.6,
				1.3,
				Vector3.INF,
				1
			)
		elif f == 55 and not mi8.dead:
			world.effects.combat_vfx.spawn_flares(
				WorldSpace.to_world(mi8.pos) + Vector3(0.0, 2.4, 0.0), Vector3(-1.0, 0.0, 0.2)
			)
		elif f == 100:
			world.effects.blast(mid_w + Vector3(3.2, 0.0, -1.2), true, 0.0)
		elif f == 160:
			world.effects.blast(lz_w + Vector3(5.2, 0.0, 2.0), false, 0.0)
		_keep_actors_alive(b)
		await _step_movie_frame()

	# WHY: Act 5a (21.8-23.6 s = 54 f) - smooth dual-scale zoom back out 5.1 m -> 40 m.
	game.speed = 1.0
	var out_e := mid_w + Vector3(1.0, 0.0, 0.0)
	for f: int in 54:
		var u := _smooth(float(f) / 53.0)
		var z := lerpf(CLOSE_ZOOM, 40.0, u)
		cam.focus(close_f.lerp(out_e, u))
		cam.set_yaw_deg(lerpf(-26.0, 0.0, u), true)
		cam.set_zoom(z, true)
		_sync_hud_alpha(sidebar, hud, z)
		_keep_actors_alive(b)
		await _step_movie_frame()

	# WHY: Act 5b (23.6-28.0 s = 132 f) - locked 40 m aftermath hold showing battle & nameplates.
	cam.focus(out_e)
	cam.set_yaw_deg(0.0, true)
	cam.set_zoom(40.0, true)
	_sync_hud_alpha(sidebar, hud, 40.0)
	for f: int in 132:
		if f == 45:
			world.effects.blast(mid_w + Vector3(4.2, 0.0, 1.5), true, 0.0)
		_keep_actors_alive(b)
		await _step_movie_frame()


func _step_movie_frame() -> void:
	await process_frame
	if _movie_out_dir != "":
		await RenderingServer.frame_post_draw
		var path := _movie_out_dir.path_join("frame%06d.jpg" % _movie_frame)
		root.get_texture().get_image().save_jpg(path, 0.96)
		_movie_frame += 1


func _keep_actors_alive(b: Dictionary) -> void:
	for key: String in ["hawk", "mi8", "abrams_1", "t90_1", "pantsir", "sq_drop"]:
		var ent := b.get(key) as Entity
		if ent != null and not ent.dead:
			var floor_hp := Fx.div(ent.def.max_hp * 2, 5)
			if ent.hp < floor_hp:
				ent.hp = floor_hp


func _sync_hud_alpha(sidebar: Sidebar, hud: Hud, zoom_m: float) -> void:
	var a := smoothstep(HUD_FADE_LOW, HUD_FADE_HIGH, zoom_m)
	sidebar.visible = a > 0.02
	hud.visible = a > 0.02
	sidebar.modulate.a = a
	hud.modulate.a = a


func _sync_and_save(world: WorldView, sidebar: Sidebar, pi: PlayerInput, path: String) -> void:
	TeamVisuals.sync_presentation()
	world.effects.sync_presentation()
	world.tactical_overlay.sync_presentation()
	sidebar.set("_refresh", 0.0)
	pi.queue_redraw()
	await _frames(10)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(path)
	print("  captured %s  zt=%.2f" % [path, Presentation.zoom_t()])


func _wells_near(map: MapData, center: Vector2i, radius: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for dy: int in range(-radius, radius + 1):
		for dx: int in range(-radius, radius + 1):
			var c := center + Vector2i(dx, dy)
			if map.is_well(c):
				out.append(c)
	return out


func _walkable(sim: Sim, cell: Vector2i) -> Vector2i:
	var w := sim.pathing.nearest_walkable(cell)
	return w if w != Pathing.NO_CELL else cell


func _find_open_patch(map: MapData, w: int, h: int) -> Vector2i:
	var mx := Fx.div(map.width - w, 2)
	var my := Fx.div(map.height - h, 2)
	for r: int in range(0, 38, 2):
		for dy: int in range(-r, r + 1, 2):
			for dx: int in range(-r, r + 1, 2):
				var o := Vector2i(mx + dx, my + dy)
				if _is_flat_open(map, o, w, h):
					return o
	return Vector2i(mx, my)


func _is_flat_open(map: MapData, o: Vector2i, w: int, h: int) -> bool:
	if o.x < 4 or o.y < 4 or o.x + w >= map.width - 4 or o.y + h >= map.height - 4:
		return false
	for y: int in range(o.y, o.y + h):
		for x: int in range(o.x, o.x + w):
			var c := Vector2i(x, y)
			if map.terrain_at(c) != MapData.Terrain.GROUND or map.is_well(c):
				return false
	return true


func _smooth(t: float) -> float:
	var x := clampf(t, 0.0, 1.0)
	return x * x * (3.0 - 2.0 * x)


func _frames(n: int) -> void:
	for i: int in n:
		await process_frame
