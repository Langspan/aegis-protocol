## Radar minimap: terrain, ore and every unit as a dot. Needs a powered
## Radar Station. Click to move the camera.
class_name Minimap
extends Control

const SIZE := 236.0
const PING_LIFE := 6.0

var game: Game
var rts_camera: RtsCamera
var _terrain: ImageTexture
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
			match map.terrain_at(c):
				MapData.Terrain.ROCK:
					color = Color(0.5, 0.4, 0.3)
				MapData.Terrain.WATER:
					color = Color(0.12, 0.32, 0.38)
			img.set_pixel(x, y, color)
	_terrain = ImageTexture.create_from_image(img)


func _process(delta: float) -> void:
	var kept: Array[Dictionary] = []
	for ping: Dictionary in _pings:
		var age := float(ping["age"]) + delta
		if age < PING_LIFE:
			ping["age"] = age
			kept.append(ping)
	_pings = kept
	queue_redraw()


func _on_sim_events(events: Array[Dictionary]) -> void:
	for ev: Dictionary in events:
		var kind := str(ev.get("type", ""))
		if kind == "superweapon_detected" or kind == "superweapon_launched":
			_pings.append({"pos": ev["pos"], "color": Color(1.0, 0.2, 0.15), "age": 0.0})
		elif kind == "strike_launched":
			_pings.append({"pos": ev["pos"], "color": Color(1.0, 0.7, 0.2), "age": 0.0})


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
	draw_texture_rect(_terrain, Rect2(Vector2.ZERO, Vector2(SIZE, SIZE)), false)
	for i in map.oil.size():
		if map.oil_max[i] > 0:
			var cell := Vector2(i % map.width, Fx.div(i, map.width))
			var color := Color(0.05, 0.05, 0.05) if map.oil[i] > 0 else Color(0.55, 0.45, 0.32)
			draw_rect(Rect2(cell * px - Vector2.ONE, Vector2(px + 2, px + 2)), color)
	var viewer := -1 if game.spectating else game.local_player
	for e: Entity in game.sim.entities.values():
		if (
			viewer >= 0
			and game.sim.are_enemies(viewer, e.owner)
			and SimEw.is_blinded_for(game.sim, viewer, e.pos)
		):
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


func _draw_ew_zones(px: float, viewer: int) -> void:
	for e: Entity in game.sim.entities.values():
		if e.dead or not e.deployed or e.def.ew_radius <= 0:
			continue
		var at := Vector2(e.pos) / Fx.ONE * px
		var rad := float(e.def.ew_radius) / Fx.ONE * px
		var enemy := viewer >= 0 and game.sim.are_enemies(viewer, e.owner)
		var fill := Color(0.18, 0.08, 0.25, 0.55) if enemy else Color(0.2, 0.85, 1.0, 0.14)
		var rim := Color(0.85, 0.35, 1.0, 0.8) if enemy else Color(0.25, 0.9, 1.0, 0.6)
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
