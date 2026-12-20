## Radar minimap: terrain, ore and every unit as a dot. Needs a powered
## Radar Station. Click to move the camera.
class_name Minimap
extends Control

const SIZE := 236.0
const PING_LIFE := 6.0

var game: Game
var rts_camera: RtsCamera
var _terrain: ImageTexture
var _fog_img: Image
var _fog_tex: ImageTexture
var _fog_rev: int = -1
var _fog_viewer: int = -99
var _pings: Array[Dictionary] = []


func setup(game_node: Game, cam: RtsCamera) -> void:
	game = game_node
	rts_camera = cam
	custom_minimum_size = Vector2(SIZE, SIZE)
	mouse_filter = Control.MOUSE_FILTER_STOP
	game.match_started.connect(_bake)
	game.sim_events.connect(_on_sim_events)


func online() -> bool:
	if not game.is_running():
		return false
	return game.spectating or SimEw.has_working_radar(game.sim, game.local_player)


func _bake() -> void:
	_pings.clear()
	var map := game.sim.map
	var img := Image.create(map.width, map.height, false, Image.FORMAT_RGB8)
	for y in map.height:
		for x in map.width:
			var c := Vector2i(x, y)
			var color := Color(0.72, 0.6, 0.42)
			if map.is_bridge(c):
				color = Color(0.58, 0.56, 0.52)
			elif map.terrain_at(c) == MapData.Terrain.ROCK:
				if MapLoader.is_landmark_cell(map, c):
					color = Color(0.36, 0.37, 0.38)
				else:
					color = (
						Color(0.38, 0.30, 0.22) if map.height_at(c) >= 2 else Color(0.5, 0.4, 0.3)
					)
			elif map.terrain_at(c) == MapData.Terrain.WATER:
				color = Color(0.12, 0.32, 0.38)
			elif map.surface_at(c) == MapData.Surface.ASPHALT:
				color = Color(0.34, 0.35, 0.36)
			elif map.surface_at(c) == MapData.Surface.CONCRETE:
				color = Color(0.56, 0.55, 0.51)
			img.set_pixel(x, y, color)
	_terrain = ImageTexture.create_from_image(img)
	_fog_img = Image.create(map.width, map.height, false, Image.FORMAT_RGBA8)
	_fog_img.fill(Color(0.03, 0.04, 0.05, 1.0))
	_fog_tex = ImageTexture.create_from_image(_fog_img)
	_fog_rev = -1
	_fog_viewer = -99


func _process(delta: float) -> void:
	var kept: Array[Dictionary] = []
	for ping: Dictionary in _pings:
		var age := float(ping["age"]) + delta
		if age < PING_LIFE:
			ping["age"] = age
			kept.append(ping)
	_pings = kept
	queue_redraw()


func active_ping_count() -> int:
	return _pings.size()


func _on_sim_events(events: Array[Dictionary]) -> void:
	var local := -1 if game.spectating else game.local_player
	for ev: Dictionary in events:
		var kind := str(ev.get("type", ""))
		if kind == "superweapon_detected" or kind == "superweapon_launched":
			_pings.append({"pos": ev["pos"], "color": Color(1.0, 0.2, 0.15), "age": 0.0})
		elif kind == "strike_launched":
			_pings.append({"pos": ev["pos"], "color": Color(1.0, 0.7, 0.2), "age": 0.0})
		elif (
			kind == "trained"
			and local >= 0
			and int(ev.get("player", -1)) == local
			and int(ev.get("batch_index", 0)) == 0
			and ev.has("pos")
		):
			_pings.append({"pos": ev["pos"], "color": Color(0.28, 0.90, 0.56), "age": 0.0})


