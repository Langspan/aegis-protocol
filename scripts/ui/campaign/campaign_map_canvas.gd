## Dark ops-room world map canvas for Campaign Fronts (Variant C).
## Draws Natural Earth coastlines, rail links, theater regions, division counters, glowing fronts,
## and supports click-select/redeploy/interdict, drag-pan, and zoom via ZoomInput.
class_name CampaignMapCanvas
extends Control

signal front_clicked(front_id: String)
signal link_clicked(link_id: String)
signal region_clicked(region_id: String)
signal empty_clicked

const OUTLINE_PATH := "res://assets/campaign/world_outline.json"
const OCEAN_COLOR := Color(0.031, 0.047, 0.074, 1.0)
const GRID_COLOR := Color(0.09, 0.14, 0.21, 0.65)
const LAND_FILL := Color(0.075, 0.112, 0.158, 1.0)
const COAST_LINE := Color(0.22, 0.36, 0.49, 0.90)
const BORDER_LINE := Color(0.14, 0.22, 0.31, 0.65)
const BLUE_ACCENT := Color(0.24, 0.56, 0.98, 1.0)
const RED_ACCENT := Color(0.94, 0.27, 0.27, 1.0)
const DRAG_THRESHOLD := 6.0
const MIN_ZOOM := 0.85
const MAX_ZOOM := 6.5

var sim: CampaignSim
var selected_region_id: String = ""
var selected_front_id: String = ""
var selected_link_id: String = ""
var selected_division_id: int = -1
var battle_flashes: Array[Dictionary] = []

var _outline: Dictionary = {}
var _center_geo := Vector2(84.0, 37.5)
var _zoom := 1.18
var _pan_dragging := false
var _left_pressed := false
var _left_dragged := false
var _press_pos := Vector2.ZERO
var _last_mouse := Vector2.ZERO


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_outline = _load_outline()
	_sync_size()
	get_viewport().size_changed.connect(_sync_size)


## Sets camera center (lon, lat) and zoom factor cleanly.
func set_camera(center: Vector2, zoom_val: float) -> void:
	_center_geo = Vector2(clampf(center.x, -160.0, 170.0), clampf(center.y, -45.0, 68.0))
	_zoom = clampf(zoom_val, MIN_ZOOM, MAX_ZOOM)
	queue_redraw()


## Focuses one of the preset strategic theater camera views.
func focus_theater(theater: String) -> void:
	match theater:
		"world":
			set_camera(Vector2(68.0, 35.0), 0.96)
		"europe":
			set_camera(Vector2(31.0, 50.8), 3.7)
		"mideast":
			set_camera(Vector2(49.0, 31.8), 3.9)
		"asia":
			set_camera(Vector2(130.0, 33.5), 3.1)
		_:
			set_camera(Vector2(80.0, 37.5), 1.18)


## Returns the current map zoom multiplier.
func get_zoom() -> float:
	return _zoom


## Returns the current camera center in (lon, lat) degrees.
func get_center_geo() -> Vector2:
	return _center_geo


## Projects WGS-84 (lon, lat) degrees into local canvas pixel coordinates.
func geo_to_screen(geo: Vector2) -> Vector2:
	var half := Vector2((size.x - 348.0) * 0.5, (size.y + 54.0) * 0.5)
	var base_scale := minf(size.x / 310.0, size.y / 145.0) * _zoom
	return Vector2(
		half.x + (geo.x - _center_geo.x) * base_scale,
		half.y - (geo.y - _center_geo.y) * base_scale * 1.28
	)


## Inverse projects a local canvas pixel into WGS-84 (lon, lat) degrees.
func screen_to_geo(screen: Vector2) -> Vector2:
	var half := Vector2((size.x - 348.0) * 0.5, (size.y + 54.0) * 0.5)
	var base_scale := maxf(0.01, minf(size.x / 310.0, size.y / 145.0) * _zoom)
	return Vector2(
		_center_geo.x + (screen.x - half.x) / base_scale,
		_center_geo.y - (screen.y - half.y) / (base_scale * 1.28)
	)


## Returns the screen position of a region center for overlays and real-input bots.
func region_screen_pos(region_id: String) -> Vector2:
	if sim == null or not sim.regions_by_id.has(region_id):
		return Vector2.ZERO
	var r: Dictionary = sim.regions_by_id[region_id]
	return geo_to_screen(_mdeg_to_geo(r["center_mdeg"] as Vector2i))


## Returns the screen midpoint of an active front badge for overlays and real-input bots.
func front_screen_pos(front_id: String) -> Vector2:
	if sim == null:
		return Vector2.ZERO
	var f := sim.find_front(front_id)
	if f.is_empty():
		return Vector2.ZERO
	return (region_screen_pos(str(f["a"])) + region_screen_pos(str(f["b"]))) * 0.5


## Returns the screen midpoint of a rail link for overlays and real-input bots.
func link_screen_pos(target_link_id: String) -> Vector2:
	if sim == null:
		return Vector2.ZERO
	var pair := CampaignLogistics.find_link_pair(sim, target_link_id)
	if pair.is_empty():
		return Vector2.ZERO
	return (region_screen_pos(str(pair[0])) + region_screen_pos(str(pair[1]))) * 0.5


