## Repeatable 1920x1080 BEFORE/AFTER building inspection capture tool.
## Captures all priority buildings at default 40 m / 55 deg strategic camera (both teams),
## tactical ~15 m views, close ~6 m hero views, and powered/producing vs unpowered status.
## Usage: godot --path . -s res://tools/building_shots.gd -- <out_dir> [prefix]
extends SceneTree

const MAIN_SCENE := "res://scenes/main.tscn"
const VIEWPORT_SIZE := Vector2i(1920, 1080)

const CORE_BUILDINGS: Array[String] = [
	"construction_yard",
	"power_plant",
	"refinery",
	"barracks",
	"war_factory",
]
const ADV_BUILDINGS: Array[String] = [
	"radar",
	"airfield",
	"helipad",
	"tech_center",
	"guard_turret",
	"bunker",
	"sam_site",
	"point_defense",
	"repair_depot",
]
const CLOSE_HERO_BUILDINGS: Array[String] = [
	"construction_yard",
	"power_plant",
	"refinery",
	"barracks",
	"war_factory",
	"bunker",
	"sam_site",
	"radar",
	"airfield",
	"helipad",
	"tech_center",
]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir := args[0] if args.size() > 0 else OS.get_user_data_dir()
	var prefix := args[1] if args.size() > 1 else "shot"
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = VIEWPORT_SIZE
	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	root.add_child(main)
	await _frames(4)

	await _shot_strategic_core(main, out_dir.path_join("%s_40m_core_both.png" % prefix))
	await _shot_strategic_adv(main, out_dir.path_join("%s_40m_adv_both.png" % prefix))
	await _shot_status_compare(main, out_dir.path_join("%s_40m_status_compare.png" % prefix))
	await _shot_tactical_group(
		main,
		out_dir.path_join("%s_15m_core_us.png" % prefix),
		["construction_yard", "power_plant", "refinery"],
		0,
		false
	)
	await _shot_tactical_group(
		main,
		out_dir.path_join("%s_15m_prod_ru.png" % prefix),
		["barracks", "war_factory", "radar"],
		1,
		true
	)
	await _shot_tactical_group(
		main,
		out_dir.path_join("%s_15m_defenses_both.png" % prefix),
		["guard_turret", "bunker", "sam_site", "point_defense"],
		0,
		false,
		true
	)
	await _shot_tactical_group(
		main,
		out_dir.path_join("%s_15m_air_tech.png" % prefix),
		["airfield", "helipad", "tech_center"],
		0,
		false
	)
	for b_id: String in CLOSE_HERO_BUILDINGS:
		await _shot_close_hero(main, b_id, out_dir.path_join("%s_6m_%s.png" % [prefix, b_id]))

	main.queue_free()
	await _frames(2)
	ModelLibrary.clear_cache()
	quit()


func _reset_scene(main: Node, map_seed: int) -> Dictionary:
	main.call("start", "usa", 0, map_seed, false)
	var game: Game = main.get_node("Game")
	var world: WorldView = main.get_node("WorldView")
	var cam: RtsCamera = main.get_node("RtsCamera")
	var sidebar: Control = main.get_node("UI/Sidebar")
	var hud: Control = main.get_node("UI/Hud")
	var input: PlayerInput = main.get_node("UI/PlayerInput")
	game.paused = true
	game.fog_enabled = false
	cam.cancel_fly_in()
	cam.set_zoom(RtsCamera.DEFAULT_ZOOM, true)
	sidebar.visible = false
	hud.visible = false
	input.select([])
	return {"game": game, "world": world, "cam": cam, "input": input}


func _shot_strategic_core(main: Node, path: String) -> void:
	var ctx := _reset_scene(main, 7)
	var sim: Sim = ctx["game"].sim
	var cam: RtsCamera = ctx["cam"]
	_clear_units(sim)
	var base := _find_flat_patch(sim.map, 24, 12)
	var xs: Array[int] = [0, 5, 9, 14, 18]
	for i: int in CORE_BUILDINGS.size():
		sim.spawn_building(CORE_BUILDINGS[i], 0, base + Vector2i(xs[i], 0))
		sim.spawn_building(CORE_BUILDINGS[i], 1, base + Vector2i(xs[i], 6))
	SimEconomy.refresh_owned(sim)
	cam.set_zoom(RtsCamera.DEFAULT_ZOOM, true)
	cam.focus(WorldSpace.cell_center(base + Vector2i(10, 4)))
	await _frames(10)
	await _capture(path)


