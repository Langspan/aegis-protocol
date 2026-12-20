## Two-player economy, power and army scoreboard shown in the sidebar during spectate mode.
class_name SpectatePanel
extends VBoxContainer

var _header := Label.new()
var _cards: Array[Dictionary] = []


func _init() -> void:
	name = "SpectatePanel"
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 8)
	_header.add_theme_font_size_override("font_size", 18)
	_header.add_theme_color_override("font_color", Color(0.95, 0.86, 0.48))
	_header.visible = false
	visible = false


func header_label() -> Label:
	return _header


## Toggles player build controls vs spectate scoreboard and rebuilds cards when spectating.
func apply_mode(spectating: bool, play_controls: Array[Control], sim: Sim) -> void:
	for ctrl: Control in play_controls:
		ctrl.visible = not spectating
	_header.visible = spectating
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
		var panel := PanelContainer.new()
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 3)
		panel.add_child(box)
		var title := Label.new()
		title.add_theme_font_size_override("font_size", 15)
		title.add_theme_color_override("font_color", WorldSpace.player_color(p.id).lightened(0.35))
		box.add_child(title)
		var credits := Label.new()
		credits.add_theme_font_size_override("font_size", 15)
		credits.add_theme_color_override("font_color", Color(1.0, 0.86, 0.35))
		box.add_child(credits)
		var power := Label.new()
		power.add_theme_font_size_override("font_size", 12)
		box.add_child(power)
		var bar := ProgressBar.new()
		bar.show_percentage = false
		bar.custom_minimum_size.y = 6
		box.add_child(bar)
		var army := Label.new()
		army.add_theme_font_size_override("font_size", 12)
		army.add_theme_color_override("font_color", Color(0.84, 0.88, 0.92))
		box.add_child(army)
		add_child(panel)
		var card := {
			"player": p.id,
			"title": title,
			"credits": credits,
			"power": power,
			"bar": bar,
			"army": army,
		}
		_cards.append(card)
	refresh(sim)


func refresh(sim: Sim) -> void:
	if sim == null:
		return
	var secs := Fx.div(sim.tick, Rules.TICKS_PER_SECOND)
	_header.text = "SPECTATING   %d:%02d" % [Fx.div(secs, 60), secs % 60]
	for card: Dictionary in _cards:
		var pid := int(card["player"])
		var s := compute_player_summary(sim, pid)
		var fname: String = Rules.FACTION_NAMES.get(str(s["faction"]), str(s["faction"]))
		(card["title"] as Label).text = "%s (P%d)" % [fname, pid + 1]
		(card["credits"] as Label).text = "$ %d" % int(s["credits"])
		var low := bool(s["low_power"])
		var pw_lbl := card["power"] as Label
		pw_lbl.text = (
			"Power %d / %d%s"
			% [int(s["power_used"]), int(s["power_made"]), "  LOW!" if low else ""]
		)
		pw_lbl.add_theme_color_override(
			"font_color", Color(1.0, 0.42, 0.38) if low else Color(0.76, 0.9, 0.76)
		)
		var bar := card["bar"] as ProgressBar
		bar.max_value = maxi(int(s["power_made"]), 1)
		bar.value = mini(int(s["power_used"]), int(s["power_made"]))
		bar.modulate = Color.RED if low else Color(0.5, 1.0, 0.5)
		(card["army"] as Label).text = (
			"Army $%d  (%d u / %d b)" % [int(s["army_value"]), int(s["units"]), int(s["buildings"])]
		)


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