func _gui_input(event: InputEvent) -> void:
	var zstep := ZoomInput.step(event, 1.18)
	if not is_equal_approx(zstep, 1.0):
		var anchor := _event_pos(event)
		_zoom_at(anchor, 1.0 / zstep)
		accept_event()
		return
	if event is InputEventMouseButton:
		_handle_mouse_button(event as InputEventMouseButton)
	elif event is InputEventMouseMotion:
		_handle_mouse_motion(event as InputEventMouseMotion)


func _handle_mouse_button(mb: InputEventMouseButton) -> void:
	if mb.button_index == MOUSE_BUTTON_MIDDLE or mb.button_index == MOUSE_BUTTON_RIGHT:
		_pan_dragging = mb.pressed
		_last_mouse = mb.position
		accept_event()
	elif mb.button_index == MOUSE_BUTTON_LEFT:
		if mb.pressed:
			_left_pressed = true
			_left_dragged = false
			_press_pos = mb.position
			_last_mouse = mb.position
		else:
			var was_drag := _left_dragged
			_left_pressed = false
			_left_dragged = false
			if not was_drag:
				_pick_at(mb.position)
		accept_event()


func _handle_mouse_motion(mm: InputEventMouseMotion) -> void:
	if _left_pressed and not _left_dragged:
		if mm.position.distance_to(_press_pos) > DRAG_THRESHOLD:
			_left_dragged = true
	if _pan_dragging or _left_dragged:
		var delta := mm.position - _last_mouse
		_last_mouse = mm.position
		var base_scale := maxf(0.01, minf(size.x / 310.0, size.y / 145.0) * _zoom)
		_center_geo.x = clampf(_center_geo.x - delta.x / base_scale, -160.0, 170.0)
		_center_geo.y = clampf(_center_geo.y + delta.y / (base_scale * 1.28), -45.0, 68.0)
		queue_redraw()
		accept_event()


func _pick_at(click_s: Vector2) -> void:
	if sim == null:
		return
	var fid := _pick_front(click_s)
	if fid != "":
		front_clicked.emit(fid)
		return
	var lid := _pick_rail_link(click_s)
	if lid != "":
		link_clicked.emit(lid)
		return
	var rid := _pick_region(click_s)
	if rid != "":
		region_clicked.emit(rid)
		return
	empty_clicked.emit()


func _pick_front(click_s: Vector2) -> String:
	var best := ""
	var best_d := 26.0
	for f: Dictionary in sim.fronts:
		var mid := front_screen_pos(str(f["id"]))
		var d := click_s.distance_to(mid)
		if d < best_d:
			best_d = d
			best = str(f["id"])
	return best


func _pick_rail_link(click_s: Vector2) -> String:
	var best := ""
	var best_d := 22.0
	for pair: Array in sim.region_links:
		var a := str(pair[0])
		var b := str(pair[1])
		if sim.region_team(a) != sim.region_team(b):
			continue
		var pa := region_screen_pos(a)
		var pb := region_screen_pos(b)
		if click_s.distance_to(pa) < 24.0 or click_s.distance_to(pb) < 24.0:
			continue
		var mid := (pa + pb) * 0.5
		var d := click_s.distance_to(mid)
		if d < best_d:
			best_d = d
			best = CampaignLogistics.link_id(a, b)
	return best


func _pick_region(click_s: Vector2) -> String:
	for r: Dictionary in sim.regions:
		var pts := poly_to_screen(r["poly_mdeg"] as Array)
		if pts.size() >= 3 and Geometry2D.is_point_in_polygon(click_s, pts):
			return str(r["id"])
	var best := ""
	var best_d := 64.0
	for r: Dictionary in sim.regions:
		var c := region_screen_pos(str(r["id"]))
		var d := click_s.distance_to(c)
		if d < best_d:
			best_d = d
			best = str(r["id"])
	return best


func _zoom_at(mouse_pos: Vector2, factor: float) -> void:
	var before := screen_to_geo(mouse_pos)
	_zoom = clampf(_zoom * factor, MIN_ZOOM, MAX_ZOOM)
	var after := screen_to_geo(mouse_pos)
	_center_geo += before - after
	_center_geo = Vector2(clampf(_center_geo.x, -160.0, 170.0), clampf(_center_geo.y, -45.0, 68.0))
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), OCEAN_COLOR, true)
	_draw_graticule()
	_draw_land()
	_draw_nation_outlines()
	_draw_theater_frames()
	if sim != null:
		CampaignMapDraw.draw_overlay(self)


