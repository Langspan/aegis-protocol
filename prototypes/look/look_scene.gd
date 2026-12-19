## A staged desert battle scene with one of three lighting presets, to judge
## the look of the game. Uses HDRI skies and desert textures from the asset
## manifest when present, procedural fallbacks otherwise.
extends Node3D

enum Preset { MIDDAY, GOLDEN, HAZE }

const SIZE := 160.0
const GRID := 128
const HILL_HEIGHT := 9.0
const VALLEY_RADIUS := 45.0

@export var preset: Preset = Preset.MIDDAY

var rts_camera := RtsCamera.new()
var effects := Effects.new()
var _noise := FastNoiseLite.new()
var _boom_timer := 0.0
var _jets: Array[Node3D] = []


func _ready() -> void:
	_noise.seed = 4
	_noise.frequency = 0.012
	_noise.fractal_octaves = 5
	_build_environment()
	_build_terrain()
	_stage_battle()
	add_child(effects)
	add_child(rts_camera)
	rts_camera.bounds = Rect2(0, 0, SIZE, SIZE)
	set_view(false)


## RTS view (the normal game camera) or a low cinematic angle that shows sky and hills.
func set_view(cinematic: bool) -> void:
	rts_camera.focus(Vector3(84, 0, 78))
	rts_camera.zoom = 34.0
	rts_camera.call("_apply_zoom")
	if cinematic:
		rts_camera.camera.position = Vector3(-26, 14, 34)
		rts_camera.camera.look_at(rts_camera.global_position + Vector3(8, 2, -6))


func height_at(x: float, z: float) -> float:
	var center := Vector2(SIZE / 2.0, SIZE / 2.0)
	var d := Vector2(x, z).distance_to(center)
	var hills := clampf((d - VALLEY_RADIUS) / 30.0, 0.0, 1.0)
	var n := (_noise.get_noise_2d(x, z) + 0.5) * HILL_HEIGHT
	return n * hills * hills + _noise.get_noise_2d(x * 4.0, z * 4.0) * 0.25


func _process(delta: float) -> void:
	_boom_timer -= delta
	if _boom_timer <= 0.0:
		_boom_timer = randf_range(0.6, 1.6)
		var at := Vector3(randf_range(96, 108), 0, randf_range(56, 66))
		at.y = height_at(at.x, at.z)
		effects.blast(at, randf() < 0.4)
	for i in _jets.size():
		var jet := _jets[i]
		jet.position += -jet.global_transform.basis.z * 30.0 * delta
		if jet.position.x > SIZE + 40.0:
			jet.position.x = -40.0


func _build_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var hdri := _sky_texture()
	if hdri != null:
		var pano := PanoramaSkyMaterial.new()
		pano.panorama = hdri
		sky.sky_material = pano
	else:
		sky.sky_material = _procedural_sky()
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.ssao_enabled = true
	env.ssao_intensity = 1.5
	env.ssil_enabled = true
	env.glow_enabled = true
	env.glow_bloom = 0.05
	env.fog_enabled = true
	env.fog_sky_affect = 0.15
	env.fog_aerial_perspective = 0.6
	var sun := DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 160.0
	sun.light_angular_distance = 0.5
	match preset:
		Preset.MIDDAY:
			sun.rotation = Vector3(deg_to_rad(-68), deg_to_rad(30), 0)
			sun.light_color = Color(1.0, 0.97, 0.9)
			sun.light_energy = 1.6
			env.fog_density = 0.0015
			env.fog_light_color = Color(0.85, 0.85, 0.82)
		Preset.GOLDEN:
			sun.rotation = Vector3(deg_to_rad(-14), deg_to_rad(-60), 0)
			sun.light_color = Color(1.0, 0.7, 0.42)
			sun.light_energy = 2.2
			env.fog_density = 0.004
			env.fog_light_color = Color(0.95, 0.7, 0.5)
			env.fog_sun_scatter = 0.4
		Preset.HAZE:
			sun.rotation = Vector3(deg_to_rad(-40), deg_to_rad(10), 0)
			sun.light_color = Color(0.95, 0.85, 0.7)
			sun.light_energy = 0.9
			env.fog_density = 0.006
			env.fog_light_color = Color(0.72, 0.62, 0.5)
			env.volumetric_fog_enabled = true
			env.volumetric_fog_density = 0.008
			env.volumetric_fog_albedo = Color(0.85, 0.72, 0.55)
	var world := WorldEnvironment.new()
	world.environment = env
	add_child(world)
	add_child(sun)


