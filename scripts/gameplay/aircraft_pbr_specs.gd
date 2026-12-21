## Static PBR and matte paint specification tables for AircraftMaterials.
class_name AircraftPbrSpecs
extends RefCounted

## Canonical unit-class entries for pass-4 aircraft and drone roles (keeps ModelRoles <= 400 lines).
const AIR_ROLE_CLASS := {
	"typhoon": "jet",
	"mohajer6": "drone",
	"switchblade600": "drone",
	"ababil3": "drone",
	"shahed129": "drone",
	"kowsar": "jet",
	"lancet3": "drone",
	"baba_yaga": "drone",
	"saetbyol9": "drone",
	"wing_loong": "drone",
	"prachand_heli": "heli",
	"tejas_mk1a": "jet",
	"fpv_swarm": "drone",
	"arash2": "drone",
}


static func heli_pbr_spec(role: String, mname: String) -> Dictionary:
	var dark_col := (
		Color(0.20, 0.22, 0.22) if role == "attack_helicopter" else Color(0.21, 0.23, 0.22)
	)
	var sea_col := Color(0.24, 0.27, 0.30) if role == "ah1z" else Color(0.25, 0.28, 0.24)
	var rubber := {
		"family": "rubber",
		"base_color": Color(0.10, 0.105, 0.11),
		"edge_color": Color(0.20, 0.20, 0.20),
		"uv_scale": 1.1,
		"normal_strength": 0.90,
		"roughness_min": 0.76,
		"roughness_max": 0.94,
		"metallic_base": 0.0,
		"metallic_tex_weight": 0.0,
		"tex_albedo_mix": 0.30,
		"detail_contrast": 0.36,
		"edge_wear_strength": 0.12,
		"dirt_height": 0.12,
		"dirt_strength": 0.14,
		"top_dust_strength": 0.04,
		"panel_scale": 1.0,
		"panel_contrast": 0.0,
	}
	var steel := _heli_metal(Color(0.22, 0.24, 0.25), Color(0.46, 0.48, 0.50), 0.68, 0.38)
	var table := {
		"Paint_SeaGrey": _heli_paint(sea_col, Color(0.47, 0.49, 0.51), 0.66, 0.26),
		"Paint_Olive": _heli_paint(Color(0.25, 0.30, 0.20), Color(0.44, 0.46, 0.39), 0.70, 0.28),
		"Paint_DarkGrey": _heli_paint(dark_col, Color(0.42, 0.44, 0.44), 0.58, 0.30),
		"Blade": _heli_paint(Color(0.14, 0.15, 0.15), Color(0.32, 0.34, 0.34), 0.38, 0.75),
		"Dark_Metal": steel,
		"Steel": steel,
		"Aluminium": _heli_metal(Color(0.42, 0.44, 0.46), Color(0.62, 0.64, 0.66), 0.74, 0.34),
		"Exhaust": _heli_metal(Color(0.16, 0.14, 0.12), Color(0.34, 0.30, 0.26), 0.55, 0.52),
		"Tyre": rubber,
		"Black_Plastic": rubber,
	}
	return table.get(mname, {})


