## Radar minimap: terrain, ore and every unit as a dot. Needs a powered
## Radar Station. Click to move the camera.
class_name Minimap
extends Control

const SIZE := 236.0

var game: Game
var rts_camera: RtsCamera
var _terrain: ImageTexture


func setup(game_node: Game, cam: RtsCamera) -> void:
	game = game_node
	rts_camera = cam
	custom_minimum_size = Vector2(SIZE, SIZE)
	mouse_filter = Control.MOUSE_FILTER_STOP
	game.match_started.connect(_bake)


func online() -> bool:
	return game.is_running() and (game.spectating or game.local_state().has_radar())


func _bake() -> void:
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


func _process(_delta: float) -> void:
	queue_redraw()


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
		draw_string(get_theme_default_font(), Vector2(60, SIZE / 2.0), "RADAR OFFLINE")
		return
	var map := game.sim.map
	var px := SIZE / map.width
	draw_texture_rect(_terrain, Rect2(Vector2.ZERO, Vector2(SIZE, SIZE)), false)
	for i in map.oil.size():
		if map.oil_max[i] > 0:
			var cell := Vector2(i % map.width, Fx.div(i, map.width))
			var color := Color(0.05, 0.05, 0.05) if map.oil[i] > 0 else Color(0.55, 0.45, 0.32)
			draw_rect(Rect2(cell * px - Vector2.ONE, Vector2(px + 2, px + 2)), color)
	for e: Entity in game.sim.entities.values():
		var color := WorldSpace.player_color(e.owner)
		var at := Vector2(e.pos) / Fx.ONE * px
		if e.is_building():
			draw_rect(Rect2(Vector2(e.cell) * px, Vector2(e.def.footprint) * px), color)
		else:
			draw_rect(Rect2(at - Vector2(1.5, 1.5), Vector2(3, 3)), color.lightened(0.3))
	var cam := rts_camera.position / WorldSpace.CELL_SIZE * px
	var view := Vector2(rts_camera.zoom, rts_camera.zoom * 0.6) / WorldSpace.CELL_SIZE * px
	draw_rect(Rect2(Vector2(cam.x, cam.z) - view / 2.0, view), Color.WHITE, false, 1.0)