func _shot_strategic_adv(main: Node, path: String) -> void:
	var ctx := _reset_scene(main, 7)
	var sim: Sim = ctx["game"].sim
	var cam: RtsCamera = ctx["cam"]
	_clear_units(sim)
	var base := _find_flat_patch(sim.map, 26, 14)
	var placements_us := [
		["radar", Vector2i(0, 0)],
		["airfield", Vector2i(4, 0)],
		["helipad", Vector2i(10, 0)],
		["tech_center", Vector2i(14, 0)],
		["guard_turret", Vector2i(19, 0)],
		["bunker", Vector2i(21, 0)],
		["sam_site", Vector2i(21, 3)],
		["point_defense", Vector2i(19, 3)],
		["repair_depot", Vector2i(0, 3)],
	]
	for item: Array in placements_us:
		sim.spawn_building(str(item[0]), 0, base + (item[1] as Vector2i))
		sim.spawn_building(str(item[0]), 1, base + (item[1] as Vector2i) + Vector2i(0, 7))
	SimEconomy.refresh_owned(sim)
	cam.set_zoom(RtsCamera.DEFAULT_ZOOM, true)
	cam.focus(WorldSpace.cell_center(base + Vector2i(11, 6)))
	await _frames(10)
	await _capture(path)


func _shot_status_compare(main: Node, path: String) -> void:
	var ctx := _reset_scene(main, 7)
	var sim: Sim = ctx["game"].sim
	var cam: RtsCamera = ctx["cam"]
	var world: WorldView = ctx["world"]
	_clear_units(sim)
	var base := _find_flat_patch(sim.map, 22, 12)
	var left_ids: Array[int] = []
	left_ids.append(sim.spawn_building("power_plant", 0, base + Vector2i(0, 1)).id)
	left_ids.append(sim.spawn_building("construction_yard", 0, base + Vector2i(3, 0)).id)
	left_ids.append(sim.spawn_building("war_factory", 0, base + Vector2i(7, 0)).id)
	left_ids.append(sim.spawn_building("barracks", 0, base + Vector2i(3, 5)).id)
	left_ids.append(sim.spawn_building("radar", 0, base + Vector2i(7, 5)).id)
	var right_ids: Array[int] = []
	right_ids.append(sim.spawn_building("power_plant", 1, base + Vector2i(13, 1)).id)
	right_ids.append(sim.spawn_building("construction_yard", 1, base + Vector2i(16, 0)).id)
	right_ids.append(sim.spawn_building("war_factory", 1, base + Vector2i(16, 5)).id)
	right_ids.append(sim.spawn_building("radar", 1, base + Vector2i(13, 5)).id)
	SimEconomy.refresh_owned(sim)
	sim.players[0].credits = 4000
	sim.players[0].queue(EntityDef.Category.VEHICLE).append("abrams")
	sim.players[0].queue(EntityDef.Category.INFANTRY).append("rifleman")
	sim.players[0].queue(EntityDef.Category.STRUCTURE).append("power_plant")
	sim.players[1].blackout_ticks = 600
	cam.set_zoom(RtsCamera.DEFAULT_ZOOM, true)
	cam.focus(WorldSpace.cell_center(base + Vector2i(10, 4)))
	await _frames(4)
	for eid: int in left_ids:
		var v := world.view_of(eid)
		if v != null and v.has_method("set_powered"):
			v.call("set_powered", true)
			v.call("set_producing", true)
	for eid: int in right_ids:
		var v := world.view_of(eid)
		if v != null and v.has_method("set_powered"):
			v.call("set_powered", false)
			v.call("set_producing", false)
	await _frames(12)
	await _capture(path)


