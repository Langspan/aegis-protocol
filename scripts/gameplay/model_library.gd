## Builds the 3D look of every unit and building: imported models from
## assets/models/manifest.json where we have them, simple shapes otherwise.
class_name ModelLibrary
extends RefCounted

const MANIFEST := "res://assets/models/manifest.json"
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
	"sniper": "sniper",
	"delta": "special_forces",
	"spetsnaz": "special_forces",
	"strategic_us": "command_center",
	"strategic_ru": "ballistic_launcher",
	"strategic_ir": "ballistic_launcher",
	"ew_truck": "command_vehicle",
	"geran": "loitering_munition",
	"shahed136": "loitering_munition",
	"basij_militia": "soldier_ru",
	"irgc_infantry": "soldier_ru",
	"toophan_team": "soldier_ru",
	"quds_commando": "special_forces",
	"zu23_technical": "recon_ru",
	"boragh_ifv": "apc_tracked",
	"zulfiqar": "tank_light",
	"karrar": "tank_heavy",
	"fajr5": "rocket_artillery",
	"fateh110": "ballistic_launcher",
	"mohajer6": "attack_drone",
	"ababil3": "attack_drone",
	"kowsar": "fighter_alt",
	"bavar373": "sam_site",
}
## Faction-specific manifest role overrides for shared unit/structure defs.
const FACTION_ROLE_BY_DEF := {
	"ifv": {"usa": "ifv", "russia": "ifv_ru", "iran": "apc_tracked"},
	"scout_car": {"usa": "recon", "russia": "recon_ru", "iran": "recon_ru"},
	"transport_heli":
	{"usa": "transport_helicopter", "russia": "transport_heli_ru", "iran": "transport_helicopter"},
	"point_defense":
	{"usa": "point_defense_us", "russia": "point_defense_ru", "iran": "point_defense_ru"},
	"sam_site": {"usa": "sam_launcher", "russia": "sam_site", "iran": "sam_site"},
}
## When a role has no model yet, use this one instead.
const FALLBACK_ROLE := {"fuel_tanker": "harvester"}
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
	"zu23_technical": 1.8,
	"boragh_ifv": 2.0,
	"zulfiqar": 2.4,
	"karrar": 2.6,
	"fajr5": 2.6,
	"fateh110": 2.8,
	"mohajer6": 1.8,
	"ababil3": 1.5,
	"kowsar": 3.4,
}
const INFANTRY_HEIGHT := 1.1
const BUILDING_FILL := 0.84
const DRONE_HEIGHT := 2.5
const HELI_HEIGHT := 3.8
const JET_HEIGHT := 6.0
## How far the Su-34 model's folded outer wings turn down for flight.
const WING_UNFOLD := 1.75

static var _manifest: Dictionary = {}
static var _scenes: Dictionary[String, PackedScene] = {}


static func manifest() -> Dictionary:
	if _manifest.is_empty() and ResourceLoader.exists(MANIFEST):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST))
		_manifest = parsed if parsed is Dictionary else {}
	return _manifest


## Drops cached scenes so nothing is held at exit (used by tests).
static func clear_cache() -> void:
	_scenes.clear()
	_manifest.clear()
	AircraftMaterials.clear_cache()
	VehicleMaterials.clear_cache()
	BuildingMaterials.clear_cache()
	TeamVisuals.clear_cache()
	SquadAnimator.clear_cache()
	HeliAnimator.clear_cache()
	BridgeView.clear_cache()
	MapLandmarksView.clear_cache()


static func sound_path(key: String) -> String:
	var sounds: Dictionary = manifest().get("sounds", {})
	return str(sounds.get(key, ""))


static func texture_path(surface: String, map: String) -> String:
	var textures: Dictionary = manifest().get("textures", {})
	var entry: Dictionary = textures.get(surface, {})
	return str(entry.get(map, ""))


static func flight_height(def: EntityDef) -> float:
	if def.is_super_bomber:
		return 8.2
	if def.is_jet():
		return JET_HEIGHT
	if def.is_heli():
		return HELI_HEIGHT
	return DRONE_HEIGHT if def.is_air() else 0.0


## Height of this entity right now: jets and helicopters sit on the ground while parked.
static func height_of(e: Entity) -> float:
	if (e.def.is_jet() or e.def.is_heli()) and e.air_state == Entity.AirState.DOCKED:
		return 0.0
	return flight_height(e.def)


