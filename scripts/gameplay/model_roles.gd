## Manifest model role, canonical class, and physical scale lookup tables for ModelLibrary.
class_name ModelRoles
extends RefCounted

## Default rendered length (m) for loitering munitions when not explicitly overridden.
const DEFAULT_LOITERING_LENGTH := 1.05
## Maximum rendered length (m) for batch/kamikaze loitering munitions so they read as small drones.
const MAX_LOITERING_LENGTH := 1.25

## Canonical class for every unit/building model role in manifest.json (plus procedural "b2").
## Classes: infantry, vehicle, heli, jet, drone, building.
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
	"light_utility": "vehicle",
	"cargo_truck": "vehicle",
	"command_vehicle": "vehicle",
	"apc_wheeled": "vehicle",
	"apc_tracked": "vehicle",
	"ifv": "vehicle",
	"ifv_ru": "vehicle",
	"ifv_wheeled": "vehicle",
	"stryker_dragoon": "vehicle",
	"rosomak": "vehicle",
	"btr4": "vehicle",
	"bmpt": "vehicle",
	"tank_light": "vehicle",
	"tank_urban": "vehicle",
	"tank_heavy": "vehicle",
	"t14_armata": "vehicle",
	"type99a": "vehicle",
	"challenger2": "vehicle",
	"k2": "vehicle",
	"altay": "vehicle",
	"leclerc": "vehicle",
	"oplot": "vehicle",
	"aa_vehicle": "vehicle",
	"aa_vehicle_us": "vehicle",
	"aa_tracked": "vehicle",
	"tor_m2": "vehicle",
	"howitzer_sp": "vehicle",
	"m109a7": "vehicle",
	"pzh2000": "vehicle",
	"rocket_artillery": "vehicle",
	"tos1a": "vehicle",
	"sam_launcher": "vehicle",
	"s400": "vehicle",
	"buk": "vehicle",
	"ballistic_launcher": "vehicle",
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
	"s400": true,
	"ballistic_launcher": true,
}

## Roles valid specifically for small one-way / batch loitering munitions.
const LOITERING_ROLES := {
	"loitering_munition": true,
	"vtol_drone": true,
}

const ROLE_BY_DEF := {
	"abrams": "tank_urban",
	"t90m": "tank_heavy",
	"pantsir": "aa_vehicle",
	"tanker": "fuel_tanker",
	"f35": "stealth_fighter",
	"su34": "fighter_alt",
	"helipad": "helipad",
	"attack_heli": "attack_helicopter",
	"transport_heli": "transport_helicopter",
	"repair_depot": "repair_depot",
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
	"oil_derrick": "oil_derrick",
	"tech_center": "tech_center",
	"delta": "soldier_us",
	"spetsnaz": "soldier_ru",
	"strategic_us": "command_center",
	"strategic_ru": "ballistic_launcher",
	"strategic_ir": "ballistic_launcher",
	"ew_truck": "command_vehicle",
	"geran": "loitering_munition",
	"shahed136": "loitering_munition",
	"basij_militia": "soldier_ru",
	"irgc_infantry": "soldier_ru",
	"toophan_team": "soldier_ru",
	"quds_commando": "soldier_ru",
	"zu23_technical": "recon_ru",
	"boragh_ifv": "apc_tracked",
	"zulfiqar": "tank_light",
	"karrar": "tank_heavy",
	"t84_oplot": "oplot",
	"leclerc_xlr": "leclerc",
	"fajr5": "rocket_artillery",
	"fateh110": "ballistic_launcher",
	"mohajer6": "tb2_bayraktar",
	"ababil3": "tb2_bayraktar",
	"kowsar": "fighter_alt",
	"bavar373": "s400",
	"m10_booker": "tank_light",
	"stryker_dragoon": "stryker_dragoon",
	"m109a7": "m109a7",
	"avenger": "aa_vehicle_us",
	"switchblade600": "loitering_munition",
	"ah1z": "ah1z",
	"f15ex": "f15ex",
	"t14_armata": "t14_armata",
	"bmpt": "bmpt",
	"malka": "howitzer_sp",
	"tor_m2": "tor_m2",
	"lancet3": "loitering_munition",
	"mi28nm": "mi28nm",
	"su57": "su57",
	"arash2": "loitering_munition",
	"kowsar_mlrs": "rocket_artillery",
	"sayyad_sam": "s400",
	"raad2": "m109a7",
	"toufan_mrap": "recon_ru",
	"shahed129": "attack_drone",
	"su22_ir": "su22",
	"j20": "j20",
	"type99a": "type99a",
	"hq9": "s400",
	"k2pl": "k2",
	"challenger3": "challenger2",
	"altay": "altay",
	"pongae5": "s400",
	"krab": "m109a7",
	"rosomak": "rosomak",
	"btr4": "btr4",
	"baba_yaga": "vtol_drone",
	"pgz09": "aa_tracked",
	"as90": "m109a7",
	"stormer_hvm": "aa_tracked",
	"typhoon_uk": "fighter_alt",
	"ebrc_jaguar": "ifv_wheeled",
	"vbci": "ifv_wheeled",
	"caesar_sph": "howitzer_sp",
	"tiger_had": "tiger_had",
	"rafale": "rafale",
	"boxer_crv": "ifv_wheeled",
	"gepard": "aa_tracked",
	"pzh2000": "pzh2000",
	"korkut_aa": "aa_tracked",
	"firtina": "m109a7",
	"tb2_bayraktar": "tb2_bayraktar",
	"akinci_ucav": "akinci_ucav",
	"arjun_mk1a": "tank_urban",
	"k9_vajra": "m109a7",
	"pinaka_mlrs": "rocket_artillery",
	"akash_sam": "buk",
	"prachand_heli": "attack_helicopter",
	"chonma_ifv": "ifv_wheeled",
	"kn25_mlrs": "rocket_artillery",
	"volat_v2": "ifv_wheeled",
	"polonez_m": "rocket_artillery",
	"buk_mb3k": "buk",
}

