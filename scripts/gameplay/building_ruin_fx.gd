## Builds cosmetic scorched building foundations and broken wall-stub / rubble MultiMeshes
## sized to destroyed buildings with building-matched materials and char/soot gradients.
class_name BuildingRuinFx
extends RefCounted

const SHADER_PATH := "res://scripts/gameplay/building_ruin.gdshader"
const COLLAPSE_DURATION := 0.36
const MAX_STUB_HEIGHT := 1.18
const MIN_STUB_HEIGHT := 0.38

## Per-building ruin palette: [wall_concrete_or_cladding, secondary_rubble, metal_girder].
const BUILDING_PALETTES := {
	"construction_yard":
	[Color(0.54, 0.51, 0.45), Color(0.62, 0.47, 0.20), Color(0.32, 0.30, 0.28)],
	"power_plant": [Color(0.56, 0.53, 0.48), Color(0.40, 0.42, 0.43), Color(0.34, 0.28, 0.24)],
	"refinery": [Color(0.58, 0.51, 0.40), Color(0.45, 0.31, 0.22), Color(0.34, 0.33, 0.32)],
	"barracks": [Color(0.55, 0.50, 0.40), Color(0.34, 0.38, 0.29), Color(0.42, 0.39, 0.33)],
	"war_factory": [Color(0.46, 0.48, 0.48), Color(0.54, 0.51, 0.45), Color(0.36, 0.27, 0.21)],
	"radar": [Color(0.56, 0.54, 0.50), Color(0.35, 0.40, 0.44), Color(0.32, 0.34, 0.36)],
	"tech_center": [Color(0.58, 0.56, 0.52), Color(0.34, 0.39, 0.43), Color(0.34, 0.35, 0.37)],
	"airfield": [Color(0.46, 0.45, 0.42), Color(0.56, 0.50, 0.40), Color(0.33, 0.33, 0.34)],
	"helipad": [Color(0.46, 0.45, 0.42), Color(0.58, 0.48, 0.24), Color(0.34, 0.34, 0.35)],
	"bunker": [Color(0.56, 0.52, 0.45), Color(0.52, 0.46, 0.36), Color(0.32, 0.30, 0.28)],
	"guard_turret": [Color(0.54, 0.51, 0.44), Color(0.42, 0.41, 0.38), Color(0.33, 0.32, 0.30)],
	"sam_site": [Color(0.52, 0.50, 0.45), Color(0.36, 0.40, 0.33), Color(0.34, 0.33, 0.31)],
	"point_defense": [Color(0.54, 0.52, 0.47), Color(0.43, 0.42, 0.39), Color(0.34, 0.34, 0.35)],
	"repair_depot": [Color(0.50, 0.48, 0.44), Color(0.58, 0.45, 0.20), Color(0.38, 0.27, 0.20)],
}
const DEFAULT_PALETTE := [Color(0.54, 0.51, 0.46), Color(0.44, 0.41, 0.37), Color(0.34, 0.29, 0.25)]

static var _shader: Shader
static var _foundation_mats: Dictionary[String, ShaderMaterial] = {}
static var _rubble_mat: ShaderMaterial


## Releases cached ruin shaders and materials.
static func clear_cache() -> void:
	_shader = null
	_foundation_mats.clear()
	_rubble_mat = null


## Returns the 3-color ruin palette [wall, secondary, steel] for a building def id.
static func palette_for(def_id: String) -> Array:
	return BUILDING_PALETTES.get(def_id, DEFAULT_PALETTE) as Array


