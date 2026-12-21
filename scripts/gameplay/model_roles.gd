## Manifest model role, canonical class, and physical scale lookup tables for ModelLibrary.
class_name ModelRoles
extends RefCounted

## Default rendered length (m) for loitering munitions when not explicitly overridden.
const DEFAULT_LOITERING_LENGTH := 1.05
## Maximum rendered length (m) for batch/kamikaze loitering munitions so they read as small drones.
const MAX_LOITERING_LENGTH := 1.25

## Canonical class (infantry/vehicle/heli/jet/drone/building) for manifest roles (plus "b2").
const ROLE_CLASS := {
	"construction_yard": "building",
	"power_plant": "building",
	"refinery": "building",
	"barracks": "building",
	"war_factory": "building",
	"radar": "building",
	"guard_turret": "building",
	"wall_barrier": "building",
	"bunker": "building",
	"repair_depot": "building",
	"airfield": "building",
	"helipad": "building",
	"tech_center": "building",
	"sam_site": "building",
	"point_defense_us": "building",
	"point_defense_ru": "building",
	"command_center": "building",
	"oil_derrick": "building",
	"soldier_us": "infantry",
	"soldier_ru": "infantry",
	"soldier_iran": "infantry",
	"soldier_basij": "infantry",
	"soldier_quds": "infantry",
	"soldier_poland": "infantry",
	"soldier_ukraine": "infantry",
	"soldier_uk": "infantry",
	"soldier_france": "infantry",
	"soldier_germany": "infantry",
	"soldier_turkey": "infantry",
	"soldier_india": "infantry",
	"soldier_dprk": "infantry",
	"soldier_belarus": "infantry",
	"special_forces": "infantry",
	"sniper": "infantry",
	"engineer": "infantry",
	"rifleman": "infantry",
	"rocket_soldier": "infantry",
	"aa_soldier": "infantry",
	"mcv": "vehicle",
	"fuel_tanker": "vehicle",
	"harvester": "vehicle",
	"recon": "vehicle",
	"recon_ru": "vehicle",
	"jackal": "vehicle",
	"fennek": "vehicle",
	"kozak": "vehicle",
	"typhoon_mrap": "vehicle",
	"toufan_mrap": "vehicle",
	"kirpi": "vehicle",
	"zu23_technical": "vehicle",
	"ebrc_jaguar": "vehicle",
	"g6": "vehicle",
	"bohdana": "vehicle",
	"caesar_sph": "vehicle",
	"light_utility": "vehicle",
	"cargo_truck": "vehicle",
	"command_vehicle": "vehicle",
	"krasukha": "vehicle",
	"apc_wheeled": "vehicle",
	"apc_tracked": "vehicle",
	"ifv": "vehicle",
	"ifv_ru": "vehicle",
	"boragh_ifv": "vehicle",
	"borsuk": "vehicle",
	"ajax_ifv": "vehicle",
	"puma_ifv": "vehicle",
	"tulpar_ifv": "vehicle",
	"ifv_wheeled": "vehicle",
	"vbci": "vehicle",
	"boxer_crv": "vehicle",
	"stryker_dragoon": "vehicle",
	"rosomak": "vehicle",
	"btr4": "vehicle",
	"bmpt": "vehicle",
	"tank_light": "vehicle",
	"m10_booker": "vehicle",
	"tank_urban": "vehicle",
	"tank_heavy": "vehicle",
	"t14_armata": "vehicle",
	"leopard2": "vehicle",
	"t72": "vehicle",
	"zulfiqar": "vehicle",
	"karrar": "vehicle",
	"gepard": "vehicle",
	"korkut_aa": "vehicle",
	"stormer_hvm": "vehicle",
	"hq9": "vehicle",
	"type99a": "vehicle",
	"challenger2": "vehicle",
	"k2": "vehicle",
	"altay": "vehicle",
	"leclerc": "vehicle",
	"oplot": "vehicle",
	"aa_vehicle": "vehicle",
	"aa_vehicle_us": "vehicle",
	"avenger": "vehicle",
	"aa_tracked": "vehicle",
	"tor_m2": "vehicle",
	"howitzer_sp": "vehicle",
	"malka": "vehicle",
	"m109a7": "vehicle",
	"raad2": "vehicle",
	"pzh2000": "vehicle",
	"krab": "vehicle",
	"as90": "vehicle",
	"firtina": "vehicle",
	"rocket_artillery": "vehicle",
	"homar_k": "vehicle",
	"fajr5": "vehicle",
	"kowsar_mlrs": "vehicle",
	"tos1a": "vehicle",
	"sam_launcher": "vehicle",
	"iris_t_slm": "vehicle",
	"s400": "vehicle",
	"bavar373": "vehicle",
	"hisar_o": "vehicle",
	"sayyad_sam": "vehicle",
	"buk": "vehicle",
	"ballistic_launcher": "vehicle",
	"fateh110": "vehicle",
	"attack_helicopter": "heli",
	"attack_heli_ru": "heli",
	"ah1z": "heli",
	"mi28nm": "heli",
	"tiger_had": "heli",
	"transport_helicopter": "heli",
	"transport_heli_ru": "heli",
	"stealth_fighter": "jet",
	"fighter_alt": "jet",
	"su57": "jet",
	"rafale": "jet",
	"f15ex": "jet",
	"j20": "jet",
	"su22": "jet",
	"b2": "jet",
	"attack_drone": "drone",
	"tb2_bayraktar": "drone",
	"akinci_ucav": "drone",
	"vtol_drone": "drone",
	"loitering_munition": "drone",
}

