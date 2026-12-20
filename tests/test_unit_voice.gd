## Verifies unit selection & order confirmation voice audio: faction/class routing,
## shuffle-bag non-repetition, group representative choice, throttles, shift-queue
## suppression, F1/StartMenu toggle & bus slider, asset validation, credits and lockstep.
extends TestCase


func test_unit_voice_selection_orders_classes_and_factions() -> void:
	UnitVoice.set_enabled(true)
	var sim := Sim.new()
	sim.setup(11, ["usa", "russia"], [false, true])
	var mgr := AudioManager.new()
	tree.root.add_child(mgr)
	await tree.process_frame
	mgr.reset_match("desert")
	var uv := mgr.unit_voice

	var us_rifle := sim.spawn_unit("rifleman", 0, Vector2i(14, 14))
	var us_tank := sim.spawn_unit("abrams", 0, Vector2i(16, 14))
	var us_heli := sim.spawn_unit("attack_heli", 0, Vector2i(18, 14))
	var us_bldg := sim.spawn_building("barracks", 0, Vector2i(12, 12))
	var ru_rifle := sim.spawn_unit("rifleman", 1, Vector2i(30, 30))
	var ru_tank := sim.spawn_unit("t90m", 1, Vector2i(32, 30))
	var ru_heli := sim.spawn_unit("attack_heli", 1, Vector2i(34, 30))
	var ru_bldg := sim.spawn_building("barracks", 1, Vector2i(36, 30))

	check(uv.play_selection(sim, 0, [us_rifle.id], "usa"), "US rifle select should play")
	var e1 := uv.last_played()
	check_eq(str(e1["faction"]), "usa", "US rifle uses usa faction")
	check_eq(str(e1["unit_class"]), "infantry", "US rifle uses infantry class")
	check_eq(str(e1["kind"]), "select", "US rifle select uses select kind")

	check(uv.play_order(sim, 0, [us_rifle.id], "usa", "move"), "US rifle move should play")
	var e2 := uv.last_played()
	check_eq(str(e2["unit_class"]), "infantry", "US rifle move uses infantry class")
	check_eq(str(e2["kind"]), "move", "US rifle move uses move kind")
	check(str(e2["path"]) != str(e1["path"]), "move line must differ from select line")

	mgr.step(0.8)
	check(uv.play_order(sim, 0, [us_rifle.id], "usa", "attack"), "US rifle attack should play")
	check_eq(str(uv.last_played()["kind"]), "attack", "attack order uses attack kind")

	mgr.step(0.8)
	check(uv.play_order(sim, 0, [us_rifle.id], "usa", "order"), "US rifle stop/order should play")
	check_eq(str(uv.last_played()["kind"]), "order", "stop/deploy uses order kind")

	check(uv.play_selection(sim, 0, [us_tank.id], "usa"), "US tank select should play")
	check_eq(str(uv.last_played()["unit_class"]), "vehicle", "Abrams uses vehicle class")

	check(uv.play_selection(sim, 0, [us_heli.id], "usa"), "US helicopter select should play")
	check_eq(str(uv.last_played()["unit_class"]), "air", "Apache uses air class")

	check(uv.play_selection(sim, 0, [us_bldg.id], "usa"), "US building select should play")
	check_eq(str(uv.last_played()["unit_class"]), "building", "Barracks uses building class")
	check_eq(str(uv.last_played()["kind"]), "select", "building select uses select kind")

	mgr.step(0.8)
	check(uv.play_production_order("usa"), "production queued should play building order")
	check_eq(str(uv.last_played()["unit_class"]), "building", "production uses building class")
	check_eq(str(uv.last_played()["kind"]), "order", "production uses order kind")

	check(
		not uv.play_selection(sim, 0, [ru_rifle.id], "usa"),
		"selecting enemy units must never speak"
	)

	check(uv.play_selection(sim, 1, [ru_rifle.id], "russia"), "Russia infantry select plays")
	check_eq(str(uv.last_played()["faction"]), "russia", "Russia infantry uses russia faction")
	check(uv.play_selection(sim, 1, [ru_tank.id], "russia"), "Russia vehicle select plays")
	check_eq(str(uv.last_played()["unit_class"]), "vehicle", "T-90M uses vehicle class")
	check(uv.play_selection(sim, 1, [ru_heli.id], "russia"), "Russia air select plays")
	check_eq(str(uv.last_played()["unit_class"]), "air", "Ka-52 uses air class")
	check(uv.play_selection(sim, 1, [ru_bldg.id], "russia"), "Russia building select plays")
	check_eq(str(uv.last_played()["unit_class"]), "building", "Russia barracks uses building")

	var sim_ir := Sim.new()
	sim_ir.setup(12, ["iran", "usa"], [false, true])
	var ir_inf := sim_ir.spawn_unit("irgc_infantry", 0, Vector2i(14, 14))
	var ir_tank := sim_ir.spawn_unit("zulfiqar", 0, Vector2i(16, 14))
	var ir_drone := sim_ir.spawn_unit("shahed136", 0, Vector2i(18, 14))
	var ir_bldg := sim_ir.spawn_building("barracks", 0, Vector2i(12, 12))
	check(uv.play_selection(sim_ir, 0, [ir_inf.id], "iran"), "Iran infantry select plays")
	check_eq(str(uv.last_played()["faction"]), "iran", "Iran infantry uses iran faction")
	check(uv.play_selection(sim_ir, 0, [ir_tank.id], "iran"), "Iran vehicle select plays")
	check_eq(str(uv.last_played()["unit_class"]), "vehicle", "Zulfiqar uses vehicle class")
	check(uv.play_selection(sim_ir, 0, [ir_drone.id], "iran"), "Iran drone select plays")
	check_eq(str(uv.last_played()["unit_class"]), "air", "Shahed-136 uses air class")
	check(uv.play_selection(sim_ir, 0, [ir_bldg.id], "iran"), "Iran building select plays")
	check_eq(str(uv.last_played()["unit_class"]), "building", "Iran barracks uses building")

	check_eq(UnitVoice.faction_for("poland"), "usa", "Poland variant inherits US voice")
	check_eq(UnitVoice.faction_for("china"), "russia", "China variant inherits Russia voice")

	mgr.queue_free()
	await tree.process_frame


