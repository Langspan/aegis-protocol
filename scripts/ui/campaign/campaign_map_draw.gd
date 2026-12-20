## Vector drawing for Campaign Fronts (Variant C).
## Scales region labels with zoom (min readable size), hides detail chips at world zoom
## behind a single per-region strength badge, and renders active vs broken/red rail lines.
class_name CampaignMapDraw
extends RefCounted

const DETAIL_ZOOM_THRESHOLD := 2.0
const MIN_LABEL_FONT_PX := 12
const MIN_BADGE_FONT_PX := 11


## Returns zoom-scaled region label font size with a readable minimum at world zoom.
static func region_label_font_size(zoom: float) -> int:
	return int(roundf(clampf(float(MIN_LABEL_FONT_PX) + (zoom - 0.9) * 1.6, 12.0, 17.0)))


## Returns zoom-scaled badge/subtext font size with a readable minimum at world zoom.
static func badge_font_size(zoom: float) -> int:
	return int(roundf(clampf(float(MIN_BADGE_FONT_PX) + (zoom - 0.9) * 1.1, 11.0, 14.0)))


## True when the map zoom is close enough to show individual division chips and full front boxes.
static func show_detail_chips(zoom: float) -> bool:
	return zoom >= DETAIL_ZOOM_THRESHOLD


## Draws regions, rail links, fronts, division chips (or world strength badges), and flashes.
static func draw_overlay(canvas: CampaignMapCanvas) -> void:
	var sim := canvas.sim
	if sim == null:
		return
	_draw_region_polygons(canvas, sim)
	_draw_rail_links(canvas, sim)
	_draw_region_labels(canvas, sim)
	_draw_neutral_actors(canvas, sim)
	_draw_fronts(canvas, sim)
	if show_detail_chips(canvas.get_zoom()):
		_draw_divisions(canvas, sim)
	_draw_flashes(canvas)


## Delegates theater inspector BBCode formatting to CampaignInspector.
static func format_inspector(
	sim: CampaignSim,
	selected_front_id: String,
	selected_region_id: String,
	selected_link_id: String = ""
) -> String:
	return CampaignInspector.format_inspector(
		sim, selected_front_id, selected_region_id, selected_link_id
	)


## Delegates coalition standings BBCode formatting to CampaignInspector.
static func format_standings(sim: CampaignSim) -> String:
	return CampaignInspector.format_standings(sim)


static func _draw_region_polygons(canvas: CampaignMapCanvas, sim: CampaignSim) -> void:
	for r: Dictionary in sim.regions:
		var rid := str(r["id"])
		var col := canvas.team_color(sim.region_team(rid))
		var pts := canvas.poly_to_screen(r["poly_mdeg"] as Array)
		var is_sel := rid == canvas.selected_region_id
		var can_redep := (
			canvas.selected_division_id != -1
			and sim.can_redeploy_to(canvas.selected_division_id, rid)
		)
		var supplied := bool(r.get("supplied", true))
		var alpha := 0.30 if is_sel else (0.24 if can_redep else 0.16)
		canvas.draw_safe_polygon(pts, Color(col.r, col.g, col.b, alpha))
		var border := (
			Color.WHITE
			if is_sel
			else (
				UiTheme.COL_PROGRESS
				if can_redep
				else (UiTheme.COL_ALERT if not supplied else Color(col.r, col.g, col.b, 0.72))
			)
		)
		var closed := pts + PackedVector2Array([pts[0]])
		canvas.draw_polyline(
			closed, border, 2.6 if (is_sel or can_redep or not supplied) else 1.4, true
		)


