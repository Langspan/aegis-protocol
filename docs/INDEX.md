# Design index: every mechanic, unit and building

The checklist for building Aegis Protocol out. Each row says what it is, where
it sits in the build-up, whether it's in the game, whether it has a model, and
which test proves it works. `tools/check_project.py` keeps this honest: every
unit and building in `Rules` must have a row here, and every test named here
must exist.

Status: ✅ in the game · 🔨 being built · ⬜ planned. Model: ✅ real model ·
🟡 stand-in or procedural · ⬜ none yet (role named for the asset agents).

## 1. The build-up (tech tiers)

Like C&C and Age of Empires: you can't field tanks on minute one. Each tier
needs buildings from the tier before it, and every step costs oil money.

| Tier | You unlock | By building | What it opens up |
|---|---|---|---|
| 0 | Start | MCV → Construction Yard | Power Plant |
| 1 | Basic base | Power Plant, Refinery, Barracks | Infantry, Fuel Tankers, Guard Turret, walls |
| 2 | Mechanized | War Factory, Radar Station | Tanks, IFVs, AA vehicles, minimap, drones |
| 3 | Air and long range | Airfield, Helipad, Tech Center | Jets, helicopters, artillery, SAM sites, faction specials |
| 4 | Strategic | Strategic weapon building (needs Tech Center) | One faction superweapon, long cooldown |

## 2. Mechanics

