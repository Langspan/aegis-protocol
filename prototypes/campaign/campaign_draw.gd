class_name CampaignDraw
extends RefCounted
## Shared dark ops-room vector drawing helpers for edges, nodes, armies, and battle flashes.


## Draws glowing road, rail, and sea corridors between strategic nodes.
static func draw_edges(
	view: CampaignMapView, nodes_by_id: Dictionary, edges: Array[Dictionary], cut_edges: Dictionary
) -> void:
	for e: Dictionary in edges:
		var a_id: String = e["a"]
		var b_id: String = e["b"]
		if not nodes_by_id.has(a_id) or not nodes_by_id.has(b_id):
			continue
		var na: Dictionary = nodes_by_id[a_id]
		var nb: Dictionary = nodes_by_id[b_id]
		var pa := view.geo_to_screen(Vector2(float(na["lon"]), float(na["lat"])))
		var pb := view.geo_to_screen(Vector2(float(nb["lon"]), float(nb["lat"])))
		var key := _edge_key(a_id, b_id)
		var kind: String = e["kind"]
		if cut_edges.has(key):
			draw_dashed_line(view, pa, pb, Color(0.95, 0.24, 0.24, 0.85), 2.2, 7.0)
			continue
		match kind:
			"rail":
				view.draw_line(pa, pb, Color(0.18, 0.78, 1.0, 0.24), 6.0, true)
				view.draw_line(pa, pb, Color(0.42, 0.90, 1.0, 0.85), 2.2, true)
			"road":
				view.draw_line(pa, pb, Color(0.96, 0.62, 0.16, 0.20), 4.5, true)
				view.draw_line(pa, pb, Color(0.96, 0.70, 0.28, 0.72), 1.5, true)
			_:
				draw_dashed_line(view, pa, pb, Color(0.24, 0.62, 0.72, 0.50), 1.4, 8.0)


## Draws all strategic nodes with kind-specific icons, ownership colors, and crisp labels.
static func draw_nodes(
	view: CampaignMapView,
	nodes: Array[Dictionary],
	nations: Dictionary,
	selected_id: String,
	reachable: Dictionary,
	supplied_nodes: Dictionary,
	show_depots: bool
) -> void:
	var font := ThemeDB.fallback_font
	var zoom := view.get_zoom()
	for n: Dictionary in nodes:
		var nid: String = n["id"]
		var pos := view.geo_to_screen(Vector2(float(n["lon"]), float(n["lat"])))
		if (
			pos.x < -40.0
			or pos.x > view.size.x + 40.0
			or pos.y < -40.0
			or pos.y > view.size.y + 40.0
		):
			continue
		var owner: String = n["owner"]
		var col: Color = (nations[owner] as Dictionary)["color"]
		var kind: String = n["kind"]
		var radius := 7.5 if kind == "capital" else (6.5 if kind == "oil" else 5.2)

		if reachable.has(nid):
			var info: Dictionary = reachable[nid]
			var ring_col := (
				Color(0.98, 0.28, 0.28, 0.92)
				if bool(info["hostile"])
				else (
					Color(0.32, 0.94, 1.0, 0.90)
					if bool(info["rail"])
					else Color(0.98, 0.78, 0.28, 0.90)
				)
			)
			view.draw_arc(pos, radius + 7.5, 0.0, TAU, 24, ring_col, 2.2, true)
		if nid == selected_id:
			view.draw_arc(pos, radius + 5.0, 0.0, TAU, 24, Color(1.0, 1.0, 1.0, 0.95), 2.0, true)

		if not supplied_nodes.is_empty() and not supplied_nodes.has(nid):
			view.draw_arc(pos, radius + 3.0, 0.0, TAU, 16, Color(0.96, 0.26, 0.26, 0.65), 1.4, true)

		_draw_node_shape(view, pos, radius, kind, col)

		if show_depots and bool(n.get("depot", false)):
			view.draw_arc(pos, radius + 4.0, 0.0, TAU, 20, Color(0.38, 0.96, 0.68, 0.92), 1.8, true)

		if zoom >= 2.0 or kind == "capital" or nid == selected_id:
			var label: String = n["name"]
			var tag := " [OIL]" if kind == "oil" else (" *" if kind == "capital" else "")
			var text := label + tag
			var text_pos := pos + Vector2(radius + 5.0, 4.0)
			view.draw_string(
				font, text_pos + Vector2(1.0, 1.0), text, 0, -1, 11, Color(0.0, 0.0, 0.0, 0.85)
			)
			view.draw_string(font, text_pos, text, 0, -1, 11, Color(0.88, 0.94, 0.99, 0.95))