static func _draw_rail_links(canvas: CampaignMapCanvas, sim: CampaignSim) -> void:
	var font := ThemeDB.fallback_font
	var z := canvas.get_zoom()
	var line_w := clampf(1.8 + z * 0.45, 2.0, 3.6)
	for pair: Array in sim.region_links:
		var a := str(pair[0])
		var b := str(pair[1])
		var pa := canvas.region_screen_pos(a)
		var pb := canvas.region_screen_pos(b)
		var lid := CampaignLogistics.link_id(a, b)
		var status := CampaignLogistics.link_status(sim, a, b)
		var is_sel := lid == canvas.selected_link_id
		if status == "front_broken":
			_draw_dashed_line(canvas, pa, pb, Color(0.95, 0.28, 0.28, 0.35), 1.8, 7.0, 6.0)
			continue
		if status == "interdicted" or status == "cut":
			var red_col := Color(0.96, 0.24, 0.22, 0.96)
			_draw_dashed_line(canvas, pa, pb, red_col, line_w + 0.8, 8.0, 6.0)
			var mid := (pa + pb) * 0.5
			if is_sel:
				canvas.draw_arc(mid, 14.0, 0.0, TAU, 18, UiTheme.COL_CREDITS, 2.0, true)
			_draw_cut_marker(canvas, font, mid, status == "interdicted")
			continue
		var team := sim.region_team(a)
		var rail_col := (
			UiTheme.COL_CREDITS
			if is_sel
			else (Color(0.32, 0.78, 0.98, 0.78) if team == 0 else Color(0.96, 0.58, 0.28, 0.76))
		)
		canvas.draw_line(pa, pb, rail_col, line_w + (1.2 if is_sel else 0.0), true)
		if z >= DETAIL_ZOOM_THRESHOLD:
			_draw_rail_ties(canvas, pa, pb, rail_col)
		if is_sel:
			var mid := (pa + pb) * 0.5
			canvas.draw_circle(mid, 11.0, Color(0.98, 0.80, 0.28, 0.25))
			canvas.draw_arc(mid, 11.0, 0.0, TAU, 18, UiTheme.COL_CREDITS, 2.0, true)


static func _draw_region_labels(canvas: CampaignMapCanvas, sim: CampaignSim) -> void:
	var font := ThemeDB.fallback_font
	var z := canvas.get_zoom()
	var detail := show_detail_chips(z)
	var name_sz := region_label_font_size(z)
	var sub_sz := badge_font_size(z)
	for r: Dictionary in sim.regions:
		var rid := str(r["id"])
		var c := canvas.region_screen_pos(rid)
		var sup := sim.region_supply_pct(rid)
		var st := sim.strength_in(rid)
		var supplied := bool(r.get("supplied", true))
		var team_col := canvas.team_color(sim.region_team(rid))
		var sup_col := (
			UiTheme.COL_ALERT
			if not supplied or sup < 60
			else (UiTheme.COL_READY if sup >= 80 else UiTheme.COL_POWER_WARN)
		)
		var title := str(r["name"]) if z >= 1.65 else str(r.get("short_name", r["name"]))
		var tags := _region_tags(r)
		if tags != "" and detail:
			title = "%s %s" % [title, tags]
		var title_w := font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, name_sz).x
		var sub_txt := _region_badge_text(r, st, sup, supplied, detail)
		var sub_w := font.get_string_size(sub_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, sub_sz).x
		var box_w := maxf(title_w, sub_w) + (16.0 if detail else 12.0)
		var box_h := float(name_sz + sub_sz) + (12.0 if detail else 10.0)
		var box_pos := c - Vector2(box_w * 0.5, box_h * 0.5)
		var rect := Rect2(box_pos, Vector2(box_w, box_h))
		canvas.draw_rect(rect, Color(0.045, 0.068, 0.102, 0.90), true)
		canvas.draw_rect(Rect2(box_pos, Vector2(3.5, box_h)), team_col, true)
		if not detail:
			var bar_w := (box_w - 6.0) * clampf(float(sup) / 100.0, 0.0, 1.0)
			canvas.draw_rect(
				Rect2(box_pos + Vector2(4.0, box_h - 3.0), Vector2(bar_w, 2.2)), sup_col, true
			)
		var outline_col := UiTheme.COL_ALERT if not supplied else team_col.lightened(0.15)
		canvas.draw_rect(rect, outline_col, false, 1.4)
		canvas.draw_string(
			font,
			Vector2(c.x - title_w * 0.5 + 2.0, box_pos.y + float(name_sz) + 1.5),
			title,
			0,
			-1,
			name_sz,
			UiTheme.COL_TEXT_PRIMARY
		)
		canvas.draw_string(
			font,
			Vector2(c.x - sub_w * 0.5 + 2.0, box_pos.y + float(name_sz + sub_sz) + 5.5),
			sub_txt,
			0,
			-1,
			sub_sz,
			sup_col
		)


