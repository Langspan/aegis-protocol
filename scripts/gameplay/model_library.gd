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
	"tos1": "thermobaric_launcher",
	"wall": "wall_barrier",
	"sam_site": "sam_launcher",
	"point_defense": "aa_gun",
	"tech_center": "tech_center",
	"sniper": "sniper",
	"delta": "special_forces",
	"spetsnaz": "special_forces",
	"strategic_us": "command_center",
	"strategic_ru": "ballistic_launcher",
	"ew_truck": "command_vehicle",
}
## When a role has no model yet, use this one instead.
const FALLBACK_ROLE := {"fuel_tanker": "harvester"}
const VEHICLE_LENGTH := {
	"mcv": 2.6,
	"tanker": 2.3,
	"abrams": 2.6,
	"t90m": 2.6,
	"pantsir": 2.0,
	"f35": 3.4,
	"su34": 3.8,
	"reaper": 1.6,
	"scout_car": 1.8,
	"ifv": 2.1,
	"mshorad": 2.3,
	"rocket_artillery": 2.3,
	"howitzer": 2.7,
	"tos1": 2.3,
	"attack_heli": 2.8,
	"transport_heli": 3.1,
}
const INFANTRY_HEIGHT := 1.0
const BUILDING_FILL := 0.9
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
	VehicleMaterials.clear_cache()
	SquadAnimator.clear_cache()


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


## A new node showing `def`, facing -Z, sized for the map grid.
static func build(def: EntityDef, faction: String = "") -> Node3D:
	var root := Node3D.new()
	root.name = "Model"
	if def.id == "guard_turret":
		root.add_child(_turret())
	elif def.id == "airfield":
		root.add_child(_airfield(def))
	elif def.id == "helipad":
		root.add_child(_helipad(def))
	elif def.id == "repair_depot":
		root.add_child(_repair_depot(def))
	elif def.id == "sam_site":
		root.add_child(_sam_site(def))
	elif StrikeModels.handles(def):
		root.add_child(StrikeModels.try_build(def, _imported))
	elif def.is_air():
		root.add_child(_aircraft(def))
	elif def.category == EntityDef.Category.INFANTRY:
		var offsets := SquadAnimator.offsets_for(def)
		var prop_role: String = SquadAnimator.WEAPON_PROP_BY_DEF.get(def.id, "")
		var resolved := def.faction if def.faction != "" else faction
		var soldier_role := "soldier_ru" if resolved == "russia" else "soldier_us"
		for i: int in offsets.size():
			var soldier := _imported(soldier_role, "y", INFANTRY_HEIGHT)
			soldier.name = "Soldier_%d" % i
			if prop_role != "":
				_attach_prop(soldier, prop_role)
			soldier.position = offsets[i]
			root.add_child(soldier)
	elif def.is_building():
		var span := maxi(def.footprint.x, def.footprint.y) * WorldSpace.CELL_SIZE * BUILDING_FILL
		root.add_child(_imported(def.id, "xz", span))
	else:
		root.add_child(_imported(def.id, "z", VEHICLE_LENGTH.get(def.id, 2.0)))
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
	if axis == "y":
		extent = float(size[1])
	elif axis == "xz":
		extent = maxf(float(size[0]), float(size[2]))
	model.scale = Vector3.ONE * (target / maxf(extent, 0.01))
	if str(entry.get("forward", "")) == "+z":
		model.rotation.y = PI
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


static func _turret() -> Node3D:
	var root := Node3D.new()
	root.add_child(_box(Vector3(1.6, 0.4, 1.6), Color(0.55, 0.55, 0.52)))
	var turret := Node3D.new()
	turret.name = "Turret"
	turret.position.y = 0.65
	root.add_child(turret)
	turret.add_child(_cylinder(0.55, 0.5, Color(0.35, 0.4, 0.32)))
	var gun := Node3D.new()
	gun.name = "Gun"
	gun.position = Vector3(0.0, 0.05, -0.7)
	turret.add_child(gun)
	var barrel := _cylinder(0.08, 1.2, Color(0.2, 0.2, 0.2))
	barrel.rotation.x = PI / 2.0
	gun.add_child(barrel)
	var muzzle := Node3D.new()
	muzzle.name = "Muzzle"
	muzzle.position = Vector3(0.0, 0.0, -0.6)
	gun.add_child(muzzle)
	return root


static func _aircraft(def: EntityDef) -> Node3D:
	var role: String = ROLE_BY_DEF.get(def.id, def.id)
	if not manifest().has(role):
		return _drone()
	var model := _imported(def.id, "z", VEHICLE_LENGTH.get(def.id, 2.0))
	for side: String in ["L", "R"]:
		var wing := model.find_child("Wing_Fold_" + side, true, false) as Node3D
		if wing != null:
			wing.rotation.z = WING_UNFOLD if side == "L" else -WING_UNFOLD
	_tune_aircraft_materials(model, role)
	return model


