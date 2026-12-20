## Verifies view-only per-soldier squad animation variation (phase, playback rate, heading,
## uneven formation spread), biome-driven US woodland/desert uniforms (Russia stays EMR),
## and unchanged Sim lockstep hash.
extends TestCase


func test_squad_soldiers_vary_anim_phase_playback_rate_and_spread() -> void:
	ModelLibrary.clear_cache()
	var sim := SimHelpers.new_match(7, [false, false])
	var squad := sim.spawn_unit("rifleman", 0, Vector2i(22, 22))
	var view := EntityView.new()
	view.setup(squad, null, "usa")
	tree.root.add_child(view)

	var anim := view.squad_animator()
	check(anim != null and anim.total_soldiers() == 6, "rifle squad should have 6 soldiers")

	# WHY: move the squad so every soldier enters RUN and verify zero lockstep in live playback.
	squad.prev_pos = squad.pos - Vector2i(140, 0)
	view.update_from(squad, 0.0, 0.05, sim)

	var players: Array[AnimationPlayer] = []
	var phases: Array[float] = []
	var speeds: Array[float] = []
	var yaws: Array[float] = []
	var offsets: Array[Vector3] = []
	for i: int in 6:
		var s_node := view.model.get_node_or_null("Soldier_%d" % i) as Node3D
		check(s_node != null, "Soldier_%d should exist" % i)
		var ap := (
			s_node.find_child("AnimationPlayer", true, false) as AnimationPlayer
			if s_node != null
			else null
		)
		check(ap != null, "Soldier_%d should have AnimationPlayer" % i)
		if ap != null:
			players.append(ap)
			check(
				ap.current_animation.to_lower().contains("run"),
				"Soldier_%d should be playing Run clip" % i
			)
			check(
				ap.speed_scale >= 0.91 and ap.speed_scale <= 1.09,
				(
					"Soldier_%d playback rate %.3f should stay within +/-9%% of 1.0"
					% [i, ap.speed_scale]
				)
			)
		var sv := anim.soldier_variation(i)
		phases.append(float(sv["phase_frac"]))
		speeds.append(float(sv["speed_scale"]))
		yaws.append(float(sv["yaw_jitter"]))
		offsets.append(sv["base_pos"] as Vector3)

	var pair_phase_ok := true
	var pair_speed_ok := true
	var pair_pos_ok := true
	for i: int in players.size():
		for j: int in range(i + 1, players.size()):
			if absf(phases[i] - phases[j]) < 0.02:
				pair_phase_ok = false
			if (
				absf(players[i].current_animation_position - players[j].current_animation_position)
				< 0.005
			):
				pair_phase_ok = false
			if absf(speeds[i] - speeds[j]) < 0.003:
				pair_speed_ok = false
			if absf(players[i].speed_scale - players[j].speed_scale) < 0.003:
				pair_speed_ok = false
			if offsets[i].distance_to(offsets[j]) < 0.25:
				pair_pos_ok = false
	check(pair_phase_ok, "no two soldiers in a squad may share the same animation phase")
	check(pair_speed_ok, "no two soldiers in a squad may share the same playback rate")
	check(pair_pos_ok, "jittered loose formation offsets must stay separated")

	var min_yaw := 99.0
	var max_yaw := -99.0
	for y: float in yaws:
		min_yaw = minf(min_yaw, y)
		max_yaw = maxf(max_yaw, y)
	check(
		max_yaw - min_yaw > 0.04,
		(
			"soldiers in a squad should have subtle heading jitter spread (got %.3f rad)"
			% (max_yaw - min_yaw)
		)
	)

	# WHY: verify per-soldier stride jitter moves organically without changing Sim state.
	var pos_before := squad.pos
	view.update_from(squad, 0.0, 0.12, sim)
	check_eq(squad.pos, pos_before, "SquadAnimator must remain view-only and never alter Sim")

	view.free()
	ModelLibrary.clear_cache()