static func air_paint_spec(role: String, mname: String) -> Array:
	var table := {
		"stealth_fighter":
		{
			"Paint_Charcoal": [Color(0.27, 0.29, 0.32), 0.58, 0.2, 0.32],
			"Canopy_Gold": [Color(0.24, 0.2, 0.13, 0.68), 0.1, 0.35, 0.5],
			"Paint_Yellow": [Color(0.36, 0.34, 0.28), 0.65, 0.1, 0.32],
		},
		"fighter_alt":
		{
			"Paint_Gull": [Color(0.37, 0.42, 0.48), 0.66, 0.14, 0.3],
			"Paint_White": [Color(0.48, 0.52, 0.56), 0.7, 0.08, 0.28],
			"Plastic_White": [Color(0.48, 0.52, 0.56), 0.7, 0.08, 0.28],
			"Paint_DarkGrey": [Color(0.22, 0.25, 0.29), 0.64, 0.14, 0.32],
			"Paint_Yellow": [Color(0.42, 0.39, 0.32), 0.66, 0.1, 0.32],
		},
		"loitering_munition":
		{
			"Paint_DarkGrey": [Color(0.34, 0.36, 0.33), 0.72, 0.10, 0.26],
			"Dark_Metal": [Color(0.16, 0.17, 0.18), 0.52, 0.48, 0.32],
		},
		"vtol_drone":
		{
			"Plastic_White": [Color(0.27, 0.30, 0.24), 0.72, 0.12, 0.26],
			"Plastic_Orange": [Color(0.32, 0.35, 0.26), 0.70, 0.12, 0.26],
			"Plastic_Dark": [Color(0.16, 0.18, 0.17), 0.68, 0.18, 0.28],
			"Carbon": [Color(0.15, 0.16, 0.17), 0.58, 0.24, 0.30],
			"Prop_Black": [Color(0.11, 0.12, 0.13), 0.65, 0.18, 0.28],
			"Motor_Black": [Color(0.14, 0.15, 0.16), 0.54, 0.38, 0.32],
		},
		"attack_drone":
		{
			"Paint_Grey": [Color(0.56, 0.59, 0.62), 0.66, 0.14, 0.30],
			"Paint_DarkGrey": [Color(0.16, 0.17, 0.18), 0.62, 0.22, 0.32],
			"Paint_Olive": [Color(0.24, 0.28, 0.19), 0.74, 0.12, 0.28],
			"Dark_Metal": [Color(0.18, 0.19, 0.21), 0.48, 0.52, 0.36],
			"Blade": [Color(0.11, 0.12, 0.13), 0.68, 0.18, 0.28],
			"Glass": [Color(0.08, 0.12, 0.16), 0.10, 0.40, 0.60],
		},
		"tb2_bayraktar":
		{
			"Paint_Grey": [Color(0.58, 0.60, 0.62), 0.66, 0.12, 0.30],
			"Paint_DarkGrey": [Color(0.17, 0.18, 0.19), 0.62, 0.22, 0.32],
			"Dark_Metal": [Color(0.18, 0.19, 0.21), 0.48, 0.52, 0.36],
			"Blade": [Color(0.11, 0.12, 0.13), 0.68, 0.18, 0.28],
			"Tyre": [Color(0.10, 0.105, 0.11), 0.86, 0.04, 0.24],
			"Band_Yellow": [Color(0.76, 0.62, 0.14), 0.58, 0.08, 0.32],
			"Glass": [Color(0.07, 0.11, 0.15), 0.10, 0.40, 0.60],
		},
		"su57":
		{
			"Canopy_Glass": [Color(0.07, 0.10, 0.13), 0.10, 0.38, 0.62],
		},
		"f15ex":
		{
			"F15_glass": [Color(0.07, 0.10, 0.14), 0.10, 0.38, 0.62],
		},
		"j20":
		{
			"Canopy_Glass": [Color(0.07, 0.10, 0.13), 0.10, 0.38, 0.62],
		},
		"su22":
		{
			"Paint_Olive": [Color(0.27, 0.31, 0.21), 0.68, 0.14, 0.28],
			"Paint_Tan": [Color(0.48, 0.42, 0.29), 0.70, 0.12, 0.28],
			"Paint_DarkGrey": [Color(0.22, 0.24, 0.26), 0.62, 0.20, 0.32],
			"Dark_Metal": [Color(0.18, 0.19, 0.21), 0.48, 0.54, 0.36],
			"Exhaust": [Color(0.15, 0.13, 0.12), 0.54, 0.56, 0.34],
			"Tyre": [Color(0.10, 0.105, 0.11), 0.86, 0.04, 0.24],
			"Canopy_Glass": [Color(0.07, 0.10, 0.14), 0.10, 0.38, 0.62],
		},
		"akinci_ucav":
		{
			"Paint_Grey": [Color(0.56, 0.58, 0.61), 0.66, 0.12, 0.30],
			"Paint_DarkGrey": [Color(0.18, 0.19, 0.21), 0.62, 0.22, 0.32],
			"Dark_Metal": [Color(0.18, 0.19, 0.21), 0.48, 0.52, 0.36],
			"Blade": [Color(0.11, 0.12, 0.13), 0.68, 0.18, 0.28],
			"Band_Yellow": [Color(0.76, 0.62, 0.14), 0.58, 0.08, 0.32],
			"Glass": [Color(0.07, 0.11, 0.15), 0.10, 0.40, 0.60],
		},
		"rafale":
		{
			"Canopy_Glass": [Color(0.07, 0.10, 0.13), 0.10, 0.38, 0.62],
		},
		"typhoon":
		{
			"Paint_Grey": [Color(0.43, 0.46, 0.50), 0.62, 0.16, 0.30],
			"Paint_LightGrey": [Color(0.48, 0.51, 0.55), 0.64, 0.14, 0.30],
			"Paint_DarkGrey": [Color(0.20, 0.22, 0.24), 0.64, 0.20, 0.32],
			"Paint_Ordnance": [Color(0.64, 0.65, 0.63), 0.62, 0.10, 0.28],
			"Dark_Metal": [Color(0.18, 0.20, 0.22), 0.48, 0.54, 0.36],
			"Exhaust": [Color(0.15, 0.13, 0.12), 0.52, 0.58, 0.34],
			"Canopy_Glass": [Color(0.07, 0.10, 0.14), 0.10, 0.38, 0.62],
		},
		"mohajer6":
		{
			"Paint_LightGrey": [Color(0.42, 0.45, 0.47), 0.66, 0.12, 0.28],
			"Paint_DarkGrey": [Color(0.18, 0.20, 0.21), 0.64, 0.20, 0.30],
			"Dark_Metal": [Color(0.19, 0.20, 0.22), 0.48, 0.52, 0.34],
			"Blade": [Color(0.11, 0.12, 0.13), 0.68, 0.18, 0.28],
			"Tyre": [Color(0.10, 0.105, 0.11), 0.86, 0.04, 0.24],
			"Glass": [Color(0.07, 0.11, 0.15), 0.10, 0.40, 0.60],
		},
		"switchblade600":
		{
			"Paint_DarkGrey": [Color(0.19, 0.21, 0.23), 0.64, 0.18, 0.30],
			"Paint_SlateGrey": [Color(0.32, 0.35, 0.38), 0.66, 0.14, 0.28],
			"Dark_Metal": [Color(0.20, 0.21, 0.23), 0.48, 0.50, 0.34],
			"Blade": [Color(0.11, 0.12, 0.13), 0.68, 0.18, 0.28],
			"Optics_Blue": [Color(0.06, 0.14, 0.28), 0.10, 0.42, 0.62],
		},
		"ababil3":
		{
			"Paint_SandGrey": [Color(0.49, 0.46, 0.37), 0.70, 0.10, 0.26],
			"Paint_LightGrey": [Color(0.45, 0.47, 0.46), 0.66, 0.12, 0.28],
			"Paint_DarkGrey": [Color(0.18, 0.19, 0.20), 0.64, 0.20, 0.30],
			"Paint_Ordnance": [Color(0.62, 0.63, 0.60), 0.62, 0.10, 0.28],
			"Dark_Metal": [Color(0.19, 0.20, 0.22), 0.48, 0.52, 0.34],
			"Band_Yellow": [Color(0.76, 0.62, 0.14), 0.58, 0.08, 0.32],
			"Blade": [Color(0.11, 0.12, 0.13), 0.68, 0.18, 0.28],
			"Tyre": [Color(0.10, 0.105, 0.11), 0.86, 0.04, 0.24],
			"Glass": [Color(0.07, 0.11, 0.15), 0.10, 0.40, 0.60],
		},
		"shahed129":
		{
			"Paint_SandGrey": [Color(0.51, 0.46, 0.35), 0.70, 0.10, 0.26],
			"Paint_DarkGrey": [Color(0.18, 0.19, 0.20), 0.64, 0.20, 0.30],
			"Paint_Ordnance": [Color(0.62, 0.63, 0.60), 0.62, 0.10, 0.28],
			"Dark_Metal": [Color(0.19, 0.20, 0.22), 0.48, 0.52, 0.34],
			"Band_Yellow": [Color(0.76, 0.62, 0.14), 0.58, 0.08, 0.32],
			"Blade": [Color(0.11, 0.12, 0.13), 0.68, 0.18, 0.28],
			"Glass": [Color(0.07, 0.11, 0.15), 0.10, 0.40, 0.60],
		},
		"kowsar":
		{
			"Paint_Tan": [Color(0.52, 0.45, 0.32), 0.68, 0.12, 0.28],
			"Paint_Olive": [Color(0.26, 0.30, 0.20), 0.68, 0.14, 0.28],
			"Paint_LightGrey": [Color(0.46, 0.49, 0.51), 0.64, 0.14, 0.30],
			"Paint_DarkGrey": [Color(0.20, 0.22, 0.24), 0.62, 0.20, 0.32],
			"Paint_Ordnance": [Color(0.64, 0.65, 0.63), 0.62, 0.10, 0.28],
			"Dark_Metal": [Color(0.18, 0.19, 0.21), 0.48, 0.54, 0.36],
			"Band_Yellow": [Color(0.76, 0.62, 0.14), 0.58, 0.08, 0.32],
			"Exhaust": [Color(0.15, 0.13, 0.12), 0.54, 0.56, 0.34],
			"Tyre": [Color(0.10, 0.105, 0.11), 0.86, 0.04, 0.24],
			"Canopy_Glass": [Color(0.07, 0.10, 0.14), 0.10, 0.38, 0.62],
		},
		"lancet3":
		{
			"Paint_SlateGrey": [Color(0.30, 0.33, 0.36), 0.68, 0.12, 0.28],
			"Paint_DarkGrey": [Color(0.16, 0.17, 0.19), 0.64, 0.20, 0.30],
			"Dark_Metal": [Color(0.22, 0.23, 0.25), 0.48, 0.50, 0.34],
			"Blade": [Color(0.11, 0.12, 0.13), 0.68, 0.18, 0.28],
			"Optics_Blue": [Color(0.06, 0.14, 0.28), 0.10, 0.42, 0.62],
			"Optics_Gold": [Color(0.46, 0.32, 0.10), 0.12, 0.48, 0.60],
		},
		"arash2":
		{
			"Paint_SandGrey": [Color(0.32, 0.36, 0.28), 0.70, 0.10, 0.26],
			"Paint_DarkGrey": [Color(0.18, 0.19, 0.20), 0.64, 0.20, 0.30],
			"Dark_Metal": [Color(0.20, 0.21, 0.23), 0.48, 0.52, 0.34],
			"Wood_Prop": [Color(0.32, 0.18, 0.09), 0.62, 0.06, 0.26],
		},
		"wing_loong":
		{
			"Paint_LightGrey": [Color(0.55, 0.58, 0.61), 0.66, 0.12, 0.30],
			"Paint_SlateGrey": [Color(0.36, 0.39, 0.43), 0.66, 0.14, 0.30],
			"Paint_DarkGrey": [Color(0.17, 0.18, 0.20), 0.62, 0.20, 0.32],
			"Paint_Ordnance": [Color(0.64, 0.65, 0.63), 0.62, 0.10, 0.28],
			"Dark_Metal": [Color(0.19, 0.20, 0.22), 0.48, 0.52, 0.34],
			"Band_Yellow": [Color(0.76, 0.62, 0.14), 0.58, 0.08, 0.32],
			"Blade": [Color(0.11, 0.12, 0.13), 0.68, 0.18, 0.28],
			"Glass": [Color(0.07, 0.11, 0.15), 0.10, 0.40, 0.60],
		},
		"tejas_mk1a":
		{
			"Paint_LightGrey": [Color(0.49, 0.52, 0.56), 0.62, 0.16, 0.30],
			"Paint_SlateGrey": [Color(0.38, 0.41, 0.46), 0.64, 0.16, 0.30],
			"Paint_DarkGrey": [Color(0.19, 0.21, 0.24), 0.62, 0.20, 0.32],
			"Paint_Olive": [Color(0.26, 0.30, 0.20), 0.68, 0.14, 0.28],
			"Paint_Ordnance": [Color(0.64, 0.65, 0.63), 0.62, 0.10, 0.28],
			"Dark_Metal": [Color(0.18, 0.19, 0.21), 0.48, 0.54, 0.36],
			"Band_Yellow": [Color(0.76, 0.62, 0.14), 0.58, 0.08, 0.32],
			"Exhaust": [Color(0.15, 0.13, 0.12), 0.54, 0.56, 0.34],
			"Tyre": [Color(0.10, 0.105, 0.11), 0.86, 0.04, 0.24],
			"Canopy_Glass": [Color(0.07, 0.10, 0.14), 0.10, 0.38, 0.62],
		},
		"baba_yaga":
		{
			"Paint_Olive": [Color(0.25, 0.30, 0.19), 0.70, 0.12, 0.28],
			"Paint_DarkGrey": [Color(0.16, 0.17, 0.18), 0.64, 0.20, 0.30],
			"Paint_LightGrey": [Color(0.46, 0.48, 0.49), 0.66, 0.12, 0.28],
			"Dark_Metal": [Color(0.19, 0.20, 0.22), 0.48, 0.52, 0.34],
			"Band_Yellow": [Color(0.76, 0.62, 0.14), 0.58, 0.08, 0.32],
			"Blade": [Color(0.11, 0.12, 0.13), 0.68, 0.18, 0.28],
			"Glass": [Color(0.07, 0.11, 0.15), 0.10, 0.40, 0.60],
		},
		"saetbyol9":
		{
			"Paint_SlateGrey": [Color(0.32, 0.36, 0.40), 0.66, 0.14, 0.30],
			"Paint_DarkGrey": [Color(0.16, 0.18, 0.20), 0.64, 0.20, 0.32],
			"Paint_LightGrey": [Color(0.48, 0.51, 0.54), 0.66, 0.12, 0.28],
			"Paint_Ordnance": [Color(0.64, 0.65, 0.62), 0.62, 0.10, 0.28],
			"Dark_Metal": [Color(0.18, 0.20, 0.22), 0.48, 0.52, 0.34],
			"Band_Yellow": [Color(0.76, 0.62, 0.14), 0.58, 0.08, 0.32],
			"Blade": [Color(0.11, 0.12, 0.13), 0.68, 0.18, 0.28],
			"Glass": [Color(0.07, 0.11, 0.15), 0.10, 0.40, 0.60],
		},
	}
	var by_role: Dictionary = table.get(role, {})
	return by_role.get(mname, [])