| Mechanic | Status | How it works | Test |
|---|---|---|---|
| Faction names for shared units | ✅ | Same unit, each side's real name (Stinger / Igla) | `test_shared_units_use_each_sides_name` |
| Deterministic sim (lockstep-ready) | ✅ | Integer sim, 15 ticks/s, orders only through Commands | `test_same_seed_and_commands_give_the_same_game` |
| Mirrored fair maps | ✅ | Seeded, point-symmetric, every well and base reachable | `test_map_is_mirrored_and_reachable` |
| Hand-made skirmish maps | ✅ | Data-driven JSON maps under `maps/` (`Crossroads`, `Ridge Line`) loaded deterministically by `MapLoader` alongside `Random`, with integer heights, 3D river bridges (`BridgeView`) and `StartMenu` map picker | `test_handmade_maps_load_mirror_and_reachability`, `test_start_menu_map_picker_wires_through_main_start`, `test_ai_vs_ai_finishes_within_20_min_on_each_handmade_map`, `test_handmade_maps_stay_lockstep_deterministic` |
| MCV deploy | ✅ | MCV unpacks into the Construction Yard | `test_mcv_deploys_into_construction_yard` |
| Oil economy | ✅ | Tankers pump wells, haul crude to a Refinery for credits; wells run dry | `test_build_power_and_refinery_then_harvest_for_credits`, `test_tankers_never_get_stuck_across_many_maps` |
| Wells block ground | ✅ | Pumpjacks block movement and building | `test_wells_block_movement_and_building` |
| Tech tree prerequisites | ✅ | Each def lists the buildings it needs | `test_cannot_build_without_prerequisites_or_far_away` |
| Build radius | ✅ | New buildings must touch your base | `test_cannot_build_without_prerequisites_or_far_away` |
| Production queues | ✅ | One queue per category, pay as it builds, cancel refunds | `test_build_power_and_refinery_then_harvest_for_credits` |
| Power | ✅ | Low power halves production and turns off radar | `test_low_power_halves_production` |
| Rally points | ✅ | New units drive to the building's rally point | `test_rally_point_sends_new_units_there` |
| Armor and warheads | ✅ | Damage % table: bullets, AP, HE, missiles, bombs vs 5 armor types | `test_armor_matters` |
| Attack, attack-move, auto-targeting | ✅ | Units pick the nearest enemy they can hit | `test_tanks_destroy_a_building_and_the_owner_loses` |
| Engineers | ✅ | Capture enemy buildings, fully repair your own | `test_engineer_captures_enemy_building` |
| Air units and AA | ✅ | Only `hits_air` weapons hit aircraft | `test_stealth_halves_air_defense_range` |
| Airfield sorties | ✅ | Jets park (2 per airfield), bomb per pass, fly home, rearm | `test_jet_bombs_a_building_then_flies_home_and_rearms`, `test_airfield_parks_two_jets_only` |
| Stealth | ✅ | Air defense must be twice as close to lock on | `test_stealth_halves_air_defense_range` |
| Splash damage | ✅ | Bombs hit everything near the impact | `test_jet_bombs_a_building_then_flies_home_and_rearms` |
| Skirmish AI | ✅ | Builds, trains, defends, expands, attacks in waves, uses jets, 4 personalities (`rush`/`boom`/`tech`/`turtle`) | `test_ai_beats_a_passive_player`, `test_ai_builds_an_airfield_and_strikes`, `test_each_ai_personality_beats_passive_ai_and_is_distinct` |
| Victory | ✅ | Lose your Construction Yards and MCVs and you lose | `test_tanks_destroy_a_building_and_the_owner_loses` |
| Base defenses | ✅ | Guard turret, AT bunker, SAM site, point defense and walls in Defense tab | `test_guard_turret_shoots_enemy_tank`, `test_bunker_kills_approaching_tank`, `test_sam_site_shoots_down_jet_at_long_range_and_ignores_tanks`, `test_point_defense_kills_drone` |
| Walls | ✅ | Cheap 1-cell barriers (HESCO/concrete) that block ground units | `test_wall_blocks_pathing_and_tanks_can_destroy_it` |
| Repair and sell | ✅ | Repair Depot heals vehicles for credits; repair or sell buildings for half back | `test_repair_depot_heals_damaged_tank_and_charges_credits`, `test_selling_building_refunds_half_and_removes_it` |
| Tech Center (tier 3 gate) | ✅ | Unlocks faction specials, artillery, SAM sites | `test_tech_center_gates_sam_site_and_specialists` |
| Helicopters | ✅ | Hover, free movement, land at a Helipad to rearm | `test_attack_heli_kills_tank_and_returns_to_rearm_when_empty`, `test_helipad_parks_one_heli_only` |
| Artillery | ✅ | Long range, minimum range, splash damage, slow arcing shells (needs radar) | `test_artillery_hits_long_range_and_respects_min_range` |
| Infantry transport | ✅ | IFVs and transport helicopters carry a squad; `HOT_DROP` flies UH-60/Mi-8 to LZ, hover-drops squad under fire with flares, and returns | `test_squad_boards_ifv_rides_and_unloads_elsewhere`, `test_passengers_die_with_carrier`, `test_transport_heli_flies_squad_over_ridge`, `test_transport_hotdrop_sim_and_lockstep_hash` |
| Fog of war / shroud | ✅ | Deterministic per-player sight grid (unseen black shroud, seen grey fog with last-known building ghosts, hidden enemy units); AI respects fog and scouts; fog-aware minimap, Krasukha EW downlink/radar jamming, and spectate/F1 debug toggle | `test_fog_of_war_shroud_seen_ghosts_and_lockstep_hash`, `test_ai_respects_fog_of_war_and_scouts_to_find_enemy`, `test_fog_view_minimap_and_debug_toggle` |
| Neutral oil derricks | ✅ | Mirrored neutral `oil_derrick` structures captured with an engineer for steady passive income; AI captures them too | `test_neutral_oil_derricks_mirror_yield_income_and_ai_captures_them` |
| Support powers | ✅ | Recharging strikes (Tomahawk / Kinzhal) unlocked by Radar Station | `test_support_powers_recharge_with_radar_and_strike_target` |
| Superweapons | ✅ | Tier 4, long cooldown, warning, countdown and minimap ping to the enemy | `test_superweapons_require_tech_center_warn_enemy_and_fire`, `test_b2_carpet_bombs_target_line_and_only_close_aa_hits_it` |
| Veterancy | ✅ | Units earn XP from kills (by victim cost) across 3 ranks (Veteran, Hardened, Elite) with chevrons over the unit and in the stats panel, modest damage/armor/rate bonuses, and slow Elite self-heal | `test_veterancy_xp_ranks_bonuses_elite_heal_and_ui` |
| Wreckage and craters | ✅ | Destroyed vehicles leave darkened charred wrecks with askew turrets that smoke and fade; big explosions leave normal-mapped crater decals | `test_destroyed_vehicles_leave_smoking_wreckage_and_blast_craters` |
| Dual-scale camera and look | ✅ | 4–80 m camera bands with pitch curve (−60° to −15°), subtle yaw, free spectator (`V`: pause, orbit, fly, entity tracking, slow-mo 0.25×, no shake), `zoom_t`-driven post/ACES bloom/DOF/volumetric haze, 5.7× close VFX density, 256-cap persistent marks, and fading LOD transitions | `test_camera_bands_zoom_pitch_and_no_clipping`, `test_free_spectator_camera_toggle_pause_slowmo_orbit_fly_and_no_shake`, `test_post_processing_and_dof_driven_by_presentation_t`, `test_zooming_in_increases_vfx_density_and_battlefield_marks_accumulate`, `test_lod_transitions_fade_and_use_lod0_close_up`, `test_zoom_t_mapping_and_ui_fade_thresholds` |
| Grounded presentation, temperate biome & combat VFX | ✅ | Selectable Desert & Temperate (Eastern-European conifer + natural grass/dirt/gravel) biomes, ACES + HDR bloom, UH-60/Apache `vehicle_pbr` matte olive/grey + feathered motion-blurred rotor discs, soft `smoke_billow.gdshader` smoke & ~9.5 s linger + 10 s fade rotor-wash dust, pinpoint HDR flares with continuous curling smoke ribbons, batched smoke-piercing nameplates, and thin selective 40 m range overlays | `test_zoom_t_mapping_and_ui_fade_thresholds`, `test_rotor_wash_linger_and_fade_timing`, `test_transport_hotdrop_sim_and_lockstep_hash`, `test_temperate_biome_conifers_and_particle_budget`, `test_closeup_smoke_and_vfx_emitters_are_soft_and_capped`, `test_rotor_disc_and_wash_have_zero_rim_alpha_and_linger_fade`, `test_helicopters_use_vehicle_pbr_pipeline_with_panel_lines`, `test_temperate_terrain_avoids_striped_mud_and_range_circles_are_thin_and_selective` |
| Live HUD policy, nameplate declutter, camera motion & building ruins (Phase B) | ✅ | Shared 6-layer `OverlayPolicy` across live HUD, F1 debug toggles, and capture tools (`CINEMATIC_CAPTURE`/`COMMANDER_CAPTURE` with clean recovery and fog-safe EW domes); priority-ordered non-overlapping `NameplateLayout` keeping selected/target/hovered/badge plates crisp with non-hue team/role cues; zero-overshoot `CameraMotion` pan reversal, logarithmic zoom, dynamic near-plane, bridge-deck picking, and dithered conifer crown fade; broken wall-stub & building-palette `BuildingRuinFx` ruins (1 MultiMesh/ruin) | `test_building_ruins_have_broken_stubs_building_palette_and_no_tall_black_box`, `test_nameplate_declutter_reduces_overlaps_and_keeps_selected_and_target_labels`, `test_overlay_policy_shared_by_hud_and_capture_with_independent_toggles`, `test_camera_near_plane_zoom_limits_reversal_tree_fade_and_bridge_picking` |
| Graphics presets & unified lighting (Phase C) | ✅ | Player-selectable `Low`/`Medium`/`High`/`Ultra` `GraphicsSettings` in `StartMenu` and F1 `DebugMenu` persisted in `SaveData` v5 (`SaveStore`, migrating v1–v4 saves; view-only, lockstep hash identical) scaling shadow atlas/cascades/distance, MSAA/FXAA, SSAO/SSIL, volumetric fog, render scale, foliage density, VFX caps, and LOD bias; balanced `WorldLook` sky fill, side-lit sun, grounded shadows, non-milky water, bounded blast exposure, player-accessible Time of Day, and trailer capture unified with live game lighting | `test_graphics_presets_apply_persist_and_migrate_old_saves`, `test_shadow_settings_scale_per_preset_and_zoom`, `test_trailer_capture_shares_world_look_with_no_grade_overrides`, `test_world_look_lighting_sky_fill_and_exposure_bounded_through_blast` |
| Production assets across zoom range (Phase D) | ✅ | Distinct 40 m base building silhouette nodes (Barracks gable/water tower, wider Radar dish/pedestal, Bunker hood/twin ATGM, bold Power/Refinery/War Factory stacks/tanks, ATC/HAS/Satcom/FARP), capped building yellow (≤ 4.5%), roof team trim (≤ 4.0%), and amber status lamps (≤ 2.0%), outward-oriented Pantsir-S1 (`aa_vehicle`) HQ/LOD1 normals, dielectric intact vehicle paint + `canvas_1k_arm.jpg` G-channel roughness + LOD1 parity, operational `TerrainSiteMask` haul roads/aprons/shoulders/drainage + real terrain PBR roughness, conifer road/bridge-approach clearance, military supply dumps replacing `Prop_Cars`, 3D PBR mipmaps across 113 textures, and cheap 12-tri `LOD1ShadowProxy` for 19–44 m infantry grounding | `test_building_function_silhouettes_exist_with_distinct_feature_nodes`, `test_pantsir_normals_face_outward_in_hq_and_lod1`, `test_no_conifer_on_road_or_bridge_approach_cells`, `test_no_civilian_pickup_spawns_in_live_maps`, `test_building_emissive_trim_yellow_caps_pbr_mips_and_infantry_shadow_proxy` |
| Combat effects weight & surface response (Phase E) | ✅ | View-only sim-event-driven impact arrival sync (`ImpactFx` + `ProjectileFx` callbacks), 30/60 fps-safe localized HDR impact cores (`>= 2` frames) and preset-capped `OmniLight3D` pool (`2/4/6/8` with impact-over-muzzle priority), TAA-resilient spark bursts, surface-matched angular mesh ejecta (`CombatSurface` + `VfxEjectaAssets` + `BattlefieldMarks`: armor shards/sparks, concrete/asphalt chips, sand/soil clods, bridge deck landing, preset chunk/lifetime caps and distant culling), tighter decelerating surface dust fronts with per-puff plume density variation, unified `CombatSurface.SCENE_WIND` across all smoke/aftermath emitters, surface/speed/wheel-vs-track vehicle dust and water-spray rotor wash (`CombatVfx`, `RotorWashFx`), and pan-consistent wrecks/ruins/craters (lockstep hash unchanged) | `test_surface_matched_dust_wheel_vs_track_and_water_rotor_wash`, `test_light_pool_cap_scales_per_preset_with_impact_priority`, `test_fragment_counts_shapes_and_debris_lifetime_caps_per_preset`, `test_one_frame_impact_flash_survives_at_30fps_and_60fps`, `test_effects_driven_by_sim_events_only_and_lockstep_unchanged`, `test_aftermath_ruins_wrecks_craters_and_debris_persist_across_camera_pan` |
| Packaged acceptance, Low shadow bias, CPU perf headroom & fog isolation (Phase F1) | ✅ | Per-preset `WorldLook`/`GraphicsSettings` shadow bias scaling eliminating Low-preset 1024-atlas terrain shadow-acne striping while preserving tight High/Ultra contact bias; O(N) tick-cached `RockCoverOverlay`, Y-band spatial `NameplateLayout` bucketing, batched `TacticalNameplates` compact glyphs, and strategic-zoom staggered `SquadAnimator` animation LOD + fog-hidden `AnimationPlayer` pause (`202`-unit 1080p High `75.2 fps`); complete opposing-viewpoint Fog-of-War isolation across units, `LOD1ShadowProxy`, muzzle lights, non-superweapon strikes, ruins (`WreckageFx.sync_fog`), EW domes, and `TacticalOverlay3D` objective rings; and Crossroads bridge capture/overlay toggle invariance | `test_low_preset_shadow_bias_prevents_terrain_acne_and_keeps_high_tight`, `test_rock_cover_overlay_cached_o_n_and_squad_anim_lod_and_fog_pause`, `test_fog_of_war_isolates_units_shadows_lights_trails_nameplates_ruins_and_ew_domes`, `test_capture_overlay_toggle_leaves_world_state_and_commands_intact_on_bridge` |
| Verified-game recapture, building LOD overlap & RockCoverView overlay sync (Phase F2) | ✅ | Full-opacity LOD0/LOD1 overlap in `BuildingMaterials` eliminating the 30 m custom-PBR fade hole across High and Low presets; `RockCoverView` synced to `OverlayPolicy.range_rings_alpha()` for clean cinematic capture and live toggle parity; `tools/record_trailer.gd` & `tools/trailer_shots_*.gd` locked to default `High` preset and shared `WorldLook` with zero scripted bonus blasts, fake scars, hidden props, or post-grading, deterministic Crossroads commander-to-bridge continuity (`s04 -> s05`), and sequence-time overlay fades with verified abort/scrub recovery | `test_building_lod_overlap_prevents_30m_fade_hole_across_presets`, `test_rock_cover_view_respects_overlay_policy_and_restores_in_live_play`, `test_overlay_policy_sequence_fade_scrub_hard_cut_and_abort_recovery`, `test_trailer_bridge_story_determinism_and_no_fake_world_cheats` |
| Expansion tension and forward refineries | ✅ | Tiered oil fields (base 85–105 drying ~6–8 min, expansions 145–190, center 210–260, richer derricks); forward refineries beside explored wells and $2000 MCVs; fog-honest AI expansion & defense | `test_map_oil_tiers_and_derrick_richness`, `test_forward_refinery_requires_explored_oil_and_grants_defense_build_radius`, `test_ai_expands_on_purpose_and_defends_expansion_under_fog` |
| AI personalities | ✅ | Four distinct personalities (`rush`, `boom`, `tech`, `turtle`) chosen by seed (`auto`) or Start Menu; lockstep deterministic | `test_each_ai_personality_beats_passive_ai_and_is_distinct`, `test_personalities_and_expansion_stay_lockstep_deterministic` |
| AI difficulty & new-player polish | ✅ | Deterministic Easy/Normal/Hard difficulty in `StartMenu` & `AiDifficulty` (Normal gates attacks until 6:00 and strikes until 8:00; Hard keeps full pressure); consecutive HUD toast merging `(xN)` & building-ready text; muted Russian EMR/Ratnik uniform | `test_difficulty_gates_normal_and_easy_attacks_and_strikes_while_hard_keeps_pressure`, `test_hud_merges_consecutive_toasts_and_names_ready_building`, `test_russian_emr_uniform_is_desaturated_olive_and_distinct_from_us_ocp` |
| Early / mid / late progression | ✅ | Early mech (IFV/Scout/MCV) → mid Radar (MBTs/arty/drones) → late Tech Center/Air/Tier 4; multi-factory production scaling; balanced Abrams vs T-90M | `test_early_mid_late_progression_and_abrams_vs_t90m_balance` |
| Audio mix, adaptive music & faction radio | ✅ | Bus graph (`Master` > `Music`/`MusicDuck`, `SFX` > `Weapons`/`Explosions`/`Ambience`/`UI`, `Radio`), F1 dB mixer, ~6 dB explosion/radio ducking, smooth Menu/Calm/Combat cross-fading music, biome wind/birds & fight-scaled distant artillery/small-arms bed, 4–80 m positional 3D combat SFX, throttled US/Russia non-voice radio tones & warnings | `test_audio_bus_layout_hierarchy_effects_and_debug_sliders`, `test_every_audio_file_exists_loads_and_is_credited`, `test_audio_throttling_cooldowns_voice_cap_and_3d_attenuation`, `test_adaptive_music_ducking_and_biome_battle_ambience` |
| Unit audio feedback (voices) | ✅ | Data-driven spoken selection & order confirmation lines (`data/audio/unit_voice.json`, `UnitVoice`) for US (English), Russia (Russian) & Iran (Persian) across infantry, vehicle, air & building classes (219 OGGs, all < 1.5 s, shuffle-bag non-repeat, single representative group line, micro-order & shift-queue throttles, `UnitVoice` bus under `Radio`, explosion ducking, F1 slider/toggle & StartMenu toggle; Sim/lockstep untouched) | `test_unit_voice_selection_orders_classes_and_factions`, `test_unit_voice_variation_shuffle_bag_and_group_representative`, `test_unit_voice_throttles_micro_orders_and_shift_queue`, `test_unit_voice_toggle_and_mixer_bus_controls`, `test_unit_voice_assets_exist_under_1_5s_credited_and_lockstep_unchanged` |
| Data-driven unit roster | ✅ | Unit & building definitions live in `data/units/*.json` (`shared`, `usa`, `russia`, `iran`, `poland`, `ukraine`, `china`, `uk`, `france`, `germany`, `turkey`, `india`, `north_korea`, `belarus`) and load deterministically into integer `Rules` via `RulesLoader` with strict integer validation and `extends` inheritance; `ModelRoles` maps every unit to a class-matched model role and scale | `test_data_driven_roster_matches_golden_baseline`, `test_data_driven_roster_preserves_lockstep_hash`, `test_bad_unit_data_file_fails_with_clear_message`, `test_nations2_all_data_files_load_and_total_at_least_150`, `test_every_unit_model_role_class_matches_data_class`, `test_loitering_and_batch_munitions_use_small_drone_models`, `test_model_role_scales_and_combat_vehicle_classes` |
| Rock outcrop cover | ✅ | Ground units adjacent to a `ROCK` cell take 60% (infantry) or 75% (vehicles) direct-fire damage when a `ROCK` cell lies on the integer line from shooter to target within 2 cells (`SimCover`; never blocks LOS; air, artillery, strikes, splash, buildings and aircraft excluded); lightweight AI infantry cover nudge, faint rock edges (`RockCoverView`), active cover shield pip and selection `COVER` tooltip (`RockCoverOverlay`) | `test_rock_cover_reduces_direct_fire_for_infantry_and_vehicles`, `test_rock_cover_ignores_rock_behind_to_side_or_far_away`, `test_rock_cover_excluded_for_air_artillery_strikes_splash_buildings_and_aircraft`, `test_rock_cover_ai_nudge_view_edges_selection_tooltip_and_determinism` |

