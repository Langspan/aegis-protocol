## Side-by-side visual comparison scene: original vs upgraded HQ vs LOD1 vehicles.
class_name VehicleShowcase
extends Node3D

const VEHICLE_PAIRS: Array[Array] = [
	["tank_heavy", "modern_main_battle_tank.glb"],
	["tank_light", "light_recon_tank.glb"],
	["ifv", "ifv.glb"],
	["aa_vehicle", "anti_aircraft_tank.glb"],
	["howitzer_sp", "howitzer_sp.glb"],
	["aa_vehicle_us", "aa_vehicle_us.glb"],
	["fuel_tanker", "military_fuel_tanker_6x6.glb"],
	["mcv", "communications_shelter_truck.glb"],
	["harvester", "military_dump_truck_6x6.glb"],
	["rocket_artillery", "rocket_artillery.glb"],
	["recon", "armored_scout_car.glb"],
	["aa_gun", "twin_anti_aircraft_gun.glb"],
	["howitzer", "towed_howitzer.glb"],
	["sam_launcher", "towed_rocket_launcher.glb"],
	["ballistic_launcher", "rocket_on_erector_trailer.glb"],
]

const VEHICLES_DIR := "res://assets/models/vehicles/"
const ROW_SPACING := 12.0
const COL_SPACING := 8.5

var camera: Camera3D


func _ready() -> void:
	_setup_lighting()
	_setup_ground()
	_populate_pairs()
	camera = Camera3D.new()
	camera.fov = 38.0
	camera.position = Vector3(12.0, 12.0, 20.0)
	add_child(camera)
	camera.look_at(Vector3(12.0, 1.5, 0.0), Vector3.UP)
	camera.make_current()


func _setup_lighting() -> void:
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	var sun := DirectionalLight3D.new()
	sun.shadow_enabled = true
	add_child(env)
	add_child(sun)
	WorldLook.apply(env.environment, sun)
	env.environment.fog_enabled = false


func _setup_ground() -> void:
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(220.0, 220.0)
	ground.mesh = plane
	var mat := StandardMaterial3D.new()
	var sand_alb := ModelLibrary.texture_path("sand", "albedo")
	var sand_norm := ModelLibrary.texture_path("sand", "normal")
	var sand_rgh := ModelLibrary.texture_path("sand", "roughness")
	if sand_alb != "" and ResourceLoader.exists(sand_alb):
		mat.albedo_texture = load(sand_alb) as Texture2D
		mat.albedo_color = Color(0.95, 0.89, 0.80)
		mat.uv1_scale = Vector3(32.0, 32.0, 1.0)
	else:
		mat.albedo_color = Color(0.76, 0.67, 0.53)
	if sand_norm != "" and ResourceLoader.exists(sand_norm):
		mat.normal_enabled = true
		mat.normal_texture = load(sand_norm) as Texture2D
		mat.normal_scale = 0.65
	if sand_rgh != "" and ResourceLoader.exists(sand_rgh):
		mat.roughness_texture = load(sand_rgh) as Texture2D
	mat.roughness = 0.92
	ground.material_override = mat
	ground.position = Vector3(18.0, 0.0, 24.0)
	add_child(ground)


func _populate_pairs() -> void:
	var cols := 5
	for i: int in VEHICLE_PAIRS.size():
		var pair: Array = VEHICLE_PAIRS[i]
		var role := str(pair[0])
		var orig_file := str(pair[1])
		var col := i % cols
		var row := int(floor(float(i) / float(cols)))
		var origin := Vector3(col * (COL_SPACING * 2.1), 0.0, row * ROW_SPACING)
		_spawn_raw(VEHICLES_DIR + orig_file, origin + Vector3(-2.6, 0.0, 0.0), -0.55)
		var hq := _spawn_raw(
			VEHICLES_DIR + role + "_hq.glb", origin + Vector3(2.6, 0.0, 0.0), -0.55
		)
		if hq != null:
			VehicleMaterials.apply_to(hq, role)
		_add_label(role + "  (OLD | UPGRADED)", origin + Vector3(0.0, 0.35, 5.2))


func _spawn_raw(path: String, at: Vector3, yaw: float) -> Node3D:
	if not ResourceLoader.exists(path):
		return null
	var packed := load(path) as PackedScene
	if packed == null:
		return null
	var node := packed.instantiate() as Node3D
	if node == null:
		return null
	node.position = at
	node.rotation.y = yaw
	add_child(node)
	return node


func _add_label(text: String, at: Vector3) -> void:
	var label := Label3D.new()
	label.text = text
	label.font_size = 72
	label.pixel_size = 0.008
	label.outline_size = 12
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position = at
	add_child(label)