## Gives military aircraft realistic matte/satin tactical paint so they read as grey
## military airframes under the midday desert sun rather than glossy plastic toys.
static func _tune_aircraft_materials(model: Node3D, role: String) -> void:
	for child in model.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var dup: Mesh = null
		for s in mi.mesh.get_surface_count():
			var src := mi.mesh.surface_get_material(s) as StandardMaterial3D
			if src == null:
				continue
			var tuned := _tuned_air_mat(src, role)
			if tuned != null:
				if dup == null:
					dup = mi.mesh.duplicate() as Mesh
				dup.surface_set_material(s, tuned)
		if dup != null:
			mi.mesh = dup


static func _tuned_air_mat(src: StandardMaterial3D, role: String) -> StandardMaterial3D:
	var mname := src.resource_name
	var color := src.albedo_color
	var rough := src.roughness
	var metal := src.metallic
	var spec_val := src.metallic_specular
	if mname == "Aluminium" or mname == "Steel":
		color = src.albedo_color.darkened(0.28)
		rough = 0.5
		metal = 0.55
		spec_val = 0.35
	else:
		var spec := _air_paint_spec(role, mname)
		if spec.is_empty():
			return null
		color = spec[0] as Color
		rough = float(spec[1])
		metal = float(spec[2])
		spec_val = float(spec[3])
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.albedo_texture = src.albedo_texture
	mat.normal_enabled = src.normal_enabled
	mat.normal_texture = src.normal_texture
	mat.transparency = src.transparency
	mat.cull_mode = src.cull_mode
	mat.roughness = rough
	mat.metallic = metal
	mat.metallic_specular = spec_val
	return mat


static func _air_paint_spec(role: String, mname: String) -> Array:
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
		"attack_helicopter":
		{
			"Paint_Olive": [Color(0.34, 0.37, 0.32), 0.74, 0.1, 0.28],
			"Paint_DarkGrey": [Color(0.23, 0.25, 0.28), 0.68, 0.14, 0.32],
		},
		"transport_helicopter":
		{
			"Paint_SeaGrey": [Color(0.38, 0.42, 0.46), 0.72, 0.1, 0.28],
			"Paint_DarkGrey": [Color(0.23, 0.25, 0.28), 0.68, 0.14, 0.32],
		},
	}
	var by_role: Dictionary = table.get(role, {})
	return by_role.get(mname, [])


## A concrete apron with a hardened shelter at the back and two parking spots in front.
static func _airfield(def: EntityDef) -> Node3D:
	var span := Vector2(def.footprint) * WorldSpace.CELL_SIZE
	var root := Node3D.new()
	var apron := _box(Vector3(span.x - 0.6, 0.12, span.y - 0.6), Color(0.42, 0.42, 0.4))
	root.add_child(apron)
	for x: float in [-span.x / 4.0, span.x / 4.0]:
		var line := _box(Vector3(0.12, 0.13, span.y * 0.45), Color(0.85, 0.75, 0.3))
		line.position.x = x
		line.position.z = span.y * 0.22
		root.add_child(line)
	var shelter := _imported("airfield", "xz", span.x * 0.6)
	shelter.rotation.y = 0.0
	shelter.position.z = -span.y * 0.22
	root.add_child(shelter)
	return root


## Landing pad raised slightly above the base slab so its painted markings stay visible.
static func _helipad(def: EntityDef) -> Node3D:
	var span := maxi(def.footprint.x, def.footprint.y) * WorldSpace.CELL_SIZE * BUILDING_FILL
	var pad := _imported("helipad", "xz", span)
	pad.position.y = 0.11
	return pad


## Concrete repair bay with yellow service markings in front and the workshop hall at the back.
static func _repair_depot(def: EntityDef) -> Node3D:
	var span := Vector2(def.footprint) * WorldSpace.CELL_SIZE
	var root := Node3D.new()
	var pad := _box(Vector3(span.x - 0.5, 0.11, span.y - 0.5), Color(0.4, 0.42, 0.4))
	root.add_child(pad)
	for x: float in [-span.x * 0.25, span.x * 0.25]:
		var stripe := _box(Vector3(0.14, 0.12, span.y * 0.42), Color(0.9, 0.78, 0.2))
		stripe.position = Vector3(x, 0.0, span.y * 0.2)
		root.add_child(stripe)
	var hall := _imported("repair_depot", "xz", span.x * 0.72)
	hall.rotation.y = 0.0
	hall.position.z = -span.y * 0.22
	root.add_child(hall)
	return root


## Composes a SAM launcher trailer beside its tracking radar on the same pad.
static func _sam_site(def: EntityDef) -> Node3D:
	var span := maxi(def.footprint.x, def.footprint.y) * WorldSpace.CELL_SIZE
	var root := Node3D.new()
	var launcher := _imported("sam_launcher", "xz", span * 0.55)
	launcher.position = Vector3(-span * 0.18, 0.0, span * 0.08)
	root.add_child(launcher)
	var radar := _imported("sam_radar", "xz", span * 0.45)
	radar.position = Vector3(span * 0.22, 0.0, -span * 0.14)
	root.add_child(radar)
	return root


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