## Launcher vehicle roles also mounted on fixed base pads for SAM/ballistic structures.
const BUILDING_COMPATIBLE_VEHICLE_ROLES := {
	"sam_launcher": true,
	"iris_t_slm": true,
	"s400": true,
	"bavar373": true,
	"hisar_o": true,
	"hq9": true,
	"ballistic_launcher": true,
}

## Roles valid specifically for small one-way / batch loitering munitions.
const LOITERING_ROLES := {
	"loitering_munition": true,
	"vtol_drone": true,
	"lancet3": true,
	"switchblade600": true,
	"fpv_swarm": true,
	"arash2": true,
}

const ROLE_BY_DEF := {
	"abrams": "tank_urban",
	"t90m": "tank_heavy",
	"pantsir": "aa_vehicle",
	"tanker": "fuel_tanker",
	"f35": "stealth_fighter",
	"su34": "fighter_alt",
	"attack_heli": "attack_helicopter",
	"transport_heli": "transport_helicopter",
	"reaper": "attack_drone",
	"scout_car": "recon",
	"rifleman": "soldier_us",
	"rocket_soldier": "soldier_us",
	"aa_soldier": "soldier_us",
	"engineer": "soldier_us",
	"sniper": "soldier_us",
	"ifv": "ifv",
	"mshorad": "aa_vehicle_us",
	"rocket_artillery": "rocket_artillery",
	"howitzer": "howitzer_sp",
	"tos1": "tos1a",
	"wall": "wall_barrier",
	"sam_site": "sam_site",
	"guard_turret": "guard_turret",
	"point_defense": "point_defense_us",
	"delta": "soldier_us",
	"spetsnaz": "soldier_ru",
	"strategic_us": "command_center",
	"strategic_ru": "ballistic_launcher",
	"strategic_ir": "ballistic_launcher",
	"ew_truck": "krasukha",
	"geran": "loitering_munition",
	"shahed136": "loitering_munition",
	"basij_militia": "soldier_basij",
	"irgc_infantry": "soldier_iran",
	"toophan_team": "soldier_iran",
	"quds_commando": "soldier_quds",
	"grot_squad": "soldier_poland",
	"piorun_team": "soldier_poland",
	"stugna_team": "soldier_ukraine",
	"uk_rifles": "soldier_uk",
	"starstreak_team": "soldier_uk",
	"fr_rifles": "soldier_france",
	"mmp_team": "soldier_france",
	"de_rifles": "soldier_germany",
	"tr_rifles": "soldier_turkey",
	"in_rifles": "soldier_india",
	"kpa_infantry": "soldier_dprk",
	"bulsae_team": "soldier_dprk",
	"by_rifles": "soldier_belarus",
	"zu23_technical": "zu23_technical",
	"boragh_ifv": "boragh_ifv",
	"zulfiqar": "zulfiqar",
	"karrar": "karrar",
	"t84_oplot": "oplot",
	"leclerc_xlr": "leclerc",
	"fajr5": "fajr5",
	"fateh110": "fateh110",
	"mohajer6": "mohajer6",
	"ababil3": "ababil3",
	"kowsar": "kowsar",
	"bavar373": "bavar373",
	"m10_booker": "m10_booker",
	"stryker_dragoon": "stryker_dragoon",
	"m109a7": "m109a7",
	"avenger": "avenger",
	"switchblade600": "switchblade600",
	"ah1z": "ah1z",
	"f15ex": "f15ex",
	"t14_armata": "t14_armata",
	"bmpt": "bmpt",
	"malka": "malka",
	"tor_m2": "tor_m2",
	"lancet3": "lancet3",
	"mi28nm": "mi28nm",
	"su57": "su57",
	"arash2": "arash2",
	"kowsar_mlrs": "kowsar_mlrs",
	"sayyad_sam": "sayyad_sam",
	"raad2": "raad2",
	"toufan_mrap": "toufan_mrap",
	"shahed129": "shahed129",
	"su22_ir": "su22",
	"j20": "j20",
	"type99a": "type99a",
	"hq9": "hq9",
	"dongfeng_mengshi": "dongfeng_mengshi",
	"zbd04a": "zbd04a",
	"phl16": "phl16",
	"wing_loong": "wing_loong",
	"k2pl": "k2",
	"leopard_2pl": "leopard2",
	"leopard_2a8": "leopard2",
	"challenger3": "challenger2",
	"altay": "altay",
	"pongae5": "s400",
	"krab": "krab",
	"borsuk": "borsuk",
	"rosomak": "rosomak",
	"btr4": "btr4",
	"baba_yaga": "baba_yaga",
	"fpv_swarm": "fpv_swarm",
	"pgz09": "pgz09",
	"ajax_ifv": "ajax_ifv",
	"as90": "as90",
	"stormer_hvm": "stormer_hvm",
	"typhoon_uk": "typhoon",
	"ebrc_jaguar": "ebrc_jaguar",
	"vbci": "vbci",
	"caesar_sph": "caesar_sph",
	"bohdana": "bohdana",
	"homar_k": "homar_k",
	"pcl181": "pcl181",
	"jackal": "jackal",
	"kozak": "kozak",
	"kirpi": "kirpi",
	"kalyani_m4": "kalyani_m4",
	"cayman_scout": "typhoon_mrap",
	"tiger_had": "tiger_had",
	"rafale": "rafale",
	"fennek": "fennek",
	"boxer_crv": "boxer_crv",
	"puma_ifv": "puma_ifv",
	"gepard": "gepard",
	"pzh2000": "pzh2000",
	"iris_t_slm": "iris_t_slm",
	"tulpar_ifv": "tulpar_ifv",
	"korkut_aa": "korkut_aa",
	"firtina": "firtina",
	"hisar_o": "hisar_o",
	"tb2_bayraktar": "tb2_bayraktar",
	"akinci_ucav": "akinci_ucav",
	"abhay_ifv": "abhay_ifv",
	"arjun_mk1a": "arjun_mk1a",
	"k9_vajra": "k9_vajra",
	"pinaka_mlrs": "pinaka_mlrs",
	"akash_sam": "akash_sam",
	"prachand_heli": "prachand_heli",
	"tejas_mk1a": "tejas_mk1a",
	"chonma_ifv": "ifv_wheeled",
	"kn25_mlrs": "rocket_artillery",
	"volat_v2": "ifv_wheeled",
	"polonez_m": "rocket_artillery",
	"buk_mb3k": "buk",
	"t72b3m_by": "t72",
}