### Detail level (target: the Systemic War comp, see `docs/COMP_SYSTEMIC_WAR.md`)

| Mechanic | Status | How it works | Test |
|---|---|---|---|
| Detail: vehicle models | ✅ | Turret and gun nodes that aim at the target; recoil; hull keeps its own facing; upgraded 120mm Abrams & T-90M guns and details | `test_vehicle_turrets_split_aim_toward_target_and_recoil_on_shot`, `test_abrams_and_t90m_have_kitbashed_guns_hierarchy_and_vehicle_pbr` |
| Detail: infantry squads | ✅ | 6 (rifles) / 3 (teams) animated US (coyote/multicam) & Russia (EMR green) soldiers with anatomical MakeHuman CC0 heads, 2K SSS skin/normal/pore shaders, 5 facial morphs + per-soldier variation, 800k-tri baked gear, faded LOD0/LOD1, weapon props, and per-HP casualties | `test_infantry_squad_shows_soldiers_for_hp_with_weapons_and_animations`, `test_two_hundred_soldiers_share_animation_library_and_materials`, `test_kitbashed_soldiers_meet_budget_have_lod1_and_two_handed_animations`, `test_infantry_heads_meet_lod_budgets_and_have_facial_variants`, `test_infantry_skin_shader_has_sss_normals_and_faded_lod`, `test_infantry_squad_produces_varied_faces_and_skin_within_one_squad` |
| Detail: infantry animation variation | ✅ | View-only seeded per-soldier phase offsets (applied on every Run/Idle entry), ±8% playback-rate spread, heading/stride sway jitter, and loose asymmetric squad offsets (`SquadAnimator`, Sim/lockstep untouched) | `test_squad_soldiers_vary_anim_phase_playback_rate_and_spread` |
| Detail: biome infantry uniforms | ✅ | `InfantryMaterials` + `infantry_gear.gdshader` switch US squads to green-dominant woodland/OCP (LOD0 + LOD1) with damp earth boot grime on Temperate while Desert keeps warm tan OCP and Russia keeps EMR green | `test_infantry_uniforms_follow_biome_and_keep_lockstep_hash` |
| Weapon systems | ✅ | Several weapons per unit (main gun + MG), each with damage, penetration, range, aim time, burst; armor value | `test_tank_mg_kills_infantry_while_main_gun_hits_vehicle`, `test_penetration_below_armor_does_little_or_no_damage` |
| Suppression | ✅ | Infantry under heavy fire get pinned: slower, slower fire rate, decays out of fire | `test_suppressed_infantry_moves_slower_fires_slower_and_recovers` |
| Detail: map props and ground cover | ✅ | Seeded view-only MultiMesh grass/scrub, boulders, sandbags, hedgehogs, razor wire, fences, military fuel drum clusters, ammo crate stacks, concrete barriers, lamp posts, and central ruined buildings off paths | `test_map_props_and_ground_cover_are_seeded_multimeshed_and_off_paths`, `test_no_civilian_pickup_spawns_in_live_maps` |
| Real-place maps | ✅ | Hand-made maps inspired by real places (`Oil Terminal` coastal tank farm/refinery/piers with two land approaches per side; `Airbase` abandoned military airfield with 120 m runway kill zone, hardened aircraft shelters, ATC towers, perimeter fence, and rich airfield oil) plus modular LOD0/LOD1 concrete-and-asphalt road bridges (`BridgeView`, `MapLandmarksView`) | `test_real_place_maps_load_symmetry_reachability_and_landmarks`, `test_modular_bridge_has_lod0_under_8k_lod1_piers_ramps_and_deck_height`, `test_ai_vs_ai_finishes_within_20_min_on_real_place_maps`, `test_real_place_maps_stay_lockstep_deterministic` |
| Unit stats panel | ✅ | Selected unit shows cost, armor, sight, speed and each weapon's numbers | `test_unit_stats_panel_lists_stats_and_weapons` |
| Military command UI and HUD | ✅ | Dark industrial StyleBox theme, 3D-rendered portrait icons, 6-tab production with progressive-disclosure detail card, queue strip & cancel refunds, collapsible selection intel, spectate scoreboard, and order/shift-preview feedback | `test_ui_theme_applied_to_sidebar_hud_and_spectate_controls`, `test_sidebar_queue_cancel_refunds_and_selection_panel_updates`, `test_order_feedback_shift_preview_and_attack_lines`, `test_sidebar_progressive_disclosure_detail_card_via_real_input` |
| End-to-end real-input playthrough | ✅ | Windowed (`tools/playthrough_bot.gd`) and headless real-input bot exercising start menu, camera controls, MCV deploy, base building, queue/cancel refunds, box select, move/attack-move, groups, Shift+click, stop, rally, spectator/cinematic, and 3-min stability | `test_full_human_playthrough_via_real_input`, `test_queuing_unit_keeps_tile_stable_for_second_click_and_edge_pan_tracks_motion` |


## 3. Units and buildings

`ID` is the id in `Rules` (planned ids are proposals). "Unique" rows exist
for one faction only. Iran (third faction) comes after the US and Russia are complete.

### Buildings

| ID | United States | Russia | Tier | Role | Status | Model role | Model | Test |
|---|---|---|---|---|---|---|---|---|
| `construction_yard` | Construction Yard | Construction Yard | 0 | Builds every structure | ✅ | `construction_yard` | ✅ | `test_mcv_deploys_into_construction_yard`, `test_priority_buildings_meet_lod_budget_and_footprint_fill` |
| `power_plant` | Power Plant | Power Plant | 1 | +100 power | ✅ | `power_plant` | ✅ | `test_build_power_and_refinery_then_harvest_for_credits`, `test_building_team_trim_is_thin_and_driven_by_presentation`, `test_building_status_hooks_drive_power_and_production_visuals` |
| `refinery` | Refinery | Refinery | 1 | Turns crude into credits, comes with a tanker | ✅ | `refinery` | ✅ | `test_build_power_and_refinery_then_harvest_for_credits`, `test_building_status_hooks_drive_power_and_production_visuals` |
| `barracks` | Barracks | Barracks | 1 | Trains infantry | ✅ | `barracks` | ✅ | `test_cannot_build_without_prerequisites_or_far_away`, `test_building_status_hooks_drive_power_and_production_visuals` |
| `guard_turret` | Guard Turret | Guard Turret | 1 | Anti-vehicle base defense | ✅ | `guard_turret` | ✅ | `test_guard_turret_shoots_enemy_tank`, `test_upgraded_defense_and_repair_depot_models_and_turret_aim` |
| `wall` | HESCO Barrier | Concrete Barrier | 1 | Blocks ground units | ✅ | `wall_barrier` | ✅ | `test_wall_blocks_pathing_and_tanks_can_destroy_it` |
| `bunker` | Javelin Bunker | Kornet Bunker | 1 | Garrisoned anti-tank defense | ✅ | `bunker` | ✅ | `test_bunker_kills_approaching_tank`, `test_priority_buildings_meet_lod_budget_and_footprint_fill` |
| `war_factory` | War Factory | War Factory | 2 | Builds vehicles | ✅ | `war_factory` | ✅ | `test_ai_beats_a_passive_player`, `test_building_status_hooks_drive_power_and_production_visuals` |
| `radar` | Radar Station | Radar Station | 2 | Minimap; unlocks advanced units | ✅ | `radar` | ✅ | `test_ai_beats_a_passive_player`, `test_building_status_hooks_drive_power_and_production_visuals` |
| `repair_depot` | Repair Depot | Repair Depot | 2 | Repairs vehicles parked on it | ✅ | `repair_depot` | ✅ | `test_repair_depot_heals_damaged_tank_and_charges_credits`, `test_upgraded_defense_and_repair_depot_models_and_turret_aim` |
| `airfield` | Airfield | Airfield | 3 | Parks and rearms two jets | ✅ | `airfield` | ✅ | `test_airfield_parks_two_jets_only`, `test_priority_buildings_meet_lod_budget_and_footprint_fill` |
| `helipad` | Helipad | Helipad | 3 | Builds and rearms helicopters | ✅ | `helipad` | ✅ | `test_helipad_parks_one_heli_only`, `test_priority_buildings_meet_lod_budget_and_footprint_fill` |
| `tech_center` | Tech Center | Tech Center | 3 | Unlocks specials and long-range weapons | ✅ | `tech_center` | ✅ | `test_tech_center_gates_sam_site_and_specialists`, `test_priority_buildings_meet_lod_budget_and_footprint_fill` |
| `sam_site` | Patriot Battery | S-400 Triumf | 3 | Long-range air defense | ✅ | `sam_launcher` / `sam_site` | ✅ | `test_sam_site_shoots_down_jet_at_long_range_and_ignores_tanks`, `test_priority_buildings_meet_lod_budget_and_footprint_fill`, `test_faction_specific_model_roles_map_distinct_us_and_russia_assets` |
| `point_defense` | C-RAM (Phalanx) | Tor-M2 | 3 | Short-range AA, shoots down drones and missiles | ✅ | `point_defense_us` / `point_defense_ru` | ✅ | `test_point_defense_kills_drone`, `test_upgraded_defense_and_repair_depot_models_and_turret_aim` |
| `strategic_us` | Strategic Command (unique) | — | 4 | B-2 Spirit strike: stealth bomber carpet-bombs a target | ✅ | `command_center` | 🟡 radome | `test_superweapons_require_tech_center_warn_enemy_and_fire`, `test_b2_carpet_bombs_target_line_and_only_close_aa_hits_it` |
| `strategic_ru` | — | Iskander-M Site (unique) | 4 | Ballistic missile strike on a target | ✅ | `ballistic_launcher` | ✅ | `test_superweapons_require_tech_center_warn_enemy_and_fire`, `test_sketchfab_vehicles_and_aircraft_meet_budgets_and_node_hierarchies` |
| `oil_derrick` | Oil Derrick (neutral) | Oil Derrick (neutral) | 0 | Capturable map structure giving steady passive income | ✅ | `oil_derrick` | ✅ | `test_neutral_oil_derricks_mirror_yield_income_and_ai_captures_them` |