## Resolves the manifest model role for `def_id` and `faction`.
static func role_for_def(def_id: String, faction: String = "") -> String:
	var base_fac := Rules.base_faction_of(faction) if faction != "" else ""
	if faction != "" and FACTION_ROLE_BY_DEF.has(def_id):
		var by_fac: Dictionary = FACTION_ROLE_BY_DEF[def_id]
		if by_fac.has(faction):
			return str(by_fac[faction])
		if by_fac.has(base_fac):
			return str(by_fac[base_fac])
	if ROLE_BY_DEF.has(def_id):
		return str(ROLE_BY_DEF[def_id])
	var def := Rules.get_def(def_id)
	if def != null and def.base_def_id != "":
		return role_for_def(def.base_def_id, faction)
	return def_id


## A new node showing `def`, facing -Z, sized for the map grid.
static func build(def: EntityDef, faction: String = "") -> Node3D:
	var root := Node3D.new()
	root.name = "Model"
	var resolved := def.faction if def.faction != "" else faction
	if def.id == "guard_turret":
		root.add_child(_guard_turret(def))
	elif def.id == "point_defense":
		root.add_child(_point_defense(def, resolved))
	elif def.id == "airfield":
		root.add_child(_airfield(def))
	elif def.id == "helipad":
		root.add_child(_helipad(def))
	elif def.id == "repair_depot":
		root.add_child(_repair_depot(def))
	elif def.id == "sam_site" or def.id == "bavar373" or def.base_def_id == "sam_site":
		root.add_child(_sam_site(def, resolved))
	elif StrikeModels.handles(def):
		root.add_child(StrikeModels.try_build(def, _imported, _scenes))
	elif def.is_air():
		root.add_child(_aircraft(def, resolved))
	elif def.category == EntityDef.Category.INFANTRY:
		var offsets := SquadAnimator.offsets_for(def)
		var base_fac := Rules.base_faction_of(resolved)
		var soldier_role := "soldier_us" if base_fac == "usa" or base_fac == "" else "soldier_ru"
		for i: int in offsets.size():
			var soldier := _imported(soldier_role, "y", INFANTRY_HEIGHT)
			soldier.name = "Soldier_%d" % i
			var prop_role := SquadAnimator.weapon_role_for(def.id, resolved, i, offsets.size())
			if prop_role != "":
				_attach_prop(soldier, prop_role)
			soldier.position = offsets[i]
			root.add_child(soldier)
	elif def.is_building():
		var span := maxi(def.footprint.x, def.footprint.y) * WorldSpace.CELL_SIZE * BUILDING_FILL
		var b_role := role_for_def(def.id, resolved)
		root.add_child(_imported(b_role, "xz", span))
	else:
		var role := role_for_def(def.id, resolved)
		var length: float = float(
			VEHICLE_LENGTH.get(def.id, VEHICLE_LENGTH.get(def.base_def_id, 2.0))
		)
		var veh := _imported(role, "z", length)
		VehicleSilhouettes.tune(veh, def.base_def_id if def.base_def_id != "" else def.id)
		root.add_child(veh)
	return root


static func _imported(def_id: String, axis: String, target: float) -> Node3D:
	var role: String = ROLE_BY_DEF.get(def_id, def_id)
	if not manifest().has(role):
		role = FALLBACK_ROLE.get(role, role)
	var entry: Dictionary = manifest().get(role, {})
	var path := str(entry.get("path", ""))
	if path == "" or not ResourceLoader.exists(path):
		return _box(Vector3(target, target * 0.5, target), Color(0.5, 0.55, 0.45))
	if not _scenes.has(path):
		_scenes[path] = load(path)
	var model: Node3D = _scenes[path].instantiate()
	var size: Array = entry.get("size_m", [1.0, 1.0, 1.0])
	var extent := float(size[2])
	if axis == "x":
		extent = float(size[0])
	elif axis == "y":
		extent = float(size[1])
	elif axis == "xz":
		extent = maxf(float(size[0]), float(size[2]))
	model.scale = Vector3.ONE * (target / maxf(extent, 0.01))
	if str(entry.get("forward", "")) == "+z":
		model.rotation.y = PI
	if BuildingMaterials.uses_building_pbr(entry):
		BuildingMaterials.enhance_imported(model, role, entry)
	elif not path.begins_with("res://assets/models/aircraft/"):
		VehicleMaterials.enhance_imported(model, role, entry)
	return model


