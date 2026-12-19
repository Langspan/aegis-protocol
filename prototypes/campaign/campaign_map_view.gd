class_name CampaignMapView
extends Control
## Dark ops-room world map canvas with real Natural Earth coastlines,
## nation tinting, tactical graticule, pan/zoom, and theater camera presets.

signal map_clicked(geo: Vector2, button: int)
signal map_hovered(geo: Vector2)

const OCEAN_COLOR := Color(0.032, 0.056, 0.098)
const GRID_COLOR := Color(0.085, 0.145, 0.235, 0.65)
const LAND_FILL := Color(0.078, 0.125, 0.188)
const COAST_LINE := Color(0.22, 0.42, 0.58, 0.90)
const BORDER_LINE := Color(0.14, 0.25, 0.36, 0.65)

var outline: Dictionary = {}
var nations: Dictionary = {}
var overlay_drawer: Callable = Callable()

var _center_geo := Vector2(58.0, 38.0)
var _zoom := 1.0
var _dragging := false
var _last_mouse := Vector2.ZERO


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	outline = CampaignWorld.load_outline()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_sync_size()
	get_viewport().size_changed.connect(_sync_size)


func _sync_size() -> void:
	var vp := get_viewport_rect().size
	if size.x < 10.0 or size.y < 10.0:
		size = vp
	queue_redraw()


## Sets the camera center (lon, lat) and zoom factor cleanly.
func set_camera(center: Vector2, zoom_val: float) -> void:
	_center_geo = Vector2(clampf(center.x, -160.0, 170.0), clampf(center.y, -45.0, 68.0))
	_zoom = clampf(zoom_val, 0.85, 6.5)
	queue_redraw()


## Focuses one of the preset strategic theater views.
func focus_theater(theater: String) -> void:
	match theater:
		"world":
			set_camera(Vector2(38.0, 26.0), 0.90)
		"europe":
			set_camera(Vector2(31.0, 50.8), 3.7)
		"mideast":
			set_camera(Vector2(49.0, 31.8), 3.9)
		"asia":
			set_camera(Vector2(130.0, 33.5), 3.1)
		_:
			set_camera(Vector2(84.0, 37.5), 1.18)


## Projects WGS-84 (lon, lat) into local canvas pixel coordinates.
func geo_to_screen(geo: Vector2) -> Vector2:
	var half := Vector2((size.x - 310.0) * 0.5, (size.y + 48.0) * 0.5)
	var base_scale := minf(size.x / 310.0, size.y / 145.0) * _zoom
	var x := half.x + (geo.x - _center_geo.x) * base_scale
	var y := half.y - (geo.y - _center_geo.y) * base_scale * 1.28
	return Vector2(x, y)


## Inverse projects a local canvas pixel into WGS-84 (lon, lat).
func screen_to_geo(screen: Vector2) -> Vector2:
	var half := Vector2((size.x - 310.0) * 0.5, (size.y + 48.0) * 0.5)
	var base_scale := maxf(0.01, minf(size.x / 310.0, size.y / 145.0) * _zoom)
	var lon := _center_geo.x + (screen.x - half.x) / base_scale
	var lat := _center_geo.y - (screen.y - half.y) / (base_scale * 1.28)
	return Vector2(lon, lat)


## Returns the current zoom level so overlays can scale icons sensibly.
func get_zoom() -> float:
	return _zoom


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_zoom_at(mb.position, 1.18)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_zoom_at(mb.position, 1.0 / 1.18)
		elif mb.button_index == MOUSE_BUTTON_MIDDLE or mb.button_index == MOUSE_BUTTON_RIGHT:
			_dragging = mb.pressed
			_last_mouse = mb.position
			if not mb.pressed and mb.button_index == MOUSE_BUTTON_RIGHT:
				map_clicked.emit(screen_to_geo(mb.position), MOUSE_BUTTON_RIGHT)
		elif mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			map_clicked.emit(screen_to_geo(mb.position), MOUSE_BUTTON_LEFT)
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _dragging:
			var delta := mm.position - _last_mouse
			_last_mouse = mm.position
			var base_scale := maxf(0.01, minf(size.x / 310.0, size.y / 145.0) * _zoom)
			_center_geo.x = clampf(_center_geo.x - delta.x / base_scale, -160.0, 170.0)
			_center_geo.y = clampf(_center_geo.y + delta.y / (base_scale * 1.28), -45.0, 68.0)
			queue_redraw()
		else:
			map_hovered.emit(screen_to_geo(mm.position))


func _zoom_at(mouse_pos: Vector2, factor: float) -> void:
	var before := screen_to_geo(mouse_pos)
	_zoom = clampf(_zoom * factor, 0.85, 6.5)
	var after := screen_to_geo(mouse_pos)
	_center_geo += before - after
	_center_geo = Vector2(clampf(_center_geo.x, -160.0, 170.0), clampf(_center_geo.y, -45.0, 68.0))
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), OCEAN_COLOR, true)
	_draw_graticule()
	_draw_land()
	_draw_nations()
	_draw_theater_frames()
	if overlay_drawer.is_valid():
		overlay_drawer.call(self)