func _shot_tactical_group(
	main: Node,
	path: String,
	def_ids: Array[String],
	owner_id: int,
	producing: bool,
	alternate_teams := false
) -> void:
	var ctx := _reset_scene(main, 7)
	var sim: Sim = ctx["game"].sim
	var cam: RtsCamera = ctx["cam"]
	var world: WorldView = ctx["world"]
	_clear_units(sim)
	var base := _find_flat_patch(sim.map, 18, 10)
	var x_off := 0
	var spawned: Array[int] = []
	for i: int in def_ids.size():
		var def := Rules.get_def(def_ids[i])
		var team := (i % 2) if alternate_teams else owner_id
		var ent := sim.spawn_building(def_ids[i], team, base + Vector2i(x_off, 2))
		spawned.append(ent.id)
		x_off += maxi(def.footprint.x, 2) + 2
	SimEconomy.refresh_owned(sim)
	if producing:
		sim.players[owner_id].credits = 4000
		sim.players[owner_id].queue(EntityDef.Category.VEHICLE).append("t90m")
		sim.players[owner_id].queue(EntityDef.Category.INFANTRY).append("rifleman")
	var mid_x := Fx.div(x_off - 2, 2)
	cam.set_zoom(15.0, true)
	cam.focus(WorldSpace.cell_center(base + Vector2i(mid_x, 3)))
	await _frames(6)
	if producing:
		for eid: int in spawned:
			var v := world.view_of(eid)
			if v != null and v.has_method("set_producing"):
				v.call("set_producing", true)
	await _frames(10)
	await _capture(path)


func _shot_close_hero(main: Node, def_id: String, path: String) -> void:
	var ctx := _reset_scene(main, 7)
	var sim: Sim = ctx["game"].sim
	var cam: RtsCamera = ctx["cam"]
	var world: WorldView = ctx["world"]
	_clear_units(sim)
	var base := _find_flat_patch(sim.map, 10, 10)
	var def := Rules.get_def(def_id)
	var ent := sim.spawn_building(def_id, 0, base + Vector2i(2, 2))
	SimEconomy.refresh_owned(sim)
	var center := WorldSpace.to_world(ent.pos)
	var span := float(maxi(def.footprint.x, def.footprint.y)) * WorldSpace.CELL_SIZE
	var zoom_dist := clampf(span * 1.15, 6.0, 9.5)
	cam.set_zoom(zoom_dist, true)
	cam.focus(center)
	await _frames(4)
	var v := world.view_of(ent.id)
	if v != null and v.has_method("set_producing"):
		v.call("set_powered", true)
		v.call("set_producing", true)
	await _frames(10)
	await _capture(path)


func _clear_units(sim: Sim) -> void:
	for e: Entity in sim.entities.values():
		if e.def.id != "oil_derrick":
			e.dead = true
	sim.step()


func _find_flat_patch(map: MapData, w: int, h: int) -> Vector2i:
	var mid_x := Fx.div(map.width - w, 2)
	var mid_y := Fx.div(map.height - h, 2)
	for radius: int in range(0, 32, 2):
		for dy: int in range(-radius, radius + 1, 2):
			for dx: int in range(-radius, radius + 1, 2):
				var origin := Vector2i(mid_x + dx, mid_y + dy)
				if _patch_clear(map, origin, w, h):
					return origin
	return Vector2i(16, 16)


func _patch_clear(map: MapData, origin: Vector2i, w: int, h: int) -> bool:
	if (
		origin.x < 4
		or origin.y < 4
		or origin.x + w >= map.width - 4
		or origin.y + h >= map.height - 4
	):
		return false
	for y: int in range(origin.y, origin.y + h):
		for x: int in range(origin.x, origin.x + w):
			var c := Vector2i(x, y)
			if map.terrain_at(c) != MapData.Terrain.GROUND or map.is_well(c):
				return false
	return true


func _frames(count: int) -> void:
	for _i in count:
		await process_frame


func _capture(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var err := img.save_png(path)
	print("SHOT %s (err=%d, %dx%d)" % [path, err, img.get_width(), img.get_height()])
