## Regression tests for the second close-up VFX pass:
## flare salvo cooldown (>= 6 s), active salvo cap (<= 3), downward arc & <= 1 m apex,
## thin ~2 s trail dissolve, ground-hugging stretched dust/smoke, and natural scorch decals.
extends TestCase


func test_flare_salvo_cooldown_and_cap() -> void:
	check(
		SimTransport.FLARE_COOLDOWN_TICKS >= 6 * Rules.TICKS_PER_SECOND,
		"sim flare cooldown must be >= 6 s (got %d ticks)" % SimTransport.FLARE_COOLDOWN_TICKS
	)
	check(
		SimTransport.MAX_ACTIVE_FLARE_SALVOS <= 3,
		"sim active flare salvo cap must be <= 3 (got %d)" % SimTransport.MAX_ACTIVE_FLARE_SALVOS
	)

	var sim := SimHelpers.new_match(19, [false, false])
	var helis: Array[Entity] = []
	for i: int in 5:
		var h := sim.spawn_unit("transport_heli", 0, Vector2i(24 + i * 2, 24))
		helis.append(h)
	var enemy_aa := sim.spawn_unit("pantsir", 1, Vector2i(26, 28))

	# WHY: bullet damage must not trigger countermeasure flares; only missile threats do.
	sim.events.clear()
	(
		sim
		. events
		. append(
			{
				"type": "shot",
				"from": enemy_aa.id,
				"to": helis[0].id,
				"warhead": EntityDef.Warhead.BULLET,
			}
		)
	)
	sim.damage(helis[0], 5, enemy_aa)
	check_eq(_count_flare_events(sim), 0, "bullet hits do not trigger aircraft flares")

	sim.events.clear()
	(
		sim
		. events
		. append(
			{
				"type": "shot",
				"from": enemy_aa.id,
				"to": helis[0].id,
				"warhead": EntityDef.Warhead.MISSILE,
			}
		)
	)
	sim.damage(helis[0], 5, enemy_aa)
	check_eq(_count_flare_events(sim), 1, "missile threat triggers one flare salvo")

	# WHY: repeated missile hits inside the >= 6 s cooldown window must not re-fire flares.
	sim.tick += 5 * Rules.TICKS_PER_SECOND
	sim.events.clear()
	(
		sim
		. events
		. append(
			{
				"type": "shot",
				"from": enemy_aa.id,
				"to": helis[0].id,
				"warhead": EntityDef.Warhead.MISSILE,
			}
		)
	)
	sim.damage(helis[0], 5, enemy_aa)
	check_eq(_count_flare_events(sim), 0, "same aircraft stays on flare cooldown at 5 s")

	sim.tick += SimTransport.FLARE_COOLDOWN_TICKS
	sim.events.clear()
	for h: Entity in helis:
		(
			sim
			. events
			. append(
				{
					"type": "shot",
					"from": enemy_aa.id,
					"to": h.id,
					"warhead": EntityDef.Warhead.MISSILE,
				}
			)
		)
		sim.damage(h, 5, enemy_aa)
	var capped_events := _count_flare_events(sim)
	check(
		capped_events > 0 and capped_events <= 3,
		"sim caps simultaneous flare salvos to <= 3 (got %d)" % capped_events
	)

	Presentation.reset()
	var assets := VfxAssets.new()
	var vfx := CombatVfx.new()
	tree.root.add_child(vfx)
	vfx.setup(assets)
	check(FlareVfx.CLUSTER_POOL <= 3, "FlareVfx cluster pool capped at <= 3")
	check(FlareVfx.SALVO_COOLDOWN_SEC >= 6.0, "FlareVfx cooldown >= 6 s")
	check(FlareVfx.TRAIL_LIFE_SEC <= 2.0, "FlareVfx trail dissolves within <= 2 s")

	check(vfx.spawn_flares(Vector3(0.0, 3.0, 0.0), Vector3.RIGHT, 101), "first salvo spawns")
	vfx._process(1.0)
	check(
		not vfx.spawn_flares(Vector3(0.0, 3.0, 0.0), Vector3.RIGHT, 101),
		"same aircraft blocked during >= 6 s cooldown"
	)
	for i: int in range(1, 6):
		vfx.spawn_flares(Vector3(float(i) * 12.0, 3.0, 0.0), Vector3.RIGHT, 101 + i)
	check(
		vfx.active_flare_salvo_count() <= 3,
		"never more than 3 active flare salvos on screen (got %d)" % vfx.active_flare_salvo_count()
	)
	for step_i: int in 60:
		vfx._process(0.05)
	check_eq(vfx.active_flare_salvo_count(), 0, "flare salvos finish and dissolve cleanly")
	for step_i: int in 80:
		vfx._process(0.05)
	check(
		vfx.spawn_flares(Vector3(0.0, 3.0, 0.0), Vector3.RIGHT, 101),
		"aircraft can launch flares again once cooldown expires"
	)

	vfx.queue_free()
	await tree.process_frame
	Presentation.reset()


