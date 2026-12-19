class_name CampaignOverlayDraw
extends RefCounted
## Variant-specific map overlays for Variant B (depot radii & convoys) and Variant C (fronts).


## Draws circular depot supply bubbles for Variant B.
static func draw_depot_radii(
	view: CampaignMapView, nodes: Array[Dictionary], nations: Dictionary, radius_deg: float
) -> void:
	for n: Dictionary in nodes:
		if not bool(n.get("depot", false)):
			continue
		var c_geo := Vector2(float(n["lon"]), float(n["lat"]))
		var center := view.geo_to_screen(c_geo)
		var edge := view.geo_to_screen(c_geo + Vector2(radius_deg, 0.0))
		var rx := absf(edge.x - center.x)
		var col: Color = (nations[n["owner"] as String] as Dictionary)["color"]
		view.draw_circle(center, rx, Color(col.r, col.g, col.b, 0.085))
		view.draw_arc(center, rx, 0.0, TAU, 48, Color(col.r, col.g, col.b, 0.45), 1.6, true)


## Draws active and raided convoy routes from depots to armies for Variant B.
static func draw_convoys(view: CampaignMapView, convoy_lines: Array[Dictionary]) -> void:
	var font := ThemeDB.fallback_font
	for c: Dictionary in convoy_lines:
		var a := view.geo_to_screen(c["from"] as Vector2)
		var b := view.geo_to_screen(c["to"] as Vector2)
		if bool(c["raided"]):
			CampaignDraw.draw_dashed_line(view, a, b, Color(1.0, 0.46, 0.14, 0.95), 2.8, 6.0)
			var mid := (a + b) * 0.5
			view.draw_string(
				font, mid + Vector2(-24.0, -6.0), "RAIDED!", 0, -1, 10, Color(1.0, 0.62, 0.22)
			)
		else:
			view.draw_line(a, b, Color(0.24, 0.94, 0.60, 0.25), 5.0, true)
			CampaignDraw.draw_dashed_line(view, a, b, Color(0.38, 0.98, 0.68, 0.92), 2.2, 8.0)
			view.draw_circle(a.lerp(b, 0.55), 3.2, Color(0.68, 1.0, 0.82))


## Draws operational region polygons, rail/supply labels, and glowing front lines for Variant C.
static func draw_fronts_overlay(
	view: CampaignMapView,
	regions: Array[Dictionary],
	regions_by_id: Dictionary,
	nations: Dictionary,
	fronts: Array[Dictionary],
	selected_region_id: String,
	selected_front_idx: int,
	strength_fn: Callable,
	supply_fn: Callable,
	flashes: Array[Dictionary]
) -> void:
	var font := ThemeDB.fallback_font
	for r: Dictionary in regions:
		var rid: String = r["id"]
		var col: Color = (nations[r["owner"] as String] as Dictionary)["color"]
		var pts := PackedVector2Array()
		for p: Variant in r["poly"] as Array:
			pts.append(view.geo_to_screen(p as Vector2))
		var alpha := 0.30 if rid == selected_region_id else 0.17
		view.draw_colored_polygon(pts, Color(col.r, col.g, col.b, alpha))
		var border := Color.WHITE if rid == selected_region_id else Color(col.r, col.g, col.b, 0.72)
		var stroke_w := 2.2 if rid == selected_region_id else 1.4
		view.draw_polyline(pts + PackedVector2Array([pts[0]]), border, stroke_w, true)

		var c := view.geo_to_screen(r["center"] as Vector2)
		var st: int = int(strength_fn.call(rid))
		var sup: int = int(supply_fn.call(rid))
		var zoom := view.get_zoom()
		if zoom >= 1.8 or rid == selected_region_id:
			view.draw_string(
				font,
				c + Vector2(-38.0, -4.0),
				r["name"] as String,
				0,
				-1,
				11,
				Color(0.95, 0.98, 1.0)
			)
			var sub := "STR %d | RAIL %d | SUP %d%%" % [st, int(r["rail_cap"]), sup]
			var sup_col := (
				Color(0.35, 0.96, 0.62)
				if sup >= 80
				else (Color(0.98, 0.78, 0.24) if sup >= 60 else Color(0.98, 0.34, 0.34))
			)
			view.draw_string(font, c + Vector2(-46.0, 11.0), sub, 0, -1, 9, sup_col)
		else:
			view.draw_string(
				font,
				c + Vector2(-30.0, 4.0),
				"%s (%d%%)" % [(r["name"] as String).left(11), sup],
				0,
				-1,
				9,
				Color(0.90, 0.95, 1.0, 0.92)
			)

	for i: int in fronts.size():
		var f: Dictionary = fronts[i]
		var ra: Dictionary = regions_by_id[f["a"] as String]
		var rb: Dictionary = regions_by_id[f["b"] as String]
		var pa := view.geo_to_screen(ra["center"] as Vector2)
		var pb := view.geo_to_screen(rb["center"] as Vector2)
		var mid := (pa + pb) * 0.5
		var dir := (pb - pa).normalized()
		var perp := Vector2(-dir.y, dir.x) * 26.0
		var sel := i == selected_front_idx
		view.draw_line(pa, pb, Color(0.98, 0.36, 0.42, 0.28), 2.0, true)
		view.draw_line(
			mid - perp, mid + perp, Color(1.0, 0.24, 0.36, 0.35), 11.0 if sel else 7.0, true
		)
		var line_col := Color(1.0, 0.88, 0.42) if sel else Color(1.0, 0.32, 0.40)
		view.draw_line(mid - perp, mid + perp, line_col, 3.0, true)
		var rect := Rect2(mid + Vector2(-24.0, -18.0), Vector2(48.0, 14.0))
		view.draw_rect(rect, Color(0.04, 0.06, 0.11, 0.92), true)
		var fill_w := 44.0 * float(int(f["progress"])) / 100.0
		view.draw_rect(
			Rect2(rect.position + Vector2(2.0, 10.0), Vector2(fill_w, 2.5)),
			Color(0.32, 0.72, 1.0),
			true
		)
		var box_col := Color(1.0, 0.90, 0.40) if sel else Color(0.85, 0.30, 0.38)
		view.draw_rect(rect, box_col, false, 1.4)
		view.draw_string(
			font,
			rect.position + Vector2(4.0, 9.0),
			"FR %d%%" % int(f["progress"]),
			0,
			-1,
			9,
			Color.WHITE
		)
	CampaignDraw.draw_battles(view, flashes)