func _draw_graticule() -> void:
	var font := ThemeDB.fallback_font
	for lon_i: int in range(-180, 181, 20):
		var a := geo_to_screen(Vector2(float(lon_i), -60.0))
		var b := geo_to_screen(Vector2(float(lon_i), 78.0))
		if a.x >= -20.0 and a.x <= size.x + 20.0:
			draw_line(a, b, GRID_COLOR, 1.0)
			var tag := "%dE" % lon_i if lon_i >= 0 else "%dW" % absi(lon_i)
			draw_string(
				font, Vector2(a.x + 4.0, size.y - 8.0), tag, 0, -1, 10, UiTheme.COL_TEXT_DIM
			)
	for lat_i: int in range(-40, 81, 20):
		var a := geo_to_screen(Vector2(-180.0, float(lat_i)))
		var b := geo_to_screen(Vector2(180.0, float(lat_i)))
		if a.y >= -20.0 and a.y <= size.y + 20.0:
			var col := Color(0.16, 0.28, 0.40, 0.65) if lat_i == 0 else GRID_COLOR
			draw_line(a, b, col, 1.0)
			var tag := "%dN" % lat_i if lat_i >= 0 else "%dS" % absi(lat_i)
			draw_string(font, Vector2(8.0, a.y - 3.0), tag, 0, -1, 10, UiTheme.COL_TEXT_DIM)


func _draw_land() -> void:
	for ring_v: Variant in _outline.get("land", []):
		var pts := _ring_to_screen(ring_v as Array)
		if pts.size() >= 3:
			draw_safe_polygon(pts, LAND_FILL)
			draw_polyline(pts, COAST_LINE, 1.2, true)
	for ring_v: Variant in _outline.get("borders", []):
		var pts := _ring_to_screen(ring_v as Array)
		if pts.size() >= 3:
			draw_polyline(pts, BORDER_LINE, 0.9, true)


func _draw_nation_outlines() -> void:
	if sim == null:
		return
	var nation_polys: Dictionary = _outline.get("nations", {})
	for nid: String in nation_polys.keys():
		if not sim.nations.has(nid):
			continue
		var col := team_color(sim.nation_team(nid))
		var fill := Color(col.r, col.g, col.b, 0.10)
		var stroke := Color(col.r, col.g, col.b, 0.35)
		for ring_v: Variant in nation_polys[nid] as Array:
			var pts := _ring_to_screen(ring_v as Array)
			if pts.size() >= 3:
				draw_safe_polygon(pts, fill)
				draw_polyline(pts, stroke, 1.2, true)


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
		draw_rect(Rect2(tl, br - tl), Color(0.32, 0.56, 0.78, 0.16), false, 1.0)
		draw_string(
			font, tl + Vector2(6.0, 15.0), str(b[0]), 0, -1, 12, Color(0.58, 0.80, 0.96, 0.62)
		)


## Returns the coalition accent color (Blue = 0, Red = 1).
func team_color(team: int) -> Color:
	return BLUE_ACCENT if team == 0 else RED_ACCENT


## Projects a milli-degree region polygon into screen space.
func poly_to_screen(poly_mdeg: Array) -> PackedVector2Array:
	var pts := PackedVector2Array()
	pts.resize(poly_mdeg.size())
	for i: int in poly_mdeg.size():
		pts[i] = geo_to_screen(_mdeg_to_geo(poly_mdeg[i] as Vector2i))
	return pts


## Draws a filled polygon only if triangulation succeeds cleanly.
func draw_safe_polygon(pts: PackedVector2Array, color: Color) -> void:
	# WHY: triangulate first so simplified degenerate rings skip fill without warnings.
	var open_pts := pts
	if (
		open_pts.size() >= 4
		and open_pts[0].distance_squared_to(open_pts[open_pts.size() - 1]) < 0.01
	):
		open_pts = open_pts.slice(0, open_pts.size() - 1)
	if open_pts.size() < 3 or Geometry2D.triangulate_polygon(open_pts).is_empty():
		return
	draw_colored_polygon(open_pts, color)


func _mdeg_to_geo(mdeg: Vector2i) -> Vector2:
	return Vector2(float(mdeg.x) / 1000.0, float(mdeg.y) / 1000.0)


func _ring_to_screen(ring: Array) -> PackedVector2Array:
	var pts := PackedVector2Array()
	pts.resize(ring.size())
	for i: int in ring.size():
		var pair: Array = ring[i]
		pts[i] = geo_to_screen(Vector2(float(pair[0]), float(pair[1])))
	return pts


func _event_pos(event: InputEvent) -> Vector2:
	if event is InputEventMouse:
		return (event as InputEventMouse).position
	if event is InputEventMagnifyGesture:
		return (event as InputEventMagnifyGesture).position
	if event is InputEventPanGesture:
		return (event as InputEventPanGesture).position
	return size * 0.5


func _sync_size() -> void:
	var vp := get_viewport_rect().size
	if size.x < 10.0 or size.y < 10.0:
		size = vp
	queue_redraw()


static func _load_outline() -> Dictionary:
	var raw := FileAccess.get_file_as_string(OUTLINE_PATH)
	if raw.is_empty():
		return {"land": [], "nations": {}, "borders": []}
	var parsed: Variant = JSON.parse_string(raw)
	return (
		parsed as Dictionary if parsed is Dictionary else {"land": [], "nations": {}, "borders": []}
	)