static func _attach_prop(soldier: Node3D, prop_role: String) -> void:
	var entry: Dictionary = manifest().get(prop_role, {})
	var path := str(entry.get("path", ""))
	if path == "" or not ResourceLoader.exists(path):
		return
	if not _scenes.has(path):
		_scenes[path] = load(path)
	var prop: Node3D = _scenes[path].instantiate()
	SquadAnimator.attach_weapon(soldier, prop, prop_role, entry)


static func _box(size: Vector3, color: Color) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.position.y = size.y / 2.0
	node.material_override = flat(color)
	return node


static func _cylinder(radius: float, height: float, color: Color) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = flat(color)
	return node


## Fortified 57mm automated gun turret with Turret/Gun/Muzzle nodes for TurretAnimator.
static func _guard_turret(def: EntityDef) -> Node3D:
	var span := maxi(def.footprint.x, def.footprint.y) * WorldSpace.CELL_SIZE
	var turret := _imported("guard_turret", "x", span * BUILDING_FILL)
	turret.position.y = 0.08
	return turret


## Faction point defense: US Phalanx C-RAM or Russian/Iranian Tor-M2 emplacement.
static func _point_defense(def: EntityDef, faction: String) -> Node3D:
	var span := maxi(def.footprint.x, def.footprint.y) * WorldSpace.CELL_SIZE
	var base := Rules.base_faction_of(faction)
	var role := "point_defense_us" if base == "usa" or base == "" else "point_defense_ru"
	var pd := _imported(role, "x", span * BUILDING_FILL)
	pd.position.y = 0.08
	return pd


static func _aircraft(def: EntityDef, faction: String = "") -> Node3D:
	var role := role_for_def(def.id, faction)
	if not manifest().has(role):
		return _drone()
	var length: float = float(VEHICLE_LENGTH.get(def.id, VEHICLE_LENGTH.get(def.base_def_id, 2.0)))
	var model := _imported(role, "z", length)
	for side: String in ["L", "R"]:
		var wing := model.find_child("Wing_Fold_" + side, true, false) as Node3D
		if wing != null:
			wing.rotation.z = WING_UNFOLD if side == "L" else -WING_UNFOLD
	AircraftMaterials.tune_and_attach_lod1(model, role, _scenes)
	return model


## Full-footprint forward military airbase with hardened shelter, ATC tower, and apron.
static func _airfield(def: EntityDef) -> Node3D:
	var span := maxi(def.footprint.x, def.footprint.y) * WorldSpace.CELL_SIZE * BUILDING_FILL
	var base := _imported("airfield", "xz", span)
	base.position.y = 0.06
	return base


## Landing pad raised slightly above the base slab so its painted markings stay visible.
static func _helipad(def: EntityDef) -> Node3D:
	var span := maxi(def.footprint.x, def.footprint.y) * WorldSpace.CELL_SIZE * BUILDING_FILL
	var pad := _imported("helipad", "xz", span)
	pad.position.y = 0.11
	return pad


## Open drive-on concrete repair bay with overhead portal gantry crane and rear workshop.
static func _repair_depot(def: EntityDef) -> Node3D:
	var span := maxi(def.footprint.x, def.footprint.y) * WorldSpace.CELL_SIZE * BUILDING_FILL
	var depot := _imported("repair_depot", "xz", span)
	depot.rotation.y = 0.0
	depot.position.y = 0.08
	return depot


## Integrated SAM site: US Patriot MAN 8x8 launcher or Russian/Iranian fortified battery.
static func _sam_site(def: EntityDef, faction: String = "") -> Node3D:
	var span := maxi(def.footprint.x, def.footprint.y) * WorldSpace.CELL_SIZE * BUILDING_FILL
	var base := Rules.base_faction_of(faction)
	var role := "sam_launcher" if base == "usa" else "sam_site"
	var site := _imported(role, "xz", span)
	site.position.y = 0.06
	return site


static func _drone() -> Node3D:
	var root := Node3D.new()
	root.add_child(_box(Vector3(0.5, 0.18, 0.8), Color(0.3, 0.32, 0.35)))
	for x: float in [-0.45, 0.45]:
		for z: float in [-0.45, 0.45]:
			var rotor := _cylinder(0.25, 0.03, Color(0.15, 0.15, 0.15, 0.7))
			rotor.position = Vector3(x, 0.2, z)
			root.add_child(rotor)
	return root


static func flat(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.8
	if color.a < 1.0:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return mat
