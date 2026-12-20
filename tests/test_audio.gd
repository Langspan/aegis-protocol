## Verifies audio bus layout, credited audio files, throttling/voice caps,
## 3D attenuation, faction radio tones, adaptive music transitions and ducking.
extends TestCase


func test_audio_bus_layout_hierarchy_effects_and_debug_sliders() -> void:
	for bus_name: StringName in AudioCatalog.REQUIRED_BUSES:
		var idx := AudioServer.get_bus_index(bus_name)
		check(idx != -1, "bus '%s' should exist in default_bus_layout.tres" % str(bus_name))

	var expected_sends: Dictionary[StringName, StringName] = {
		AudioCatalog.BUS_MUSIC: AudioCatalog.BUS_MASTER,
		AudioCatalog.BUS_MUSIC_DUCK: AudioCatalog.BUS_MUSIC,
		AudioCatalog.BUS_SFX: AudioCatalog.BUS_MASTER,
		AudioCatalog.BUS_WEAPONS: AudioCatalog.BUS_SFX,
		AudioCatalog.BUS_EXPLOSIONS: AudioCatalog.BUS_SFX,
		AudioCatalog.BUS_AMBIENCE: AudioCatalog.BUS_SFX,
		AudioCatalog.BUS_UI: AudioCatalog.BUS_SFX,
		AudioCatalog.BUS_RADIO: AudioCatalog.BUS_MASTER,
	}
	for bus_name: StringName in expected_sends:
		var idx := AudioServer.get_bus_index(bus_name)
		if idx != -1:
			check(
				AudioServer.get_bus_send(idx) == expected_sends[bus_name],
				(
					"bus '%s' should send to '%s', got '%s'"
					% [str(bus_name), str(expected_sends[bus_name]), AudioServer.get_bus_send(idx)]
				)
			)

	var master_idx := AudioServer.get_bus_index(AudioCatalog.BUS_MASTER)
	var has_limiter := false
	for i: int in AudioServer.get_bus_effect_count(master_idx):
		if AudioServer.get_bus_effect(master_idx, i) is AudioEffectHardLimiter:
			has_limiter = true
	check(has_limiter, "Master bus should include an AudioEffectHardLimiter")

	var radio_idx := AudioServer.get_bus_index(AudioCatalog.BUS_RADIO)
	var has_bandpass := false
	for i: int in AudioServer.get_bus_effect_count(radio_idx):
		if AudioServer.get_bus_effect(radio_idx, i) is AudioEffectBandPassFilter:
			has_bandpass = true
	check(has_bandpass, "Radio bus should include an AudioEffectBandPassFilter")

	var saved_db: Dictionary[StringName, float] = {}
	var saved_mute: Dictionary[StringName, bool] = {}
	for bus_name: StringName in AudioCatalog.SLIDER_BUSES:
		var idx := AudioServer.get_bus_index(bus_name)
		saved_db[bus_name] = AudioServer.get_bus_volume_db(idx)
		saved_mute[bus_name] = AudioServer.is_bus_mute(idx)

	var game := Game.new()
	var menu := DebugMenu.new()
	tree.root.add_child(game)
	tree.root.add_child(menu)
	menu.setup(game)
	await tree.process_frame
	for bus_name: StringName in AudioCatalog.SLIDER_BUSES:
		var slider := menu.audio_slider(bus_name)
		check(slider != null, "DebugMenu should provide dB slider for bus '%s'" % str(bus_name))
		if slider != null:
			slider.value = -12.0
			check(
				absf(AudioCatalog.get_bus_db(bus_name) - (-12.0)) < 0.2,
				"slider should update '%s' bus to -12 dB" % str(bus_name)
			)
			slider.value = AudioCatalog.MIN_SLIDER_DB
			var idx := AudioServer.get_bus_index(bus_name)
			check(AudioServer.is_bus_mute(idx), "slider at min should mute '%s'" % str(bus_name))

	menu.queue_free()
	game.queue_free()
	await tree.process_frame
	for bus_name: StringName in AudioCatalog.SLIDER_BUSES:
		var idx := AudioServer.get_bus_index(bus_name)
		AudioServer.set_bus_mute(idx, saved_mute[bus_name])
		AudioServer.set_bus_volume_db(idx, saved_db[bus_name])