### Infantry

| ID | United States | Russia | Tier | Role | Status | Model role | Model | Test |
|---|---|---|---|---|---|---|---|---|
| `rifleman` | Rifle Squad (M4) | Motor Rifle Squad (AK-12) | 1 | Cheap screen, anti-infantry | ✅ | `soldier_us` / `soldier_ru` + `weapon_m4a1`/`weapon_m249`/`weapon_ak12`/`weapon_ak74m`/`weapon_pkm` | ✅ | `test_ai_beats_a_passive_player`, `test_infantry_weapons_meet_budget_share_1k_atlas_and_attach_to_hand_bone` |
| `rocket_soldier` | Javelin Team | Kornet Team | 1 | Anti-tank | ✅ | `soldier_us` / `soldier_ru` + `weapon_javelin`/`weapon_kornet` | ✅ | `test_armor_matters`, `test_infantry_weapons_meet_budget_share_1k_atlas_and_attach_to_hand_bone` |
| `aa_soldier` | Stinger Team | Igla Team | 1 | Anti-air | ✅ | `soldier_us` / `soldier_ru` + `weapon_stinger`/`weapon_igla` | ✅ | `test_aa_team_shoots_aircraft_but_not_tanks`, `test_infantry_weapons_meet_budget_share_1k_atlas_and_attach_to_hand_bone` |
| `engineer` | Combat Engineer | Sapper | 1 | Capture and repair | ✅ | `soldier_us` / `soldier_ru` | ✅ | `test_engineer_captures_enemy_building` |
| `sniper` | Sniper Team (M2010) | Sniper Team (SV-98) | 2 | Long-range anti-infantry marksmen | ✅ | `soldier_us` / `soldier_ru` + `weapon_m110`/`weapon_svd` | ✅ | `test_sniper_kills_rifle_squad_before_it_can_get_in_range`, `test_infantry_weapons_meet_budget_share_1k_atlas_and_attach_to_hand_bone` |
| `delta` | Delta Operators (unique) | — | 3 | Demolish buildings with charges | ✅ | `soldier_us` | ✅ | `test_delta_destroys_enemy_war_factory_with_demolition_charge` |
| `spetsnaz` | — | Spetsnaz (unique) | 3 | Infiltrate: sabotage power or steal credits | ✅ | `soldier_ru` | ✅ | `test_spetsnaz_steals_half_of_enemy_credits_from_refinery`, `test_spetsnaz_blackouts_enemy_power_for_sixty_seconds` |

### Vehicles

| ID | United States | Russia | Tier | Role | Status | Model role | Model | Test |
|---|---|---|---|---|---|---|---|---|
| `mcv` | MCV | MCV | 2 | Deploys a new Construction Yard | ✅ | `mcv` | ✅ | `test_mcv_deploys_into_construction_yard` |
| `tanker` | Fuel Tanker | Fuel Tanker | 1 | Pumps and hauls oil | ✅ | `fuel_tanker` | ✅ | `test_tankers_never_get_stuck_across_many_maps` |
| `scout_car` | JLTV | Tigr-M | 2 | Fast scout, machine gun | ✅ | `recon` / `recon_ru` | ✅ | `test_scout_car_beats_infantry_but_loses_to_a_tank`, `test_faction_specific_model_roles_map_distinct_us_and_russia_assets` |
| `ifv` | M2 Bradley | BMP-3 | 2 | Fast autocannon vehicle; carries one squad | ✅ | `ifv` / `ifv_ru` | ✅ | `test_ifv_beats_infantry_and_loses_to_tank`, `test_squad_boards_ifv_rides_and_unloads_elsewhere`, `test_faction_specific_model_roles_map_distinct_us_and_russia_assets`, `test_sketchfab_vehicles_and_aircraft_meet_budgets_and_node_hierarchies` |
| `abrams` | M1A2 Abrams | — | 2 | US main battle tank | ✅ | `tank_urban` | ✅ | `test_tanks_destroy_a_building_and_the_owner_loses` |
| `t90m` | — | T-90M Proryv | 2 | Russian main battle tank | ✅ | `tank_heavy` | ✅ | `test_ai_beats_a_passive_player` |
| `mshorad` | M-SHORAD Stryker | — | 2 | US mobile air defense | ✅ | `aa_vehicle_us` | ✅ | `test_mshorad_shoots_su34` |
| `pantsir` | — | Pantsir-S1 | 2 | Russian mobile air defense | ✅ | `aa_vehicle` | ✅ | `test_stealth_halves_air_defense_range`, `test_sketchfab_vehicles_and_aircraft_meet_budgets_and_node_hierarchies` |
| `rocket_artillery` | M142 HIMARS | — | 3 | US long-range precision rockets | ✅ | `rocket_artillery` | ✅ | `test_artillery_hits_long_range_and_respects_min_range`, `test_sketchfab_vehicles_and_aircraft_meet_budgets_and_node_hierarchies` |
| `howitzer` | — | 2S19 Msta-S | 3 | Russian self-propelled artillery | ✅ | `howitzer_sp` | ✅ | `test_howitzer_bombards_at_long_range_with_splash` |
| `tos1` | — | TOS-1A Solntsepyok (unique) | 3 | Thermobaric rockets that flatten infantry and bases | ✅ | `tos1a` | ✅ | `test_tos1_flattens_infantry_with_huge_splash`, `test_sketchfab_vehicles_and_aircraft_meet_budgets_and_node_hierarchies`, `test_faction_specific_model_roles_map_distinct_us_and_russia_assets` |
| `ew_truck` | — | Krasukha EW (unique) | 3 | Jams drones and radar nearby | ✅ | `command_vehicle` | 🟡 armored comms + EW dish | `test_ew_truck_jams_reaper_drones_and_blinds_enemy_radar` |
| `m10_booker` | M10 Booker | — | 2 | Fast 105 mm light fire-support tank | ✅ | `tank_light` | 🟡 stand-in | `test_nations2_all_data_files_load_and_total_at_least_150`, `test_nations2_skirmish_ai_builds_new_units_for_each_faction` |
| `stryker_dragoon` | Stryker Dragoon | — | 2 | Fast 8×8 wheeled 30 mm IFV; carries 1 squad | ✅ | `ifv_wheeled` | 🟡 stand-in | `test_nations2_all_data_files_load_and_total_at_least_150`, `test_nations2_skirmish_ai_builds_new_units_for_each_faction`, `test_every_unit_model_role_class_matches_data_class` |
| `m109a7` | M109A7 Paladin | — | 3 | Tracked US 155 mm self-propelled howitzer | ✅ | `m109a7` | ✅ | `test_nations2_all_data_files_load_and_total_at_least_150`, `test_nations2_skirmish_ai_builds_new_units_for_each_faction`, `test_realmodels1_vehicles_and_aircraft_meet_budgets_and_hierarchies`, `test_realmodels1_unit_to_role_mappings` |
| `avenger` | AN/TWQ-1 Avenger | — | 2 | Fast wheeled Stinger + .50 cal mobile AA truck | ✅ | `aa_vehicle_us` | 🟡 stand-in | `test_nations2_all_data_files_load_and_total_at_least_150`, `test_nations2_skirmish_ai_builds_new_units_for_each_faction`, `test_model_role_scales_and_combat_vehicle_classes` |
| `t14_armata` | — | T-14 Armata | 3 | Next-gen Russian heavy MBT with 2A82-1M 125 mm gun | ✅ | `t14_armata` | ✅ | `test_nations2_all_data_files_load_and_total_at_least_150`, `test_nations2_skirmish_ai_builds_new_units_for_each_faction`, `test_realmodels1_vehicles_and_aircraft_meet_budgets_and_hierarchies`, `test_realmodels1_unit_to_role_mappings` |
| `bmpt` | — | BMPT Terminator | 3 | Tank-chassis twin-30 mm + Ataka fire-support vehicle | ✅ | `bmpt` | ✅ | `test_nations2_all_data_files_load_and_total_at_least_150`, `test_nations2_skirmish_ai_builds_new_units_for_each_faction`, `test_realmodels1_vehicles_and_aircraft_meet_budgets_and_hierarchies`, `test_realmodels1_unit_to_role_mappings` |
| `malka` | — | 2S7M Malka | 3 | Heavy 203 mm long-range siege artillery | ✅ | `howitzer_sp` | 🟡 stand-in | `test_nations2_all_data_files_load_and_total_at_least_150`, `test_nations2_skirmish_ai_builds_new_units_for_each_faction` |
| `tor_m2` | — | Tor-M2 | 2 | Tracked vertical-launch short-range SAM vehicle | ✅ | `tor_m2` | ✅ | `test_nations2_all_data_files_load_and_total_at_least_150`, `test_nations2_skirmish_ai_builds_new_units_for_each_faction`, `test_every_unit_model_role_class_matches_data_class`, `test_realmodels1_vehicles_and_aircraft_meet_budgets_and_hierarchies`, `test_realmodels1_unit_to_role_mappings` |

