## Pooled localized impact hot cores (30/60 fps visibility guarantee) and preset-capped
## OmniLight3D flashes with impact-over-muzzle priority. Child of Effects.
class_name ImpactFx
extends Node3D

const CORE_POOL := 16
const CORE_MIN_LIFE := 0.068
const CORE_MIN_FRAMES := 2
const LIGHT_POOL := 8

var _cores: Array[Dictionary] = []
var _core_cursor := 0
var _lights: Array[Dictionary] = []


func setup(assets: VfxAssets) -> void:
	for i: int in CORE_POOL:
		var core := MeshInstance3D.new()
		core.name = "ImpactCore_%d" % i
		core.mesh = assets.impact_core_mesh
		core.material_override = assets.impact_core_mat
		core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		core.visible = false
		add_child(core)
		(
			_cores
			. append(
				{
					"node": core,
					"age": 1.0,
					"life": CORE_MIN_LIFE,
					"base_scale": 1.0,
					"frames": 0,
				}
			)
		)
	for i: int in LIGHT_POOL:
		var light := OmniLight3D.new()
		light.name = "ImpactLight_%d" % i
		light.light_color = Color(1.0, 0.78, 0.48)
		light.light_energy = 0.0
		light.omni_range = 10.0
		light.omni_attenuation = 2.0
		light.shadow_enabled = false
		light.visible = false
		add_child(light)
		_lights.append({"light": light, "age": 1.0, "life": 0.3, "peak": 4.0, "is_muzzle": false})


func clear_all() -> void:
	for entry: Dictionary in _cores:
		(entry["node"] as MeshInstance3D).visible = false
		entry["age"] = 1.0
		entry["frames"] = 0
	for entry: Dictionary in _lights:
		var light: OmniLight3D = entry["light"]
		light.visible = false
		light.light_energy = 0.0
		entry["age"] = 1.0
		entry["is_muzzle"] = false


## Spawns a localized HDR hot core guaranteed visible for >= 2 rendered frames at 30 and 60 fps.
func spawn_core(at: Vector3, base_scale: float = 1.0, life: float = 0.075) -> void:
	if _cores.is_empty():
		return
	var entry := _cores[_core_cursor]
	_core_cursor = (_core_cursor + 1) % _cores.size()
	var node: MeshInstance3D = entry["node"]
	node.position = at
	node.scale = Vector3.ONE * base_scale
	node.visible = true
	entry["age"] = 0.0
	entry["life"] = maxf(life, CORE_MIN_LIFE)
	entry["base_scale"] = base_scale
	entry["frames"] = 0


## Triggers a pooled OmniLight3D flash strictly capped by GraphicsSettings.vfx_caps().lights.
func flash_light(at: Vector3, energy: float, rng: float, life: float, is_muzzle: bool) -> void:
	var cap := clampi(int(GraphicsSettings.vfx_caps()["lights"]), 0, _lights.size())
	if _lights.is_empty() or cap <= 0:
		return
	var chosen: Dictionary = {}
	var oldest_muzzle: Dictionary = {}
	var oldest_any: Dictionary = {}
	for i: int in cap:
		var entry: Dictionary = _lights[i]
		var l: OmniLight3D = entry["light"]
		if not l.visible:
			if chosen.is_empty():
				chosen = entry
		else:
			if (
				bool(entry["is_muzzle"])
				and (oldest_muzzle.is_empty() or float(entry["age"]) > float(oldest_muzzle["age"]))
			):
				oldest_muzzle = entry
			if oldest_any.is_empty() or float(entry["age"]) > float(oldest_any["age"]):
				oldest_any = entry
	if chosen.is_empty():
		if is_muzzle:
			# WHY: impact and blast lights always take priority over muzzle flashes at cap.
			if oldest_muzzle.is_empty():
				return
			chosen = oldest_muzzle
		else:
			chosen = oldest_muzzle if not oldest_muzzle.is_empty() else oldest_any
	var light: OmniLight3D = chosen["light"]
	light.position = at
	light.light_energy = energy
	light.omni_range = rng
	light.visible = true
	chosen["age"] = 0.0
	chosen["life"] = life
	chosen["peak"] = energy
	chosen["is_muzzle"] = is_muzzle
	enforce_caps()


## Disables any lights beyond the active GraphicsSettings preset light cap.
func enforce_caps() -> void:
	var cap := clampi(int(GraphicsSettings.vfx_caps()["lights"]), 0, _lights.size())
	for i: int in range(cap, _lights.size()):
		var entry: Dictionary = _lights[i]
		var l: OmniLight3D = entry["light"]
		if l.visible:
			l.visible = false
			l.light_energy = 0.0
			entry["is_muzzle"] = false


