## Shared world for the air-strike prototypes: desert, a Russian base with a
## SAM site, camera, HUD, and helpers to spawn jets, bombs and missiles.
class_name AirSandbox
extends Node3D

const SIZE := 120.0
const JET_SPEED := 28.0
const SAM_RANGE := 40.0
const SAM_RANGE_STEALTH := 14.0
const SAM_RELOAD := 3.0
const FLARE_SPOOF_CHANCE := 0.5
const BOMB_RADIUS := 5.0
const BOMB_DAMAGE := 250

var effects := Effects.new()
var rts_camera := RtsCamera.new()
var hud := Label.new()
var log_label := Label.new()
var jets: Array[AirJet] = []
var targets: Array[Dictionary] = []
var stealth := true
var sam_reload := 0.0
var show_rings := true
var _rings: Array[MeshInstance3D] = []
var _log: Array[String] = []


func _ready() -> void:
	_build_world()
	add_child(effects)
	add_child(rts_camera)
	rts_camera.bounds = Rect2(0, 0, SIZE, SIZE)
	rts_camera.focus(Vector3(60, 0, 60))
	rts_camera.zoom = 60.0
	rts_camera.call("_apply_zoom")
	var ui := CanvasLayer.new()
	add_child(ui)
	hud.position = Vector2(12, 10)
	hud.add_theme_font_size_override("font_size", 16)
	ui.add_child(hud)
	log_label.position = Vector2(12, 160)
	log_label.add_theme_color_override("font_color", Color(1, 0.9, 0.6))
	ui.add_child(log_label)
	reset_targets()


func say(text: String) -> void:
	_log.push_front(text)
	_log.resize(mini(_log.size(), 8))
	log_label.text = "\n".join(_log)


func ground_click(event: InputEvent, button: MouseButton) -> Variant:
	var click := event as InputEventMouseButton
	if click == null or not click.pressed or click.button_index != button:
		return null
	return rts_camera.ground_point(click.position)


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	match key.keycode:
		KEY_S:
			stealth = not stealth
			for jet in jets:
				jet.set_stealth(stealth)
			say("Jets are now " + ("stealth F-35s" if stealth else "non-stealth fighters"))
		KEY_R:
			get_tree().reload_current_scene()
		KEY_TAB:
			show_rings = not show_rings
			for ring in _rings:
				ring.visible = show_rings


func spawn_jet(at: Vector3, heading: float) -> AirJet:
	var jet := AirJet.new()
	jet.sandbox = self
	add_child(jet)
	jet.global_position = at
	jet.heading = heading
	jet.set_stealth(stealth)
	jets.append(jet)
	return jet


func drop_bomb(from: Vector3, velocity: Vector3) -> void:
	var bomb := MeshInstance3D.new()
	var mesh := CapsuleMesh.new()
	mesh.radius = 0.15
	mesh.height = 1.0
	bomb.mesh = mesh
	bomb.material_override = ModelLibrary.flat(Color(0.3, 0.32, 0.3))
	add_child(bomb)
	bomb.global_position = from
	var fall := sqrt(2.0 * from.y / 9.8)
	var land := from + Vector3(velocity.x, 0, velocity.z) * fall
	land.y = 0.0
	var tween := bomb.create_tween()
	tween.tween_method(
		func(t: float) -> void:
			var at := from.lerp(land, t)
			at.y = from.y * (1.0 - t * t)
			bomb.global_position = at,
		0.0,
		1.0,
		fall
	)
	tween.tween_callback(func() -> void: _explode(land))
	tween.tween_callback(bomb.queue_free)


func sam_alive() -> bool:
	for t in targets:
		if t["kind"] == "sam" and t["hp"] > 0:
			return true
	return false


func sam_position() -> Vector3:
	for t in targets:
		if t["kind"] == "sam":
			return t["node"].global_position
	return Vector3.ZERO


func alive_targets() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for t in targets:
		if t["hp"] > 0:
			out.append(t)
	return out


func nearest_target(point: Vector3) -> Dictionary:
	var best: Dictionary = {}
	for t in alive_targets():
		var d: float = (t["node"].global_position - point).length()
		if best.is_empty() or d < (best["node"].global_position - point).length():
			best = t
	return best