### Aircraft

| ID | United States | Russia | Tier | Role | Status | Model role | Model | Test |
|---|---|---|---|---|---|---|---|---|
| `reaper` | MQ-9 Reaper (unique) | — | 2 | Armed recon drone | ✅ | `attack_drone` | ✅ | `test_ai_beats_a_passive_player`, `test_sketchfab_vehicles_and_aircraft_meet_budgets_and_node_hierarchies` |
| `geran` | — | Geran-2 swarm (unique) | 2 | Cheap one-way attack drones, launched in fives | ✅ | `loitering_munition` | ✅ | `test_geran_launches_in_fives_explodes_on_impact_and_aa_counters_it`, `test_sketchfab_vehicles_and_aircraft_meet_budgets_and_node_hierarchies` |
| `attack_heli` | AH-64 Apache | Ka-52 Alligator | 3 | Tank hunter, hovers, rearms at the Helipad | ✅ | `attack_helicopter` / `attack_heli_ru` | ✅ | `test_attack_heli_kills_tank_and_returns_to_rearm_when_empty`, `test_aa_team_and_pantsir_shoot_helis`, `test_realmodels1_vehicles_and_aircraft_meet_budgets_and_hierarchies`, `test_realmodels1_unit_to_role_mappings` |
| `transport_heli` | UH-60 Black Hawk | Mi-8 | 3 | Carries a squad anywhere | ✅ | `transport_helicopter` / `transport_heli_ru` | ✅ | `test_transport_heli_flies_squad_over_ridge`, `test_faction_specific_model_roles_map_distinct_us_and_russia_assets` |
| `f35` | F-35A Lightning II (unique) | — | 3 | Stealth strike jet | ✅ | `stealth_fighter` | ✅ | `test_jet_bombs_a_building_then_flies_home_and_rearms` |
| `su34` | — | Su-34 Fullback (unique) | 3 | Armored strike jet, 3 bombs | ✅ | `fighter_alt` | ✅ | `test_ai_builds_an_airfield_and_strikes` |
| `b2` | B-2 Spirit (unique, via Strategic Command) | — | 4 | Stealth bomber superweapon | ✅ | `stealth_bomber` | ✅ | `test_b2_carpet_bombs_target_line_and_only_close_aa_hits_it`, `test_sketchfab_vehicles_and_aircraft_meet_budgets_and_node_hierarchies` |
| `switchblade600` | Switchblade 600 | — | 2 | Four fast precision anti-armor loitering munitions | ✅ | `loitering_munition` | 🟡 stand-in (small 0.80 m) | `test_nations2_all_data_files_load_and_total_at_least_150`, `test_nations2_skirmish_ai_builds_new_units_for_each_faction`, `test_loitering_and_batch_munitions_use_small_drone_models` |
| `ah1z` | AH-1Z Viper | — | 3 | Fast agile USMC attack helicopter (6 Hellfires) | ✅ | `attack_helicopter` | 🟡 stand-in | `test_nations2_all_data_files_load_and_total_at_least_150`, `test_nations2_skirmish_ai_builds_new_units_for_each_faction` |
| `f15ex` | F-15EX Eagle II | — | 3 | Heavy 4-bomb non-stealth strike eagle | ✅ | `f15ex` | ✅ | `test_nations2_all_data_files_load_and_total_at_least_150`, `test_nations2_skirmish_ai_builds_new_units_for_each_faction`, `test_realmodels1_vehicles_and_aircraft_meet_budgets_and_hierarchies`, `test_realmodels1_unit_to_role_mappings` |
| `lancet3` | — | Lancet-3 Swarm | 2 | Four fast anti-armor shaped-charge loitering drones | ✅ | `loitering_munition` | 🟡 stand-in (small 0.85 m) | `test_nations2_all_data_files_load_and_total_at_least_150`, `test_nations2_skirmish_ai_builds_new_units_for_each_faction`, `test_loitering_and_batch_munitions_use_small_drone_models` |
| `mi28nm` | — | Mi-28NM Havoc | 3 | Armored Russian night-hunter gunship with LMUR ATGMs | ✅ | `attack_helicopter` | 🟡 stand-in | `test_nations2_all_data_files_load_and_total_at_least_150`, `test_nations2_skirmish_ai_builds_new_units_for_each_faction` |
| `su57` | — | Su-57 Felon | 3 | Russian 5th-generation stealth strike fighter | ✅ | `su57` | ✅ | `test_nations2_all_data_files_load_and_total_at_least_150`, `test_nations2_skirmish_ai_builds_new_units_for_each_faction`, `test_realmodels1_vehicles_and_aircraft_meet_budgets_and_hierarchies`, `test_realmodels1_unit_to_role_mappings` |

### Iran (third skirmish faction — asymmetric missiles, drones and irregulars)

23 Iran-specific units and structures defined in `data/units/iran.json` (plus Iran-localized shared structures and units, Radar support power `qiam_strike`, and Tier-4 `shahab3` ballistic superweapon). Existing manifest roles are used as stand-ins except `shahed136` (shares the real Geran-2/Shahed-136 `loitering_munition` model).

| ID | Name | Tier | Role | Status | Model role | Model | Test |
|---|---|---|---|---|---|---|---|
| `basij_militia` | Basij Militia | 1 | Ultra-cheap irregular rifle + light RPG swarm infantry | ✅ | `soldier_ru` | 🟡 stand-in | `test_iran_roster_loads_plays_and_builds_all_models` |
| `irgc_infantry` | IRGC Ground Force | 1 | Core Iranian rifle + PKM squad (replaces `rifleman`) | ✅ | `soldier_ru` | 🟡 stand-in | `test_iran_roster_loads_plays_and_builds_all_models` |
| `toophan_team` | Toophan ATGM Team | 1 | Cheap tandem-warhead anti-tank team (replaces `rocket_soldier`) | ✅ | `soldier_ru` | 🟡 stand-in | `test_iran_roster_loads_plays_and_builds_all_models` |
| `quds_commando` | Quds Force Saboteur | 3 | Fast Tier-3 building demolition commando | ✅ | `soldier_ru` | 🟡 stand-in | `test_iran_roster_loads_plays_and_builds_all_models` |
| `zu23_technical` | ZU-23 Technical | 2 | Fast twin-23 mm gun truck; shreds infantry & drones (replaces `scout_car`) | ✅ | `recon_ru` | 🟡 stand-in | `test_iran_roster_loads_plays_and_builds_all_models` |
| `boragh_ifv` | Boragh IFV | 2 | Affordable tracked 23 mm + Toophan IFV; carries 1 squad (replaces `ifv`) | ✅ | `apc_tracked` | 🟡 stand-in | `test_iran_roster_loads_plays_and_builds_all_models` |
| `zulfiqar` | Zulfiqar-3 Tank | 2 | Cheap mass-producible medium MBT with lighter armor | ✅ | `tank_light` | 🟡 stand-in | `test_iran_roster_loads_plays_and_builds_all_models` |
| `karrar` | Karrar MBT | 3 | Upgraded Iranian heavy tank with 125 mm gun & barrel ATGM | ✅ | `tank_heavy` | 🟡 stand-in | `test_iran_roster_loads_plays_and_builds_all_models` |
| `fajr5` | Fajr-5 MLRS | 2 | Mobile 333 mm saturation rocket artillery truck | ✅ | `rocket_artillery` | 🟡 stand-in | `test_iran_roster_loads_plays_and_builds_all_models` |
| `fateh110` | Fateh-110 TEL | 3 | Road-mobile tactical ballistic missile launcher | ✅ | `ballistic_launcher` | 🟡 stand-in | `test_iran_roster_loads_plays_and_builds_all_models` |
| `shahed136` | Shahed-136 Swarm | 2 | Six cheap one-way attack drones launched per War Factory build | ✅ | `loitering_munition` | ✅ | `test_iran_roster_loads_plays_and_builds_all_models` |
| `mohajer6` | Mohajer-6 UCAV | 2 | Armed recon drone with Qaem-5 guided munitions | ✅ | `tb2_bayraktar` | 🟡 stand-in | `test_iran_roster_loads_plays_and_builds_all_models`, `test_realmodels1_unit_to_role_mappings` |
| `ababil3` | Ababil-3 Drone | 2 | Cheap early-tier recon and harassment drone | ✅ | `tb2_bayraktar` | 🟡 stand-in | `test_iran_roster_loads_plays_and_builds_all_models`, `test_realmodels1_unit_to_role_mappings` |
| `kowsar` | HESA Kowsar | 3 | Light, cheap domestic strike jet (2 guided bombs) | ✅ | `fighter_alt` | 🟡 stand-in | `test_iran_roster_loads_plays_and_builds_all_models` |
| `bavar373` | Bavar-373 SAM | 3 | Long-range strategic SAM battery (replaces `sam_site`) | ✅ | `sam_site` | 🟡 stand-in | `test_iran_roster_loads_plays_and_builds_all_models` |
| `strategic_ir` | Missile City Silo | 4 | Tier-4 hardened silo unlocking Shahab-3 ballistic superweapon | ✅ | `ballistic_launcher` | 🟡 stand-in | `test_iran_roster_loads_plays_and_builds_all_models` |
| `arash2` | Arash-2 Drone | 3 | Three heavy long-range strike drones with oversized warheads | ✅ | `loitering_munition` | 🟡 stand-in (small 1.15 m) | `test_nations2_all_data_files_load_and_total_at_least_150`, `test_nations2_skirmish_ai_builds_new_units_for_each_faction`, `test_loitering_and_batch_munitions_use_small_drone_models` |
| `kowsar_mlrs` | Kowsar MLRS | 2 | Light, fast-firing mobile 122 mm rocket artillery truck | ✅ | `rocket_artillery` | 🟡 stand-in | `test_nations2_all_data_files_load_and_total_at_least_150`, `test_nations2_skirmish_ai_builds_new_units_for_each_faction` |
| `sayyad_sam` | Sayyad Tactical SAM | 2 | Mobile Khordad-15 / Sayyad-3 medium-range SAM vehicle | ✅ | `sam_launcher` | 🟡 stand-in | `test_nations2_all_data_files_load_and_total_at_least_150`, `test_nations2_skirmish_ai_builds_new_units_for_each_faction` |
| `raad2` | Raad-2 155 mm SPH | 2 | Tracked Iranian 155 mm self-propelled howitzer | ✅ | `m109a7` | 🟡 stand-in | `test_nations2_all_data_files_load_and_total_at_least_150`, `test_nations2_skirmish_ai_builds_new_units_for_each_faction`, `test_realmodels1_unit_to_role_mappings` |
| `toufan_mrap` | Toofan MRAP | 2 | Armored 4×4 mine-resistant troop carrier; carries 1 squad | ✅ | `recon_ru` | 🟡 stand-in | `test_nations2_all_data_files_load_and_total_at_least_150`, `test_nations2_skirmish_ai_builds_new_units_for_each_faction` |
| `shahed129` | Shahed-129 UCAV | 3 | Heavy Iranian armed drone carrying Sadid-345 ATGMs | ✅ | `attack_drone` | 🟡 stand-in | `test_nations2_all_data_files_load_and_total_at_least_150`, `test_nations2_skirmish_ai_builds_new_units_for_each_faction` |
| `su22_ir` | Su-22 Fitter (IRGC) | 3 | Heavy IRGC 3-bomb swing-wing strike bomber | ✅ | `fighter_alt` | 🟡 stand-in | `test_nations2_all_data_files_load_and_total_at_least_150`, `test_nations2_skirmish_ai_builds_new_units_for_each_faction` |

