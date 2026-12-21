## View-only combat surface, drive-type, and unified scene-wind helpers for VFX.
## Reads MapData, TerrainSiteMask, BridgeView, and ModelRoles without ever mutating the Sim.
class_name CombatSurface
extends RefCounted

enum Kind { SAND, SOIL, GRAVEL, ASPHALT, CONCRETE, WATER, ARMOR, INFANTRY }

## Single coherent battlefield breeze (m/s horizontal drift) shared by all smoke and dust layers.
const SCENE_WIND := Vector3(0.85, 0.0, 0.38)

## Manifest model roles representing wheeled vehicles (all other ground vehicles are tracked).
const WHEELED_ROLES := {
	"mcv": true,
	"fuel_tanker": true,
	"harvester": true,
	"recon": true,
	"recon_ru": true,
	"jackal": true,
	"fennek": true,
	"kozak": true,
	"typhoon_mrap": true,
	"toufan_mrap": true,
	"kirpi": true,
	"dongfeng_mengshi": true,
	"kalyani_m4": true,
	"cayman_scout": true,
	"zu23_technical": true,
	"ebrc_jaguar": true,
	"g6": true,
	"bohdana": true,
	"caesar_sph": true,
	"pcl181": true,
	"light_utility": true,
	"cargo_truck": true,
	"command_vehicle": true,
	"krasukha": true,
	"groza_ew": true,
	"apc_wheeled": true,
	"ifv_wheeled": true,
	"vbci": true,
	"boxer_crv": true,
	"stryker_dragoon": true,
	"rosomak": true,
	"btr4": true,
	"chonma_ifv": true,
	"volat_v2": true,
	"aa_vehicle": true,
	"aa_vehicle_us": true,
	"avenger": true,
	"rocket_artillery": true,
	"homar_k": true,
	"phl16": true,
	"pinaka_mlrs": true,
	"kn25_mlrs": true,
	"polonez_m": true,
	"fajr5": true,
	"kowsar_mlrs": true,
	"ballistic_launcher": true,
	"fateh110": true,
	"sam_launcher": true,
	"iris_t_slm": true,
	"s400": true,
	"pongae5": true,
	"bavar373": true,
	"hisar_o": true,
	"sayyad_sam": true,
	"hq9": true,
	"buk": true,
}

const DUST_COLORS := {
	Kind.SAND: Color(0.86, 0.78, 0.63),
	Kind.SOIL: Color(0.58, 0.52, 0.43),
	Kind.GRAVEL: Color(0.66, 0.65, 0.62),
	Kind.ASPHALT: Color(0.50, 0.50, 0.49),
	Kind.CONCRETE: Color(0.70, 0.68, 0.64),
	Kind.WATER: Color(0.84, 0.91, 0.96),
	Kind.ARMOR: Color(0.46, 0.45, 0.44),
}

const VEH_DUST_STRENGTH := {
	Kind.ASPHALT: 0.0,
	Kind.WATER: 0.0,
	Kind.CONCRETE: 0.16,
	Kind.GRAVEL: 0.64,
	Kind.SOIL: 0.84,
	Kind.SAND: 1.0,
}

const ROTOR_STRENGTH := {
	Kind.ASPHALT: 0.22,
	Kind.CONCRETE: 0.28,
	Kind.GRAVEL: 0.72,
	Kind.WATER: 0.86,
	Kind.SOIL: 0.92,
	Kind.SAND: 1.0,
}

const EJECTA_COLORS := {
	Kind.ARMOR: Color(0.32, 0.33, 0.29),
	Kind.ASPHALT: Color(0.30, 0.30, 0.31),
	Kind.CONCRETE: Color(0.64, 0.62, 0.58),
	Kind.GRAVEL: Color(0.52, 0.50, 0.47),
	Kind.SOIL: Color(0.30, 0.24, 0.18),
	Kind.SAND: Color(0.72, 0.63, 0.47),
	Kind.WATER: Color(0.76, 0.86, 0.92),
}

const KIND_NAMES := {
	Kind.SAND: "sand",
	Kind.SOIL: "soil",
	Kind.GRAVEL: "gravel",
	Kind.ASPHALT: "asphalt",
	Kind.CONCRETE: "concrete",
	Kind.WATER: "water",
	Kind.ARMOR: "armor",
	Kind.INFANTRY: "infantry",
}

static var _cached_map_id: int = -1
static var _cached_w: int = 0
static var _cached_h: int = 0
static var _cached_site_img: Image


## Returns the unified scene wind vector combined with `rise_mps` vertical buoyancy.
static func wind_drift(rise_mps: float = 0.0, horizontal_mul: float = 1.0) -> Vector3:
	return Vector3(SCENE_WIND.x * horizontal_mul, rise_mps, SCENE_WIND.z * horizontal_mul)


## Caches the active map's TerrainSiteMask image so per-frame surface queries stay O(1).
static func bind_site_mask(map: MapData, site_tex: ImageTexture) -> void:
	if map == null or site_tex == null:
		clear_cache()
		return
	_cached_map_id = map.get_instance_id()
	_cached_w = map.width
	_cached_h = map.height
	_cached_site_img = site_tex.get_image()