## Populates `holder` with a scorched gradient slab and 1 broken-wall/rubble MultiMesh.
static func populate(
	holder: Node3D,
	def: EntityDef,
	_assets: VfxAssets,
	rng: RandomNumberGenerator,
	_collapse_height: float = 0.0
) -> Dictionary:
	var span := Vector2(def.footprint) * WorldSpace.CELL_SIZE
	var palette := palette_for(def.id)
	var wall_col: Color = palette[0]
	var sec_col: Color = palette[1]
	var steel_col: Color = palette[2]

	var pad := MeshInstance3D.new()
	pad.name = "FoundationSlab"
	var pad_mesh := BoxMesh.new()
	pad_mesh.size = Vector3(maxf(span.x - 0.18, 1.2), 0.06, maxf(span.y - 0.18, 1.2))
	pad.mesh = pad_mesh
	pad.position.y = 0.03
	pad.material_override = _get_foundation_mat(span, wall_col)
	pad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(pad)

	var instances: Array[Dictionary] = []
	_append_broken_walls(instances, span, wall_col, sec_col, rng)
	_append_interior_rubble(instances, span, wall_col, sec_col, steel_col, rng)

	var rubble_box := BoxMesh.new()
	rubble_box.size = Vector3.ONE
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = rubble_box
	mm.instance_count = instances.size()
	for i: int in instances.size():
		var inst: Dictionary = instances[i]
		mm.set_instance_transform(i, inst["xf"] as Transform3D)
		mm.set_instance_color(i, inst["col"] as Color)

	var rubble_mm := MultiMeshInstance3D.new()
	rubble_mm.name = "RubbleChunks"
	rubble_mm.multimesh = mm
	rubble_mm.material_override = _get_rubble_mat()
	rubble_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	rubble_mm.set_meta("ruin_instances", instances)
	holder.add_child(rubble_mm)
	return {
		"rubble_mm": rubble_mm,
		"span": span,
	}


## Briefly settles the ruin rubble from blast shock over COLLAPSE_DURATION without any solid box.
static func step_collapse(entry: Dictionary, age: float) -> void:
	var rubble_mm: MultiMeshInstance3D = entry.get("rubble_mm") as MultiMeshInstance3D
	if rubble_mm == null or not is_instance_valid(rubble_mm):
		return
	if bool(entry.get("settled", false)):
		return
	var ct := clampf(age / COLLAPSE_DURATION, 0.0, 1.0)
	var ease_out := 1.0 - pow(1.0 - ct, 2.0)
	rubble_mm.scale = Vector3(1.0, lerpf(1.16, 1.0, ease_out), 1.0)
	if ct >= 1.0:
		rubble_mm.scale = Vector3.ONE
		entry["settled"] = true


