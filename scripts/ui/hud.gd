## Messages ("Construction complete"), victory/defeat banner, controls help.
class_name Hud
extends Control

signal play_again

const MESSAGE_SECONDS := 4.0
const MAX_MESSAGES := 6
const HELP := (
	"Left: select / drag box   Right: move, attack, board   A: attack-move   S: stop\n"
	+ "D: deploy/unload   R: repair   X: sell   Ctrl+1-9: group   Space: home   F1: debug"
)

var game: Game
var _log := VBoxContainer.new()
var _super_box := VBoxContainer.new()
var _banner := PanelContainer.new()
var _banner_text := Label.new()
var _was_low_power := false


func setup(game_node: Game, input: PlayerInput) -> void:
	game = game_node
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_log.position = Vector2(12, 10)
	_log.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_log)
	_super_box.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_super_box.offset_left = -(Sidebar.WIDTH + 290.0)
	_super_box.offset_right = -(Sidebar.WIDTH + 14.0)
	_super_box.offset_top = 12.0
	_super_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_super_box)
	var help := Label.new()
	help.text = HELP
	help.modulate = Color(1, 1, 1, 0.55)
	help.add_theme_font_size_override("font_size", 12)
	help.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	help.position = Vector2(12, -44)
	add_child(help)
	_build_banner()
	game.sim_events.connect(_on_events)
	game.match_over.connect(_on_match_over)
	game.match_started.connect(func() -> void: _banner.visible = false)
	input.notice.connect(say)


func say(text: String) -> void:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 18)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 4)
	_log.add_child(label)
	if _log.get_child_count() > MAX_MESSAGES:
		_log.get_child(0).queue_free()
	var tween := label.create_tween()
	tween.tween_interval(MESSAGE_SECONDS)
	tween.tween_property(label, "modulate:a", 0.0, 0.5)
	tween.tween_callback(label.queue_free)


func _process(_delta: float) -> void:
	if game == null or not game.is_running():
		return
	_refresh_superweapons()
	if game.spectating:
		return
	var low := game.local_state().low_power()
	if low and not _was_low_power:
		say("Low power! Build a Power Plant.")
	_was_low_power = low


func _refresh_superweapons() -> void:
	for child in _super_box.get_children():
		child.queue_free()
	var me := -1 if game.spectating else game.local_player
	for p: PlayerState in game.sim.players:
		if p.defeated:
			continue
		for pid: String in RulesStrikes.powers_for(p.faction):
			var spec := RulesStrikes.power_def(pid)
			if not bool(spec["superweapon"]):
				continue
			if int(p.owned.get(str(spec["building"]), 0)) <= 0:
				continue
			var rem := int(p.power_cooldowns.get(pid, int(spec["cooldown"])))
			var secs := Fx.div(rem + Rules.TICKS_PER_SECOND - 1, Rules.TICKS_PER_SECOND)
			var is_enemy := me >= 0 and game.sim.are_enemies(me, p.id)
			var prefix := "ENEMY " if is_enemy else ""
			var timer := "READY!" if rem <= 0 else "%d:%02d" % [Fx.div(secs, 60), secs % 60]
			var lbl := Label.new()
			lbl.text = "%s%s: %s" % [prefix, str(spec["name"]), timer]
			lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			lbl.add_theme_font_size_override("font_size", 16)
			lbl.add_theme_color_override("font_outline_color", Color.BLACK)
			lbl.add_theme_constant_override("outline_size", 4)
			var col := Color(1.0, 0.3, 0.25) if is_enemy else Color(0.45, 0.95, 1.0)
			lbl.add_theme_color_override("font_color", col)
			_super_box.add_child(lbl)