func _gui_input(event: InputEvent) -> void:
	var button := event as InputEventMouseButton
	var motion := event as InputEventMouseMotion
	var held := motion != null and motion.button_mask & MOUSE_BUTTON_MASK_LEFT
	if (button != null and button.pressed and button.button_index == MOUSE_BUTTON_LEFT) or held:
		if online():
			var map_px := (event as InputEventMouse).position / SIZE
			var world_size := Vector2(game.sim.map.width, game.sim.map.height)
			var at := map_px * world_size * WorldSpace.CELL_SIZE
			rts_camera.focus(Vector3(at.x, 0, at.y))


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, Vector2(SIZE, SIZE)), Color(0.05, 0.07, 0.06))
	if game == null or not online() or _terrain == null:
		var jammed := (
			game != null
			and game.is_running()
			and not game.spectating
			and game.local_state().has_radar()
			and SimEw.is_radar_jammed(game.sim, game.local_player)
		)
		var msg := "RADAR JAMMED" if jammed else "RADAR OFFLINE"
		var msg_col := Color(1.0, 0.35, 0.3) if jammed else Color.WHITE
		draw_string(get_theme_default_font(), Vector2(60, SIZE / 2.0), msg, 0, -1, 16, msg_col)
		return
	var map := game.sim.map
	var px := SIZE / map.width
	var viewer := game.fog_viewer()
	draw_texture_rect(_terrain, Rect2(Vector2.ZERO, Vector2(SIZE, SIZE)), false)
	for i in map.oil.size():
		if map.oil_max[i] > 0:
			var cell_i := Vector2i(i % map.width, Fx.div(i, map.width))
			if viewer >= 0 and not game.sim.fog.is_explored(viewer, cell_i):
				continue
			var cell := Vector2(cell_i)
			var color := Color(0.05, 0.05, 0.05) if map.oil[i] > 0 else Color(0.55, 0.45, 0.32)
			draw_rect(Rect2(cell * px - Vector2.ONE, Vector2(px + 2, px + 2)), color)
	if viewer >= 0 and _fog_tex != null:
		_refresh_fog_texture(viewer)
		draw_texture_rect(_fog_tex, Rect2(Vector2.ZERO, Vector2(SIZE, SIZE)), false)
		for entry: Dictionary in game.sim.fog.known_for(viewer).values():
			var def := Rules.get_def(str(entry["def"]))
			if def == null:
				continue
			var cell_b: Vector2i = entry["cell"]
			if game.sim.fog.is_building_pos_visible(viewer, cell_b, def.footprint):
				continue
			if SimEw.is_blinded_for(game.sim, viewer, entry["pos"]):
				continue
			var gcol := WorldSpace.player_color(int(entry["owner"])).darkened(0.38)
			draw_rect(Rect2(Vector2(cell_b) * px, Vector2(def.footprint) * px), gcol)
	for e: Entity in game.sim.entities.values():
		if _is_hidden_enemy(viewer, e):
			continue
		var color := WorldSpace.player_color(e.owner)
		var at := Vector2(e.pos) / Fx.ONE * px
		if e.is_building():
			draw_rect(Rect2(Vector2(e.cell) * px, Vector2(e.def.footprint) * px), color)
		else:
			draw_rect(Rect2(at - Vector2(1.5, 1.5), Vector2(3, 3)), color.lightened(0.3))
	_draw_ew_zones(px, viewer)
	_draw_pings(px)
	var cam := rts_camera.position / WorldSpace.CELL_SIZE * px
	var view := Vector2(rts_camera.zoom, rts_camera.zoom * 0.6) / WorldSpace.CELL_SIZE * px
	draw_rect(Rect2(Vector2(cam.x, cam.z) - view / 2.0, view), Color.WHITE, false, 1.0)


func _refresh_fog_texture(viewer: int) -> void:
	var fog := game.sim.fog
	if fog.revision == _fog_rev and viewer == _fog_viewer:
		return
	if viewer < 0 or viewer >= fog.grids.size():
		return
	_fog_rev = fog.revision
	_fog_viewer = viewer
	var grid: PackedByteArray = fog.grids[viewer]
	for y: int in fog.height:
		var row := y * fog.width
		for x: int in fog.width:
			var s := grid[row + x]
			if s == SimFog.VISIBLE:
				_fog_img.set_pixel(x, y, Color(0.0, 0.0, 0.0, 0.0))
			elif s == SimFog.SEEN:
				_fog_img.set_pixel(x, y, Color(0.04, 0.05, 0.06, 0.52))
			else:
				_fog_img.set_pixel(x, y, Color(0.02, 0.03, 0.04, 1.0))
	_fog_tex.update(_fog_img)


func _is_hidden_enemy(viewer: int, e: Entity) -> bool:
	if viewer < 0:
		return false
	if e.owner < 0:
		return not game.sim.fog.is_explored(viewer, e.center_cell())
	if not game.sim.are_enemies(viewer, e.owner):
		return false
	if not game.sim.fog.is_entity_visible(viewer, e, game.sim):
		return true
	return SimEw.is_blinded_for(game.sim, viewer, e.pos)


func _draw_ew_zones(px: float, viewer: int) -> void:
	for e: Entity in game.sim.entities.values():
		if e.dead or not e.deployed or e.def.ew_radius <= 0:
			continue
		var is_foe := viewer >= 0 and e.owner >= 0 and game.sim.are_enemies(viewer, e.owner)
		if is_foe and not game.sim.fog.is_explored(viewer, e.center_cell()):
			continue
		var at := Vector2(e.pos) / Fx.ONE * px
		var rad := float(e.def.ew_radius) / Fx.ONE * px
		var fill := Color(0.18, 0.08, 0.25, 0.55) if is_foe else Color(0.2, 0.85, 1.0, 0.14)
		var rim := Color(0.85, 0.35, 1.0, 0.8) if is_foe else Color(0.25, 0.9, 1.0, 0.6)
		draw_circle(at, rad, fill)
		draw_arc(at, rad, 0.0, TAU, 28, rim, 1.5)


func _draw_pings(px: float) -> void:
	for ping: Dictionary in _pings:
		var pos: Vector2i = ping["pos"]
		var at := Vector2(pos) / Fx.ONE * px
		var age := float(ping["age"])
		var cycle := fmod(age * 1.4, 1.0)
		var col: Color = ping["color"]
		col.a = 1.0 - cycle
		draw_arc(at, 4.0 + cycle * 18.0, 0.0, TAU, 24, col, 2.0)
		draw_circle(at, 3.0, ping["color"])