static func _append_broken_walls(
	out: Array[Dictionary],
	span: Vector2,
	wall_col: Color,
	sec_col: Color,
	rng: RandomNumberGenerator
) -> void:
	var hx := maxf(span.x * 0.5 - 0.34, 0.55)
	var hz := maxf(span.y * 0.5 - 0.34, 0.55)
	var thick := clampf(minf(span.x, span.y) * 0.065, 0.22, 0.34)
	var segs_x := clampi(int(roundf(span.x / 2.2)), 2, 3)
	var segs_z := clampi(int(roundf(span.y / 2.2)), 2, 3)
	# WHY: broken perimeter wall stubs at varied heights leave an open hollow interior, never a box.
	for side_z: float in [-1.0, 1.0]:
		var skip_idx := rng.randi_range(0, segs_x - 1) if segs_x > 2 else -1
		for s: int in segs_x:
			if s == skip_idx and rng.randf() < 0.72:
				continue
			var u := (float(s) + 0.5) / float(segs_x) - 0.5
			var seg_len := (span.x / float(segs_x)) * rng.randf_range(0.56, 0.84)
			var h := rng.randf_range(MIN_STUB_HEIGHT, MAX_STUB_HEIGHT)
			if s == 0 or s == segs_x - 1:
				h = clampf(h * rng.randf_range(0.88, 1.12), MIN_STUB_HEIGHT, MAX_STUB_HEIGHT)
			var pos := Vector3(
				u * (span.x - 0.8) + rng.randf_range(-0.18, 0.18),
				h * 0.46 + 0.03,
				side_z * hz + rng.randf_range(-0.08, 0.08)
			)
			var rot := Basis.from_euler(
				Vector3(
					side_z * rng.randf_range(-0.06, 0.11),
					rng.randf_range(-0.06, 0.06),
					rng.randf_range(-0.05, 0.05)
				)
			)
			var base_c := wall_col if rng.randf() < 0.72 else sec_col
			(
				out
				. append(
					{
						"xf": Transform3D(rot.scaled(Vector3(seg_len, h, thick)), pos),
						"col": _vary_color(base_c, rng, 0.82, 1.08),
					}
				)
			)
	for side_x: float in [-1.0, 1.0]:
		var skip_idx := rng.randi_range(0, segs_z - 1)
		for s: int in segs_z:
			if s == skip_idx and rng.randf() < 0.65:
				continue
			var u := (float(s) + 0.5) / float(segs_z) - 0.5
			var seg_len := (span.y / float(segs_z)) * rng.randf_range(0.52, 0.82)
			var h := rng.randf_range(MIN_STUB_HEIGHT, MAX_STUB_HEIGHT * 0.94)
			var pos := Vector3(
				side_x * hx + rng.randf_range(-0.08, 0.08),
				h * 0.46 + 0.03,
				u * (span.y - 0.8) + rng.randf_range(-0.18, 0.18)
			)
			var rot := Basis.from_euler(
				Vector3(
					rng.randf_range(-0.05, 0.05),
					rng.randf_range(-0.06, 0.06),
					-side_x * rng.randf_range(-0.06, 0.11)
				)
			)
			var base_c := wall_col if rng.randf() < 0.68 else sec_col
			(
				out
				. append(
					{
						"xf": Transform3D(rot.scaled(Vector3(thick, h, seg_len)), pos),
						"col": _vary_color(base_c, rng, 0.80, 1.06),
					}
				)
			)


static func _append_interior_rubble(
	out: Array[Dictionary],
	span: Vector2,
	wall_col: Color,
	sec_col: Color,
	steel_col: Color,
	rng: RandomNumberGenerator
) -> void:
	var area := span.x * span.y
	var chunk_n := clampi(int(roundf(area * 0.32)) + 6, 8, 16)
	var half_x := maxf(span.x * 0.36, 0.45)
	var half_z := maxf(span.y * 0.36, 0.45)
	for i: int in chunk_n:
		var is_slab := i < 4
		var sz := (
			Vector3(
				rng.randf_range(0.70, 1.35),
				rng.randf_range(0.14, 0.26),
				rng.randf_range(0.55, 1.15)
			)
			if is_slab
			else Vector3(
				rng.randf_range(0.32, 0.78),
				rng.randf_range(0.18, 0.46),
				rng.randf_range(0.28, 0.72)
			)
		)
		var pos := Vector3(
			rng.randf_range(-half_x, half_x), sz.y * 0.42 + 0.04, rng.randf_range(-half_z, half_z)
		)
		var rot := Basis.from_euler(
			Vector3(rng.randf_range(-0.34, 0.34), rng.randf() * TAU, rng.randf_range(-0.34, 0.34))
		)
		var pick := rng.randf()
		var base_c := wall_col if pick < 0.48 else (sec_col if pick < 0.82 else steel_col)
		var dist_norm := Vector2(pos.x, pos.z).length() / maxf(maxf(half_x, half_z), 0.5)
		# WHY: char chunks near the blast center more than outer rubble for an organic soot gradient.
		var char_mul := lerpf(0.68, 1.02, clampf(dist_norm, 0.0, 1.0))
		out.append(
			{
				"xf": Transform3D(rot.scaled(sz), pos),
				"col": _vary_color(base_c, rng, 0.86, 1.08) * char_mul
			}
		)

	var beam_n := clampi(int(roundf(maxf(span.x, span.y) * 0.45)), 2, 4)
	for _b: int in beam_n:
		var blen := rng.randf_range(1.15, minf(maxf(span.x, span.y) * 0.52, 2.6))
		var bsz := Vector3(0.13, 0.11, blen)
		var bpos := Vector3(
			rng.randf_range(-half_x * 0.85, half_x * 0.85),
			rng.randf_range(0.18, 0.42),
			rng.randf_range(-half_z * 0.85, half_z * 0.85)
		)
		var brot := Basis.from_euler(
			Vector3(rng.randf_range(-0.32, 0.32), rng.randf() * TAU, rng.randf_range(-0.22, 0.22))
		)
		(
			out
			. append(
				{
					"xf": Transform3D(brot.scaled(bsz), bpos),
					"col": _vary_color(steel_col, rng, 0.82, 1.06),
				}
			)
		)


