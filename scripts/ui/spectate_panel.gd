## Two-player economy, power, production, and army scoreboard shown in the
## sidebar during spectate mode.
class_name SpectatePanel
extends VBoxContainer

var _header_card := PanelContainer.new()
var _header := Label.new()
var _cards: Array[Dictionary] = []


func _init() -> void:
	name = "SpectatePanel"
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 8)
	_header_card.add_theme_stylebox_override(
		"panel", UiTheme.make_accent_card(UiTheme.COL_BG_CARD, UiTheme.COL_CREDITS, 3, 8, 5)
	)
	_header.add_theme_font_size_override("font_size", 15)
	_header.add_theme_color_override("font_color", UiTheme.COL_CREDITS)
	_header_card.add_child(_header)
	_header_card.visible = false
	visible = false


func header_label() -> Control:
	return _header_card


## Toggles player build controls vs spectate scoreboard and rebuilds cards when spectating.
func apply_mode(spectating: bool, play_controls: Array[Control], sim: Sim) -> void:
	for ctrl: Control in play_controls:
		ctrl.visible = not spectating
	_header_card.visible = spectating
	visible = spectating
	if spectating:
		rebuild(sim)


func rebuild(sim: Sim) -> void:
	for child: Node in get_children():
		child.queue_free()
	_cards.clear()
	if sim == null:
		return
	for p: PlayerState in sim.players:
		var accent := WorldSpace.player_color(p.id).lightened(0.22)
		var panel := PanelContainer.new()
		panel.add_theme_stylebox_override(
			"panel", UiTheme.make_accent_card(UiTheme.COL_BG_CARD, accent, 3, 8, 7)
		)
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 4)
		panel.add_child(box)

		var top_row := HBoxContainer.new()
		box.add_child(top_row)
		var title := Label.new()
		title.add_theme_font_size_override("font_size", 14)
		title.add_theme_color_override("font_color", accent.lightened(0.22))
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top_row.add_child(title)
		var credits := Label.new()
		credits.add_theme_font_size_override("font_size", 15)
		credits.add_theme_color_override("font_color", UiTheme.COL_CREDITS)
		top_row.add_child(credits)

		var power_row := HBoxContainer.new()
		box.add_child(power_row)
		var power := Label.new()
		power.add_theme_font_size_override("font_size", 12)
		power.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		power_row.add_child(power)
		var low_pill := Label.new()
		low_pill.text = "LOW"
		low_pill.add_theme_font_size_override("font_size", 10)
		low_pill.add_theme_color_override("font_color", UiTheme.COL_ALERT)
		low_pill.visible = false
		power_row.add_child(low_pill)

		var bar := ProgressBar.new()
		bar.show_percentage = false
		bar.custom_minimum_size.y = 8.0
		box.add_child(bar)

		var army := Label.new()
		army.add_theme_font_size_override("font_size", 12)
		army.add_theme_color_override("font_color", UiTheme.COL_TEXT_PRIMARY)
		box.add_child(army)

		var prod := Label.new()
		prod.add_theme_font_size_override("font_size", 11)
		prod.add_theme_color_override("font_color", UiTheme.COL_TEXT_MUTED)
		prod.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		prod.clip_text = true
		box.add_child(prod)

		add_child(panel)
		var card := {
			"player": p.id,
			"title": title,
			"credits": credits,
			"power": power,
			"low_pill": low_pill,
			"bar": bar,
			"army": army,
			"prod": prod,
		}
		_cards.append(card)
	refresh(sim)


func refresh(sim: Sim) -> void:
	if sim == null:
		return
	var secs := Fx.div(sim.tick, Rules.TICKS_PER_SECOND)
	_header.text = "SPECTATING   %02d:%02d" % [Fx.div(secs, 60), secs % 60]
	for card: Dictionary in _cards:
		var pid := int(card["player"])
		var s := compute_player_summary(sim, pid)
		var fname: String = Rules.FACTION_NAMES.get(str(s["faction"]), str(s["faction"]))
		(card["title"] as Label).text = "%s (P%d)" % [fname, pid + 1]
		(card["credits"] as Label).text = UiTheme.format_credits(int(s["credits"]))
		var low := bool(s["low_power"])
		var pw_lbl := card["power"] as Label
		pw_lbl.text = (
			"Power %d / %d%s"
			% [int(s["power_used"]), int(s["power_made"]), "  LOW!" if low else ""]
		)
		pw_lbl.add_theme_color_override(
			"font_color", UiTheme.COL_ALERT if low else UiTheme.COL_TEXT_MUTED
		)
		(card["low_pill"] as Label).visible = low
		var bar := card["bar"] as ProgressBar
		bar.max_value = float(maxi(int(s["power_made"]), 1))
		bar.value = float(mini(int(s["power_used"]), int(s["power_made"])))
		var fill_col := UiTheme.COL_ALERT if low else UiTheme.COL_POWER_OK
		bar.add_theme_stylebox_override("fill", UiTheme.make_bar_fill(fill_col))
		(card["army"] as Label).text = (
			"Army $%d  (%d u / %d b)" % [int(s["army_value"]), int(s["units"]), int(s["buildings"])]
		)
		(card["prod"] as Label).text = _active_production_text(sim.players[pid])


func summary_text() -> String:
	var parts: Array[String] = [_header.text]
	for card: Dictionary in _cards:
		parts.append((card["title"] as Label).text)
		parts.append((card["credits"] as Label).text)
		parts.append((card["power"] as Label).text)
		parts.append((card["army"] as Label).text)
	return "\n".join(parts)


## Computes economy and army totals for one player (used by the spectate scoreboard).
static func compute_player_summary(sim: Sim, player_id: int) -> Dictionary:
	var p: PlayerState = sim.players[player_id]
	var army_value := 0
	var unit_count := 0
	var building_count := 0
	for e: Entity in sim.entities.values():
		if e.dead or e.owner != player_id:
			continue
		if e.is_building():
			building_count += 1
		else:
			unit_count += 1
			army_value += e.def.cost
	return {
		"faction": p.faction,
		"credits": p.credits,
		"power_used": p.power_used,
		"power_made": p.power_made,
		"low_power": p.low_power(),
		"army_value": army_value,
		"units": unit_count,
		"buildings": building_count,
	}


static func _active_production_text(p: PlayerState) -> String:
	var active: Array[String] = []
	for cat: int in SimEconomy.QUEUES:
		var fid := p.front(cat)
		if fid == "":
			continue
		var def := Rules.get_def(fid)
		if def != null:
			active.append("%s %d%%" % [def.name_for(p.faction), p.progress_percent(cat)])
	if active.is_empty():
		return "Production: idle"
	return "Building: " + ", ".join(active)