## Clears cached site-mask lookup data (called between matches and in tests).
static func clear_cache() -> void:
	_cached_map_id = -1
	_cached_w = 0
	_cached_h = 0
	_cached_site_img = null


## Classifies the ground surface beneath `world_pos` for dust, rotor wash, tracks, and craters.
static func classify_ground(map: MapData, biome: String, world_pos: Vector3) -> Kind:
	var natural := Kind.SOIL if biome == "temperate" else Kind.SAND
	if map == null:
		return natural
	var cell := WorldSpace.to_cell(world_pos)
	if not map.in_bounds(cell):
		return natural
	var out := natural
	if map.is_bridge(cell) or map.surface_at(cell) == MapData.Surface.ASPHALT:
		out = Kind.ASPHALT
	elif map.terrain_at(cell) == MapData.Terrain.WATER:
		out = Kind.WATER
	elif map.surface_at(cell) == MapData.Surface.CONCRETE:
		out = Kind.CONCRETE
	elif BridgeView.approach_dirt_weight(map, cell) > 0.14 or _shoulder_weight(map, cell) > 0.34:
		out = Kind.GRAVEL
	return out


## Classifies an impact target surface (armor, concrete building, infantry, or ground fallback).
static func classify_hit(map: MapData, biome: String, target: Entity, impact_pos: Vector3) -> Kind:
	if target != null and target.def != null:
		if target.def.is_building():
			return Kind.CONCRETE
		if target.def.category == EntityDef.Category.VEHICLE or target.def.is_air():
			return Kind.ARMOR
		if target.def.category == EntityDef.Category.INFANTRY:
			return Kind.INFANTRY
	return classify_ground(map, biome, impact_pos)


## True when `def` rides on rubber wheels rather than armored tracks.
static func is_wheeled(def: EntityDef, faction: String = "") -> bool:
	if def == null:
		return false
	var role := ""
	if ModelRoles.FACTION_ROLE_BY_DEF.has(def.id) and faction != "":
		var fmap: Dictionary = ModelRoles.FACTION_ROLE_BY_DEF[def.id]
		role = str(fmap.get(faction, ""))
	if role == "":
		role = str(ModelRoles.ROLE_BY_DEF.get(def.id, ""))
	if role == "":
		role = str(ModelScales.EXTRA_ROLE_BY_DEF.get(def.id, ""))
	if role == "" and def.base_def_id != "":
		role = str(ModelRoles.ROLE_BY_DEF.get(def.base_def_id, ""))
	return WHEELED_ROLES.has(role)


## Dust/spray RGB tint matched to surface kind and biome.
static func dust_color(kind: Kind, biome: String = "desert") -> Color:
	if kind == Kind.INFANTRY:
		return Color(0.62, 0.56, 0.47) if biome == "temperate" else Color(0.82, 0.75, 0.61)
	return DUST_COLORS.get(kind, Color(0.76, 0.72, 0.64)) as Color


## Persistent vehicle dust opacity/emission multiplier by surface (0 on asphalt and bridges).
static func vehicle_dust_strength(kind: Kind) -> float:
	return float(VEH_DUST_STRENGTH.get(kind, 0.50))


## Rotor-wash opacity multiplier by ground surface (minimal on paved decks, crisp on sand/water).
static func rotor_wash_strength(kind: Kind) -> float:
	return float(ROTOR_STRENGTH.get(kind, 0.85))


## True when tracked/wheeled vehicles should leave pressed dirt track decals on `kind`.
static func allows_track_marks(kind: Kind) -> bool:
	return kind == Kind.SAND or kind == Kind.SOIL or kind == Kind.GRAVEL


## Ejecta fragment base color for `kind` and biome.
static func ejecta_color(kind: Kind, biome: String = "desert") -> Color:
	if kind == Kind.INFANTRY:
		return Color(0.34, 0.28, 0.21) if biome == "temperate" else Color(0.70, 0.62, 0.46)
	return EJECTA_COLORS.get(kind, Color(0.36, 0.32, 0.28)) as Color


## Human-readable surface key for logs and regression tests.
static func kind_name(kind: Kind) -> String:
	return str(KIND_NAMES.get(kind, "unknown"))


## Speed ratio [0, 1.35] from one sim tick of entity motion (view-only, reads Entity).
static func vehicle_speed_ratio(e: Entity) -> float:
	var step_cells := float(Fx.dist(e.prev_pos, e.pos)) / float(Fx.ONE)
	var mps := step_cells * float(Rules.TICKS_PER_SECOND) * WorldSpace.CELL_SIZE
	return clampf(mps / 6.0, 0.0, 1.35)


static func _shoulder_weight(map: MapData, cell: Vector2i) -> float:
	if (
		_cached_site_img != null
		and _cached_map_id == map.get_instance_id()
		and cell.x >= 0
		and cell.y >= 0
		and cell.x < _cached_w
		and cell.y < _cached_h
	):
		return _cached_site_img.get_pixel(cell.x, cell.y).b
	return 0.0