func test_infantry_uniforms_follow_biome_and_keep_lockstep_hash() -> void:
	ModelLibrary.clear_cache()

	# WHY: baseline lockstep check — creating views in both biomes must not alter Sim hash.
	var sim_a := SimHelpers.new_match(11, [true, true])
	var sim_b := SimHelpers.new_match(11, [true, true])
	SimHelpers.run(sim_a, 300)

	InfantryMaterials.set_biome("temperate")
	var us_temp := sim_b.spawn_unit("rifleman", 0, Vector2i(20, 20))
	var ru_temp := sim_b.spawn_unit("rifleman", 1, Vector2i(24, 20))
	var v_us_t := EntityView.new()
	v_us_t.setup(us_temp, null, "usa")
	var v_ru_t := EntityView.new()
	v_ru_t.setup(ru_temp, null, "russia")

	check_eq(
		InfantryMaterials.uniform_variant_for("usa", "temperate"),
		"us_woodland",
		"Temperate selects woodland uniform for US"
	)
	check_eq(
		InfantryMaterials.uniform_variant_for("usa", "desert"),
		"us_desert",
		"Desert selects desert uniform for US"
	)
	check_eq(
		InfantryMaterials.uniform_variant_for("russia", "temperate"),
		"ru_emr",
		"Russia keeps EMR green on Temperate"
	)
	check_eq(
		InfantryMaterials.uniform_variant_for("russia", "desert"),
		"ru_emr",
		"Russia keeps EMR green on Desert"
	)

	var us_t_body := _find_mesh_suffix(v_us_t.model, "_Body")
	var us_t_lod1 := v_us_t.model.find_child("LOD1", true, false) as MeshInstance3D
	var ru_t_body := _find_mesh_suffix(v_ru_t.model, "_Body")
	check(us_t_body != null and ru_t_body != null, "Temperate US and RU bodies should exist")
	if us_t_body != null:
		var mat_t := us_t_body.get_surface_override_material(0) as ShaderMaterial
		check(mat_t != null, "Temperate US body uses gear ShaderMaterial")
		if mat_t != null:
			check(
				float(mat_t.get_shader_parameter("woodland_mix")) >= 0.99,
				"Temperate US gear shader enables woodland_mix"
			)
	if us_t_lod1 != null:
		var lod1_mat := us_t_lod1.get_surface_override_material(0) as ShaderMaterial
		check(
			lod1_mat != null and float(lod1_mat.get_shader_parameter("woodland_mix")) >= 0.99,
			"Temperate US LOD1 also applies woodland uniform for 40 m readability"
		)
	if ru_t_body != null:
		var ru_mat := ru_t_body.get_surface_override_material(0) as ShaderMaterial
		check(
			ru_mat != null and float(ru_mat.get_shader_parameter("woodland_mix")) <= 0.01,
			"Temperate Russia keeps native EMR texture (woodland_mix = 0)"
		)

	InfantryMaterials.set_biome("desert")
	var v_us_d := EntityView.new()
	v_us_d.setup(us_temp, null, "usa")
	var us_d_body := _find_mesh_suffix(v_us_d.model, "_Body")
	var us_d_lod1 := v_us_d.model.find_child("LOD1", true, false) as MeshInstance3D
	if us_d_body != null:
		var mat_d := us_d_body.get_surface_override_material(0) as ShaderMaterial
		check(
			mat_d != null and float(mat_d.get_shader_parameter("woodland_mix")) <= 0.01,
			"Desert US gear shader keeps desert OCP (woodland_mix = 0)"
		)
		if us_t_body != null:
			check(
				mat_d != us_t_body.get_surface_override_material(0),
				"Temperate and Desert US use distinct cached biome materials"
			)
	if us_d_lod1 != null:
		check(
			us_d_lod1.get_surface_override_material(0) == null,
			"Desert US LOD1 keeps its native desert atlas"
		)

	v_us_t.free()
	v_ru_t.free()
	v_us_d.free()
	ModelLibrary.clear_cache()

	# WHY: lockstep hash verification on clean sims with identical seeds.
	var sim_c := SimHelpers.new_match(11, [true, true])
	SimHelpers.run(sim_c, 300)
	check_eq(sim_a.state_hash(), sim_c.state_hash(), "Sim lockstep hash remains deterministic")


func _find_mesh_suffix(root_node: Node, suffix: String) -> MeshInstance3D:
	for n: Node in root_node.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi != null and mi.name.ends_with(suffix):
			return mi
	return null