static func _draw_divisions(canvas: CampaignMapCanvas, sim: CampaignSim) -> void:
	var font := ThemeDB.fallback_font
	var chip_font := badge_font_size(canvas.get_zoom())
	var per_reg: Dictionary = {}
	for d: Dictionary in sim.divisions:
		var rid := str(d["region"])
		var idx := int(per_reg.get(rid, 0))
		per_reg[rid] = idx + 1
		var base := canvas.region_screen_pos(rid)
		var chip_w := 84.0
		var chip_h := 24.0
		var pos := base + Vector2(-chip_w * 0.5 + float(idx) * 10.0, -48.0 - float(idx) * 27.0)
		var rect := Rect2(pos, Vector2(chip_w, chip_h))
		var team := sim.nation_team(str(d["owner"]))
		var col := canvas.team_color(team)
		var is_sel := int(d["id"]) == canvas.selected_division_id
		canvas.draw_rect(rect, UiTheme.COL_BG_RECESSED, true)
		canvas.draw_rect(Rect2(pos, Vector2(chip_w, 4.0)), col, true)
		var border := UiTheme.COL_CREDITS if is_sel else col.lightened(0.25)
		canvas.draw_rect(rect, border, false, 2.0 if is_sel else 1.2)
		var str_val := int(d["strength"])
		var fill_w := (chip_w - 4.0) * clampf(float(str_val) / 100.0, 0.0, 1.0)
		var bar_col := UiTheme.health_color(float(str_val) / 100.0)
		canvas.draw_rect(
			Rect2(pos + Vector2(2.0, chip_h - 4.5), Vector2(fill_w, 3.0)), bar_col, true
		)
		var kind_tag := CampaignWorldData.template_tag(str(d["kind"]))
		var code := "%s %s %d" % [str(d["owner"]).left(2).to_upper(), kind_tag, str_val]
		canvas.draw_string(
			font, pos + Vector2(4.0, 16.5), code, 0, -1, chip_font, UiTheme.COL_TEXT_PRIMARY
		)
		if team == 0 and not bool(d["moved"]):
			canvas.draw_circle(pos + Vector2(chip_w - 5.5, 5.5), 3.0, UiTheme.COL_READY)