## Formats the Variant C inspector BBCode for either a selected front or region.
static func format_fronts_inspector(
	regions_by_id: Dictionary,
	nations: Dictionary,
	fronts: Array[Dictionary],
	selected_front_idx: int,
	selected_region_id: String,
	strength_fn: Callable,
	supply_fn: Callable
) -> String:
	var lines: Array[String] = ["[b][color=#7DD3FC]THEATER FRONT INSPECTOR[/color][/b]"]
	if selected_front_idx != -1 and selected_front_idx < fronts.size():
		var f: Dictionary = fronts[selected_front_idx]
		var ra: Dictionary = regions_by_id[f["a"] as String]
		var rb: Dictionary = regions_by_id[f["b"] as String]
		var bs: int = int(strength_fn.call(f["a"] as String))
		var rs: int = int(strength_fn.call(f["b"] as String))
		lines.append("[b][color=#FDE047]%s vs %s[/color][/b]" % [ra["name"], rb["name"]])
		lines.append("Push: %d%% (100%% captures)" % int(f["progress"]))
		lines.append("Blue: STR %d · SUP %d%%" % [bs, int(f["blue_supply"])])
		lines.append("Red:  STR %d · SUP %d%%" % [rs, int(f["red_supply"])])
	elif not selected_region_id.is_empty():
		var r: Dictionary = regions_by_id[selected_region_id]
		var o_name: String = (nations[r["owner"] as String] as Dictionary)["name"]
		var sup: int = int(supply_fn.call(selected_region_id))
		var st: int = int(strength_fn.call(selected_region_id))
		lines.append("[b]%s[/b] (%s)" % [r["name"], o_name])
		lines.append("Rail Cap: %d · Supply: %d%%" % [int(r["rail_cap"]), sup])
		lines.append("Forces: STR %d · Income +$%d" % [st, int(r["income"])])
	else:
		lines.append("[color=#94A3B8]Click a Front badge or Region sector.[/color]")
	return "\n".join(lines)


## Picks the closest active front badge to a screen point, or -1.
static func pick_front(
	view: CampaignMapView, fronts: Array[Dictionary], regions_by_id: Dictionary, click_s: Vector2
) -> int:
	for i: int in fronts.size():
		var f: Dictionary = fronts[i]
		var ra: Dictionary = regions_by_id[f["a"] as String]
		var rb: Dictionary = regions_by_id[f["b"] as String]
		var pa := view.geo_to_screen(ra["center"] as Vector2)
		var pb := view.geo_to_screen(rb["center"] as Vector2)
		if click_s.distance_to((pa + pb) * 0.5) < 28.0:
			return i
	return -1


## Picks the closest operational region center to a screen point.
static func pick_region(
	view: CampaignMapView, regions: Array[Dictionary], click_s: Vector2
) -> String:
	var best := ""
	var best_d := 64.0
	for r: Dictionary in regions:
		var d := click_s.distance_to(view.geo_to_screen(r["center"] as Vector2))
		if d < best_d:
			best_d = d
			best = r["id"] as String
	return best
