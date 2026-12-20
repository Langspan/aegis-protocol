## Tactical HUD overlay: dark-themed command notifications, superweapon
## countdown cards, crisp controls strip, and victory/defeat modal banner.
class_name Hud
extends Control

signal play_again

const MESSAGE_SECONDS := 4.5
const MAX_MESSAGES := 5
const HELP := (
	"LMB: Select / Box   RMB: Move, Attack, Harvest   Shift+RMB: Queue   A: Attack-Move   "
	+ "S: Stop   D: Deploy/Unload   R: Repair   X: Sell   Ctrl+1-9: Group   F2-F7: Tabs   F1: Debug"
)

var game: Game
var player_input: PlayerInput
var order_feedback := OrderFeedback.new()
var _log := VBoxContainer.new()
var _super_box := VBoxContainer.new()
var _help_panel := PanelContainer.new()
var _banner := PanelContainer.new()
var _banner_title := Label.new()
var _banner_sub := Label.new()
var _again_button := Button.new()
var _was_low_power := false
var _toasts: HudToasts
var _last_ready_pos := Vector3.INF


func setup(game_node: Game, input: PlayerInput) -> void:
	game = game_node
	player_input = input
	theme = UiTheme.load_theme()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	_log.position = Vector2(14.0, 12.0)
	_log.add_theme_constant_override("separation", 4)
	_log.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_log)
	_toasts = HudToasts.new(_log)

	_super_box.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_super_box.offset_left = -(Sidebar.WIDTH + 296.0)
	_super_box.offset_right = -(Sidebar.WIDTH + 14.0)
	_super_box.offset_top = 12.0
	_super_box.add_theme_constant_override("separation", 5)
	_super_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_super_box)

	_help_panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_help_panel.offset_left = 12.0
	_help_panel.offset_top = -34.0
	_help_panel.offset_bottom = -10.0
	_help_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_help_panel.add_theme_stylebox_override(
		"panel",
		UiTheme.make_box(
			Color(0.055, 0.075, 0.102, 0.80), UiTheme.COL_BORDER_SUBTLE, 1, 2, 1, 10, 4
		)
	)
	var help := Label.new()
	help.text = HELP
	help.add_theme_font_size_override("font_size", 11)
	help.add_theme_color_override("font_color", Color(0.84, 0.89, 0.94, 0.92))
	help.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_help_panel.add_child(help)
	add_child(_help_panel)

	_build_banner()
	game.sim_events.connect(_on_events)
	game.match_over.connect(_on_match_over)
	game.match_started.connect(_on_match_started)
	input.notice.connect(say)
	input.order_issued.connect(order_feedback.record_order)


func _on_match_started() -> void:
	_banner.visible = false
	_was_low_power = false
	_last_ready_pos = Vector3.INF
	order_feedback.clear()
	if _toasts != null:
		_toasts.clear()


## Focuses camera on the latest completed production location without altering unit selection.
func focus_last_production() -> bool:
	if _last_ready_pos == Vector3.INF or player_input == null or player_input.rts_camera == null:
		return false
	player_input.rts_camera.focus(_last_ready_pos)
	return true


## Returns the text of every currently active toast in display order.
func active_toast_texts() -> Array[String]:
	return _toasts.active_texts() if _toasts != null else []


## Posts a styled tactical notification toast to the top-left feed.
## Identical consecutive toasts merge into a single line with a count suffix, e.g. "(x3)".
func say(
	text: String, accent: Color = HudToasts.DEFAULT_ACCENT, on_click: Callable = Callable()
) -> void:
	if _toasts == null:
		_toasts = HudToasts.new(_log)
	_toasts.say(text, accent, on_click)


## Normalized strategic zoom blend in [0.0, 1.0]: 0.0 close (<= 14 m), 1.0 strategic (>= 40 m).
static func zoom_t_for(cam: RtsCamera) -> float:
	if cam == null:
		return 1.0
	return smoothstep(14.0, 40.0, cam.zoom)


func _process(delta: float) -> void:
	order_feedback.step(delta)
	if game == null or not game.is_running():
		return
	var zt := zoom_t_for(player_input.rts_camera if player_input != null else null)
	OverlayPolicy.sync_screen_widget(_help_panel, true, lerpf(0.25, 1.0, zt))
	OverlayPolicy.sync_screen_widget(_log, true, lerpf(0.75, 1.0, zt))
	OverlayPolicy.sync_screen_widget(_super_box, true, 1.0)
	queue_redraw()
	_refresh_superweapons()
	if game.spectating:
		return
	var low := game.local_state().low_power()
	if low and not _was_low_power:
		say("Low power! Build a Power Plant.", UiTheme.COL_ALERT)
	_was_low_power = low


func _draw() -> void:
	if game == null or not game.is_running() or player_input == null:
		return
	var cam := player_input.rts_camera
	if cam == null or cam.camera == null:
		return
	var shift_preview := (
		Input.is_key_pressed(KEY_SHIFT)
		and player_input.placing == ""
		and player_input.targeting_power == ""
	)
	var mouse := get_viewport().get_mouse_position()
	var mouse_world := cam.ground_point(mouse) if shift_preview else Vector3.ZERO
	order_feedback.draw_orders(
		self, game, cam, player_input.selected, shift_preview, mouse_world, zoom_t_for(cam)
	)