const FACTION_ROLE_BY_DEF := {
	"rifleman": {"usa": "soldier_us", "russia": "soldier_ru", "iran": "soldier_iran"},
	"rocket_soldier": {"usa": "soldier_us", "russia": "soldier_ru", "iran": "soldier_iran"},
	"aa_soldier": {"usa": "soldier_us", "russia": "soldier_ru", "iran": "soldier_iran"},
	"engineer": {"usa": "soldier_us", "russia": "soldier_ru", "iran": "soldier_iran"},
	"sniper": {"usa": "soldier_us", "russia": "soldier_ru", "iran": "soldier_iran"},
	"ifv": {"usa": "ifv", "russia": "ifv_ru", "iran": "apc_tracked"},
	"scout_car": {"usa": "recon", "russia": "recon_ru", "iran": "recon_ru"},
	"attack_heli":
	{
		"usa": "attack_helicopter",
		"russia": "attack_heli_ru",
		"iran": "attack_helicopter",
		"china": "attack_helicopter",
		"india": "attack_helicopter",
	},
	"transport_heli":
	{
		"usa": "transport_helicopter",
		"russia": "transport_heli_ru",
		"iran": "transport_helicopter",
		"ukraine": "transport_heli_ru",
		"china": "transport_helicopter",
	},
	"point_defense":
	{"usa": "point_defense_us", "russia": "point_defense_ru", "iran": "point_defense_ru"},
	"sam_site": {"usa": "sam_launcher", "russia": "sam_site", "iran": "sam_site"},
}

