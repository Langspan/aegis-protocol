## National infantry uniform palettes, camo configs, and regional facial/skin presets.
class_name NationalUniformSpecs
extends RefCounted

## National uniform specs keyed by manifest role name.
const SPECS := {
	"soldier_iran":
	{
		"base_role": "soldier_ru",
		"camo_tex": "camo_iran_woodland.png",
		"camo_scale": 5.2,
		"helmet_color": Color(0.24, 0.28, 0.20),
		"helmet_camo_mix": 0.42,
		"kit_color": Color(0.32, 0.33, 0.24),
		"kit_camo_mix": 0.20,
		"boot_color": Color(0.14, 0.13, 0.11),
		"civilian_mix": 0.0,
		"skin_group": "mideast",
		"headgear": "",
		"headgear_color": Color(0.24, 0.28, 0.20),
	},
	"soldier_basij":
	{
		"base_role": "soldier_ru",
		"camo_tex": "camo_iran_basij.png",
		"camo_scale": 4.8,
		"helmet_color": Color(0.21, 0.22, 0.18),
		"helmet_camo_mix": 0.20,
		"kit_color": Color(0.44, 0.37, 0.26),
		"kit_camo_mix": 0.06,
		"boot_color": Color(0.17, 0.14, 0.11),
		"civilian_mix": 0.82,
		"skin_group": "mideast",
		"headgear": "militia_band",
		"headgear_color": Color(0.14, 0.19, 0.11),
	},
	"soldier_quds":
	{
		"base_role": "soldier_ru",
		"camo_tex": "camo_iran_quds.png",
		"camo_scale": 5.6,
		"helmet_color": Color(0.13, 0.14, 0.15),
		"helmet_camo_mix": 0.18,
		"kit_color": Color(0.11, 0.12, 0.13),
		"kit_camo_mix": 0.08,
		"boot_color": Color(0.09, 0.09, 0.10),
		"civilian_mix": 0.0,
		"skin_group": "mideast",
		"headgear": "nvg_ops",
		"headgear_color": Color(0.11, 0.12, 0.13),
	},
	"soldier_poland":
	{
		"base_role": "soldier_us",
		"camo_tex": "camo_poland_wz93.png",
		"camo_scale": 5.2,
		"helmet_color": Color(0.24, 0.30, 0.21),
		"helmet_camo_mix": 0.62,
		"kit_color": Color(0.25, 0.28, 0.21),
		"kit_camo_mix": 0.22,
		"boot_color": Color(0.12, 0.12, 0.11),
		"civilian_mix": 0.0,
		"skin_group": "slavic",
		"headgear": "",
		"headgear_color": Color(0.24, 0.29, 0.20),
	},
	"soldier_ukraine":
	{
		"base_role": "soldier_us",
		"camo_tex": "camo_ukraine_mm14.png",
		"camo_scale": 5.8,
		"helmet_color": Color(0.47, 0.48, 0.39),
		"helmet_camo_mix": 0.56,
		"kit_color": Color(0.43, 0.41, 0.31),
		"kit_camo_mix": 0.24,
		"boot_color": Color(0.35, 0.29, 0.22),
		"civilian_mix": 0.0,
		"skin_group": "slavic",
		"headgear": "",
		"headgear_color": Color(0.50, 0.48, 0.36),
	},
	"soldier_uk":
	{
		"base_role": "soldier_us",
		"camo_tex": "camo_uk_mtp.png",
		"camo_scale": 5.0,
		"helmet_color": Color(0.55, 0.52, 0.41),
		"helmet_camo_mix": 0.64,
		"kit_color": Color(0.52, 0.47, 0.36),
		"kit_camo_mix": 0.28,
		"boot_color": Color(0.37, 0.30, 0.21),
		"civilian_mix": 0.0,
		"skin_group": "western",
		"headgear": "",
		"headgear_color": Color(0.54, 0.50, 0.38),
	},
	"soldier_france":
	{
		"base_role": "soldier_us",
		"camo_tex": "camo_france_cce.png",
		"camo_scale": 4.8,
		"helmet_color": Color(0.29, 0.33, 0.24),
		"helmet_camo_mix": 0.58,
		"kit_color": Color(0.37, 0.33, 0.25),
		"kit_camo_mix": 0.20,
		"boot_color": Color(0.18, 0.14, 0.11),
		"civilian_mix": 0.0,
		"skin_group": "western",
		"headgear": "",
		"headgear_color": Color(0.29, 0.34, 0.24),
	},
	"soldier_germany":
	{
		"base_role": "soldier_us",
		"camo_tex": "camo_germany_flecktarn.png",
		"camo_scale": 5.6,
		"helmet_color": Color(0.24, 0.29, 0.20),
		"helmet_camo_mix": 0.72,
		"kit_color": Color(0.28, 0.32, 0.23),
		"kit_camo_mix": 0.32,
		"boot_color": Color(0.11, 0.11, 0.12),
		"civilian_mix": 0.0,
		"skin_group": "western",
		"headgear": "",
		"headgear_color": Color(0.23, 0.28, 0.19),
	},
	"soldier_turkey":
	{
		"base_role": "soldier_us",
		"camo_tex": "camo_turkey_m2021.png",
		"camo_scale": 5.6,
		"helmet_color": Color(0.51, 0.45, 0.35),
		"helmet_camo_mix": 0.35,
		"kit_color": Color(0.49, 0.43, 0.32),
		"kit_camo_mix": 0.16,
		"boot_color": Color(0.42, 0.35, 0.26),
		"civilian_mix": 0.0,
		"skin_group": "mideast",
		"headgear": "",
		"headgear_color": Color(0.51, 0.45, 0.35),
	},
	"soldier_india":
	{
		"base_role": "soldier_ru",
		"camo_tex": "camo_india_digital.png",
		"camo_scale": 5.8,
		"helmet_color": Color(0.24, 0.29, 0.19),
		"helmet_camo_mix": 0.35,
		"kit_color": Color(0.31, 0.30, 0.21),
		"kit_camo_mix": 0.20,
		"boot_color": Color(0.15, 0.13, 0.11),
		"civilian_mix": 0.0,
		"skin_group": "south_asian",
		"headgear": "patka",
		"headgear_color": Color(0.17, 0.20, 0.13),
	},
	"soldier_dprk":
	{
		"base_role": "soldier_ru",
		"camo_tex": "camo_dprk_olive.png",
		"camo_scale": 5.0,
		"helmet_color": Color(0.24, 0.28, 0.19),
		"helmet_camo_mix": 0.10,
		"kit_color": Color(0.42, 0.33, 0.22),
		"kit_camo_mix": 0.05,
		"boot_color": Color(0.12, 0.12, 0.12),
		"civilian_mix": 0.0,
		"skin_group": "east_asian",
		"headgear": "steel_pot",
		"headgear_color": Color(0.16, 0.20, 0.12),
	},
	"soldier_belarus":
	{
		"base_role": "soldier_ru",
		"camo_tex": "camo_belarus_woodland.png",
		"camo_scale": 5.4,
		"helmet_color": Color(0.21, 0.29, 0.23),
		"helmet_camo_mix": 0.50,
		"kit_color": Color(0.20, 0.26, 0.22),
		"kit_camo_mix": 0.24,
		"boot_color": Color(0.11, 0.12, 0.11),
		"civilian_mix": 0.0,
		"skin_group": "slavic",
		"headgear": "",
		"headgear_color": Color(0.21, 0.29, 0.23),
	},
}