func _refresh_superweapons() -> void:
	for child: Node in _super_box.get_children():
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
			var col := UiTheme.COL_ALERT if is_enemy else Color(0.32, 0.88, 1.0)
			var card := PanelContainer.new()
			card.mouse_filter = Control.MOUSE_FILTER_IGNORE
			card.add_theme_stylebox_override(
				"panel", UiTheme.make_accent_card(Color(0.06, 0.08, 0.11, 0.90), col, 3, 10, 5)
			)
			var lbl := Label.new()
			lbl.text = "%s%s:  %s" % [prefix, str(spec["name"]).to_upper(), timer]
			lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			lbl.add_theme_font_size_override("font_size", 14)
			lbl.add_theme_color_override("font_color", col.lightened(0.22))
			lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			card.add_child(lbl)
			_super_box.add_child(card)


func _on_events(events: Array[Dictionary]) -> void:
	var me := -1 if game.spectating else game.local_player
	for ev: Dictionary in events:
		var mine := int(ev.get("player", -1)) == me
		match str(ev["type"]):
			"ready":
				if mine:
					var bdef := Rules.get_def(str(ev.get("def", "")))
					var fac := game.local_state().faction if game.is_running() else "usa"
					var bname := bdef.name_for(fac) if bdef != null else "Structure"
					var rmsg := (
						"%s ready - click it in the sidebar, then click the map to place it."
						% bname
					)
					say(rmsg, UiTheme.COL_READY)
			"trained":
				if mine and int(ev.get("batch_index", 0)) == 0:
					_announce_trained(ev)
			"captured":
				say(
					"Building captured!" if mine else "One of our buildings was captured!",
					UiTheme.COL_READY if mine else UiTheme.COL_ALERT
				)
			"c4_planted":
				say(
					(
						"Demolition charge planted!"
						if mine
						else "Warning: C4 planted on our building!"
					),
					UiTheme.COL_POWER_WARN if mine else UiTheme.COL_ALERT
				)
			"infiltrated":
				if str(ev.get("kind", "")) == "power":
					say(
						"Enemy power grid sabotaged!" if mine else "Spetsnaz sabotaged our power!",
						UiTheme.COL_READY if mine else UiTheme.COL_ALERT
					)
				else:
					var stolen := int(ev.get("amount", 0))
					var msg := (
						"Stolen $%d from enemy Refinery!" % stolen
						if mine
						else "Spetsnaz stole $%d from our Refinery!" % stolen
					)
					say(msg, UiTheme.COL_CREDITS if mine else UiTheme.COL_ALERT)
			"cant_place":
				if mine:
					say(
						"Can't build there: build next to your base, on open ground.",
						UiTheme.COL_POWER_WARN
					)
			"cant_deploy":
				if mine:
					say("Can't deploy here: find open, flat ground.", UiTheme.COL_POWER_WARN)
			"cant_unload":
				if mine:
					say("Can't unload here: move over open ground.", UiTheme.COL_POWER_WARN)
			"sold":
				if mine:
					say("Building sold for $%d." % int(ev.get("refund", 0)), UiTheme.COL_CREDITS)
			"not_ready":
				if mine:
					say("That aircraft is still rearming.", UiTheme.COL_POWER_WARN)
			"no_dock":
				if mine:
					say(
						"No free parking: build another Airfield or Helipad.",
						UiTheme.COL_POWER_WARN
					)
			"defeated":
				if not mine:
					say("Enemy base destroyed!", UiTheme.COL_READY)
			"superweapon_detected":
				var sdef := Rules.get_def(str(ev.get("def", "")))
				var sname := sdef.display_name if sdef != null else "Superweapon"
				say(
					"%s online!" % sname if mine else "WARNING: Enemy %s detected!" % sname,
					UiTheme.COL_PROGRESS if mine else UiTheme.COL_ALERT
				)
			"superweapon_countdown":
				var pname := str(RulesStrikes.power_def(str(ev.get("power", ""))).get("name", ""))
				var s_rem := int(ev.get("seconds", 0))
				var cmsg := (
					"%s ready in %d s." % [pname, s_rem]
					if mine
					else "WARNING: Enemy %s ready in %d s!" % [pname, s_rem]
				)
				say(cmsg, UiTheme.COL_PROGRESS if mine else UiTheme.COL_ALERT)
			"superweapon_ready":
				var rname := str(RulesStrikes.power_def(str(ev.get("power", ""))).get("name", ""))
				say(
					"%s READY!" % rname if mine else "WARNING: Enemy %s READY!" % rname,
					UiTheme.COL_READY if mine else UiTheme.COL_ALERT
				)
			"superweapon_launched":
				var lname := str(RulesStrikes.power_def(str(ev.get("power", ""))).get("name", ""))
				say(
					"%s launched!" % lname if mine else "WARNING: Incoming enemy %s!" % lname,
					UiTheme.COL_CREDITS if mine else UiTheme.COL_ALERT
				)
			"strike_launched":
				var kname := str(RulesStrikes.power_def(str(ev.get("power", ""))).get("name", ""))
				say(
					"%s launched!" % kname if mine else "Warning: Enemy %s incoming!" % kname,
					UiTheme.COL_CREDITS if mine else UiTheme.COL_ALERT
				)
			"ew_deployed":
				if mine:
					var active := bool(ev.get("deployed", false))
					var emsg := "Krasukha EW deployed: jamming active."
					if not active:
						emsg = "Krasukha EW packed for movement."
					say(emsg, UiTheme.COL_PROGRESS)
			"drone_jammed":
				if mine:
					say(
						"Warning: Drone jammed by enemy EW - returning to base!",
						UiTheme.COL_POWER_WARN
					)
			"unit_jammed":
				if mine:
					say("Drone jammed - signal lost!", UiTheme.COL_ALERT)
			"promoted":
				if mine:
					var rname := SimVeterancy.rank_name(int(ev.get("rank", 1)))
					say("Unit promoted to %s!" % rname, UiTheme.COL_CREDITS)


