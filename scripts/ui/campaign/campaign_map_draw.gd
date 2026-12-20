## Vector drawing and inspector text formatting for Campaign Fronts (Variant C).
class_name CampaignMapDraw
extends RefCounted


## Draws theater regions, division counters, glowing front lines, and battle flashes on canvas.
static func draw_overlay(canvas: CampaignMapCanvas) -> void:
	var sim := canvas.sim
	if sim == null:
		return
	_draw_regions(canvas, sim)
	_draw_divisions(canvas, sim)
	_draw_fronts(canvas, sim)
	_draw_flashes(canvas)


## Formats the right-hand theater inspector BBCode for the selected front or region.
static func format_inspector(
	sim: CampaignSim, selected_front_id: String, selected_region_id: String
) -> String:
	var lines: Array[String] = ["[b][color=#38BDF8]THEATER INSPECTOR[/color][/b]"]
	var front := sim.find_front(selected_front_id)
	if not front.is_empty():
		var ra: Dictionary = sim.regions_by_id[str(front["a"])]
		var rb: Dictionary = sim.regions_by_id[str(front["b"])]
		lines.append("[b][color=#FACC15]%s vs %s[/color][/b]" % [str(ra["name"]), str(rb["name"])])
		lines.append("Progress: %d%% (100%% captures)" % int(front["progress"]))
		var b_line := (
			"Blue: STR %d · SUP %d%%"
			% [sim.strength_in(str(front["a"])), int(front["blue_supply"])]
		)
		var r_line := (
			"Red:  STR %d · SUP %d%%" % [sim.strength_in(str(front["b"])), int(front["red_supply"])]
		)
		lines.append(b_line)
		lines.append(r_line)
		lines.append("Terrain: %s (%s)" % [str(rb["battle_map"]), str(rb["biome"])])
		if bool(front["pushed_this_turn"]):
			lines.append("[color=#94A3B8]Already pushed this turn.[/color]")
	elif selected_region_id != "" and sim.regions_by_id.has(selected_region_id):
		var r: Dictionary = sim.regions_by_id[selected_region_id]
		var own_name := str((sim.nations[str(r["owner"])] as Dictionary)["name"])
		lines.append("[b]%s[/b] (%s)" % [str(r["name"]), own_name])
		var rail_line := (
			"Rail Cap: %d · Supply: %d%%"
			% [int(r["rail_cap"]), sim.region_supply_pct(selected_region_id)]
		)
		lines.append(rail_line)
		var force_line := (
			"Forces: STR %d · Income +$%d" % [sim.strength_in(selected_region_id), int(r["income"])]
		)
		lines.append(force_line)
		lines.append("Battle terrain: %s (%s)" % [str(r["battle_map"]), str(r["biome"])])
		for d: Dictionary in sim.divisions_in(selected_region_id):
			var state := "MOVED" if bool(d["moved"]) else "READY"
			var d_line := (
				"- %s [%s] STR %d (%s)"
				% [
					str(d["name"]),
					CampaignWorldData.template_name(str(d["kind"])),
					int(d["strength"]),
					state,
				]
			)
			lines.append(d_line)
	else:
		lines.append("[color=#94A3B8]Click a Front line or Region on the map.[/color]")
	return "\n".join(lines)


## Formats coalition and nation standings BBCode.
static func format_standings(sim: CampaignSim) -> String:
	var counts: Dictionary = {}
	var totals: Dictionary = {}
	for r: Dictionary in sim.regions:
		var own := str(r["owner"])
		counts[own] = int(counts.get(own, 0)) + 1
	for d: Dictionary in sim.divisions:
		var own := str(d["owner"])
		totals[own] = int(totals.get(own, 0)) + int(d["strength"])
	var lines: Array[String] = ["[b][color=#38BDF8]COALITION STANDINGS[/color][/b]"]
	for nid: String in CampaignWorldData.NATION_ORDER:
		var n: Dictionary = sim.nations[nid]
		var col := "#3B82F6" if int(n["team"]) == 0 else "#EF4444"
		var tag := "BLUE" if int(n["team"]) == 0 else "RED"
		var row := (
			"[color=%s]■[/color] %-13s [%s] %2d | STR %3d | $%d"
			% [
				col,
				str(n["name"]),
				tag,
				int(counts.get(nid, 0)),
				int(totals.get(nid, 0)),
				int(n["treasury"]),
			]
		)
		lines.append(row)
	return "\n".join(lines)