func test_unit_voice_variation_shuffle_bag_and_group_representative() -> void:
	UnitVoice.set_enabled(true)
	var mgr := AudioManager.new()
	tree.root.add_child(mgr)
	await tree.process_frame
	mgr.reset_match("desert")
	var uv := mgr.unit_voice
	uv.setup(true, 4242)

	for kind: String in ["select", "move", "attack", "order"]:
		var seen: Dictionary[String, bool] = {}
		var prev := ""
		for i: int in 20:
			var path := uv.play_direct("usa", "infantry", kind)
			check(not path.is_empty(), "play_direct should return a path for %s" % kind)
			check(
				path != prev,
				(
					"20 consecutive %s calls must never repeat back-to-back (%s at #%d)"
					% [kind, path, i]
				)
			)
			prev = path
			seen[path] = true
		check(
			seen.size() >= 5,
			"20 consecutive %s calls must use >= 5 distinct lines (got %d)" % [kind, seen.size()]
		)

	var sim := Sim.new()
	sim.setup(13, ["usa", "russia"], [false, true])
	var group: Array[int] = []
	for i: int in 12:
		group.append(sim.spawn_unit("abrams", 0, Vector2i(14 + (i % 4), 14 + Fx.div(i, 4))).id)
	for i: int in 5:
		group.append(sim.spawn_unit("rifleman", 0, Vector2i(20 + i, 14)).id)
	for i: int in 3:
		group.append(sim.spawn_unit("attack_heli", 0, Vector2i(20 + i, 18)).id)

	uv.clear_history()
	var group_ok := uv.play_selection(sim, 0, group, "usa")
	check(group_ok, "mixed group of 20 units should play a selection line")
	check_eq(uv.play_history().size(), 1, "group of 20 units must play exactly ONE voice line")
	check_eq(
		str(uv.last_played()["unit_class"]),
		"vehicle",
		"12 tanks + 5 infantry + 3 helis should pick representative class 'vehicle'"
	)

	var unit_bus_idx := AudioServer.get_bus_index(AudioCatalog.BUS_UNIT_VOICE)
	var bus_vol_before := AudioServer.get_bus_volume_db(unit_bus_idx)
	mgr.set_camera_focus_for_test(Vector3.ZERO)
	check(mgr.play_sfx_3d("explosion", Vector3(4.0, 0.0, 4.0)), "explosion triggers ducking")
	for i: int in 4:
		mgr.step(0.05)
	check(
		uv.current_explosion_duck_db() <= -5.0,
		"unit voices must duck under big explosions (got %.2f dB)" % uv.current_explosion_duck_db()
	)
	check(
		absf(AudioServer.get_bus_volume_db(unit_bus_idx) - bus_vol_before) < 0.01,
		"explosion ducking must not overwrite the UnitVoice bus slider"
	)

	mgr.queue_free()
	await tree.process_frame