## Draws NATO-style tactical army counters stacked cleanly above their node.
static func draw_armies(
	view: CampaignMapView,
	armies: Array[Dictionary],
	nodes_by_id: Dictionary,
	nations: Dictionary,
	selected_army_id: int,
	player_nation: String
) -> void:
	var font := ThemeDB.fallback_font
	var per_node: Dictionary = {}
	for a: Dictionary in armies:
		var nid: String = a["node"]
		var count: int = int(per_node.get(nid, 0))
		per_node[nid] = count + 1
		var n: Dictionary = nodes_by_id[nid]
		var base := view.geo_to_screen(Vector2(float(n["lon"]), float(n["lat"])))
		var pos := base + Vector2(-24.0 + float(count) * 14.0, -28.0 - float(count) * 10.0)
		var rect := Rect2(pos, Vector2(48.0, 20.0))
		var col: Color = (nations[a["owner"] as String] as Dictionary)["color"]
		var selected := int(a["id"]) == selected_army_id

		view.draw_rect(rect, Color(0.04, 0.07, 0.12, 0.92), true)
		view.draw_rect(Rect2(pos, Vector2(48.0, 4.0)), col, true)
		var border := Color(1.0, 0.98, 0.55) if selected else col.lightened(0.25)
		view.draw_rect(rect, border, false, 2.2 if selected else 1.4)

		var str_val: int = int(a["strength"])
		var fill_w := 44.0 * clampf(float(str_val) / 100.0, 0.0, 1.0)
		var bar_col := Color(0.28, 0.92, 0.52) if bool(a["supplied"]) else Color(0.96, 0.28, 0.24)
		view.draw_rect(Rect2(pos + Vector2(2.0, 16.0), Vector2(fill_w, 2.5)), bar_col, true)

		var code := "%s %d" % [(a["owner"] as String).left(2).to_upper(), str_val]
		view.draw_string(font, pos + Vector2(4.0, 13.5), code, 0, -1, 10, Color(0.95, 0.98, 1.0))

		if not bool(a["supplied"]):
			var badge_pos := pos + Vector2(44.0, -2.0)
			view.draw_circle(badge_pos, 6.5, Color(0.92, 0.18, 0.18))
			view.draw_string(font, badge_pos + Vector2(-2.5, 3.5), "!", 0, -1, 10, Color.WHITE)
		elif (a["owner"] as String) == player_nation and int(a["mp"]) > 0:
			view.draw_circle(pos + Vector2(44.0, 4.0), 3.2, Color(0.32, 0.98, 0.64))


## Draws glowing battle flash markers for recent clashes.
static func draw_battles(view: CampaignMapView, flashes: Array[Dictionary]) -> void:
	var font := ThemeDB.fallback_font
	for b: Dictionary in flashes:
		var pos := view.geo_to_screen(b["geo"] as Vector2)
		view.draw_circle(pos, 18.0, Color(1.0, 0.42, 0.12, 0.22))
		view.draw_arc(pos, 14.0, 0.0, TAU, 20, Color(1.0, 0.62, 0.20, 0.90), 2.2, true)
		var tag := "⚔ " + String(b["label"])
		view.draw_string(font, pos + Vector2(-34.0, 26.0), tag, 0, -1, 10, Color(1.0, 0.82, 0.36))


## Draws a clean dashed line between two screen points.
static func draw_dashed_line(
	view: CampaignMapView, a: Vector2, b: Vector2, col: Color, width: float, dash: float
) -> void:
	var total := a.distance_to(b)
	if total < 1.0:
		return
	var dir := (b - a) / total
	var d := 0.0
	while d < total:
		var seg_end := minf(d + dash, total)
		view.draw_line(a + dir * d, a + dir * seg_end, col, width, true)
		d += dash * 1.8


static func _draw_node_shape(
	view: CampaignMapView, pos: Vector2, r: float, kind: String, col: Color
) -> void:
	view.draw_circle(pos, r + 2.4, Color(col.r, col.g, col.b, 0.24))
	match kind:
		"capital":
			var pts := PackedVector2Array(
				[
					pos + Vector2(0.0, -r),
					pos + Vector2(r, 0.0),
					pos + Vector2(0.0, r),
					pos + Vector2(-r, 0.0),
				]
			)
			view.draw_colored_polygon(pts, col)
			view.draw_polyline(pts + PackedVector2Array([pts[0]]), Color.WHITE, 1.4, true)
		"oil":
			var pts := PackedVector2Array()
			for i: int in 6:
				var ang := float(i) * TAU / 6.0 - PI * 0.5
				pts.append(pos + Vector2(cos(ang), sin(ang)) * r)
			view.draw_colored_polygon(pts, Color(0.98, 0.72, 0.16))
			view.draw_polyline(pts + PackedVector2Array([pts[0]]), col, 1.8, true)
		"airbase":
			var pts := PackedVector2Array(
				[
					pos + Vector2(0.0, -r),
					pos + Vector2(r, r * 0.8),
					pos + Vector2(-r, r * 0.8),
				]
			)
			view.draw_colored_polygon(pts, col)
			view.draw_polyline(
				pts + PackedVector2Array([pts[0]]), Color(0.86, 0.96, 1.0), 1.2, true
			)
		"port":
			view.draw_circle(pos, r, col)
			view.draw_arc(pos, r + 1.5, 0.0, TAU, 16, Color(0.56, 0.92, 1.0), 1.4, true)
		_:
			view.draw_circle(pos, r, col)
			view.draw_arc(pos, r, 0.0, TAU, 16, Color(0.92, 0.96, 1.0, 0.75), 1.0, true)


static func _edge_key(a: String, b: String) -> String:
	return a + "|" + b if a < b else b + "|" + a