func test_every_audio_file_exists_loads_and_is_credited() -> void:
	var credits := FileAccess.get_file_as_string("res://assets/CREDITS.txt")
	check(not credits.is_empty(), "assets/CREDITS.txt should exist and be non-empty")
	var manifest := ModelLibrary.manifest()
	var manifest_sounds: Dictionary = manifest.get("sounds", {})

	for key: String in AudioCatalog.SOUNDS:
		var path: String = AudioCatalog.SOUNDS[key]
		check(ResourceLoader.exists(path), "audio '%s' missing at %s" % [key, path])
		check(
			str(manifest_sounds.get(key, "")) == path,
			"manifest.json sounds['%s'] should match AudioCatalog" % key
		)
		var stream := load(path) as AudioStream
		check(stream != null, "audio '%s' should load as AudioStream (%s)" % [key, path])
		var rel_path := path.trim_prefix("res://")
		check(
			credits.contains(rel_path), "audio file %s must be credited in CREDITS.txt" % rel_path
		)
		if key.begins_with("music_") or key.begins_with("ambience_"):
			var ogg := stream as AudioStreamOggVorbis
			check(ogg != null and ogg.loop, "looping track '%s' should have loop=true" % key)

	var dir := DirAccess.open("res://assets/sounds")
	check(dir != null, "res://assets/sounds directory should exist")
	if dir != null:
		for fname: String in dir.get_files():
			if fname.ends_with(".ogg") or fname.ends_with(".wav"):
				var rel := "assets/sounds/%s" % fname
				check(credits.contains(rel), "sound file %s on disk must be in CREDITS.txt" % rel)
	ModelLibrary.clear_cache()


func test_audio_throttling_cooldowns_voice_cap_and_3d_attenuation() -> void:
	var mgr := AudioManager.new()
	tree.root.add_child(mgr)
	await tree.process_frame
	mgr.reset_match("desert")
	mgr.set_camera_focus_for_test(Vector3.ZERO)

	var pool_3d := mgr.players_3d()
	check(pool_3d.size() == AudioManager.VOICES_3D, "should allocate 3D SFX pool")
	for p: AudioStreamPlayer3D in pool_3d:
		check(
			p.attenuation_model == AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE,
			"3D player should use inverse-distance attenuation"
		)
		check(
			p.unit_size >= 12.0 and p.max_distance >= 100.0,
			"3D attenuation should be tuned for the 4-80 m camera"
		)

	var far_ok := mgr.play_sfx_3d("shot", Vector3(200.0, 0.0, 0.0))
	check(not far_ok, "sounds beyond MAX_AUDIBLE_DIST should be culled")

	var start_us := Time.get_ticks_usec()
	var accepted := 0
	for i: int in 200:
		var key := "shot_rifle" if i % 2 == 0 else "shot"
		if mgr.play_sfx_3d(key, Vector3(float(i % 10), 0.0, 4.0)):
			accepted += 1
	mgr.step(0.016)
	var elapsed_ms := float(Time.get_ticks_usec() - start_us) / 1000.0
	check(
		accepted > 0 and accepted <= int(AudioManager.COMBAT_BURST_CAP),
		(
			"200-unit burst should be throttled to <= %d (got %d)"
			% [int(AudioManager.COMBAT_BURST_CAP), accepted]
		)
	)
	check(
		mgr.active_voice_count() <= AudioManager.MAX_ACTIVE_VOICES,
		(
			"active voices %d should never exceed cap %d"
			% [mgr.active_voice_count(), AudioManager.MAX_ACTIVE_VOICES]
		)
	)
	check(elapsed_ms < 5.0, "200-shot burst handling should be fast (got %.3f ms)" % elapsed_ms)

	# WHY: verify rapid spam-clicking on radio acknowledgements does not stack.
	var radio_hits := 0
	for i: int in 20:
		if mgr.play_radio_ack("usa", "select"):
			radio_hits += 1
	check(radio_hits == 1, "spam-clicking radio ack should throttle to 1 (got %d)" % radio_hits)
	mgr.step(0.40)
	check(mgr.play_radio_ack("russia", "attack"), "radio ack should fire again after cooldown")
	check(
		AudioCatalog.radio_ack_key("usa", "move") != AudioCatalog.radio_ack_key("russia", "move"),
		"US and Russia should use distinct faction radio tone patterns"
	)

	mgr.queue_free()
	await tree.process_frame