static func _draw_regions(canvas: CampaignMapCanvas, sim: CampaignSim) -> void:
	var font := ThemeDB.fallback_font
	for r: Dictionary in sim.regions:
		var rid := str(r["id"])
		var col := canvas.team_color(sim.region_team(rid))
		var pts := canvas.poly_to_screen(r["poly_mdeg"] as Array)
		var is_sel := rid == canvas.selected_region_id
		var can_redep := (
			canvas.selected_division_id != -1
			and sim.can_redeploy_to(canvas.selected_division_id, rid)
		)
		var alpha := 0.30 if is_sel else (0.24 if can_redep else 0.16)
		canvas.draw_safe_polygon(pts, Color(col.r, col.g, col.b, alpha))
		var border := (
			Color.WHITE
			if is_sel
			else (UiTheme.COL_PROGRESS if can_redep else Color(col.r, col.g, col.b, 0.72))
		)
		var closed := pts + PackedVector2Array([pts[0]])
		canvas.draw_polyline(closed, border, 2.4 if (is_sel or can_redep) else 1.4, true)
		var c := canvas.region_screen_pos(rid)
		var sup := sim.region_supply_pct(rid)
		var st := sim.strength_in(rid)
		var sup_col := (
			UiTheme.COL_READY
			if sup >= 80
			else (UiTheme.COL_POWER_WARN if sup >= 60 else UiTheme.COL_ALERT)
		)
		if canvas.get_zoom() >= 1.8 or is_sel:
			canvas.draw_string(
				font, c + Vector2(-42.0, -4.0), str(r["name"]), 0, -1, 11, UiTheme.COL_TEXT_PRIMARY
			)
			var sub := "STR %d | RAIL %d | SUP %d%%" % [st, int(r["rail_cap"]), sup]
			canvas.draw_string(font, c + Vector2(-50.0, 11.0), sub, 0, -1, 9, sup_col)
		else:
			var short_lbl := "%s (%d%%)" % [str(r["name"]).left(11), sup]
			canvas.draw_string(
				font, c + Vector2(-32.0, 6.0), short_lbl, 0, -1, 9, UiTheme.COL_TEXT_PRIMARY
			)


static func _draw_divisions(canvas: CampaignMapCanvas, sim: CampaignSim) -> void:
	if canvas.get_zoom() < 1.5:
		return
	var font := ThemeDB.fallback_font
	var per_reg: Dictionary = {}
	for d: Dictionary in sim.divisions:
		var rid := str(d["region"])
		var idx := int(per_reg.get(rid, 0))
		per_reg[rid] = idx + 1
		var base := canvas.region_screen_pos(rid)
		var pos := base + Vector2(-28.0 + float(idx) * 8.0, -34.0 - float(idx) * 21.0)
		var rect := Rect2(pos, Vector2(56.0, 19.0))
		var team := sim.nation_team(str(d["owner"]))
		var col := canvas.team_color(team)
		var is_sel := int(d["id"]) == canvas.selected_division_id
		canvas.draw_rect(rect, UiTheme.COL_BG_RECESSED, true)
		canvas.draw_rect(Rect2(pos, Vector2(56.0, 3.5)), col, true)
		var border := UiTheme.COL_CREDITS if is_sel else col.lightened(0.25)
		canvas.draw_rect(rect, border, false, 2.0 if is_sel else 1.2)
		var str_val := int(d["strength"])
		var fill_w := 52.0 * clampf(float(str_val) / 100.0, 0.0, 1.0)
		var bar_col := UiTheme.health_color(float(str_val) / 100.0)
		canvas.draw_rect(Rect2(pos + Vector2(2.0, 15.0), Vector2(fill_w, 2.5)), bar_col, true)
		var kind_tag := str(d["kind"]).left(3).to_upper()
		var code := "%s %s %d" % [str(d["owner"]).left(2).to_upper(), kind_tag, str_val]
		canvas.draw_string(font, pos + Vector2(3.0, 12.5), code, 0, -1, 9, UiTheme.COL_TEXT_PRIMARY)
		if team == 0 and not bool(d["moved"]):
			canvas.draw_circle(pos + Vector2(52.0, 4.0), 2.8, UiTheme.COL_READY)