func reset_targets() -> void:
	for t in targets:
		t["node"].queue_free()
	targets.clear()
	_add_target("sam", "flak_track", Vector3(78, 0, 40), 300)
	_add_target("radar", "radar", Vector3(84, 0, 34), 300)
	_add_target("building", "refinery", Vector3(92, 0, 22), 500)
	_add_target("building", "barracks", Vector3(70, 0, 22), 400)
	_add_target("building", "power_plant", Vector3(100, 0, 40), 400)
	for i in 4:
		_add_target("tank", "bison_tank", Vector3(64 + i * 4, 0, 48 + (i % 2) * 3), 200)
	_build_rings()


func _process(delta: float) -> void:
	sam_reload = maxf(sam_reload - delta, 0.0)
	if not sam_alive() or sam_reload > 0.0:
		return
	var sam := sam_position()
	for jet in jets:
		if jet.dead or jet.global_position.y < 2.0:
			continue
		var reach := SAM_RANGE_STEALTH if jet.stealthy else SAM_RANGE
		var flat := Vector2(jet.global_position.x - sam.x, jet.global_position.z - sam.z)
		if flat.length() <= reach:
			_launch_missile(sam, jet)
			sam_reload = SAM_RELOAD
			return


func _launch_missile(from: Vector3, jet: AirJet) -> void:
	var missile := AirMissile.new()
	missile.target = jet
	missile.sandbox = self
	add_child(missile)
	missile.global_position = from + Vector3.UP * 1.5
	effects.play_sound("shot")
	say("SAM launch!")
	jet.pop_flares()


func missile_hit(missile: AirMissile, jet: AirJet) -> void:
	if randf() < FLARE_SPOOF_CHANCE:
		say("Missile spoofed by flares")
		effects.blast(missile.global_position - Vector3.UP * 0.5, false)
	else:
		say("Jet shot down!")
		jet.shot_down()


func _explode(at: Vector3) -> void:
	effects.blast(at, true)
	for t in alive_targets():
		var node: Node3D = t["node"]
		if node.global_position.distance_to(at) <= BOMB_RADIUS:
			t["hp"] -= BOMB_DAMAGE
			if t["hp"] <= 0:
				effects.blast(node.global_position, true)
				node.visible = false
				say("Destroyed: " + str(t["kind"]))


func _add_target(kind: String, def_id: String, at: Vector3, hp: int) -> void:
	var node := ModelLibrary.build(Rules.get_def(def_id))
	if kind == "sam":
		var tubes := ModelLibrary.flat(Color(0.35, 0.4, 0.3))
		var launcher := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(1.2, 0.5, 3.0)
		launcher.mesh = box
		launcher.material_override = tubes
		launcher.rotation.x = deg_to_rad(-60.0)
		launcher.position = Vector3(0, 1.6, 0.3)
		node.add_child(launcher)
	add_child(node)
	node.global_position = at
	targets.append({"kind": kind, "node": node, "hp": hp})


func _build_rings() -> void:
	for ring in _rings:
		ring.queue_free()
	_rings.clear()
	for spec: Array in [
		[SAM_RANGE, Color(1, 0.3, 0.2, 0.5)], [SAM_RANGE_STEALTH, Color(1, 0.8, 0.2, 0.6)]
	]:
		var ring := MeshInstance3D.new()
		var torus := TorusMesh.new()
		torus.inner_radius = float(spec[0]) - 0.3
		torus.outer_radius = float(spec[0])
		ring.mesh = torus
		ring.material_override = ModelLibrary.flat(spec[1])
		add_child(ring)
		ring.global_position = sam_position() + Vector3.UP * 0.1
		ring.visible = show_rings
		_rings.append(ring)


func _build_world() -> void:
	var env := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = Sky.new()
	environment.sky.sky_material = ProceduralSkyMaterial.new()
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.glow_enabled = true
	env.environment = environment
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.rotation = Vector3(deg_to_rad(-50), deg_to_rad(35), 0)
	add_child(sun)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(SIZE * 3.0, SIZE * 3.0)
	ground.mesh = plane
	ground.position = Vector3(SIZE / 2.0, 0, SIZE / 2.0)
	var mat := StandardMaterial3D.new()
	var tex_path := ModelLibrary.texture_path("dirt", "albedo")
	if tex_path != "":
		mat.albedo_texture = load(tex_path)
		mat.uv1_scale = Vector3(36, 36, 1)
	mat.albedo_color = Color(1.0, 0.9, 0.75)
	ground.material_override = mat
	add_child(ground)