func test_adaptive_music_ducking_and_biome_battle_ambience() -> void:
	var mgr := AudioManager.new()
	tree.root.add_child(mgr)
	await tree.process_frame
	mgr.set_camera_focus_for_test(Vector3.ZERO)

	check(mgr.music_state() == AudioAtmosphere.MusicState.MENU, "should start in MENU music state")
	check(mgr.active_music_key() == "music_menu", "menu state should select music_menu")

	mgr.reset_match("temperate")
	for i: int in 20:
		mgr.step(0.15)
	check(mgr.music_state() == AudioAtmosphere.MusicState.CALM, "match start should use CALM music")
	check(mgr.active_music_key() == "music_calm", "calm state should select music_calm")
	var temp_amb := mgr.ambience_gains_db()
	check(
		temp_amb["birds"] > -28.0 and temp_amb["wind"] > -25.0,
		"temperate biome should play wind and birds ambience (got %s)" % str(temp_amb)
	)
	var quiet_arty: float = temp_amb["artillery"]

	mgr.set_biome("desert")
	for i: int in 25:
		mgr.step(0.15)
	var desert_amb := mgr.ambience_gains_db()
	check(
		desert_amb["birds"] < -42.0 and desert_amb["wind"] > -25.0,
		"desert biome should keep wind and silence temperate birds (got %s)" % str(desert_amb)
	)

	for i: int in 24:
		mgr.report_combat_event(Vector3(6.0, 0.0, 6.0), 1.5, false)
		mgr.step(0.10)
	check(
		mgr.music_state() == AudioAtmosphere.MusicState.COMBAT,
		(
			"nearby combat intensity should switch music to COMBAT (intensity=%.2f)"
			% mgr.combat_intensity()
		)
	)
	check(mgr.active_music_key() == "music_combat", "combat state should select music_combat")
	var battle_amb := mgr.ambience_gains_db()
	check(
		battle_amb["artillery"] > quiet_arty + 10.0 and battle_amb["small_arms"] > -30.0,
		(
			"distant artillery and small-arms beds should scale up during fights (got %s)"
			% str(battle_amb)
		)
	)

	for i: int in 120:
		mgr.step(0.15)
	check(
		mgr.music_state() == AudioAtmosphere.MusicState.CALM,
		(
			"music should smoothly return to CALM after combat subsides (intensity=%.2f)"
			% mgr.combat_intensity()
		)
	)

	var music_bus_idx := AudioServer.get_bus_index(AudioCatalog.BUS_MUSIC)
	var music_vol_before := AudioServer.get_bus_volume_db(music_bus_idx)
	mgr.report_combat_event(Vector3(4.0, 0.0, 4.0), 1.0, true)
	for i: int in 4:
		mgr.step(0.05)
	check(
		mgr.music_state() == AudioAtmosphere.MusicState.COMBAT,
		"base under attack should immediately escalate music to COMBAT"
	)
	check(
		mgr.current_duck_db() <= -4.5 and mgr.current_duck_db() >= -6.5,
		"radio warning should duck MusicDuck by ~6 dB (got %.2f dB)" % mgr.current_duck_db()
	)
	check(
		absf(AudioServer.get_bus_volume_db(music_bus_idx) - music_vol_before) < 0.01,
		"ducking should never overwrite the player's Music bus slider"
	)

	for i: int in 30:
		mgr.step(0.10)
	check(
		mgr.current_duck_db() > -0.5,
		"music ducking should recover smoothly to 0 dB (got %.2f dB)" % mgr.current_duck_db()
	)

	var exp_ok := mgr.play_sfx_3d("explosion", Vector3(4.0, 0.0, 4.0))
	check(exp_ok, "explosion should trigger")
	for i: int in 4:
		mgr.step(0.05)
	check(
		mgr.current_duck_db() <= -4.5,
		"explosion should duck music by ~6 dB (got %.2f dB)" % mgr.current_duck_db()
	)

	mgr.set_menu_mode(true)
	check(mgr.music_state() == AudioAtmosphere.MusicState.MENU, "returning to menu should use MENU")

	mgr.queue_free()
	await tree.process_frame