static func _heli_paint(base: Color, edge: Color, wear: float, uv_s: float) -> Dictionary:
	return {
		"family": "armor",
		"base_color": base,
		"edge_color": edge,
		"grime_color": Color(0.18, 0.17, 0.15),
		"top_dust_color": Color(0.42, 0.41, 0.36),
		"uv_scale": uv_s,
		"normal_strength": 1.18,
		"roughness_min": 0.58,
		"roughness_max": 0.89,
		"metallic_base": 0.10,
		"metallic_tex_weight": 0.16,
		"tex_albedo_mix": 0.30,
		"detail_contrast": 0.56,
		"edge_wear_strength": wear,
		"dirt_height": 0.10,
		"dirt_strength": 0.10,
		"top_dust_strength": 0.12,
		"crevice_grime_strength": 0.56,
		"rust_strength": 0.08,
		"panel_scale": 0.64,
		"panel_contrast": 1.85,
	}


static func _heli_metal(base: Color, edge: Color, metallic: float, r_min: float) -> Dictionary:
	return {
		"family": "steel",
		"base_color": base,
		"edge_color": edge,
		"grime_color": Color(0.14, 0.13, 0.12),
		"uv_scale": 0.85,
		"normal_strength": 1.05,
		"roughness_min": r_min,
		"roughness_max": r_min + 0.34,
		"metallic_base": metallic,
		"metallic_tex_weight": 0.35,
		"tex_albedo_mix": 0.40,
		"detail_contrast": 0.48,
		"edge_wear_strength": 0.52,
		"dirt_height": 0.08,
		"dirt_strength": 0.12,
		"top_dust_strength": 0.06,
		"panel_scale": 0.9,
		"panel_contrast": 0.75,
	}
