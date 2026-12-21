## Player graphics quality presets (Low / Medium / High / Ultra), persisted via SaveStore.
## Pure view-layer controller: adjusts shadow atlas/cascades/distance, AA, SSAO/SSIL, volumetric
## fog, render scale, foliage density, VFX particle caps, and LOD bias without touching the Sim.
class_name GraphicsSettings
extends RefCounted

const LOW := "low"
const MEDIUM := "medium"
const HIGH := "high"
const ULTRA := "ultra"
const ORDER: Array[String] = [LOW, MEDIUM, HIGH, ULTRA]
const LABELS := {
	LOW: "Low",
	MEDIUM: "Medium",
	HIGH: "High",
	ULTRA: "Ultra",
}
const FOLIAGE_PREFIXES: Array[String] = [
	"Cover_Grass",
	"Cover_Scrub",
	"Prop_Conifers",
	"Conifers_",
	"Shrubs_",
]

const PRESETS := {
	LOW:
	{
		"shadow_atlas_size": 1024,
		"shadow_filter_quality": 1,
		"shadow_splits_close": 2,
		"shadow_splits_strategic": 1,
		"shadow_dist_close": 34.0,
		"shadow_dist_strategic": 60.0,
		"shadow_bias_close": 0.085,
		"shadow_bias_strategic": 0.115,
		"shadow_normal_bias_close": 1.35,
		"shadow_normal_bias_strategic": 1.85,
		"msaa_3d": Viewport.MSAA_DISABLED,
		"screen_space_aa": Viewport.SCREEN_SPACE_AA_FXAA,
		"use_taa": false,
		"ssao_enabled": false,
		"ssao_quality": 0,
		"ssao_scale": 0.0,
		"ssil_enabled": false,
		"ssil_intensity": 0.0,
		"volumetric_fog_allowed": false,
		"volumetric_fog_size": 64,
		"render_scale": 0.80,
		"foliage_density": 0.35,
		"vfx_scale": 0.45,
		"max_explosion_smoke": 1,
		"max_vfx_lights": 2,
		"max_debris_chunks": 20,
		"debris_lifetime_sec": 6.0,
		"fragment_scale": 0.45,
		"secondary_vfx_dist": 32.0,
		"mesh_lod_threshold": 2.5,
		"lod_range_scale": 0.72,
		"infantry_lod1_shadows": false,
	},
	MEDIUM:
	{
		"shadow_atlas_size": 2048,
		"shadow_filter_quality": 2,
		"shadow_splits_close": 4,
		"shadow_splits_strategic": 2,
		"shadow_dist_close": 42.0,
		"shadow_dist_strategic": 74.0,
		"shadow_bias_close": 0.032,
		"shadow_bias_strategic": 0.048,
		"shadow_normal_bias_close": 0.52,
		"shadow_normal_bias_strategic": 0.90,
		"msaa_3d": Viewport.MSAA_2X,
		"screen_space_aa": Viewport.SCREEN_SPACE_AA_DISABLED,
		"use_taa": false,
		"ssao_enabled": true,
		"ssao_quality": 1,
		"ssao_scale": 0.85,
		"ssil_enabled": false,
		"ssil_intensity": 0.0,
		"volumetric_fog_allowed": false,
		"volumetric_fog_size": 64,
		"render_scale": 0.90,
		"foliage_density": 0.65,
		"vfx_scale": 0.72,
		"max_explosion_smoke": 2,
		"max_vfx_lights": 4,
		"max_debris_chunks": 36,
		"debris_lifetime_sec": 12.0,
		"fragment_scale": 0.72,
		"secondary_vfx_dist": 42.0,
		"mesh_lod_threshold": 1.5,
		"lod_range_scale": 0.88,
		"infantry_lod1_shadows": true,
	},
	HIGH:
	{
		"shadow_atlas_size": 4096,
		"shadow_filter_quality": 2,
		"shadow_splits_close": 4,
		"shadow_splits_strategic": 2,
		"shadow_dist_close": 48.0,
		"shadow_dist_strategic": 86.0,
		"shadow_bias_close": 0.018,
		"shadow_bias_strategic": 0.028,
		"shadow_normal_bias_close": 0.32,
		"shadow_normal_bias_strategic": 0.62,
		"msaa_3d": Viewport.MSAA_4X,
		"screen_space_aa": Viewport.SCREEN_SPACE_AA_DISABLED,
		"use_taa": false,
		"ssao_enabled": true,
		"ssao_quality": 2,
		"ssao_scale": 1.0,
		"ssil_enabled": false,
		"ssil_intensity": 0.0,
		"volumetric_fog_allowed": true,
		"volumetric_fog_size": 64,
		"render_scale": 1.0,
		"foliage_density": 1.0,
		"vfx_scale": 1.0,
		"max_explosion_smoke": 3,
		"max_vfx_lights": 6,
		"max_debris_chunks": 48,
		"debris_lifetime_sec": 22.0,
		"fragment_scale": 1.0,
		"secondary_vfx_dist": 54.0,
		"mesh_lod_threshold": 1.0,
		"lod_range_scale": 1.0,
		"infantry_lod1_shadows": true,
	},
	ULTRA:
	{
		"shadow_atlas_size": 4096,
		"shadow_filter_quality": 3,
		"shadow_splits_close": 4,
		"shadow_splits_strategic": 4,
		"shadow_dist_close": 56.0,
		"shadow_dist_strategic": 108.0,
		"shadow_bias_close": 0.016,
		"shadow_bias_strategic": 0.024,
		"shadow_normal_bias_close": 0.30,
		"shadow_normal_bias_strategic": 0.56,
		"msaa_3d": Viewport.MSAA_4X,
		"screen_space_aa": Viewport.SCREEN_SPACE_AA_DISABLED,
		"use_taa": false,
		"ssao_enabled": true,
		"ssao_quality": 3,
		"ssao_scale": 1.12,
		"ssil_enabled": true,
		"ssil_intensity": 0.36,
		"volumetric_fog_allowed": true,
		"volumetric_fog_size": 96,
		"render_scale": 1.0,
		"foliage_density": 1.0,
		"vfx_scale": 1.20,
		"max_explosion_smoke": 4,
		"max_vfx_lights": 8,
		"max_debris_chunks": 72,
		"debris_lifetime_sec": 32.0,
		"fragment_scale": 1.20,
		"secondary_vfx_dist": 76.0,
		"mesh_lod_threshold": 0.6,
		"lod_range_scale": 1.0,
		"infantry_lod1_shadows": true,
	},
}


