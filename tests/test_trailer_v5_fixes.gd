## Regression tests for live-game fixes uncovered by trailer v4 review:
## 1) Spark, hot-fragment, and burst-tracer throttling under heavy combat load.
## 2) Clamped ember/spark height & velocity with real gravity and ground fade (no sky-hanging dots).
## 3) Sculpted 3D B-2 Spirit flying-wing airframe & RAM PBR materials (no flat dark slab).
extends TestCase


func _make_effects() -> Effects:
	var fx := Effects.new()
	fx.setup(VfxAssets.new())
	tree.root.add_child(fx)
	return fx


func test_heavy_fight_caps_sparks_hot_fragments_and_thins_burst_tracers() -> void:
	var prev_preset := GraphicsSettings.current_preset()
	GraphicsSettings.set_preset(GraphicsSettings.HIGH, false)
	Presentation.update_from_zoom(10.0)
	var fx := _make_effects()
	fx.sync_presentation()

	# WHY: simulate a heavy climax carpet-bomb + vehicle kill cascade and verify spark caps hold.
	for i: int in 6:
		var pos := Vector3(float(i) * 2.5, 0.0, 0.0)
		fx.bomb(pos, CombatSurface.Kind.CONCRETE)
		fx.blast(pos + Vector3(0.0, 0.0, 2.0), true, 0.0, CombatSurface.Kind.ARMOR)
	var total_sparks := 0
	for child: Node in fx.get_children():
		if child is ExplosionFx:
			total_sparks += (child as ExplosionFx).active_spark_count()
	check(total_sparks > 0, "busy fight still emits readable explosion sparks")
	check(
		total_sparks <= Effects.MAX_ACTIVE_SPARKS + 26,
		(
			"overlapping blasts must cap total active sparks (got %d, cap %d)"
			% [total_sparks, Effects.MAX_ACTIVE_SPARKS + 26]
		)
	)

	# WHY: verify per-frame and concurrent hot armor spark caps while solid shards still spawn.
	var marks := fx.marks()
	marks.clear_all()
	for i: int in 8:
		marks.spawn_debris_burst(
			Vector3(float(i) * 1.5, 0.4, 0.0), 6, 1.2, CombatSurface.Kind.ARMOR, Vector3.RIGHT, 0.0
		)
	check(
		marks.active_hot_spark_count() <= BattlefieldMarks.MAX_HOT_SPARKS_PER_FRAME,
		(
			"same-frame hot fragments must be capped at %d (got %d)"
			% [BattlefieldMarks.MAX_HOT_SPARKS_PER_FRAME, marks.active_hot_spark_count()]
		)
	)
	check(
		marks.active_debris_count() > marks.active_hot_spark_count(),
		"excess fragments past hot-spark cap must stay solid armor shards"
	)

	# WHY: rapid bullet bursts thin duplicate visual tracers while keeping every on_hit callback.
	var proj := fx.get_node("Projectiles") as ProjectileFx
	proj.clear_all()
	var hits := [0]
	var bump := func() -> void: hits[0] = int(hits[0]) + 1
	for i: int in 20:
		proj.spawn_shot(
			Vector3(0.0, 0.8, 0.0),
			Vector3(10.0, 0.8, float(i) * 0.1),
			EntityDef.Warhead.BULLET,
			0.4,
			0,
			bump,
			true
		)
		proj.step_fx(0.016)
	var vis_bullets := proj.active_visible_tracer_count()
	check(
		vis_bullets > 0 and vis_bullets <= 4,
		"rapid single-origin bullet burst must thin duplicate tracers (got %d)" % vis_bullets
	)
	for _s: int in 30:
		proj.step_fx(0.02)
	check_eq(int(hits[0]), 20, "thinned burst tracers must still invoke every on_hit callback")

	# WHY: main-gun AP shots always show a readable tracer even during rapid fire.
	proj.clear_all()
	for i: int in 3:
		proj.spawn_shot(
			Vector3(0.0, 1.0, float(i) * 2.0),
			Vector3(14.0, 1.0, float(i) * 2.0),
			EntityDef.Warhead.ARMOR_PIERCING,
			0.5,
			0,
			Callable(),
			true
		)
	check_eq(proj.active_visible_tracer_count(), 3, "AP main-gun shots must never be suppressed")

	fx.queue_free()
	await tree.process_frame
	GraphicsSettings.set_preset(prev_preset, false)