## Sets the end-of-match banner button label ("PLAY AGAIN" or "RETURN TO CAMPAIGN").
func set_return_label(label_text: String) -> void:
	_again_button.text = label_text


func _announce_trained(ev: Dictionary) -> void:
	var fac := game.local_state().faction if game.is_running() else "usa"
	var udef := Rules.get_def(str(ev.get("def", "")))
	if udef == null and game.is_running():
		var ent := game.sim.get_entity(int(ev.get("id", -1)))
		udef = ent.def if ent != null else null
	var uname := udef.name_for(fac) if udef != null else "Unit"
	var batch := maxi(int(ev.get("batch_size", 1)), 1)
	var label := "%s (x%d)" % [uname, batch] if batch > 1 else uname
	var pdef := Rules.get_def(str(ev.get("producer", "")))
	var pname := pdef.name_for(fac) if pdef != null else "Base"
	var cb := Callable()
	var loc := ""
	if ev.has("pos") and ev["pos"] is Vector2i:
		var spos: Vector2i = ev["pos"]
		var wpos := WorldSpace.to_world(spos)
		_last_ready_pos = wpos
		loc = " (%s)" % HudToasts.sector_label(spos, game.sim.map if game.is_running() else null)
		cb = func() -> void: _focus_world(wpos)
	say("%s ready at %s%s." % [label, pname, loc], UiTheme.COL_READY, cb)


func _focus_world(wpos: Vector3) -> void:
	if player_input != null and player_input.rts_camera != null:
		player_input.rts_camera.focus(wpos)


func _on_match_over(winner: int) -> void:
	var won := winner == game.local_player
	var accent := UiTheme.COL_READY if won else UiTheme.COL_ALERT
	if game.spectating:
		accent = WorldSpace.player_color(winner).lightened(0.22)
		_banner_title.text = (
			"%s WINS" % Rules.faction_name(game.sim.players[winner].faction).to_upper()
		)
		_banner_sub.text = "Match concluded."
	else:
		_banner_title.text = "VICTORY" if won else "DEFEAT"
		_banner_sub.text = (
			"Enemy command eliminated."
			if won
			else "Your base was destroyed — try again, commander."
		)
	var sb := UiTheme.make_box(Color(0.067, 0.086, 0.114, 0.96), accent, 2, 3, 2, 24, 18)
	sb.border_width_top = 4
	_banner.add_theme_stylebox_override("panel", sb)
	_banner_title.add_theme_color_override("font_color", accent.lightened(0.18))
	_banner.visible = true


func _build_banner() -> void:
	_banner.set_anchors_preset(Control.PRESET_CENTER)
	_banner.offset_left = -230.0
	_banner.offset_right = 230.0
	_banner.offset_top = -92.0
	_banner.offset_bottom = 92.0
	_banner.visible = false
	add_child(_banner)
	var rows := VBoxContainer.new()
	rows.alignment = BoxContainer.ALIGNMENT_CENTER
	rows.add_theme_constant_override("separation", 10)
	_banner.add_child(rows)
	_banner_title.add_theme_font_size_override("font_size", 34)
	_banner_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rows.add_child(_banner_title)
	_banner_sub.add_theme_font_size_override("font_size", 14)
	_banner_sub.add_theme_color_override("font_color", UiTheme.COL_TEXT_MUTED)
	_banner_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rows.add_child(_banner_sub)
	_again_button.text = "PLAY AGAIN"
	_again_button.custom_minimum_size = Vector2(210.0, 36.0)
	_again_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_again_button.focus_mode = Control.FOCUS_NONE
	_again_button.add_theme_font_size_override("font_size", 14)
	_again_button.pressed.connect(func() -> void: play_again.emit())
	rows.add_child(_again_button)