static func _vary_color(c: Color, rng: RandomNumberGenerator, lo: float, hi: float) -> Color:
	var s := rng.randf_range(lo, hi)
	return Color(clampf(c.r * s, 0.0, 1.0), clampf(c.g * s, 0.0, 1.0), clampf(c.b * s, 0.0, 1.0))


static func _ensure_shader() -> Shader:
	if _shader == null:
		_shader = load(SHADER_PATH) as Shader
	return _shader


static func _bind_concrete_textures(mat: ShaderMaterial) -> void:
	var alb := ModelLibrary.texture_path("weathered_concrete", "albedo")
	if alb != "" and ResourceLoader.exists(alb):
		mat.set_shader_parameter("albedo_tex", load(alb) as Texture2D)
	var norm := ModelLibrary.texture_path("weathered_concrete", "normal")
	if norm != "" and ResourceLoader.exists(norm):
		mat.set_shader_parameter("normal_tex", load(norm) as Texture2D)
	var rgh := ModelLibrary.texture_path("weathered_concrete", "roughness")
	if rgh != "" and ResourceLoader.exists(rgh):
		mat.set_shader_parameter("roughness_tex", load(rgh) as Texture2D)


static func _get_foundation_mat(span: Vector2, wall_col: Color) -> ShaderMaterial:
	var r_key := "%.1f:%.2f" % [maxf(span.x, span.y) * 0.5, wall_col.r]
	if _foundation_mats.has(r_key):
		return _foundation_mats[r_key]
	var mat := ShaderMaterial.new()
	mat.shader = _ensure_shader()
	_bind_concrete_textures(mat)
	mat.set_shader_parameter("base_tint", wall_col.lerp(Color(0.44, 0.41, 0.37), 0.50))
	mat.set_shader_parameter("soot_tint", Color(0.09, 0.08, 0.075))
	mat.set_shader_parameter("ash_tint", Color(0.25, 0.23, 0.21))
	mat.set_shader_parameter("dust_tint", Color(0.48, 0.44, 0.38))
	mat.set_shader_parameter("uv_scale", 0.45)
	mat.set_shader_parameter("normal_strength", 1.2)
	mat.set_shader_parameter("soot_radius", maxf(maxf(span.x, span.y) * 0.46, 1.4))
	mat.set_shader_parameter("soot_strength", 0.82)
	mat.set_shader_parameter("is_foundation", 1.0)
	_foundation_mats[r_key] = mat
	return mat


static func _get_rubble_mat() -> ShaderMaterial:
	if _rubble_mat != null:
		return _rubble_mat
	var mat := ShaderMaterial.new()
	mat.shader = _ensure_shader()
	_bind_concrete_textures(mat)
	mat.set_shader_parameter("base_tint", Color(0.86, 0.83, 0.78))
	mat.set_shader_parameter("soot_tint", Color(0.11, 0.10, 0.095))
	mat.set_shader_parameter("ash_tint", Color(0.28, 0.26, 0.24))
	mat.set_shader_parameter("dust_tint", Color(0.52, 0.48, 0.42))
	mat.set_shader_parameter("uv_scale", 0.62)
	mat.set_shader_parameter("normal_strength", 1.3)
	mat.set_shader_parameter("soot_radius", 2.8)
	mat.set_shader_parameter("soot_strength", 0.56)
	mat.set_shader_parameter("is_foundation", 0.0)
	_rubble_mat = mat
	return _rubble_mat