class Notifier:
	extends RefCounted
	signal changed(preset_id: String)


static var _current: String = HIGH
static var _revision: int = 0
static var _viewport_ref: WeakRef
static var _notifier: Notifier


## Returns the shared notifier emitted whenever the active preset changes.
static func notifier() -> Notifier:
	if _notifier == null:
		_notifier = Notifier.new()
	return _notifier


## Monotonic counter incremented on every preset change for cheap polling in WorldView.
static func revision() -> int:
	return _revision


## Active preset id ("low", "medium", "high", or "ultra").
static func current_preset() -> String:
	return _current


## Display label for `preset_id` ("Low", "Medium", "High", "Ultra").
static func display_name(preset_id: String) -> String:
	var norm := SaveData.normalize_graphics_preset(preset_id)
	return str(LABELS.get(norm, "High"))


## Returns the configuration dictionary for `preset_id` (or the active preset if empty).
static func config(preset_id: String = "") -> Dictionary:
	var norm := _current if preset_id == "" else SaveData.normalize_graphics_preset(preset_id)
	return PRESETS[norm] as Dictionary


## Active VFX particle density multiplier for the current preset.
static func vfx_scale() -> float:
	return float(config()["vfx_scale"])


## Active concurrent explosion smoke cap for the current preset.
static func max_explosion_smoke() -> int:
	return int(config()["max_explosion_smoke"])


## Returns VFX scalability caps (lights, debris, debris_life, fragment_scale, secondary_dist).
static func vfx_caps(preset_id: String = "") -> Dictionary:
	var cfg := config(preset_id)
	return {
		"lights": int(cfg.get("max_vfx_lights", 6)),
		"debris": int(cfg.get("max_debris_chunks", 64)),
		"debris_life": float(cfg.get("debris_lifetime_sec", 22.0)),
		"fragment_scale": float(cfg.get("fragment_scale", 1.0)),
		"secondary_dist": float(cfg.get("secondary_vfx_dist", 62.0)),
	}


## Active foliage visible instance ratio in [0, 1].
static func foliage_density() -> float:
	return float(config()["foliage_density"])


## Active LOD visibility-range multiplier.
static func lod_range_scale() -> float:
	return float(config()["lod_range_scale"])


## Whether cheap 12-tri infantry LOD1 shadow proxies cast shadows at 19..44 m.
static func infantry_lod1_shadows_enabled() -> bool:
	return bool(config().get("infantry_lod1_shadows", true))


## Loads the saved graphics preset from SaveStore without overwriting the save file.
static func load_from_save(path: String = "") -> String:
	var data := SaveStore.load_data(path)
	return set_preset(data.graphics_preset, false)


