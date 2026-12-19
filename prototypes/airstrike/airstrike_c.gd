## Variant C: loitering close air support. One jet circles the area you pick
## for 40 s; right-click targets and it dives on each, up to 4 bombs.
extends AirSandbox

const COOLDOWN := 45.0
const ON_STATION := 40.0
const BOMBS := 4
const ORBIT_RADIUS := 18.0

var _cooldown := 0.0
var _armed := false
var _jet: AirJet
var _center := Vector3.ZERO
var _time_left := 0.0
var _bombs_left := 0
var _queue: Array[Vector3] = []
var _button := Button.new()


func _ready() -> void:
	super()
	_button.position = Vector2(12, 300)
	_button.add_theme_font_size_override("font_size", 20)
	_button.focus_mode = Control.FOCUS_NONE
	_button.pressed.connect(func() -> void: _armed = _cooldown <= 0.0 and _jet == null)
	hud.get_parent().add_child(_button)


func _unhandled_input(event: InputEvent) -> void:
	var left: Variant = ground_click(event, MOUSE_BUTTON_LEFT)
	if left is Vector3 and _armed:
		_armed = false
		_center = left
		_time_left = ON_STATION
		_bombs_left = BOMBS
		_jet = spawn_jet(Vector3(-15, AirJet.CRUISE_ALT, left.z), -PI / 2.0)
		say("CAS on the way")
	var right: Variant = ground_click(event, MOUSE_BUTTON_RIGHT)
	if right is Vector3 and _jet != null and _bombs_left > 0:
		_queue.append(right)
		say("Target marked (%d queued)" % _queue.size())


func _process(delta: float) -> void:
	super(delta)
	_cooldown = maxf(_cooldown - delta, 0.0)
	_fly_jet(delta)
	if _armed:
		_button.text = "Click where the jet should circle..."
	elif _jet != null:
		_button.text = "On station %.0fs, %d bombs" % [_time_left, _bombs_left]
	elif _cooldown > 0.0:
		_button.text = "CAS (%.0fs)" % _cooldown
	else:
		_button.text = "CALL CAS READY"
	hud.text = (
		"VARIANT C: LOITERING CAS  (stealth %s)\n" % ("ON" if stealth else "OFF")
		+ "Call the jet, then right-click targets while it circles.\n"
		+ "S: stealth on/off   Tab: SAM rings   R: reset"
	)


func _fly_jet(delta: float) -> void:
	if _jet == null:
		return
	if not is_instance_valid(_jet) or _jet.dead:
		_end_station()
		return
	_time_left -= delta
	if _time_left <= 0.0 or (_bombs_left == 0 and _jet.bombs == 0):
		_jet.fly_to(Vector3(-60, 0, _center.z))
		if _jet.global_position.x < -30.0:
			jets.erase(_jet)
			_jet.queue_free()
			_end_station()
		return
	if _jet.bombs > 0:
		return
	if not _queue.is_empty():
		_jet.attack(_queue.pop_front(), 1)
		_bombs_left -= 1
		return
	var from_center := _jet.global_position - _center
	var angle := atan2(from_center.z, from_center.x) + 0.7
	_jet.fly_to(_center + Vector3(cos(angle), 0, sin(angle)) * ORBIT_RADIUS)


func _end_station() -> void:
	_jet = null
	_queue.clear()
	_cooldown = COOLDOWN