func active_light_count() -> int:
	var count := 0
	for entry: Dictionary in _lights:
		if (entry["light"] as OmniLight3D).visible:
			count += 1
	return count


func active_muzzle_light_count() -> int:
	var count := 0
	for entry: Dictionary in _lights:
		if (entry["light"] as OmniLight3D).visible and bool(entry["is_muzzle"]):
			count += 1
	return count


func active_core_count() -> int:
	var count := 0
	for entry: Dictionary in _cores:
		if (entry["node"] as MeshInstance3D).visible:
			count += 1
	return count


func _process(delta: float) -> void:
	step_fx(delta)


## Advances impact cores and pooled lights (directly callable in 30/60 fps regression tests).
func step_fx(delta: float) -> void:
	for entry: Dictionary in _cores:
		var node: MeshInstance3D = entry["node"]
		if not node.visible:
			continue
		var frames := int(entry["frames"]) + 1
		entry["frames"] = frames
		var age := float(entry["age"]) + delta
		var life := float(entry["life"])
		entry["age"] = age
		if age >= life and frames >= CORE_MIN_FRAMES:
			node.visible = false
			continue
		var t := clampf(age / maxf(life, 0.001), 0.0, 1.0)
		node.scale = Vector3.ONE * (float(entry["base_scale"]) * lerpf(1.15, 0.18, t * t))
	for entry: Dictionary in _lights:
		var light: OmniLight3D = entry["light"]
		if not light.visible:
			continue
		var age := float(entry["age"]) + delta
		var life := float(entry["life"])
		entry["age"] = age
		if age >= life:
			light.visible = false
			light.light_energy = 0.0
			entry["is_muzzle"] = false
			continue
		var remain := 1.0 - age / life
		light.light_energy = float(entry["peak"]) * remain * remain


## Dispatches a sim "shot" event from WorldView into Effects with surface and deck-height context.
static func dispatch_shot_event(world: WorldView, ev: Dictionary, viewer: int, local: int) -> void:
	var f_vis := true
	if viewer >= 0:
		f_vis = world.game.sim.fog.is_visible(viewer, Fx.to_cell(ev["from_pos"]))
		var t_vis := world.game.sim.fog.is_visible(viewer, Fx.to_cell(ev["to_pos"]))
		if not f_vis and not t_vis:
			return
	var from_w := WorldSpace.to_world(ev["from_pos"])
	var to_w := WorldSpace.to_world(ev["to_pos"])
	var shooter_id := int(ev.get("from", -1))
	var weapon_idx := int(ev.get("weapon_idx", 0))
	var shooter_view := world.view_of(shooter_id)
	var muzzle_world := Vector3.INF
	if shooter_view != null and f_vis:
		shooter_view.on_shot(from_w, to_w, weapon_idx)
		muzzle_world = shooter_view.muzzle_world_pos(weapon_idx)
	var ground_surf := CombatSurface.classify_ground(world.game.sim.map, world.game.biome, to_w)
	var floor_y := BridgeView.deck_y_at(world.game.sim.map, to_w)
	var to_floor := Vector3(to_w.x, floor_y, to_w.z)
	if bool(ev.get("arc", false)):
		var arc_origin := muzzle_world if muzzle_world != Vector3.INF else from_w
		world.effects.artillery_shot(
			arc_origin,
			to_floor,
			int(ev.get("splash", 0)) >= 2500,
			muzzle_world != Vector3.INF,
			ground_surf,
			f_vis
		)
		return
	var shooter := world.game.sim.get_entity(shooter_id)
	var target := world.game.sim.get_entity(int(ev["to"]))
	var from_h := ModelLibrary.height_of(shooter) if shooter != null else 0.0
	var to_h := ModelLibrary.height_of(target) if target != null else 0.0
	var shot_o := shooter.owner if shooter != null else 0
	var heavy_b := shooter != null and shooter.def.category != EntityDef.Category.INFANTRY
	var wh := int(ev.get("warhead", EntityDef.Warhead.BULLET)) as EntityDef.Warhead
	var mz := EntityView.entity_radius(shooter.def) * 0.85 if shooter != null else 0.5
	var hit_ctx := {
		"surface": CombatSurface.classify_hit(world.game.sim.map, world.game.biome, target, to_w),
		"ground": ground_surf,
		"floor_y": floor_y,
		"show_muzzle": f_vis,
	}
	world.effects.fire_shot(
		from_w, to_floor, to_h, wh, mz, from_h + 0.65, muzzle_world, shot_o, heavy_b, hit_ctx
	)
	if (
		target != null
		and target.owner == local
		and target.is_building()
		and not world.game.spectating
	):
		world.audio.report_combat_event(to_w, 2.0, true)