## Regional skin & beard presets: [melanin, warmth, stubble, age_contrast].
const REGIONAL_SKIN_PRESETS := {
	"mideast":
	[
		Vector4(0.18, 0.08, 0.62, 0.30),
		Vector4(0.28, 0.06, 0.78, 0.44),
		Vector4(0.12, 0.10, 0.54, 0.26),
		Vector4(0.36, 0.05, 0.85, 0.60),
		Vector4(0.22, 0.09, 0.48, 0.34),
		Vector4(0.32, 0.06, 0.70, 0.48),
	],
	"south_asian":
	[
		Vector4(0.42, 0.07, 0.58, 0.28),
		Vector4(0.56, 0.05, 0.72, 0.42),
		Vector4(0.36, 0.08, 0.44, 0.24),
		Vector4(0.64, 0.04, 0.80, 0.56),
		Vector4(0.48, 0.06, 0.52, 0.32),
		Vector4(0.52, 0.05, 0.66, 0.46),
	],
	"east_asian":
	[
		Vector4(0.08, 0.09, 0.14, 0.22),
		Vector4(0.16, 0.08, 0.22, 0.36),
		Vector4(0.04, 0.10, 0.10, 0.20),
		Vector4(0.20, 0.07, 0.28, 0.50),
		Vector4(0.12, 0.08, 0.12, 0.26),
		Vector4(0.14, 0.09, 0.20, 0.40),
	],
}

## Deterministic 6-profile facial variation presets per base faction:
## [BroadJaw, LongGaunt, HeavyBrow, WeatheredAge, BroadFeatures].
const SHAPE_PRESETS_US: Array[Array] = [
	[0.45, 0.0, 0.25, 0.15, 0.0],
	[0.0, 0.55, 0.10, 0.35, 0.15],
	[0.20, 0.0, 0.50, 0.20, 0.65],
	[0.65, 0.0, 0.35, 0.65, 0.0],
	[0.0, 0.45, 0.55, 0.10, 0.35],
	[0.35, 0.25, 0.0, 0.50, 0.55],
]
const SHAPE_PRESETS_RU: Array[Array] = [
	[0.55, 0.0, 0.35, 0.25, 0.10],
	[0.0, 0.60, 0.20, 0.45, 0.0],
	[0.30, 0.0, 0.60, 0.30, 0.45],
	[0.65, 0.0, 0.40, 0.72, 0.0],
	[0.15, 0.35, 0.15, 0.18, 0.65],
	[0.40, 0.40, 0.45, 0.55, 0.20],
]
const SKIN_PRESETS_US: Array[Vector4] = [
	Vector4(0.02, 0.04, 0.32, 0.22),
	Vector4(0.28, 0.08, 0.62, 0.38),
	Vector4(0.74, 0.04, 0.42, 0.26),
	Vector4(-0.14, 0.10, 0.82, 0.68),
	Vector4(0.46, 0.06, 0.14, 0.18),
	Vector4(0.14, -0.02, 0.52, 0.48),
]
const SKIN_PRESETS_RU: Array[Vector4] = [
	Vector4(-0.12, 0.08, 0.48, 0.32),
	Vector4(-0.04, 0.04, 0.78, 0.52),
	Vector4(0.10, 0.12, 0.30, 0.28),
	Vector4(-0.18, 0.10, 0.88, 0.74),
	Vector4(0.26, 0.04, 0.20, 0.22),
	Vector4(0.04, 0.06, 0.62, 0.46),
]
const EYE_COLORS: Array[Vector4] = [
	Vector4(0.36, 0.23, 0.13, 1.0),
	Vector4(0.48, 0.34, 0.18, 1.0),
	Vector4(0.32, 0.42, 0.48, 1.0),
	Vector4(0.36, 0.42, 0.28, 1.0),
	Vector4(0.22, 0.15, 0.10, 1.0),
	Vector4(0.42, 0.32, 0.20, 1.0),
]