func _on_events(events: Array[Dictionary]) -> void:
	var me := -1 if game.spectating else game.local_player
	for ev in events:
		var mine := int(ev.get("player", -1)) == me
		match str(ev["type"]):
			"ready":
				if mine:
					say("Construction complete. Click it, then click the map.")
			"trained":
				if mine:
					say("Unit ready.")
			"captured":
				say("Building captured!" if mine else "One of our buildings was captured!")
			"c4_planted":
				say(
					"Demolition charge planted!" if mine else "Warning: C4 planted on our building!"
				)
			"infiltrated":
				if str(ev.get("kind", "")) == "power":
					say("Enemy power grid sabotaged!" if mine else "Spetsnaz sabotaged our power!")
				else:
					var stolen := int(ev.get("amount", 0))
					var msg := (
						"Stolen $%d from enemy Refinery!" % stolen
						if mine
						else "Spetsnaz stole $%d from our Refinery!" % stolen
					)
					say(msg)
			"cant_place":
				if mine:
					say("Can't build there: build next to your base, on open ground.")
			"cant_deploy":
				if mine:
					say("Can't deploy here: find open, flat ground.")
			"cant_unload":
				if mine:
					say("Can't unload here: move over open ground.")
			"sold":
				if mine:
					say("Building sold for $%d." % int(ev.get("refund", 0)))
			"not_ready":
				if mine:
					say("That aircraft is still rearming.")
			"no_dock":
				if mine:
					say("No free parking: build another Airfield or Helipad.")
			"defeated":
				if not mine:
					say("Enemy base destroyed!")
			"superweapon_detected":
				var sdef := Rules.get_def(str(ev.get("def", "")))
				var sname := sdef.display_name if sdef != null else "Superweapon"
				say("%s online!" % sname if mine else "WARNING: Enemy %s detected!" % sname)
			"superweapon_countdown":
				var pname := str(RulesStrikes.power_def(str(ev.get("power", ""))).get("name", ""))
				var s_rem := int(ev.get("seconds", 0))
				var cmsg := (
					"%s ready in %d s." % [pname, s_rem]
					if mine
					else "WARNING: Enemy %s ready in %d s!" % [pname, s_rem]
				)
				say(cmsg)
			"superweapon_ready":
				var rname := str(RulesStrikes.power_def(str(ev.get("power", ""))).get("name", ""))
				say("%s READY!" % rname if mine else "WARNING: Enemy %s READY!" % rname)
			"superweapon_launched":
				var lname := str(RulesStrikes.power_def(str(ev.get("power", ""))).get("name", ""))
				say("%s launched!" % lname if mine else "WARNING: Incoming enemy %s!" % lname)
			"strike_launched":
				var kname := str(RulesStrikes.power_def(str(ev.get("power", ""))).get("name", ""))
				say("%s launched!" % kname if mine else "Warning: Enemy %s incoming!" % kname)
			"ew_deployed":
				if mine:
					var active := bool(ev.get("deployed", false))
					var emsg := "Krasukha EW deployed: jamming active."
					if not active:
						emsg = "Krasukha EW packed for movement."
					say(emsg)
			"drone_jammed":
				if mine:
					say("Warning: Drone jammed by enemy EW - returning to base!")
			"unit_jammed":
				if mine:
					say("Drone jammed - signal lost!")
			"promoted":
				if mine:
					var rname := SimVeterancy.rank_name(int(ev.get("rank", 1)))
					say("Unit promoted to %s!" % rname)


func _on_match_over(winner: int) -> void:
	var won := winner == game.local_player
	if game.spectating:
		_banner_text.text = "%s wins!" % Rules.FACTION_NAMES[game.sim.players[winner].faction]
	else:
		_banner_text.text = "VICTORY!" if won else "DEFEAT - try again, commander!"
	_banner.visible = true


func _build_banner() -> void:
	_banner.set_anchors_preset(Control.PRESET_CENTER)
	_banner.position = Vector2(-220, -80)
	_banner.custom_minimum_size = Vector2(440, 160)
	_banner.visible = false
	add_child(_banner)
	var rows := VBoxContainer.new()
	rows.alignment = BoxContainer.ALIGNMENT_CENTER
	_banner.add_child(rows)
	_banner_text.add_theme_font_size_override("font_size", 34)
	_banner_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rows.add_child(_banner_text)
	var again := Button.new()
	again.text = "Play again"
	again.pressed.connect(func() -> void: play_again.emit())
	rows.add_child(again)