func _draw_graticule() -> void:
	var font := ThemeDB.fallback_font
	for lon_i: int in range(-180, 181, 20):
		var a := geo_to_screen(Vector2(float(lon_i), -60.0))
		var b := geo_to_screen(Vector2(float(lon_i), 78.0))
		if a.x >= -20.0 and a.x <= size.x + 20.0:
			draw_line(a, b, GRID_COLOR, 1.0)
			var tag := "%dE" % lon_i if lon_i >= 0 else "%dW" % abs(lon_i)
			draw_string(
				font, Vector2(a.x + 4.0, size.y - 8.0), tag, 0, -1, 10, Color(0.3, 0.45, 0.6, 0.55)
			)
	for lat_i: int in range(-40, 81, 20):
		var a := geo_to_screen(Vector2(-180.0, float(lat_i)))
		var b := geo_to_screen(Vector2(180.0, float(lat_i)))
		if a.y >= -20.0 and a.y <= size.y + 20.0:
			var col := Color(0.16, 0.30, 0.44, 0.65) if lat_i == 0 else GRID_COLOR
			draw_line(a, b, col, 1.0)
			var tag := "%dN" % lat_i if lat_i >= 0 else "%dS" % abs(lat_i)
			draw_string(font, Vector2(8.0, a.y - 3.0), tag, 0, -1, 10, Color(0.3, 0.45, 0.6, 0.55))


func _draw_land() -> void:
	var land_rings: Array = outline.get("land", [])
	for ring: Variant in land_rings:
		var pts := _ring_to_screen(ring as Array)
		if pts.size() >= 3:
			_draw_safe_polygon(pts, LAND_FILL)
			draw_polyline(pts, COAST_LINE, 1.25, true)
	var border_rings: Array = outline.get("borders", [])
	for ring: Variant in border_rings:
		var pts := _ring_to_screen(ring as Array)
		if pts.size() >= 3:
			draw_polyline(pts, BORDER_LINE, 0.9, true)


func _draw_nations() -> void:
	var nation_polys: Dictionary = outline.get("nations", {})
	for nid: String in nation_polys.keys():
		if not nations.has(nid):
			continue
		var col: Color = (nations[nid] as Dictionary)["color"]
		var fill := Color(col.r, col.g, col.b, 0.16)
		var stroke := Color(col.r, col.g, col.b, 0.55)
		var rings: Array = nation_polys[nid]
		for ring: Variant in rings:
			var pts := _ring_to_screen(ring as Array)
			if pts.size() >= 3:
				_draw_safe_polygon(pts, fill)
				draw_polyline(pts, stroke, 1.5, true)


func _draw_theater_frames() -> void:
	var boxes := [
		["EASTERN EUROPE", Vector2(14.0, 44.5), Vector2(46.0, 58.0)],
		["MIDDLE EAST", Vector2(33.5, 23.0), Vector2(59.0, 40.0)],
		["EAST ASIA", Vector2(110.0, 12.0), Vector2(147.0, 49.0)],
	]
	var font := ThemeDB.fallback_font
	for b: Array in boxes:
		var tl := geo_to_screen(Vector2((b[1] as Vector2).x, (b[2] as Vector2).y))
		var br := geo_to_screen(Vector2((b[2] as Vector2).x, (b[1] as Vector2).y))
		var rect := Rect2(tl, br - tl)
		draw_rect(rect, Color(0.32, 0.62, 0.85, 0.18), false, 1.0)
		draw_string(
			font,
			tl + Vector2(6.0, 14.0),
			b[0] as String,
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			11,
			Color(0.55, 0.82, 0.98, 0.50)
		)


func _ring_to_screen(ring: Array) -> PackedVector2Array:
	var pts := PackedVector2Array()
	pts.resize(ring.size())
	for i: int in ring.size():
		var pair: Array = ring[i]
		pts[i] = geo_to_screen(Vector2(float(pair[0]), float(pair[1])))
	return pts


func _draw_safe_polygon(pts: PackedVector2Array, color: Color) -> void:
	# WHY: triangulate first so degenerate simplified rings skip fill without warnings.
	var open_pts := pts
	if (
		open_pts.size() >= 4
		and open_pts[0].distance_squared_to(open_pts[open_pts.size() - 1]) < 0.01
	):
		open_pts = open_pts.slice(0, open_pts.size() - 1)
	if open_pts.size() < 3:
		return
	var tris := Geometry2D.triangulate_polygon(open_pts)
	if tris.is_empty():
		return
	var cols := PackedColorArray([color])
	draw_colored_polygon(open_pts, color)
	if cols.is_empty():
		return