func test_unit_voice_throttles_micro_orders_and_shift_queue() -> void:
	UnitVoice.set_enabled(true)
	var sim := Sim.new()
	sim.setup(14, ["usa", "russia"], [false, true])
	var u1 := sim.spawn_unit("rifleman", 0, Vector2i(14, 14))
	var u2 := sim.spawn_unit("abrams", 0, Vector2i(18, 14))

	var mgr := AudioManager.new()
	tree.root.add_child(mgr)
	await tree.process_frame
	mgr.reset_match("desert")
	var uv := mgr.unit_voice

	check(uv.play_selection(sim, 0, [u1.id], "usa"), "first select should speak")
	mgr.step(0.3)
	check(
		not uv.play_selection(sim, 0, [u1.id], "usa"),
		"re-clicking exact same selection within 1 s must be suppressed"
	)
	check(
		uv.play_selection(sim, 0, [u2.id], "usa"),
		"selecting a different unit is a real selection change and speaks"
	)
	mgr.step(1.1)
	check(
		uv.play_selection(sim, 0, [u2.id], "usa"),
		"re-clicking same selection after >= 1 s speaks again"
	)

	uv.clear_history()
	var rapid_hits := 0
	for i: int in 6:
		if uv.play_order(sim, 0, [u1.id], "usa", "move", false):
			rapid_hits += 1
		mgr.step(0.1)
	check_eq(rapid_hits, 1, "rapid repeated orders within 0.7 s must play only 1 line")
	mgr.step(0.8)
	check(
		uv.play_order(sim, 0, [u1.id], "usa", "move", false),
		"deliberate order after 0.7 s cooldown should speak again"
	)

	mgr.step(1.5)
	uv.clear_history()
	var shift_hits := 0
	for i: int in 6:
		if uv.play_order(sim, 0, [u1.id], "usa", "move", true):
			shift_hits += 1
		mgr.step(0.85)
	check_eq(shift_hits, 1, "shift-queue waypoint spam must play at most 1 line")

	mgr.step(1.5)
	var prod_hits := 0
	for i: int in 5:
		if uv.play_production_order("usa"):
			prod_hits += 1
		mgr.step(0.1)
	check_eq(prod_hits, 1, "spam-queuing production within 0.7 s must play only 1 line")

	mgr.queue_free()
	await tree.process_frame


func test_unit_voice_toggle_and_mixer_bus_controls() -> void:
	var bus_idx := AudioServer.get_bus_index(AudioCatalog.BUS_UNIT_VOICE)
	check(bus_idx != -1, "UnitVoice bus must exist in default_bus_layout.tres")
	check_eq(
		AudioServer.get_bus_send(bus_idx),
		AudioCatalog.BUS_RADIO,
		"UnitVoice bus must route through Radio bus"
	)

	var saved_db := AudioServer.get_bus_volume_db(bus_idx)
	var saved_mute := AudioServer.is_bus_mute(bus_idx)
	var saved_enabled := UnitVoice.is_enabled()

	var game := Game.new()
	var debug_menu := DebugMenu.new()
	var start_menu := StartMenu.new()
	var mgr := AudioManager.new()
	tree.root.add_child(game)
	tree.root.add_child(debug_menu)
	tree.root.add_child(start_menu)
	tree.root.add_child(mgr)
	debug_menu.setup(game)
	await tree.process_frame

	var slider := debug_menu.audio_slider(AudioCatalog.BUS_UNIT_VOICE)
	check(slider != null, "DebugMenu must provide 'Unit voices' volume slider")
	if slider != null:
		slider.value = -9.0
		check(
			absf(AudioCatalog.get_bus_db(AudioCatalog.BUS_UNIT_VOICE) - (-9.0)) < 0.2,
			"Unit voices slider must update UnitVoice bus to -9 dB"
		)
		slider.value = AudioCatalog.MIN_SLIDER_DB
		check(AudioServer.is_bus_mute(bus_idx), "Unit voices slider at min must mute bus")
		slider.value = 0.0

	var f1_toggle := debug_menu.unit_voices_toggle()
	var menu_toggle := start_menu.unit_voices_toggle()
	check(f1_toggle != null and menu_toggle != null, "both F1 and StartMenu toggles must exist")

	var sim := Sim.new()
	sim.setup(15, ["usa", "russia"], [false, true])
	var u := sim.spawn_unit("rifleman", 0, Vector2i(14, 14))

	f1_toggle.button_pressed = false
	check(not UnitVoice.is_enabled(), "F1 toggle OFF disables UnitVoice")
	check(
		not mgr.unit_voice.play_selection(sim, 0, [u.id], "usa"),
		"disabled toggle must mute selection voices"
	)
	check(
		not mgr.unit_voice.play_order(sim, 0, [u.id], "usa", "move"),
		"disabled toggle must mute order voices"
	)
	check(
		not mgr.unit_voice.play_production_order("usa"),
		"disabled toggle must mute production voices"
	)

	start_menu.refresh_campaign_buttons()
	check(not menu_toggle.button_pressed, "StartMenu toggle syncs OFF when returning to menu")
	menu_toggle.button_pressed = true
	check(UnitVoice.is_enabled(), "StartMenu toggle ON re-enables UnitVoice")
	check(
		mgr.unit_voice.play_order(sim, 0, [u.id], "usa", "move"),
		"re-enabling toggle allows voices to play again"
	)

	mgr.queue_free()
	start_menu.queue_free()
	debug_menu.queue_free()
	game.queue_free()
	await tree.process_frame
	AudioServer.set_bus_mute(bus_idx, saved_mute)
	AudioServer.set_bus_volume_db(bus_idx, saved_db)
	UnitVoice.set_enabled(saved_enabled)