static func _draw_fronts(canvas: CampaignMapCanvas, sim: CampaignSim) -> void:
	var font := ThemeDB.fallback_font
	var z := canvas.get_zoom()
	var detail := show_detail_chips(z)
	var badge_sz := badge_font_size(z)
	for f: Dictionary in sim.fronts:
		var fid := str(f["id"])
		var pa := canvas.region_screen_pos(str(f["a"]))
		var pb := canvas.region_screen_pos(str(f["b"]))
		var mid := (pa + pb) * 0.5
		var dir := (pb - pa).normalized()
		var perp := Vector2(-dir.y, dir.x) * (28.0 if detail else 18.0)
		var sel := fid == canvas.selected_front_id
		var pushed := bool(f["pushed_this_turn"])
		var cf := CampaignDiplomacy.ceasefire_turns_left(sim, fid)
		var glow_col := Color(0.28, 0.72, 0.98, 0.34) if cf > 0 else Color(0.95, 0.24, 0.30, 0.34)
		canvas.draw_line(mid - perp, mid + perp, glow_col, 11.0 if sel else 7.0, true)
		var line_col := (
			UiTheme.COL_CREDITS
			if sel
			else (
				UiTheme.COL_PROGRESS
				if cf > 0
				else (UiTheme.COL_TEXT_DIM if pushed else CampaignMapCanvas.RED_ACCENT)
			)
		)
		if cf > 0:
			_draw_dashed_line(canvas, mid - perp, mid + perp, line_col, 3.0, 6.0, 4.0)
		else:
			canvas.draw_line(mid - perp, mid + perp, line_col, 3.0, true)
		if not detail and not sel and cf <= 0:
			continue
		var rect := Rect2(mid + Vector2(-42.0, -28.0), Vector2(84.0, 32.0))
		canvas.draw_rect(rect, UiTheme.COL_BG_SHELL, true)
		var fill_w := 80.0 * float(int(f["progress"])) / 100.0
		var prog_rect := Rect2(rect.position + Vector2(2.0, 27.0), Vector2(fill_w, 3.0))
		canvas.draw_rect(prog_rect, CampaignMapCanvas.BLUE_ACCENT, true)
		var box_border := (
			UiTheme.COL_CREDITS
			if sel
			else (UiTheme.COL_PROGRESS if cf > 0 else CampaignMapCanvas.RED_ACCENT)
		)
		canvas.draw_rect(rect, box_border, false, 1.6)
		var top_txt := "TRUCE %dt" % cf if cf > 0 else "FR %d%%" % int(f["progress"])
		canvas.draw_string(
			font,
			rect.position + Vector2(5.0, 12.5),
			top_txt,
			0,
			-1,
			badge_sz,
			UiTheme.COL_PROGRESS if cf > 0 else UiTheme.COL_TEXT_PRIMARY
		)
		var sup_txt := "%d/%d%%" % [int(f["blue_supply"]), int(f["red_supply"])]
		canvas.draw_string(
			font, rect.position + Vector2(5.0, 24.5), sup_txt, 0, -1, 11, UiTheme.COL_PROGRESS
		)


static func _draw_neutral_actors(canvas: CampaignMapCanvas, sim: CampaignSim) -> void:
	var font := ThemeDB.fallback_font
	var sz := badge_font_size(canvas.get_zoom())
	for nid: String in CampaignWorldData.NEUTRAL_NATION_ORDER:
		if not sim.nations.has(nid):
			continue
		var n: Dictionary = sim.nations[nid]
		var mdeg := n.get("center_mdeg", Vector2i.ZERO) as Vector2i
		if mdeg == Vector2i.ZERO:
			continue
		var pos := canvas.geo_to_screen(Vector2(float(mdeg.x) / 1000.0, float(mdeg.y) / 1000.0))
		var team := int(n["team"])
		var stripe := (
			UiTheme.COL_CREDITS
			if team == -1
			else (CampaignMapCanvas.BLUE_ACCENT if team == 0 else CampaignMapCanvas.RED_ACCENT)
		)
		var rel := CampaignDiplomacy.get_relation(sim, sim.player_nation, nid)
		var tag := "NEU %+d" % rel if team == -1 else ("BLUE ALLY" if team == 0 else "RED ALLY")
		var label := "%s · %s" % [str(n["name"]), tag]
		var tw := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x
		var rect := Rect2(pos - Vector2((tw + 14.0) * 0.5, 11.0), Vector2(tw + 14.0, 22.0))
		canvas.draw_rect(rect, Color(0.06, 0.08, 0.12, 0.88), true)
		canvas.draw_rect(Rect2(rect.position, Vector2(3.5, rect.size.y)), stripe, true)
		canvas.draw_rect(rect, stripe.lightened(0.1), false, 1.2)
		canvas.draw_string(
			font, rect.position + Vector2(8.0, 15.0), label, 0, -1, sz, UiTheme.COL_TEXT_PRIMARY
		)


