## Classic angled RTS camera: arrow keys or screen-edge scroll to pan,
## mouse wheel to zoom, middle-drag to grab the map.
class_name RtsCamera
extends Node3D

const EDGE_MARGIN := 12.0
const PITCH_DEG := -55.0
const MIN_ZOOM := 14.0
const MAX_ZOOM := 70.0
const ZOOM_STEP := 1.12

@export var pan_speed := 40.0
@export var edge_scroll := true

var zoom := 34.0
var bounds := Rect2(0, 0, 128, 128)
var camera := Camera3D.new()
var _dragging := false


func _ready() -> void:
	camera.fov = 45.0
	camera.far = 400.0
	add_child(camera)
	_apply_zoom()


func focus(world: Vector3) -> void:
	position = Vector3(world.x, 0.0, world.z)
	_clamp()


func ground_point(screen: Vector2) -> Vector3:
	var origin := camera.project_ray_origin(screen)
	var dir := camera.project_ray_normal(screen)
	var hit: Variant = Plane(Vector3.UP, 0.0).intersects_ray(origin, dir)
	return hit if hit is Vector3 else Vector3.ZERO


func _process(delta: float) -> void:
	var move := Vector2.ZERO
	move.x = Input.get_axis("ui_left", "ui_right")
	move.y = Input.get_axis("ui_up", "ui_down")
	var vp := get_viewport()
	if edge_scroll and vp != null and DisplayServer.window_is_focused():
		var mouse := vp.get_mouse_position()
		var size := vp.get_visible_rect().size
		if Rect2(Vector2.ZERO, size).has_point(mouse):
			move.x += float(mouse.x > size.x - EDGE_MARGIN) - float(mouse.x < EDGE_MARGIN)
			move.y += float(mouse.y > size.y - EDGE_MARGIN) - float(mouse.y < EDGE_MARGIN)
	if move != Vector2.ZERO:
		var speed := pan_speed * (zoom / 34.0) * delta
		position += Vector3(move.x, 0.0, move.y).limit_length(1.0) * speed
		_clamp()


func _unhandled_input(event: InputEvent) -> void:
	var button := event as InputEventMouseButton
	if button != null and button.pressed:
		if button.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom = maxf(zoom / ZOOM_STEP, MIN_ZOOM)
			_apply_zoom()
		elif button.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom = minf(zoom * ZOOM_STEP, MAX_ZOOM)
			_apply_zoom()
	if button != null and button.button_index == MOUSE_BUTTON_MIDDLE:
		_dragging = button.pressed
	var motion := event as InputEventMouseMotion
	if motion != null and _dragging:
		position -= Vector3(motion.relative.x, 0.0, motion.relative.y) * zoom * 0.0025
		_clamp()


func _apply_zoom() -> void:
	var pitch := deg_to_rad(PITCH_DEG)
	camera.position = Vector3(0.0, -sin(pitch) * zoom, cos(pitch) * zoom)
	camera.rotation = Vector3(pitch, 0.0, 0.0)


func _clamp() -> void:
	position.x = clampf(position.x, bounds.position.x, bounds.end.x)
	position.z = clampf(position.z, bounds.position.y, bounds.end.y)