func test_embers_and_hot_fragments_arc_with_gravity_clamped_height_and_ground_fade() -> void:
	var prev_preset := GraphicsSettings.current_preset()
	GraphicsSettings.set_preset(GraphicsSettings.HIGH, false)
	Presentation.update_from_zoom(10.0)
	DamageFire.clear_smoke_budget()
	var assets := VfxAssets.new()

	# WHY: verify burning-building embers use real downward gravity, short life, and capped emitters.
	var fires: Array[DamageFire] = []
	for i: int in 6:
		var df := DamageFire.new()
		df.setup(assets, Vector2i(3, 3))
		tree.root.add_child(df)
		df.set_level(2)
		fires.append(df)
	var active_ember_emitters := 0
	for df: DamageFire in fires:
		var emb: GPUParticles3D = df._embers
		var pm := emb.process_material as ParticleProcessMaterial
		check(pm.gravity.y <= -9.0, "DamageFire embers must have strong downward gravity")
		check(pm.initial_velocity_max <= 4.0, "DamageFire ember launch speed must be clamped")
		check(emb.lifetime <= 0.70, "DamageFire ember lifetime must be short")
		if emb.emitting:
			active_ember_emitters += 1
	check(
		active_ember_emitters <= DamageFire.MAX_ACTIVE_EMBERS,
		(
			"active burning ember emitters must be capped at %d (got %d)"
			% [DamageFire.MAX_ACTIVE_EMBERS, active_ember_emitters]
		)
	)
	for df: DamageFire in fires:
		df.queue_free()

	# WHY: verify explosion sparks use strong gravity, clamped velocity, and short life.
	var big_exp := ExplosionFx.new()
	big_exp.setup(assets, true)
	tree.root.add_child(big_exp)
	var sp_pm := big_exp._sparks.process_material as ParticleProcessMaterial
	check(sp_pm.gravity.y <= -20.0, "ExplosionFx sparks must arc down under strong gravity")
	check(sp_pm.initial_velocity_max <= 8.0, "ExplosionFx spark velocity must be clamped")
	check(big_exp._sparks.lifetime <= 0.60, "ExplosionFx big spark lifetime must stay short")
	big_exp.queue_free()

	# WHY: verify physical hot spark fragments clamp apex height, shrink/fade, and die promptly.
	var fx := _make_effects()
	var marks := fx.marks()
	marks.spawn_debris_burst(
		Vector3(0.0, 0.5, 0.0), 6, 2.0, CombatSurface.Kind.ARMOR, Vector3.RIGHT, 0.0
	)
	check(marks.active_hot_spark_count() > 0, "armor burst spawns airborne hot sparks")
	var max_y := 0.0
	var saw_shrink := false
	for _step: int in 40:
		marks.step_physics(0.02)
		for entry: Dictionary in marks._debris:
			if bool(entry["active"]) and bool(entry["is_spark"]):
				var mi: MeshInstance3D = entry["node"]
				max_y = maxf(max_y, mi.position.y)
				var base_s: Vector3 = entry["base_scale"]
				if mi.scale.length() < base_s.length() * 0.85:
					saw_shrink = true
	check(
		max_y <= BattlefieldMarks.HOT_SPARK_MAX_HEIGHT + 0.01,
		(
			"hot fragments must stay below %.2f m ceiling (got %.2f)"
			% [BattlefieldMarks.HOT_SPARK_MAX_HEIGHT, max_y]
		)
	)
	check(saw_shrink, "hot fragments must shrink/fade as they arc down to ground")
	check_eq(
		marks.active_hot_spark_count(),
		0,
		"all hot spark fragments must extinguish promptly instead of floating in sky"
	)

	fx.queue_free()
	await tree.process_frame
	DamageFire.clear_smoke_budget()
	GraphicsSettings.set_preset(prev_preset, false)


func test_b2_spirit_has_sculpted_airfoil_ram_materials_and_no_flat_slab() -> void:
	ModelLibrary.clear_cache()
	var b2_root := ModelLibrary.build(Rules.get_def("b2"), "usa")
	var b2 := b2_root.find_child("B2Spirit", true, false) as Node3D
	check(b2 != null, "B-2 model must expose B2Spirit root node")
	var airframe := b2.find_child("Airframe", true, false) as MeshInstance3D
	check(airframe != null and airframe.mesh != null, "B-2 must build sculpted Airframe mesh")
	check(b2.find_child("Canopy", true, false) != null, "B-2 must include faceted Canopy")
	check(b2.find_child("LeadingEdgeRAM", true, false) != null, "B-2 must include LeadingEdgeRAM")
	check(
		b2.find_child("VentralBayFairing", true, false) != null,
		"B-2 must include VentralBayFairing for low-angle shots"
	)
	check(
		(
			b2.find_child("Nacelle_L", true, false) != null
			and b2.find_child("ExhaustTrough_R", true, false) != null
		),
		"B-2 must include sculpted dorsal nacelles and exhaust troughs"
	)

	# WHY: confirm Airframe is a true tapered 3D airfoil, not a uniform-thickness flat extruded slab.
	var arr := airframe.mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var norms: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	check(
		verts.size() >= 300,
		"B-2 lofted airfoil must have rich geometry (got %d verts)" % verts.size()
	)
	var center_h := 0.0
	var tip_h := 0.0
	var angled_normals := 0
	for i: int in verts.size():
		var v := verts[i]
		if absf(v.x) < 0.5:
			center_h = maxf(center_h, absf(v.y))
		elif absf(v.x) > 3.5:
			tip_h = maxf(tip_h, absf(v.y))
		var ny := absf(norms[i].y)
		if ny > 0.15 and ny < 0.98:
			angled_normals += 1
	check(
		center_h > tip_h * 3.0,
		(
			"B-2 centerbody (%.2f m) must taper sharply toward thin wingtips (%.2f m)"
			% [center_h, tip_h]
		)
	)
	check(
		angled_normals > Fx.div(verts.size(), 4),
		(
			"B-2 airfoil must have sloped 3D normals rather than flat slab faces (%d/%d)"
			% [angled_normals, verts.size()]
		)
	)

	# WHY: confirm RAM stealth albedo + normal maps keep hull readable, never flat black.
	var mat := airframe.material_override as StandardMaterial3D
	check(mat != null, "B-2 Airframe must bind StandardMaterial3D")
	check(mat.albedo_texture != null, "B-2 Airframe must bind RAM panel-line albedo texture")
	check(
		mat.normal_enabled and mat.normal_texture != null,
		"B-2 Airframe must bind RAM panel-line normal texture"
	)
	var img := mat.albedo_texture.get_image()
	var mid_px := img.get_pixel(Fx.div(img.get_width(), 2), Fx.div(img.get_height(), 2))
	check(
		mid_px.get_luminance() > 0.20,
		(
			"B-2 RAM stealth coating must stay gunmetal-readable, not pitch black (lum %.2f)"
			% mid_px.get_luminance()
		)
	)

	b2_root.free()
	ModelLibrary.clear_cache()