const VEHICLE_LENGTH := ModelScales.VEHICLE_LENGTH


## Canonical data-driven class derived purely from an EntityDef's simulation attributes.
static func unit_class_of(def: EntityDef) -> String:
	if def.is_building():
		return "building"
	if def.category == EntityDef.Category.INFANTRY:
		return "infantry"
	if def.is_heli():
		return "heli"
	if def.is_jet() or def.is_super_bomber:
		return "jet"
	return "drone" if def.is_drone() else "vehicle"


## True when `def` is a small loitering / batch attack munition rather than a full aircraft.
static func is_loitering_munition(def: EntityDef) -> bool:
	return def.is_kamikaze or (def.is_air() and def.batch_size > 1)


## Canonical class of a manifest model role (empty string if unknown).
static func role_class_of(role: String) -> String:
	if ROLE_CLASS.has(role):
		return str(ROLE_CLASS[role])
	if VehicleMaterials.K3A_ROLE_CLASS.has(role):
		return str(VehicleMaterials.K3A_ROLE_CLASS[role])
	var sc: Script = ModelScales
	var extra: Dictionary = sc.get_script_constant_map().get("EXTRA_ROLE_CLASS", {})
	return str(extra.get(role, AircraftPbrSpecs.AIR_ROLE_CLASS.get(role, "")))


## True when `role`'s class is compatible with `def`'s simulation data class.
static func role_matches_unit_class(role: String, def: EntityDef) -> bool:
	var want := unit_class_of(def)
	var got := role_class_of(role)
	if got == want:
		return got != ""
	return want == "building" and BUILDING_COMPATIBLE_VEHICLE_ROLES.has(role)


## Target rendered Z-length (m) for a mobile unit or aircraft def.
static func length_for_def(def: EntityDef) -> float:
	if VEHICLE_LENGTH.has(def.id):
		return float(VEHICLE_LENGTH[def.id])
	if def.base_def_id != "" and VEHICLE_LENGTH.has(def.base_def_id):
		return float(VEHICLE_LENGTH[def.base_def_id])
	return DEFAULT_LOITERING_LENGTH if is_loitering_munition(def) else 2.0