func test_unit_voice_assets_exist_under_1_5s_credited_and_lockstep_unchanged() -> void:
	UnitVoice.set_enabled(true)
	var credits := FileAccess.get_file_as_string("res://assets/CREDITS.txt")
	check(not credits.is_empty(), "CREDITS.txt must exist")

	var catalog := UnitVoice.load_catalog()
	var factions_map: Dictionary = catalog.get("factions", {})
	check(not factions_map.is_empty(), "unit_voice.json must define factions")

	var checked_count := 0
	for faction: String in ["usa", "russia", "iran"]:
		check(factions_map.has(faction), "unit_voice.json must include faction '%s'" % faction)
		var classes_map: Dictionary = factions_map.get(faction, {})
		for cls: String in ["infantry", "vehicle", "air", "building"]:
			check(classes_map.has(cls), "%s must include class '%s'" % [faction, cls])
			var kinds_map: Dictionary = classes_map.get(cls, {})
			var req_kinds: Array[String] = ["select", "order"]
			if cls != "building":
				req_kinds = ["select", "move", "attack", "order"]
			for kind: String in req_kinds:
				var list: Array = kinds_map.get(kind, [])
				check(
					list.size() >= 5,
					"%s/%s/%s must have >= 5 lines (got %d)" % [faction, cls, kind, list.size()]
				)
				for raw_path: Variant in list:
					var path := str(raw_path)
					check(ResourceLoader.exists(path), "missing voice asset: %s" % path)
					var stream := load(path) as AudioStream
					check(stream != null, "failed to load AudioStream: %s" % path)
					if stream != null:
						var dur := stream.get_length()
						check(
							dur > 0.10 and dur < 1.50,
							"%s duration must be 0.10..1.50 s (got %.3f s)" % [path, dur]
						)
					var rel := path.trim_prefix("res://")
					check(
						credits.contains(rel),
						"voice file %s must be credited in assets/CREDITS.txt" % rel
					)
					checked_count += 1
	check(checked_count >= 200, "expected full voice matrix (>= 200 clips, got %d)" % checked_count)

	# WHY: prove UnitVoice playback never mutates Sim state or alters the lockstep hash.
	var sim_a := SimHelpers.new_match(11, [true, true])
	var sim_b := SimHelpers.new_match(11, [true, true])
	var uv := UnitVoice.new()
	tree.root.add_child(uv)
	uv.setup(true, 99)
	for tick_i: int in 1500:
		sim_a.step()
		sim_b.step()
		if tick_i % 45 == 0:
			var own_units := sim_b.units_of(0)
			if not own_units.is_empty():
				var ids: Array[int] = [own_units[0].id]
				uv.step(1.2)
				uv.play_selection(sim_b, 0, ids, "usa")
				uv.play_order(sim_b, 0, ids, "usa", "move")
	check_eq(
		sim_a.state_hash(),
		sim_b.state_hash(),
		"UnitVoice must never change the deterministic Sim lockstep hash"
	)
	check_eq(
		sim_a.state_hash(),
		3378458622,
		"baseline golden lockstep hash (seed 11, 1500 ticks) must remain unchanged"
	)
	uv.queue_free()
	await tree.process_frame
