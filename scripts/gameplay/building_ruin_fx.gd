## Builds cosmetic scorched building foundations, broken curb/rubble MultiMeshes,
## and brief structural-failure collapse shells sized to destroyed buildings.
class_name BuildingRuinFx
extends RefCounted

const COLLAPSE_DURATION := 0.48

static var _foundation_mat: StandardMaterial3D


## Releases cached scorched foundation material.
static func clear_cache() -> void:
	_foundation_mat = null


## Populates `holder` with a scorched slab, 1 rubble MultiMesh, and a brief collapse shell.
static func populate(
	holder: Node3D,
	def: EntityDef,
	assets: VfxAssets,
	rng: RandomNumberGenerator,
	collapse_height: float = 0.0
) -> Dictionary:
	var span := Vector2(def.footprint) * WorldSpace.CELL_SIZE
	var pad := MeshInstance3D.new()
	pad.name = "FoundationSlab"
	var pad_mesh := BoxMesh.new()
	pad_mesh.size = Vector3(maxf(span.x - 0.24, 1.2), 0.08, maxf(span.y - 0.24, 1.2))
	pad.mesh = pad_mesh
	pad.position.y = 0.04
	pad.material_override = _get_foundation_mat()
	pad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(pad)

	var slab_count := clampi(def.footprint.x * def.footprint.y + 5, 7, 14)
	var rubble_box := BoxMesh.new()
	rubble_box.size = Vector3.ONE
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = rubble_box
	mm.instance_count = slab_count
	for i: int in slab_count:
		var is_curb := i < 4
		var sz := Vector3(
			rng.randf_range(0.75, 1.55), rng.randf_range(0.24, 0.72), rng.randf_range(0.65, 1.40)
		)
		var pos := Vector3(
			rng.randf_range(-span.x * 0.34, span.x * 0.34),
			sz.y * 0.38,
			rng.randf_range(-span.y * 0.34, span.y * 0.34)
		)
		var rot := Basis.from_euler(
			Vector3(rng.randf_range(-0.32, 0.32), rng.randf() * TAU, rng.randf_range(-0.32, 0.32))
		)
		if is_curb:
			var edge_len := (span.x if i % 2 == 0 else span.y) * rng.randf_range(0.32, 0.52)
			sz = Vector3(
				edge_len if i % 2 == 0 else 0.34,
				rng.randf_range(0.26, 0.54),
				0.34 if i % 2 == 0 else edge_len
			)
			var sign_dir := -1.0 if i < 2 else 1.0
			pos = Vector3(
				(
					rng.randf_range(-span.x * 0.14, span.x * 0.14)
					if i % 2 == 0
					else sign_dir * (span.x * 0.42)
				),
				sz.y * 0.45,
				(
					sign_dir * (span.y * 0.42)
					if i % 2 == 0
					else rng.randf_range(-span.y * 0.14, span.y * 0.14)
				)
			)
			rot = Basis.from_euler(
				Vector3(
					rng.randf_range(-0.14, 0.14),
					rng.randf_range(-0.12, 0.12),
					rng.randf_range(-0.14, 0.14)
				)
			)
		mm.set_instance_transform(i, Transform3D(rot.scaled(sz), pos))
	var rubble_mm := MultiMeshInstance3D.new()
	rubble_mm.name = "RubbleChunks"
	rubble_mm.multimesh = mm
	rubble_mm.material_override = assets.wreck_mat
	rubble_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(rubble_mm)

	var col_h := (
		collapse_height if collapse_height > 0.3 else clampf(maxf(span.x, span.y) * 0.38, 1.5, 3.2)
	)
	var shell := MeshInstance3D.new()
	shell.name = "CollapseShell"
	var shell_mesh := BoxMesh.new()
	shell_mesh.size = Vector3(span.x * 0.72, col_h, span.y * 0.72)
	shell.mesh = shell_mesh
	shell.position.y = col_h * 0.5
	shell.material_override = assets.wreck_mat
	shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(shell)
	return {
		"collapse": shell,
		"collapse_h": col_h,
		"collapse_tilt": Vector2(rng.randf_range(-0.26, 0.26), rng.randf_range(-0.26, 0.26)),
		"span": span,
	}


## Steps the short cosmetic structural collapse shell and frees it once settled.
static func step_collapse(entry: Dictionary, age: float) -> void:
	var collapse: MeshInstance3D = entry.get("collapse") as MeshInstance3D
	if collapse == null or not is_instance_valid(collapse):
		return
	var ct := clampf(age / COLLAPSE_DURATION, 0.0, 1.0)
	var col_h := float(entry.get("collapse_h", 2.0))
	var tilt: Vector2 = entry.get("collapse_tilt", Vector2.ZERO)
	collapse.position.y = lerpf(col_h * 0.5, -col_h * 0.45, ct * ct)
	collapse.scale = Vector3(1.0, maxf(1.0 - ct * 0.85, 0.15), 1.0)
	collapse.rotation = Vector3(tilt.x * ct, 0.0, tilt.y * ct)
	if ct >= 1.0:
		collapse.visible = false
		collapse.queue_free()
		entry.erase("collapse")


static func _get_foundation_mat() -> StandardMaterial3D:
	if _foundation_mat != null:
		return _foundation_mat
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.24, 0.22, 0.20)
	mat.roughness = 0.96
	mat.uv1_triplanar = true
	mat.uv1_scale = Vector3.ONE * 0.45
	var alb := ModelLibrary.texture_path("weathered_concrete", "albedo")
	if alb != "" and ResourceLoader.exists(alb):
		mat.albedo_texture = load(alb) as Texture2D
	var norm := ModelLibrary.texture_path("weathered_concrete", "normal")
	if norm != "" and ResourceLoader.exists(norm):
		mat.normal_enabled = true
		mat.normal_texture = load(norm) as Texture2D
		mat.normal_scale = 0.9
	_foundation_mat = mat
	return _foundation_mat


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
		world.effects.blast(at, true, 0.78)
		world.effects.marks().spawn_debris_burst(at, 10, 1.35)
		world.effects.wreckage().add_building_rubble(def, at)
		if not world.game.spectating and int(ev.get("owner", -1)) == local:
			world.audio.report_combat_event(at, 3.0, true)
	elif def.category == EntityDef.Category.VEHICLE:
		world.effects.blast(at, true, 0.38)
		world.effects.wreck(def, at, yaw)
	elif def.is_heli():
		var crash_y := old_h if old_h > 0.1 else ModelLibrary.flight_height(def)
		var crash_pos := Vector3(at.x, maxf(crash_y, 1.2), at.z)
		var vel := Vector3(-sin(yaw), 0.0, -cos(yaw)) * 5.2
		world.effects.blast(crash_pos, false, 0.25)
		world.effects.rotor_wash.spawn_crash(
			def, crash_pos, yaw, vel, Callable(world.effects, "_on_heli_crash_impact")
		)
	elif def.is_air():
		world.effects.blast(at, true, 0.3)
	else:
		world.effects.blast(at, false, 0.0)