### National variants (10 nations — data-only campaign rosters)

81 national variants defined purely in `data/units/{poland,ukraine,china,uk,france,germany,turkey,india,north_korea,belarus}.json` via `extends` and `replaces`, bringing the Step 2 roster to **162 units/buildings** across 13 nations (exceeding the 150+ goal). All variants reuse base manifest roles as 🟡 stand-ins.

| ID | Nation | Name | Base (`extends`) | Tier | Role | Status | Model role | Model | Test |
|---|---|---|---|---|---|---|---|---|---|
| `grot_squad` | Poland | Polish Rifle Squad (Grot) | `rifleman` | 1 | Disciplined MSBS Grot rifle squad | ✅ | `soldier_us` | 🟡 stand-in | `test_national_variants_poland_ukraine_china_and_campaign_rosters` |
| `piorun_team` | Poland | Piorun MANPADS Team | `aa_soldier` | 1 | Extended-range high-accuracy MANPADS | ✅ | `soldier_us` | 🟡 stand-in | `test_national_variants_poland_ukraine_china_and_campaign_rosters` |
| `rosomak` | Poland | KTO Rosomak | `scout_car` | 2 | Armored 8×8 wheeled scout with 30 mm gun | ✅ | `ifv_wheeled` | 🟡 stand-in | `test_national_variants_poland_ukraine_china_and_campaign_rosters` |
| `borsuk` | Poland | BWP Borsuk IFV | `ifv` | 2 | Modern amphibious 30 mm + Spike-LR IFV | ✅ | `ifv` | 🟡 stand-in | `test_national_variants_poland_ukraine_china_and_campaign_rosters` |
| `k2pl` | Poland | K2PL Black Panther | `abrams` | 2 | Fast autoloaded Polish 120 mm MBT | ✅ | `tank_urban` | 🟡 stand-in | `test_national_variants_poland_ukraine_china_and_campaign_rosters` |
| `leopard_2pl` | Poland | Leopard 2PL | `abrams` | 2 | Heavy-armor upgraded Polish 120 mm MBT | ✅ | `tank_urban` | 🟡 stand-in | `test_national_variants_poland_ukraine_china_and_campaign_rosters` |
| `krab` | Poland | AHS Krab 155 mm | `howitzer` | 3 | Rapid-fire Polish 155 mm NATO SPG | ✅ | `m109a7` | 🟡 stand-in | `test_national_variants_poland_ukraine_china_and_campaign_rosters`, `test_realmodels1_unit_to_role_mappings` |
| `homar_k` | Poland | Homar-K MLRS | `rocket_artillery` | 3 | Heavy Chunmoo-chassis Polish precision MLRS | ✅ | `rocket_artillery` | 🟡 stand-in | `test_national_variants_poland_ukraine_china_and_campaign_rosters` |
| `stugna_team` | Ukraine | Stugna-P ATGM Team | `rocket_soldier` | 1 | Remote-operated long-range ATGM team | ✅ | `soldier_us` | 🟡 stand-in | `test_national_variants_poland_ukraine_china_and_campaign_rosters` |
| `kozak` | Ukraine | Kozak-2M MRAP | `scout_car` | 2 | Mine-resistant 12.7 mm Ukrainian recon MRAP | ✅ | `recon` | 🟡 stand-in | `test_national_variants_poland_ukraine_china_and_campaign_rosters` |
| `btr4` | Ukraine | BTR-4 Bucephalus | `ifv` | 2 | Fast 8×8 Ukrainian 30 mm + Barrier ATGM IFV | ✅ | `ifv_wheeled` | 🟡 stand-in | `test_national_variants_poland_ukraine_china_and_campaign_rosters` |
| `t84_oplot` | Ukraine | BM Oplot-M | `t90m` | 2 | Agile Duplet-ERA Ukrainian 125 mm MBT | ✅ | `tank_heavy` | 🟡 stand-in | `test_national_variants_poland_ukraine_china_and_campaign_rosters` |
| `bohdana` | Ukraine | 2S22 Bohdana 155 mm | `howitzer` | 3 | Mobile wheeled Ukrainian 155 mm NATO SPG | ✅ | `howitzer_sp` | 🟡 stand-in | `test_national_variants_poland_ukraine_china_and_campaign_rosters` |
| `baba_yaga` | Ukraine | Heavy Bomber Drone | `reaper` | 2 | Heavy multi-rotor mortar-bombing UCAV | ✅ | `vtol_drone` | 🟡 stand-in | `test_national_variants_poland_ukraine_china_and_campaign_rosters` |
| `fpv_swarm` | Ukraine | FPV Drone Swarm | `geran` | 2 | Five fast shaped-charge anti-armor FPV drones | ✅ | `loitering_munition` | 🟡 stand-in (small 0.70 m) | `test_national_variants_poland_ukraine_china_and_campaign_rosters`, `test_loitering_and_batch_munitions_use_small_drone_models` |
| `dongfeng_mengshi` | China | Dongfeng Mengshi | `scout_car` | 2 | Fast PLA CSK-181 armored recon vehicle | ✅ | `recon_ru` | 🟡 stand-in | `test_national_variants_poland_ukraine_china_and_campaign_rosters` |
| `zbd04a` | China | ZBD-04A IFV | `ifv` | 2 | PLA amphibious 30 mm + HJ-10 ATGM IFV | ✅ | `ifv_ru` | 🟡 stand-in | `test_national_variants_poland_ukraine_china_and_campaign_rosters` |
| `type99a` | China | Type 99A MBT | `t90m` | 2 | High-mobility PLA 125 mm composite-armor MBT | ✅ | `tank_heavy` | 🟡 stand-in | `test_national_variants_poland_ukraine_china_and_campaign_rosters` |
| `pgz09` | China | PGZ-09 SPAAG | `pantsir` | 2 | PLA tracked twin-35 mm air-burst SPAAG | ✅ | `aa_tracked` | 🟡 stand-in | `test_national_variants_poland_ukraine_china_and_campaign_rosters` |
| `pcl181` | China | PCL-181 155 mm SPH | `howitzer` | 3 | Fast truck-mounted PLA 155 mm howitzer | ✅ | `howitzer_sp` | 🟡 stand-in | `test_national_variants_poland_ukraine_china_and_campaign_rosters` |
| `phl16` | China | PHL-16 MLRS | `rocket_artillery` | 3 | Heavy Tier-3 PLA 370 mm precision MLRS | ✅ | `rocket_artillery` | 🟡 stand-in | `test_national_variants_poland_ukraine_china_and_campaign_rosters` |
| `wing_loong` | China | Wing Loong II UCAV | `reaper` | 2 | PLA armed recon drone with Blue Arrow-7 ATGMs | ✅ | `attack_drone` | 🟡 stand-in | `test_national_variants_poland_ukraine_china_and_campaign_rosters` |
| `j20` | China | J-20 Mighty Dragon | `f35` | 3 | PLA 5th-generation stealth strike fighter | ✅ | `stealth_fighter` | 🟡 stand-in | `test_national_variants_poland_ukraine_china_and_campaign_rosters` |
| `hq9` | China | HQ-9B SAM Battery | `sam_site` | 3 | Long-range PLA strategic SAM battery | ✅ | `sam_site` | 🟡 stand-in | `test_national_variants_poland_ukraine_china_and_campaign_rosters` |
| `uk_rifles` | United Kingdom | British Rifle Section (SA80A3) | `rifleman` | 1 | Disciplined L85A3 + L7A2 GPMG rifle section | ✅ | `soldier_us` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid` |
| `starstreak_team` | United Kingdom | Starstreak HVM Team | `aa_soldier` | 1 | High-velocity laser-beam-riding MANPADS team | ✅ | `soldier_us` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid` |
| `jackal` | United Kingdom | Jackal 2 MWMIK | `scout_car` | 2 | High-speed .50 cal British desert recon truck | ✅ | `recon` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid` |
| `ajax_ifv` | United Kingdom | Ajax Armored Recon IFV | `ifv` | 2 | Heavy British 40 mm CT40 tracked IFV; carries 1 squad | ✅ | `ifv` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid` |
| `challenger3` | United Kingdom | Challenger 3 MBT | `abrams` | 2 | Heavily protected 120 mm L55A1 British MBT | ✅ | `tank_urban` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid` |
| `as90` | United Kingdom | AS-90 155 mm SPH | `m109a7` | 3 | Tracked British 155 mm self-propelled howitzer | ✅ | `m109a7` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid`, `test_realmodels1_unit_to_role_mappings` |
| `stormer_hvm` | United Kingdom | Stormer HVM | `mshorad` | 2 | Tracked Starstreak short-range mobile air defense | ✅ | `aa_tracked` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid` |
| `typhoon_uk` | United Kingdom | Eurofighter Typhoon FGR4 | `f15ex` | 3 | Agile RAF 3-bomb Paveway IV multirole fighter | ✅ | `fighter_alt` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid` |
| `fr_rifles` | France | French Infantry Squad (HK416F) | `rifleman` | 1 | Mobile French HK416F + Minimi infantry squad | ✅ | `soldier_us` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid` |
| `mmp_team` | France | Akeron MP ATGM Team | `rocket_soldier` | 1 | Fire-and-forget 5th-gen French ATGM team | ✅ | `soldier_us` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid` |
| `ebrc_jaguar` | France | EBRC Jaguar | `m10_booker` | 2 | Fast French 6×6 40 mm CT40 + Akeron recon vehicle | ✅ | `ifv_wheeled` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid` |
| `vbci` | France | VBCI 8×8 IFV | `ifv` | 2 | Fast wheeled 25 mm French IFV; carries 1 squad | ✅ | `ifv_wheeled` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid` |
| `leclerc_xlr` | France | Leclerc XLR MBT | `abrams` | 2 | Fast autoloaded French 120 mm MBT | ✅ | `tank_urban` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid` |
| `caesar_sph` | France | CAESAR 155 mm SPH | `m109a7` | 3 | Ultra-mobile wheeled French 155 mm howitzer | ✅ | `howitzer_sp` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid` |
| `tiger_had` | France | Eurocopter Tiger HAD | `attack_heli` | 3 | Nimble French 30 mm + Hellfire attack helicopter | ✅ | `attack_helicopter` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid` |
| `rafale` | France | Dassault Rafale | `f15ex` | 3 | French 3-bomb AASM Hammer delta strike jet | ✅ | `fighter_alt` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid` |
| `de_rifles` | Germany | Panzergrenadier Squad (G36) | `rifleman` | 1 | Mechanized German G36A3 + MG5 rifle squad | ✅ | `soldier_us` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid` |
| `fennek` | Germany | Fennek Recon Vehicle | `scout_car` | 2 | Low-profile long-sight German 4×4 scout | ✅ | `recon` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid` |
| `puma_ifv` | Germany | SPz Puma IFV | `ifv` | 2 | Heavily armored 30 mm + Spike-LR IFV; carries 1 squad | ✅ | `ifv` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid` |
| `boxer_crv` | Germany | GTK Boxer CRV | `stryker_dragoon` | 2 | Tough modular 8×8 30 mm wheeled IFV; carries 1 squad | ✅ | `ifv_wheeled` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid` |
| `leopard_2a8` | Germany | Leopard 2A8 MBT | `abrams` | 2 | Flagship German 120 mm L/55A1 MBT with APS | ✅ | `tank_urban` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid` |
| `gepard` | Germany | Flakpanzer Gepard | `mshorad` | 2 | Armored twin-35 mm radar SPAAG against drones & helis | ✅ | `aa_tracked` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid` |
| `pzh2000` | Germany | PzH 2000 155 mm | `m109a7` | 3 | Rapid-fire autoloaded armored German 155 mm SPH | ✅ | `m109a7` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid`, `test_realmodels1_unit_to_role_mappings` |
| `iris_t_slm` | Germany | IRIS-T SLM Battery | `sam_site` | 3 | Rapid-reloading German SAM battery | ✅ | `sam_launcher` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid` |
| `tr_rifles` | Turkey | Turkish Infantry Squad (MPT-76) | `rifleman` | 1 | Hard-hitting 7.62 mm MPT-76 infantry squad | ✅ | `soldier_us` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid`, `test_nations2_campaign_turkey_and_india_use_own_units` |
| `kirpi` | Turkey | BMC Kirpi II MRAP | `scout_car` | 2 | Protected Turkish 4×4 12.7 mm MRAP scout | ✅ | `recon` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid`, `test_nations2_campaign_turkey_and_india_use_own_units` |
| `tulpar_ifv` | Turkey | Otokar Tulpar IFV | `ifv` | 2 | Heavy tracked 30 mm + OMTAS IFV; carries 1 squad | ✅ | `ifv` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid`, `test_nations2_campaign_turkey_and_india_use_own_units` |
| `altay` | Turkey | Altay MBT | `abrams` | 2 | Modern Turkish 120 mm L/55 main battle tank | ✅ | `tank_urban` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid`, `test_nations2_campaign_turkey_and_india_use_own_units` |
| `korkut_aa` | Turkey | ASELSAN Korkut SPAAG | `mshorad` | 2 | Tracked twin-35 mm ATOM airburst anti-drone SPAAG | ✅ | `aa_tracked` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid`, `test_nations2_campaign_turkey_and_india_use_own_units` |
| `firtina` | Turkey | T-155 Firtina SPH | `m109a7` | 3 | Tracked Turkish 155 mm self-propelled howitzer | ✅ | `m109a7` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid`, `test_nations2_campaign_turkey_and_india_use_own_units`, `test_realmodels1_unit_to_role_mappings` |
| `tb2_bayraktar` | Turkey | Bayraktar TB2 UCAV | `reaper` | 2 | Affordable Turkish MAM-L armed recon drone | ✅ | `tb2_bayraktar` | ✅ | `test_nations2_new_nations_extends_and_replaces_valid`, `test_nations2_campaign_turkey_and_india_use_own_units`, `test_realmodels1_vehicles_and_aircraft_meet_budgets_and_hierarchies`, `test_realmodels1_unit_to_role_mappings` |
| `akinci_ucav` | Turkey | Bayraktar Akinci UCAV | `reaper` | 3 | Heavy high-altitude Turkish MAM-T strike UCAV | ✅ | `attack_drone` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid`, `test_nations2_campaign_turkey_and_india_use_own_units` |
| `hisar_o` | Turkey | HISAR-O+ SAM Battery | `sam_site` | 3 | Indigenous Turkish medium/long-range SAM battery | ✅ | `sam_launcher` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid`, `test_nations2_campaign_turkey_and_india_use_own_units` |
| `in_rifles` | India | Indian Army Squad (SIG-716) | `rifleman` | 1 | Long-range 7.62 mm SIG-716 + Negev squad | ✅ | `soldier_ru` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid`, `test_nations2_campaign_turkey_and_india_use_own_units` |
| `kalyani_m4` | India | Kalyani M4 Armored Scout | `scout_car` | 2 | High-altitude protected 4×4 Indian scout | ✅ | `recon_ru` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid`, `test_nations2_campaign_turkey_and_india_use_own_units` |
| `abhay_ifv` | India | BMP-2 Sarath IFV | `ifv` | 2 | Indian 30 mm + Konkurs-M tracked IFV; carries 1 squad | ✅ | `ifv_ru` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid`, `test_nations2_campaign_turkey_and_india_use_own_units` |
| `arjun_mk1a` | India | Arjun Mk-1A MBT | `t90m` | 2 | Heavy Kanchan-armored 120 mm Indian MBT | ✅ | `tank_urban` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid`, `test_nations2_campaign_turkey_and_india_use_own_units` |
| `k9_vajra` | India | K9 Vajra-T 155 mm | `howitzer` | 3 | Desert-adapted Indian tracked 155 mm howitzer | ✅ | `m109a7` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid`, `test_nations2_campaign_turkey_and_india_use_own_units`, `test_realmodels1_unit_to_role_mappings` |
| `pinaka_mlrs` | India | Pinaka Mk-II MLRS | `tos1` | 2 | Indian 214 mm guided area-saturation MLRS | ✅ | `rocket_artillery` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid`, `test_nations2_campaign_turkey_and_india_use_own_units` |
| `akash_sam` | India | Akash Mobile SAM | `tor_m2` | 2 | Indigenous Indian mobile ramjet SAM launcher | ✅ | `aa_tracked` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid`, `test_nations2_campaign_turkey_and_india_use_own_units` |
| `prachand_heli` | India | HAL LCH Prachand | `attack_heli` | 3 | Agile Indian light combat helicopter with Dhruvastra | ✅ | `attack_helicopter` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid`, `test_nations2_campaign_turkey_and_india_use_own_units` |
| `tejas_mk1a` | India | HAL Tejas Mk-1A | `su34` | 3 | Agile Indian delta-wing 2-bomb strike fighter | ✅ | `fighter_alt` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid`, `test_nations2_campaign_turkey_and_india_use_own_units` |
| `kpa_infantry` | North Korea | KPA Infantry Squad (Type 88) | `rifleman` | 1 | Cheap mass-mobilized KPA rifle squad | ✅ | `soldier_ru` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid` |
| `bulsae_team` | North Korea | Bulsae-4 ATGM Team | `rocket_soldier` | 1 | Long-range NLOS electro-optical ATGM team | ✅ | `soldier_ru` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid` |
| `chonma_ifv` | North Korea | M-2010 Chunma-D APC | `ifv` | 2 | Affordable 8×8 14.5 mm + Bulsae APC; carries 1 squad | ✅ | `ifv_wheeled` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid` |
| `m2020_mbt` | North Korea | M2020 Cheonma-2 MBT | `t90m` | 2 | Modernized DPRK 125 mm + twin Bulsae MBT | ✅ | `tank_heavy` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid` |
| `koksan` | North Korea | M-1989 Koksan 170 mm | `malka` | 3 | Extreme-range DPRK 170 mm self-propelled siege gun | ✅ | `howitzer_sp` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid` |
| `kn25_mlrs` | North Korea | KN-25 600 mm Super-MLRS | `tos1` | 3 | Super-heavy 600 mm tactical rocket launcher | ✅ | `rocket_artillery` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid` |
| `pongae5` | North Korea | Pongae-5 (KN-06) SAM | `sam_site` | 3 | DPRK long-range strategic SAM battery | ✅ | `sam_site` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid` |
| `saetbyol9` | North Korea | Saetbyol-9 UCAV | `reaper` | 2 | DPRK armed reconnaissance drone | ✅ | `attack_drone` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid` |
| `by_rifles` | Belarus | Belarusian Rifle Squad | `rifleman` | 1 | Mechanized AK-74M + PKM rifle squad | ✅ | `soldier_ru` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid` |
| `cayman_scout` | Belarus | Caiman 4×4 Recon | `scout_car` | 2 | Fast Belarusian 4×4 12.7 mm scout car | ✅ | `recon_ru` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid` |
| `volat_v2` | Belarus | MZKT Volat V2 IFV | `ifv` | 2 | Belarusian 8×8 30 mm + Konkurs IFV; carries 1 squad | ✅ | `ifv_wheeled` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid` |
| `t72b3m_by` | Belarus | T-72BM2 Slingshot | `t90m` | 2 | Modernized Belarusian ERA 125 mm MBT | ✅ | `tank_heavy` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid` |
| `polonez_m` | Belarus | Polonez-M 301 mm MLRS | `tos1` | 3 | Heavy MZKT 8×8 301 mm precision MLRS | ✅ | `rocket_artillery` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid` |
| `buk_mb3k` | Belarus | Buk-MB3K SAM | `tor_m2` | 2 | Wheeled 8×8 Belarusian medium-range SAM launcher | ✅ | `sam_launcher` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid` |
| `groza_ew` | Belarus | Groza-S EW Truck | `ew_truck` | 3 | Mobile Belarusian counter-drone EW jammer truck | ✅ | `command_vehicle` | 🟡 stand-in | `test_nations2_new_nations_extends_and_replaces_valid` |

## 4. How a new row gets built (the pipeline)

1. **Model**: an asset agent finds a CC0 / CC-BY model for the model role and puts it in
   `assets/models/incoming/` with its credit; the lead session merges it into the manifest.
2. **Sim**: add the def to `Rules` (and a mechanic in `scripts/core` if it needs one).
3. **Test**: a headless test that proves the unit does its job (and its counter beats it).
4. **View**: model role in `ModelLibrary`, any animation or effect.
5. **AI**: the AI knows when to build it and how to use it.
6. **Balance**: `tools/balance_report.gd` across seeds; note results in the Game Bible fun log.
7. Flip the status to ✅ here.

## 5. Working in parallel (Claude, Antigravity, Codex, sub-agents)

Any agent session can take a row. To avoid two agents building the same thing:

1. **Claim it**: change the row's status to 🔨 and commit just that line
   ("Claim `ifv`"). With LangSpan running, also set your intent on the files you'll touch.
2. **Build it** through the pipeline above, in one focused change. `tools/check.sh` must pass.
3. **Finish it**: flip the row to ✅, name the test, commit, push.

Where the bottlenecks are: every unit's stats live in one file, `scripts/core/rules.gd`, and
the AI in `scripts/core/ai_controller.gd`. Two agents editing those at once will conflict, so
claim whole rows (stats + test + AI together), keep edits to your own unit's block, and pull
before you start. Model sourcing never conflicts: each asset agent writes only to its own
`assets/models/incoming/<group>/` folder, and the lead session merges those into the manifest.

Good first rows for a new agent: `wall`, then `ifv` (model in `assets/models/incoming/vehicles/`).

### Models still missing (no CC0 / CC-BY model found, 2026-12-19)

Geran-2 / Shahed drone, B-2 flying-wing bomber, Ka-52 coaxial helicopter, EW truck
with radar dish, a real Stinger/Igla launcher, missile silo. Build these in code
(simple shapes, like the pumpjack) or hand-check OpenGameArt's "Stealth bomber"
(node 81193), which the asset agent could not open.
Look at every model at once: `godot --path . -s res://tools/model_sheet.gd -- <out.png>`.