func test_flare_apex_height_and_downward_arc() -> void:
	Presentation.reset()
	var assets := VfxAssets.new()
	var vfx := CombatVfx.new()
	tree.root.add_child(vfx)
	vfx.setup(assets)

	var worst_apex := -99.0
	var lowest_y := 99.0
	for trial: int in 8:
		vfx.clear_all()
		var ok := vfx.spawn_flares(Vector3(0.0, 3.5, 0.0), Vector3(1.0, 0.0, 0.2), 200 + trial)
		check(ok, "trial %d salvo spawned" % trial)
		for step_i: int in 115:
			vfx._process(0.025)
			var cores := vfx.find_children("FlareCore", "MeshInstance3D", true, false)
			for c_node: Node in cores:
				var mi := c_node as MeshInstance3D
				if mi != null and mi.visible:
					var holder := mi.get_parent() as Node3D
					if holder != null:
						lowest_y = minf(lowest_y, holder.position.y)
		worst_apex = maxf(worst_apex, vfx.flare_max_apex_above_origin())

	check(
		worst_apex <= 1.0,
		"flare arc must rise at most 1.0 m above launch point (got %.3f m)" % worst_apex
	)
	check(
		lowest_y < -0.5,
		"flares must arc downward below launch height (lowest local y=%.2f m)" % lowest_y
	)
	check_eq(vfx.active_flare_salvo_count(), 0, "salvo & trails dissolve within ~2.9 s")

	vfx.queue_free()
	await tree.process_frame
	Presentation.reset()


func test_vfx_pass2_stretched_dust_and_natural_scorch() -> void:
	Presentation.reset()
	var assets := VfxAssets.new()
	var wash := RotorWashFx.new()
	tree.root.add_child(wash)
	wash.setup(assets)
	var wash_em := wash.find_children("*", "GPUParticles3D", true, false)
	check(not wash_em.is_empty(), "rotor wash creates dust emitters")
	var wash_mat := (wash_em[0] as GPUParticles3D).material_override as ShaderMaterial
	check(wash_mat != null, "rotor wash uses ShaderMaterial")
	if wash_mat != null:
		var aspect: Vector2 = wash_mat.get_shader_parameter("puff_aspect")
		var rot_s := float(wash_mat.get_shader_parameter("rotation_scale"))
		check(
			aspect.x > aspect.y * 2.0,
			"ground dust puffs are stretched wide (aspect=%s)" % str(aspect)
		)
		check(rot_s <= 0.30, "ground dust keeps low tilt to hug ground (rot_scale=%.2f)" % rot_s)

	var scorch_img := assets.scorch_tex.get_image()
	var min_lum := 1.0
	var max_alpha := 0.0
	for y: int in scorch_img.get_height():
		for x: int in scorch_img.get_width():
			var px := scorch_img.get_pixel(x, y)
			max_alpha = maxf(max_alpha, px.a)
			if px.a > 0.20:
				min_lum = minf(min_lum, (px.r + px.g + px.b) / 3.0)
	check(
		min_lum >= 0.16,
		"scorch center uses natural dark earth instead of pitch-black hole (min_lum=%.3f)" % min_lum
	)
	check(max_alpha <= 0.65, "scorch decal blends softly with terrain (max_alpha=%.2f)" % max_alpha)

	var wr := WreckageFx.new()
	tree.root.add_child(wr)
	wr.setup(assets)
	var decals := wr.find_children("*", "Decal", false, false)
	check(not decals.is_empty(), "WreckageFx creates scorch decals")
	if not decals.is_empty():
		var d := decals[0] as Decal
		check(d.albedo_mix <= 0.85, "scorch decal uses soft albedo_mix (%.2f)" % d.albedo_mix)

	wash.queue_free()
	wr.queue_free()
	await tree.process_frame
	Presentation.reset()


static func _count_flare_events(sim: Sim) -> int:
	var n := 0
	for ev: Dictionary in sim.events:
		if str(ev.get("type", "")) == "flares":
			n += 1
	return n