static func _draw_flashes(canvas: CampaignMapCanvas) -> void:
	var font := ThemeDB.fallback_font
	for b: Dictionary in canvas.battle_flashes:
		var mdeg := b["mid_mdeg"] as Vector2i
		var pos := canvas.geo_to_screen(Vector2(float(mdeg.x) / 1000.0, float(mdeg.y) / 1000.0))
		canvas.draw_circle(pos, 18.0, Color(0.98, 0.56, 0.16, 0.24))
		canvas.draw_arc(pos, 14.0, 0.0, TAU, 20, UiTheme.COL_CREDITS, 2.0, true)
		canvas.draw_string(
			font, pos + Vector2(-34.0, 28.0), str(b["label"]), 0, -1, 12, UiTheme.COL_CREDITS
		)


static func _region_tags(r: Dictionary) -> String:
	var tags: Array[String] = []
	var hub := str(r.get("supply_hub", ""))
	if hub == "capital":
		tags.append("CAP")
	elif hub == "port":
		tags.append("PRT")
	if int(r.get("oil_output", 0)) > 0:
		tags.append("OIL")
	var facs := int(r.get("factories", 0))
	if facs > 0:
		tags.append("F%d" % facs)
	return "[%s]" % "/".join(tags) if not tags.is_empty() else ""


static func _region_badge_text(
	r: Dictionary, st: int, sup: int, supplied: bool, detail: bool
) -> String:
	if not supplied:
		return "STR %d · CUT %d%%" % [st, sup] if detail else "STR %d CUT" % st
	if detail:
		var q_len := (r["production_queue"] as Array).size()
		var q_txt := " · Q%d" % q_len if q_len > 0 else ""
		return "STR %d · R%d · %d%%%s" % [st, int(r["rail_cap"]), sup, q_txt]
	return "STR %d" % st


static func _draw_dashed_line(
	canvas: CampaignMapCanvas,
	a: Vector2,
	b: Vector2,
	col: Color,
	width: float,
	dash: float,
	gap: float
) -> void:
	var total := a.distance_to(b)
	if total < 1.0:
		return
	var dir := (b - a) / total
	var pos := 0.0
	while pos < total:
		var seg_end := minf(pos + dash, total)
		canvas.draw_line(a + dir * pos, a + dir * seg_end, col, width, true)
		pos += dash + gap


static func _draw_rail_ties(canvas: CampaignMapCanvas, a: Vector2, b: Vector2, col: Color) -> void:
	var total := a.distance_to(b)
	if total < 24.0:
		return
	var dir := (b - a) / total
	var perp := Vector2(-dir.y, dir.x) * 4.0
	var tie_col := Color(col.r, col.g, col.b, 0.45)
	var pos := 16.0
	while pos < total - 16.0:
		var p := a + dir * pos
		canvas.draw_line(p - perp, p + perp, tie_col, 1.2, true)
		pos += 14.0


static func _draw_cut_marker(
	canvas: CampaignMapCanvas, font: Font, mid: Vector2, is_strike: bool
) -> void:
	canvas.draw_line(mid + Vector2(-7.0, -7.0), mid + Vector2(7.0, 7.0), UiTheme.COL_ALERT, 2.4)
	canvas.draw_line(mid + Vector2(-7.0, 7.0), mid + Vector2(7.0, -7.0), UiTheme.COL_ALERT, 2.4)
	if is_strike:
		var rect := Rect2(mid + Vector2(-17.0, -24.0), Vector2(34.0, 16.0))
		canvas.draw_rect(rect, Color(0.28, 0.06, 0.06, 0.94), true)
		canvas.draw_rect(rect, UiTheme.COL_ALERT, false, 1.3)
		canvas.draw_string(
			font, rect.position + Vector2(5.0, 12.5), "CUT", 0, -1, 11, UiTheme.COL_TEXT_PRIMARY
		)