## Builds the hit payload passed into ProjectileFx arrival callbacks.
static func make_hit_payload(
	impact: Vector3,
	ground_pos: Vector3,
	travel_dir: Vector3,
	warhead: EntityDef.Warhead,
	target_h: float,
	hit_ctx: Dictionary
) -> Dictionary:
	return {
		"impact": impact,
		"ground_pos": ground_pos,
		"dir": travel_dir,
		"warhead": warhead,
		"target_h": target_h,
		"surface": int(hit_ctx.get("surface", CombatSurface.Kind.ARMOR)),
		"ground": int(hit_ctx.get("ground", CombatSurface.Kind.SAND)),
		"floor_y": float(hit_ctx.get("floor_y", ground_pos.y)),
	}


## Resolves contact visuals on projectile arrival (hot core, light, directional ejecta, dust).
static func handle_projectile_hit(fx: Effects, hit: Dictionary) -> void:
	var impact_pos: Vector3 = hit["impact"]
	var ground_pos: Vector3 = hit["ground_pos"]
	var travel_dir: Vector3 = hit["dir"]
	var warhead: EntityDef.Warhead = int(hit["warhead"]) as EntityDef.Warhead
	var target_h := float(hit["target_h"])
	var surface_kind: CombatSurface.Kind = int(hit["surface"]) as CombatSurface.Kind
	var ground_surface: CombatSurface.Kind = int(hit["ground"]) as CombatSurface.Kind
	var floor_y := float(hit["floor_y"])
	if warhead == EntityDef.Warhead.BULLET:
		if Presentation.blend_t() <= 0.58:
			fx.impact_fx.spawn_core(impact_pos, 0.34, 0.068)
		if target_h < 1.2 and Presentation.blend_t() <= 0.58:
			var puff_pos := Vector3(ground_pos.x, floor_y + 0.16, ground_pos.z)
			fx.combat_vfx.spawn_impact_puff(puff_pos, travel_dir, ground_surface, 0.45)
			if Presentation.micro_vfx_weight() > 0.35:
				var chip_s := (
					surface_kind if surface_kind != CombatSurface.Kind.INFANTRY else ground_surface
				)
				var f_scale := float(GraphicsSettings.vfx_caps()["fragment_scale"])
				var cnt := int(roundf(lerpf(2.0, 0.0, Presentation.blend_t()) * f_scale))
				fx.marks().spawn_debris_burst(puff_pos, cnt, 0.48, chip_s, travel_dir, floor_y)
		return
	var is_missile := warhead == EntityDef.Warhead.MISSILE
	var is_ap := warhead == EntityDef.Warhead.ARMOR_PIERCING
	fx.impact_fx.spawn_core(impact_pos, 1.18 if is_missile else (0.96 if is_ap else 0.78), 0.082)
	var light_e := 3.6 if is_missile else (2.8 if is_ap else 2.1)
	var light_r := 8.2 if is_missile else (6.8 if is_ap else 5.2)
	fx.impact_fx.flash_light(
		impact_pos + Vector3.UP * 0.35, light_e, light_r, 0.16 if is_missile else 0.12, false
	)
	var blast_scale := 0.74 if is_missile else (0.56 if is_ap else 0.54)
	var blast_pos := impact_pos if target_h >= 1.2 else Vector3(ground_pos.x, floor_y, ground_pos.z)
	fx.trigger_impact_blast(blast_pos, blast_scale, is_missile, surface_kind, travel_dir)
	var f_scale := float(GraphicsSettings.vfx_caps()["fragment_scale"])
	var base_n := lerpf(
		6.0 if is_missile else (5.0 if is_ap else 4.0),
		2.0 if is_missile else 1.0,
		Presentation.blend_t()
	)
	fx.marks().spawn_debris_burst(
		impact_pos,
		int(roundf(base_n * f_scale)),
		0.96 if is_missile else 0.84,
		surface_kind,
		travel_dir,
		floor_y
	)
	if target_h < 1.2 and (is_missile or warhead == EntityDef.Warhead.HIGH_EXPLOSIVE):
		fx.scorch(Vector3(ground_pos.x, floor_y, ground_pos.z), 2.2 if is_missile else 1.5)