const FACTION_ROLE_BY_DEF := {
	"rifleman": {"usa": "soldier_us", "russia": "soldier_ru", "iran": "soldier_ru"},
	"rocket_soldier": {"usa": "soldier_us", "russia": "soldier_ru", "iran": "soldier_ru"},
	"aa_soldier": {"usa": "soldier_us", "russia": "soldier_ru", "iran": "soldier_ru"},
	"engineer": {"usa": "soldier_us", "russia": "soldier_ru", "iran": "soldier_ru"},
	"sniper": {"usa": "soldier_us", "russia": "soldier_ru", "iran": "soldier_ru"},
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

const VEHICLE_LENGTH := {
	"mcv": 2.7,
	"tanker": 2.4,
	"abrams": 2.6,
	"t90m": 2.6,
	"pantsir": 2.2,
	"f35": 3.6,
	"su34": 3.7,
	"reaper": 1.9,
	"scout_car": 1.8,
	"ifv": 2.1,
	"mshorad": 2.2,
	"rocket_artillery": 2.6,
	"howitzer": 2.8,
	"tos1": 2.7,
	"ew_truck": 2.5,
	"attack_heli": 3.5,
	"transport_heli": 4.4,
	"geran": 1.05,
	"shahed136": 1.05,
	"arash2": 1.15,
	"switchblade600": 0.80,
	"lancet3": 0.85,
	"fpv_swarm": 0.70,
	"zu23_technical": 1.8,
	"boragh_ifv": 2.0,
	"zulfiqar": 2.4,
	"karrar": 2.6,
	"fajr5": 2.6,
	"fateh110": 2.8,
	"mohajer6": 1.5,
	"ababil3": 1.3,
	"kowsar": 3.2,
	"m10_booker": 2.3,
	"stryker_dragoon": 2.15,
	"m109a7": 2.8,
	"avenger": 1.95,
	"ah1z": 3.4,
	"f15ex": 3.8,
	"t14_armata": 2.8,
	"bmpt": 2.4,
	"malka": 3.0,
	"tor_m2": 2.3,
	"mi28nm": 3.6,
	"su57": 3.7,
	"kowsar_mlrs": 2.4,
	"sayyad_sam": 2.5,
	"raad2": 2.7,
	"toufan_mrap": 1.95,
	"shahed129": 1.85,
	"su22_ir": 3.6,
	"j20": 3.75,
	"rosomak": 2.15,
	"btr4": 2.15,
	"baba_yaga": 1.25,
	"pgz09": 2.3,
	"jackal": 1.75,
	"challenger3": 2.65,
	"type99a": 2.65,
	"k2pl": 2.65,
	"altay": 2.65,
	"stormer_hvm": 2.1,
	"typhoon_uk": 3.55,
	"ebrc_jaguar": 2.2,
	"vbci": 2.15,
	"leclerc_xlr": 2.55,
	"tiger_had": 3.3,
	"rafale": 3.5,
	"fennek": 1.75,
	"boxer_crv": 2.2,
	"leopard_2a8": 2.65,
	"gepard": 2.35,
	"pzh2000": 2.85,
	"kirpi": 1.9,
	"korkut_aa": 2.25,
	"tb2_bayraktar": 1.45,
	"akinci_ucav": 1.95,
	"kozak": 1.85,
	"kalyani_m4": 1.85,
	"arjun_mk1a": 2.65,
	"pinaka_mlrs": 2.65,
	"akash_sam": 2.35,
	"prachand_heli": 3.3,
	"tejas_mk1a": 3.15,
	"chonma_ifv": 2.1,
	"kn25_mlrs": 2.8,
	"volat_v2": 2.15,
	"t72b3m_by": 2.55,
	"polonez_m": 2.75,
	"buk_mb3k": 2.55,
	"homar_k": 2.65,
	"phl16": 2.75,
}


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
	if def.is_drone():
		return "drone"
	return "vehicle"


## True when `def` is a small loitering / batch attack munition rather than a full aircraft.
static func is_loitering_munition(def: EntityDef) -> bool:
	return def.is_kamikaze or (def.is_air() and def.batch_size > 1)


## Canonical class of a manifest model role (empty string if unknown).
static func role_class_of(role: String) -> String:
	return str(ROLE_CLASS.get(role, ""))


## True when `role`'s class is compatible with `def`'s simulation data class.
static func role_matches_unit_class(role: String, def: EntityDef) -> bool:
	var want := unit_class_of(def)
	var got := role_class_of(role)
	if got == "":
		return false
	if got == want:
		return true
	if want == "building" and BUILDING_COMPATIBLE_VEHICLE_ROLES.has(role):
		return true
	return false


## Target rendered Z-length (m) for a mobile unit or aircraft def.
static func length_for_def(def: EntityDef) -> float:
	if VEHICLE_LENGTH.has(def.id):
		return float(VEHICLE_LENGTH[def.id])
	if def.base_def_id != "" and VEHICLE_LENGTH.has(def.base_def_id):
		return float(VEHICLE_LENGTH[def.base_def_id])
	if is_loitering_munition(def):
		return DEFAULT_LOITERING_LENGTH
	return 2.0