static func _draw_fronts(canvas: CampaignMapCanvas, sim: CampaignSim) -> void:
	var font := ThemeDB.fallback_font
	for f: Dictionary in sim.fronts:
		var fid := str(f["id"])
		var pa := canvas.region_screen_pos(str(f["a"]))
		var pb := canvas.region_screen_pos(str(f["b"]))
		var mid := (pa + pb) * 0.5
		var dir := (pb - pa).normalized()
		var perp := Vector2(-dir.y, dir.x) * 26.0
		var sel := fid == canvas.selected_front_id
		var pushed := bool(f["pushed_this_turn"])
		canvas.draw_line(pa, pb, Color(0.95, 0.32, 0.36, 0.25), 2.0, true)
		canvas.draw_line(
			mid - perp, mid + perp, Color(0.95, 0.24, 0.30, 0.34), 11.0 if sel else 7.0, true
		)
		var line_col := (
			UiTheme.COL_CREDITS
			if sel
			else (UiTheme.COL_TEXT_DIM if pushed else CampaignMapCanvas.RED_ACCENT)
		)
		canvas.draw_line(mid - perp, mid + perp, line_col, 3.0, true)
		var rect := Rect2(mid + Vector2(-30.0, -20.0), Vector2(60.0, 22.0))
		canvas.draw_rect(rect, UiTheme.COL_BG_SHELL, true)
		var fill_w := 56.0 * float(int(f["progress"])) / 100.0
		var prog_rect := Rect2(rect.position + Vector2(2.0, 18.0), Vector2(fill_w, 2.5))
		canvas.draw_rect(prog_rect, CampaignMapCanvas.BLUE_ACCENT, true)
		canvas.draw_rect(
			rect, UiTheme.COL_CREDITS if sel else CampaignMapCanvas.RED_ACCENT, false, 1.5
		)
		canvas.draw_string(
			font,
			rect.position + Vector2(4.0, 9.0),
			"FR %d%%" % int(f["progress"]),
			0,
			-1,
			9,
			UiTheme.COL_TEXT_PRIMARY
		)
		var sup_txt := "%d/%d%%" % [int(f["blue_supply"]), int(f["red_supply"])]
		canvas.draw_string(
			font, rect.position + Vector2(4.0, 17.0), sup_txt, 0, -1, 8, UiTheme.COL_PROGRESS
		)


static func _draw_flashes(canvas: CampaignMapCanvas) -> void:
	var font := ThemeDB.fallback_font
	for b: Dictionary in canvas.battle_flashes:
		var mdeg := b["mid_mdeg"] as Vector2i
		var pos := canvas.geo_to_screen(Vector2(float(mdeg.x) / 1000.0, float(mdeg.y) / 1000.0))
		canvas.draw_circle(pos, 18.0, Color(0.98, 0.56, 0.16, 0.24))
		canvas.draw_arc(pos, 14.0, 0.0, TAU, 20, UiTheme.COL_CREDITS, 2.0, true)
		canvas.draw_string(
			font, pos + Vector2(-28.0, 26.0), str(b["label"]), 0, -1, 10, UiTheme.COL_CREDITS
		)