## Evicts oldest entries of matching persistence kind until count < `cap`.
static func evict_oldest(wrecks: Array[Dictionary], persistent_only: bool, cap: int) -> void:
	var count := 0
	for entry: Dictionary in wrecks:
		if bool(entry.get("persistent", false)) == persistent_only:
			count += 1
	while count >= cap:
		var idx := -1
		for i: int in wrecks.size():
			if bool(wrecks[i].get("persistent", false)) == persistent_only:
				idx = i
				break
		if idx < 0:
			break
		var oldest: Dictionary = wrecks[idx]
		wrecks.remove_at(idx)
		var old_node: Node3D = oldest["node"]
		if is_instance_valid(old_node):
			old_node.queue_free()
		count -= 1


## Removes any persistent building ruins overlapping `[cell, cell + footprint)` and returns count.
static func clear_in_footprint(
	wrecks: Array[Dictionary], cell: Vector2i, footprint: Vector2i
) -> int:
	var cs := WorldSpace.CELL_SIZE
	var new_rect := Rect2(
		float(cell.x) * cs, float(cell.y) * cs, float(footprint.x) * cs, float(footprint.y) * cs
	)
	var removed := 0
	for i: int in range(wrecks.size() - 1, -1, -1):
		var entry: Dictionary = wrecks[i]
		if bool(entry.get("persistent", false)):
			var r: Rect2 = entry.get("world_rect", Rect2())
			if r.size.x > 0.0 and r.intersects(new_rect):
				var node: Node3D = entry["node"]
				if is_instance_valid(node):
					node.queue_free()
				wrecks.remove_at(i)
				removed += 1
	return removed


## Handles a sim "destroyed" event synchronously: drops live EntityView and triggers collapse/VFX.
static func on_destroyed(world: WorldView, ev: Dictionary, viewer: int, local: int) -> void:
	var dead_id := int(ev.get("id", -1))
	var old_view := world.release_view(dead_id)
	var yaw := old_view.rotation.y if old_view != null else randf() * TAU
	var old_h := old_view.model.position.y if old_view != null and old_view.model != null else 0.0
	if viewer >= 0 and not world.game.sim.fog.is_visible(viewer, Fx.to_cell(ev["pos"])):
		return
	var def := Rules.get_def(str(ev["def"]))
	var at := WorldSpace.to_world(ev["pos"], ModelLibrary.flight_height(def))
	if def.is_building():
		world.effects.blast(at, true, 0.78, CombatSurface.Kind.CONCRETE)
		world.effects.marks().spawn_debris_burst(
			at, 8, 1.32, CombatSurface.Kind.CONCRETE, Vector3.ZERO, at.y
		)
		world.effects.wreckage().add_building_rubble(def, at)
		if not world.game.spectating and int(ev.get("owner", -1)) == local:
			world.audio.report_combat_event(at, 3.0, true)
	elif def.category == EntityDef.Category.VEHICLE:
		world.effects.blast(at, true, 0.38, CombatSurface.Kind.ARMOR)
		world.effects.wreck(def, at, yaw)
	elif def.is_heli():
		var crash_y := old_h if old_h > 0.1 else ModelLibrary.flight_height(def)
		var crash_pos := Vector3(at.x, maxf(crash_y, 1.2), at.z)
		var vel := Vector3(-sin(yaw), 0.0, -cos(yaw)) * 5.2
		world.effects.blast(crash_pos, false, 0.25, CombatSurface.Kind.ARMOR)
		world.effects.rotor_wash.spawn_crash(
			def, crash_pos, yaw, vel, Callable(world.effects, "_on_heli_crash_impact")
		)
	elif def.is_air():
		world.effects.blast(at, true, 0.3, CombatSurface.Kind.ARMOR)
	else:
		var g_surf := CombatSurface.classify_ground(world.game.sim.map, world.game.biome, at)
		world.effects.blast(at, false, 0.0, g_surf)