func _sky_texture() -> Texture2D:
	var skies: Dictionary = ModelLibrary.manifest().get("skies", {})
	var key: String = ["midday", "golden", "haze"][preset]
	var path := str(skies.get(key, ""))
	return load(path) if path != "" and ResourceLoader.exists(path) else null


func _procedural_sky() -> ProceduralSkyMaterial:
	var mat := ProceduralSkyMaterial.new()
	match preset:
		Preset.GOLDEN:
			mat.sky_top_color = Color(0.3, 0.4, 0.6)
			mat.sky_horizon_color = Color(1.0, 0.65, 0.4)
		Preset.HAZE:
			mat.sky_top_color = Color(0.6, 0.55, 0.5)
			mat.sky_horizon_color = Color(0.8, 0.7, 0.55)
		_:
			mat.sky_top_color = Color(0.25, 0.5, 0.85)
			mat.sky_horizon_color = Color(0.8, 0.85, 0.9)
	mat.ground_horizon_color = mat.sky_horizon_color
	return mat


func _build_terrain() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var step := SIZE / GRID
	for z in GRID:
		for x in GRID:
			var quad: Array[Vector2] = [
				Vector2(x, z),
				Vector2(x + 1, z),
				Vector2(x + 1, z + 1),
				Vector2(x, z),
				Vector2(x + 1, z + 1),
				Vector2(x, z + 1),
			]
			for v in quad:
				var wx := v.x * step
				var wz := v.y * step
				st.set_uv(Vector2(wx, wz) / 8.0)
				st.add_vertex(Vector3(wx, height_at(wx, wz), wz))
	st.generate_normals()
	st.generate_tangents()
	var ground := MeshInstance3D.new()
	ground.mesh = st.commit()
	ground.material_override = _ground_material()
	add_child(ground)


func _ground_material() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	var surface := "sand" if ModelLibrary.texture_path("sand", "albedo") != "" else "dirt"
	for map: String in ["albedo", "normal", "roughness"]:
		var path := ModelLibrary.texture_path(surface, map)
		if path == "" or not ResourceLoader.exists(path):
			continue
		match map:
			"albedo":
				mat.albedo_texture = load(path)
			"normal":
				mat.normal_enabled = true
				mat.normal_texture = load(path)
			"roughness":
				mat.roughness_texture = load(path)
	mat.albedo_color = Color(1.0, 0.92, 0.8)
	return mat


func _place(node: Node3D, x: float, z: float, yaw := 0.0) -> Node3D:
	add_child(node)
	node.position = Vector3(x, height_at(x, z), z)
	node.rotation.y = yaw
	return node


func _stage_battle() -> void:
	var base: Array[Array] = [
		["construction_yard", 60, 92],
		["refinery", 72, 100],
		["power_plant", 52, 104],
		["war_factory", 70, 86],
		["radar", 48, 90],
		["barracks", 60, 106],
	]
	for b in base:
		_place(ModelLibrary.build(Rules.get_def(str(b[0]))), float(b[1]), float(b[2]))
	for i in 6:
		_place(PumpjackView.new(), 84.0 + (i % 3) * 5.0, 92.0 + float(Fx.div(i, 3)) * 6.0, i * 0.7)
	for i in 5:
		var tank := ModelLibrary.build(Rules.get_def("sabre_tank"))
		_place(tank, 78.0 + i * 3.5, 70.0 - i * 2.0, deg_to_rad(-120))
	for i in 4:
		var enemy := ModelLibrary.build(Rules.get_def("bison_tank"))
		_place(enemy, 102.0 + i * 3.0, 54.0 + (i % 2) * 4.0, deg_to_rad(60))
	_place(ModelLibrary.build(Rules.get_def("tanker")), 80, 98, 0.5)
	for i in 2:
		var jet := AirJet.new()
		var holder := Node3D.new()
		holder.add_child(jet)
		jet.set_process(false)
		add_child(holder)
		holder.position = Vector3(20.0 + i * 8.0, 10.0, 60.0 + i * 5.0)
		holder.rotation.y = -PI / 2.0
		_jets.append(holder)
