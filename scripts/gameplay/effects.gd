## Short-lived visuals and sounds for sim events: tracers, smoke, bangs.
## Destroyed things vanish in a puff of smoke (public-friendly, no gore).
class_name Effects
extends Node3D

const TRACER_LIFE := 0.12
const BLAST_LIFE := 0.9
const MAX_SHOT_SOUNDS_PER_SEC := 8
const VOICES := 12

var _tracer_mat := ModelLibrary.flat(Color(1.0, 0.85, 0.4))
var _fire_mat := ModelLibrary.flat(Color(1.0, 0.55, 0.15, 0.9))
var _smoke_mat := ModelLibrary.flat(Color(0.35, 0.35, 0.35, 0.7))
var _players: Array[AudioStreamPlayer] = []
var _streams: Dictionary[String, AudioStream] = {}
var _shot_budget := 0.0


func _ready() -> void:
	_tracer_mat.emission_enabled = true
	_tracer_mat.emission = Color(1.0, 0.8, 0.3)
	_fire_mat.emission_enabled = true
	_fire_mat.emission = Color(1.0, 0.45, 0.1)
	for i in VOICES:
		var p := AudioStreamPlayer.new()
		p.volume_db = -8.0
		add_child(p)
		_players.append(p)


func _exit_tree() -> void:
	for p in _players:
		p.stop()
		p.stream = null


func _process(delta: float) -> void:
	_shot_budget = minf(_shot_budget + delta * MAX_SHOT_SOUNDS_PER_SEC, 2.0)


func play_sound(key: String) -> void:
	# WHY: the headless dummy audio driver never mixes, so started streams leak at exit.
	if DisplayServer.get_name() == "headless":
		return
	if not _streams.has(key):
		var path := ModelLibrary.sound_path(key)
		_streams[key] = load(path) if path != "" and ResourceLoader.exists(path) else null
	var stream := _streams[key]
	if stream == null:
		return
	for p in _players:
		if not p.playing:
			p.stream = stream
			p.play()
			return


func shot(from: Vector3, to: Vector3, target_height: float) -> void:
	var start := from + Vector3.UP * 0.6
	var end := to + Vector3.UP * maxf(target_height, 0.4)
	var length := start.distance_to(end)
	if length < 0.01:
		return
	var tracer := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.06, 0.06, length)
	tracer.mesh = mesh
	tracer.material_override = _tracer_mat
	add_child(tracer)
	tracer.look_at_from_position((start + end) / 2.0, end, Vector3.UP)
	_fade_out(tracer, TRACER_LIFE)
	if _shot_budget >= 1.0:
		_shot_budget -= 1.0
		play_sound("shot")


## A bomb hit: one huge fireball plus a ring of smaller ones.
func bomb(at: Vector3) -> void:
	blast(at, true)
	for i in 4:
		var angle := TAU * i / 4.0 + randf() * 0.6
		blast(at + Vector3(cos(angle), 0, sin(angle)) * randf_range(1.0, 2.2), false)
	play_sound("bomb")


func blast(at: Vector3, big: bool) -> void:
	var size := 2.4 if big else 1.0
	var fire := _sphere(_fire_mat, size * 0.4)
	fire.position = at + Vector3.UP * 0.5
	add_child(fire)
	var tween := fire.create_tween()
	tween.tween_property(fire, "scale", Vector3.ONE * 2.0, BLAST_LIFE * 0.4)
	tween.tween_callback(fire.queue_free)
	var smoke := _sphere(_smoke_mat, size * 0.5)
	smoke.position = at + Vector3.UP * 0.8
	add_child(smoke)
	var rise := smoke.create_tween().set_parallel()
	rise.tween_property(smoke, "position:y", smoke.position.y + size * 1.5, BLAST_LIFE)
	rise.tween_property(smoke, "scale", Vector3.ONE * 2.5, BLAST_LIFE)
	rise.chain().tween_callback(smoke.queue_free)
	play_sound("explosion")


func _sphere(mat: Material, radius: float) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 12
	mesh.rings = 6
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = mat
	return node


func _fade_out(node: Node3D, life: float) -> void:
	var tween := node.create_tween()
	tween.tween_interval(life)
	tween.tween_callback(node.queue_free)