## 6. Campaign layer (see `docs/CAMPAIGN.md`)

| Mechanic | Status | How it works | Test |
|---|---|---|---|
| Campaign prototypes | ✅ | 3 variants of world map + logistics in `prototypes/campaign/` | `test_campaign_world_outline_and_data_valid`, `test_campaign_variant_a_rail_movement_and_supply_cut`, `test_campaign_variant_b_depot_radius_and_convoy_raid`, `test_campaign_variant_c_fronts_push_and_rail_capacity` |
| Campaign sim | ✅ | Deterministic integer Fronts sim (`scripts/campaign/`), Commands, `state_hash`, `SaveData` v3/`SaveStore` save/load with Milestone-1 migration, rail supply %, front capture at 100%, deterministic AI turns | `test_campaign_lockstep_hash_matches_across_two_runs`, `test_campaign_save_load_round_trip_through_save_store`, `test_campaign_front_capture_at_100_transfers_region_and_rebuilds_fronts`, `test_campaign_supply_pct_scales_with_rail_capacity_and_upgrades`, `test_campaign_ai_turns_are_deterministic_and_take_strategic_actions`, `test_campaign_m1_save_migration_and_m2_round_trip` |
| World map view | ✅ | Dark ops-room Fronts map (`scripts/ui/campaign/`) with Natural Earth outlines (`assets/campaign/world_outline.json`), 15 regions, zoom-scaled labels (min readable size) & world-zoom strength badges, active vs broken/red rail lines, glowing fronts, production queue & economy panels, `ZoomInput` zoom, drag pan, and `StartMenu` New/Continue entry | `test_campaign_real_input_playthrough_and_map_controls`, `test_campaign_world_zoom_readability_and_ui_panels` |
| Battle hand-off | ✅ | Pushing a contested front offers Fight (real Aegis skirmish on region map/biome with division-derived starting credits & allowed units) or Auto-resolve; battle win/loss and surviving value return to move the front | `test_campaign_battle_handoff_setup_and_result_apply` |
| Road and rail logistics | ✅ | Adjacent regional rail links tracing BFS supply paths back to friendly capitals/ports (`CampaignLogistics`); junction capture at 100% or turn interdiction strikes sever links (broken/red on map) and cut-off regions lose supply % each turn | `test_campaign_rail_supply_paths_junction_capture_and_cutoff_decay` |
| National economy | ✅ | Per-nation integer GDP, oil income from Gulf/Caspian/Siberia regions, industry level, imports, and coalition-wide AI/player sanctions cutting imports by 65% (`CampaignEconomy` + Nation Economy panel) | `test_campaign_national_economy_gdp_oil_industry_imports_and_sanctions` |
| Production | ✅ | Regional factories build 5 division types (`mechanized`, `armored`, `air_assault`, `air_defense`, `artillery`) over N turns in parallel slots with cancel refunds (`CampaignProduction` + Queue panel); losing a factory region stops its queue | `test_campaign_factory_production_queue_cancel_and_capture_halt` |
| Diplomacy | ✅ | Integer nation-pair relations (`-100..100` → allied/friendly/neutral/hostile/at war), 4 neutral actors (`Turkey`, `Saudi Arabia`, `India`, `Kazakhstan`), turn Commands (`improve_relations`, `offer_alliance`, bilateral `sanction_nation` tied to `CampaignEconomy`, `request_reinforcements`, `offer_ceasefire`, `deescalate`), 0–5 escalation ladder (superweapons, capitals, homeland strikes; Lv 5 = mutual nuclear loss), deterministic AI diplomacy & de-escalation, `SaveData` v4/M2 migration, and 1080p Diplomacy panel + top-bar gauge | `test_campaign_diplomacy_relations_states_and_neutral_actors`, `test_campaign_diplomacy_alliance_flow_and_allied_reinforcements`, `test_campaign_escalation_ladder_triggers_ai_deescalation_and_nuclear_loss`, `test_campaign_diplomacy_ai_determinism_and_neutral_alignment`, `test_campaign_m2_save_migration_and_m3_round_trip` |
| Nations | ✅ | Step 2 complete (**162 total units/buildings across 13 nations**, exceeding the 150+ goal): data-driven JSON rosters (`data/units/*.json` + `RulesLoader`), deepened USA (+7), Russia (+7), and Iran (+7, 23 total) skirmish rosters with AI/counter support, plus 10 data-only national variant rosters — Poland (8), Ukraine (7), China (9), United Kingdom (8), France (8), Germany (8), Turkey (9), India (9), North Korea (8), Belarus (7) — with Turkey and India wired into campaign allied reinforcement battles | `test_data_driven_roster_matches_golden_baseline`, `test_data_driven_roster_preserves_lockstep_hash`, `test_bad_unit_data_file_fails_with_clear_message`, `test_iran_roster_loads_plays_and_builds_all_models`, `test_national_variants_poland_ukraine_china_and_campaign_rosters`, `test_iran_vs_us_and_russia_balance_no_stalemates`, `test_nations2_all_data_files_load_and_total_at_least_150`, `test_nations2_new_nations_extends_and_replaces_valid`, `test_nations2_skirmish_ai_builds_new_units_for_each_faction`, `test_nations2_campaign_turkey_and_india_use_own_units` |