## Sets the active preset, optionally persisting via SaveStore and applying immediately.
static func set_preset(preset_id: String, persist: bool = true, path: String = "") -> String:
	var norm := SaveData.normalize_graphics_preset(preset_id)
	var changed_val := norm != _current
	_current = norm
	if persist:
		var data := SaveStore.load_data(path)
		if data.graphics_preset != norm:
			data.graphics_preset = norm
			SaveStore.save_data(data, path)
	_apply_global_rendering()
	var vp := _viewport_ref.get_ref() as Viewport if _viewport_ref != null else null
	if vp != null:
		apply_to_viewport(vp)
	WorldLook.refresh_graphics()
	if changed_val:
		_revision += 1
		if _notifier != null:
			_notifier.changed.emit(_current)
	return _current


## Binds the live Viewport so future preset changes update MSAA, render scale and LOD bias.
static func bind_viewport(vp: Viewport) -> void:
	if vp == null:
		_viewport_ref = null
		return
	_viewport_ref = weakref(vp)
	_apply_global_rendering()
	apply_to_viewport(vp)


## Applies viewport-level AA, render scale, and mesh LOD threshold from the active preset.
static func apply_to_viewport(vp: Viewport) -> void:
	if vp == null:
		return
	var cfg := config()
	vp.msaa_3d = int(cfg["msaa_3d"]) as Viewport.MSAA
	vp.screen_space_aa = int(cfg["screen_space_aa"]) as Viewport.ScreenSpaceAA
	vp.use_taa = bool(cfg["use_taa"])
	vp.scaling_3d_scale = float(cfg["render_scale"])
	vp.mesh_lod_threshold = float(cfg["mesh_lod_threshold"])


## Applies foliage density scaling to all grass, scrub, shrub and conifer MultiMeshes in `root`.
static func apply_foliage_density(root: Node) -> void:
	if root == null:
		return
	var density := foliage_density()
	for node: Node in root.find_children("*", "MultiMeshInstance3D", true, false):
		var mmi := node as MultiMeshInstance3D
		if mmi == null or mmi.multimesh == null or not _is_foliage_name(mmi.name):
			continue
		var total := mmi.multimesh.instance_count
		if density >= 0.999:
			mmi.multimesh.visible_instance_count = -1
		else:
			var want := clampi(int(roundf(float(total) * density)), 0, total)
			mmi.multimesh.visible_instance_count = want


## Applies reversible LOD visibility-range scaling to GeometryInstance3D meshes under `root`.
static func apply_lod_bias(root: Node) -> void:
	if root == null:
		return
	var scale_mul := lod_range_scale()
	var inf_proxy_on := infantry_lod1_shadows_enabled()
	for node: Node in root.find_children("*", "GeometryInstance3D", true, false):
		var gi := node as GeometryInstance3D
		if gi == null:
			continue
		if gi.name == "LOD1ShadowProxy":
			gi.visible = inf_proxy_on
		if not gi.has_meta("_gs_base_vis_end"):
			if gi.visibility_range_begin <= 0.0 and gi.visibility_range_end <= 0.0:
				continue
			gi.set_meta("_gs_base_vis_begin", gi.visibility_range_begin)
			gi.set_meta("_gs_base_vis_end", gi.visibility_range_end)
		var base_begin := float(gi.get_meta("_gs_base_vis_begin", 0.0))
		var base_end := float(gi.get_meta("_gs_base_vis_end", 0.0))
		gi.visibility_range_begin = base_begin * scale_mul
		gi.visibility_range_end = base_end * scale_mul


## Applies foliage density, LOD bias, and VFX caps to a live WorldView's sub-nodes.
static func sync_world(
	terrain: Node, units: Node, effects: Effects, atmosphere: BattleAtmosphere
) -> void:
	apply_foliage_density(terrain)
	apply_lod_bias(terrain)
	apply_lod_bias(units)
	if effects != null:
		effects.sync_presentation()
	if atmosphere != null:
		atmosphere.sync_presentation()


## Resets in-memory preset to High and clears bound viewport refs (for tests).
static func reset_defaults() -> void:
	_current = HIGH
	_viewport_ref = null
	_revision += 1
	_apply_global_rendering()


static func _apply_global_rendering() -> void:
	var cfg := config()
	var atlas := int(cfg["shadow_atlas_size"])
	var soft_q := int(cfg["shadow_filter_quality"]) as RenderingServer.ShadowQuality
	RenderingServer.directional_shadow_atlas_set_size(atlas, true)
	RenderingServer.directional_soft_shadow_filter_set_quality(soft_q)
	var ssao_q := int(cfg["ssao_quality"]) as RenderingServer.EnvironmentSSAOQuality
	RenderingServer.environment_set_ssao_quality(ssao_q, ssao_q <= 1, 0.5, 2, 50.0, 300.0)
	var vf_size := int(cfg["volumetric_fog_size"])
	RenderingServer.environment_set_volumetric_fog_volume_size(vf_size, vf_size)


static func _is_foliage_name(node_name: String) -> bool:
	for prefix: String in FOLIAGE_PREFIXES:
		if node_name.begins_with(prefix):
			return true
	return false
