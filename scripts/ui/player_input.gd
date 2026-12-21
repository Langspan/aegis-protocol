## Mouse and keyboard RTS controls for the local player. Turns clicks into
## Commands; never touches the Sim directly.
## Left: select / drag box / place. Right: move, attack, harvest, rally.
## A: attack-move. S: stop. D: deploy. Ctrl+1-9: save group, 1-9: recall.
class_name PlayerInput
extends Control

signal selection_changed(ids: Array[int])
signal notice(text: String)
signal order_issued(kind: String, unit_ids: Array, world_target: Vector3, target_id: int)

const DRAG_MIN := 6.0
const BAR_WIDTH := 34.0

var game: Game
var world: WorldView
var rts_camera: RtsCamera
var selected: Array[int] = []
var hovered_id: int = -1
var placing: String = ""
var targeting_power: String = ""
var attack_move_armed := false
var _groups: Dictionary[int, Array] = {}
var _drag_from := Vector2.ZERO
var _dragging := false
var _mouse := Vector2.ZERO
var _elapsed := 0.0


func setup(game_node: Game, world_view: WorldView, cam: RtsCamera) -> void:
	game = game_node
	world = world_view
	rts_camera = cam
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)


func begin_placement(def_id: String) -> void:
	placing = def_id
	targeting_power = ""
	attack_move_armed = false


func begin_strike(power_id: String) -> void:
	targeting_power = power_id
	placing = ""
	attack_move_armed = false


func select(ids: Array[int]) -> void:
	selected = ids.duplicate()
	world.set_selection(selected)
	if selected.is_empty() and world != null and world.audio != null:
		world.audio.unit_voice.clear_selection_memory()
	if rts_camera != null:
		rts_camera.set_follow_ids(selected)
	selection_changed.emit(selected)


func _process(delta: float) -> void:
	_elapsed += delta
	if game == null or not game.is_running():
		return
	var in_spec := rts_camera != null and rts_camera.is_spectator()
	mouse_filter = Control.MOUSE_FILTER_IGNORE if in_spec else Control.MOUSE_FILTER_STOP
	if in_spec:
		_dragging = false
		world.hide_ghost()
		world.hide_strike_preview()
		queue_redraw()
		return
	var alive: Array[int] = []
	var viewer := game.fog_viewer()
	for id in selected:
		var e := game.sim.get_entity(id)
		if e != null and (viewer < 0 or game.sim.fog.is_entity_visible(viewer, e, game.sim)):
			alive.append(id)
	if alive.size() != selected.size():
		select(alive)
	if placing != "" and game.local_state().ready_structure != placing:
		placing = ""
	if targeting_power != "":
		if not SimStrikes.is_ready(game.sim, game.local_player, targeting_power):
			targeting_power = ""
	_update_ghost()
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if game == null or not game.is_running() or (rts_camera != null and rts_camera.is_spectator()):
		return
	var motion := event as InputEventMouseMotion
	if motion != null:
		_mouse = motion.position
		hovered_id = world.entity_at(rts_camera.ground_point(_mouse)) if world != null else -1
	var button := event as InputEventMouseButton
	if button == null:
		return
	_mouse = button.position
	if button.button_index == MOUSE_BUTTON_LEFT:
		if button.pressed:
			_left_pressed()
		elif _dragging:
			_left_released(button.shift_pressed)
	elif button.button_index == MOUSE_BUTTON_RIGHT and button.pressed:
		_right_pressed(button.shift_pressed)


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo or game == null or not game.is_running():
		return
	if key.keycode == KEY_V:
		notice.emit(rts_camera.spectator.toggle_notice(rts_camera.toggle_spectator()))
		return
	if rts_camera.is_spectator():
		var spec_msg := rts_camera.spectator.handle_key(rts_camera, game, key)
		if spec_msg != "":
			notice.emit(spec_msg)
		return
	match key.keycode:
		KEY_A:
			attack_move_armed = not _own_units().is_empty()
		KEY_S:
			_issue_units(Command.Type.STOP, Vector2i.ZERO)
		KEY_D:
			_issue_units(Command.Type.DEPLOY, Vector2i.ZERO)
		KEY_R:
			_issue_building(Command.Type.REPAIR)
		KEY_X:
			_issue_building(Command.Type.SELL)
		KEY_C:
			var cine := rts_camera.toggle_cinematic()
			notice.emit("Cinematic camera (C to exit)" if cine else "RTS camera")
		KEY_ESCAPE:
			placing = ""
			targeting_power = ""
			attack_move_armed = false
			if rts_camera.is_cinematic():
				rts_camera.set_cinematic(false)
				notice.emit("RTS camera")
		KEY_H, KEY_SPACE:
			rts_camera.focus(WorldSpace.cell_center(game.local_state().start_cell))
		_:
			_group_key(key)


func _group_key(key: InputEventKey) -> void:
	var digit := key.keycode - KEY_0
	if digit < 1 or digit > 9:
		return
	if key.ctrl_pressed or key.meta_pressed:
		_groups[digit] = _own_units()
		notice.emit("Group %d saved" % digit)
	elif _groups.has(digit):
		var ids: Array[int] = []
		ids.assign(_groups[digit])
		select(ids)
		world.audio.unit_voice.play_game_voice(game, "select", selected)


func _left_pressed() -> void:
	if targeting_power != "":
		var cmd := Command.make(Command.Type.STRIKE, 0, [], _mouse_cell())
		cmd.def_id = targeting_power
		game.issue(cmd)
		targeting_power = ""
		world.effects.play_sound("click")
		return
	if placing != "":
		var cell := _placement_cell()
		var cmd := Command.make(Command.Type.PLACE, 0, [], cell)
		cmd.def_id = placing
		game.issue(cmd)
		placing = ""
		return
	if attack_move_armed:
		attack_move_armed = false
		var cell := _mouse_cell()
		var units := _own_units()
		if not units.is_empty():
			game.issue(Command.make(Command.Type.ATTACK_MOVE, 0, units, cell))
			var dest_w := WorldSpace.cell_center(cell)
			world.order_markers.show_attack_move(dest_w)
			order_issued.emit("attack_move", units, dest_w, -1)
			var shift := Input.is_key_pressed(KEY_SHIFT)
			world.audio.unit_voice.play_game_voice(game, "attack", units, shift)
		return
	_dragging = true
	_drag_from = _mouse


func _left_released(additive: bool) -> void:
	_dragging = false
	var ids: Array[int] = []
	if additive:
		ids = selected.duplicate()
	if _drag_from.distance_to(_mouse) > DRAG_MIN:
		var box := Rect2(_drag_from, _mouse - _drag_from).abs()
		for e: Entity in game.sim.entities.values():
			if e.owner == game.local_player and not e.is_building() and not e.dead:
				if box.has_point(_screen_pos(e)) and not ids.has(e.id):
					ids.append(e.id)
	else:
		var id := world.entity_at(rts_camera.ground_point(_mouse))
		if id >= 0 and ids.has(id):
			ids.erase(id)
		elif id >= 0:
			var e := game.sim.get_entity(id)
			if e.owner != game.local_player or not additive:
				ids.clear()
			ids.append(id)
	select(ids)
	world.audio.unit_voice.play_game_voice(game, "select", selected)


func _right_pressed(shift_pressed: bool = false) -> void:
	if placing != "" or targeting_power != "" or attack_move_armed:
		placing = ""
		targeting_power = ""
		attack_move_armed = false
		return
	var cell := _mouse_cell()
	var target_id := world.entity_at(rts_camera.ground_point(_mouse))
	var target := game.sim.get_entity(target_id) if target_id >= 0 else null
	var units := _own_units()
	if units.is_empty():
		var building := _single_own_building()
		if building != null:
			game.issue(Command.make(Command.Type.SET_RALLY, 0, [building.id], cell))
			order_issued.emit("rally", [building.id], WorldSpace.cell_center(cell), -1)
			world.audio.unit_voice.play_game_voice(game, "order", [building.id], shift_pressed)
			notice.emit("Rally point set")
		return
	if target != null and _try_board(units, target, cell):
		world.order_markers.show_move(WorldSpace.to_world(target.pos))
		world.audio.unit_voice.play_game_voice(game, "move", units, shift_pressed)
		return
	if target != null and _wants_attack(units, target):
		var cmd := Command.make(Command.Type.ATTACK, 0, units)
		cmd.target_id = target.id
		game.issue(cmd)
		var tpos := WorldSpace.to_world(target.pos)
		var trad := EntityView.entity_radius(target.def)
		world.order_markers.show_attack_target(tpos, trad, target.id)
		order_issued.emit("attack", units, tpos, target.id)
		world.audio.unit_voice.play_game_voice(game, "attack", units, shift_pressed)
	elif game.sim.map.oil_at(cell) > 0 and _all_harvesters(units):
		game.issue(Command.make(Command.Type.HARVEST, 0, units, cell))
		world.order_markers.show_harvest(WorldSpace.cell_center(cell))
		world.audio.unit_voice.play_game_voice(game, "move", units, shift_pressed)
	else:
		game.issue(Command.make(Command.Type.MOVE, 0, units, cell))
		var gpos := rts_camera.ground_point(_mouse)
		world.order_markers.show_move(gpos)
		order_issued.emit("move", units, gpos, -1)
		world.audio.unit_voice.play_game_voice(game, "move", units, shift_pressed)


func _try_board(units: Array[int], target: Entity, cell: Vector2i) -> bool:
	if target.owner != game.local_player or target.def.carry_capacity <= 0:
		return false
	var boarders: Array[int] = []
	var others: Array[int] = []
	for id in units:
		var u := game.sim.get_entity(id)
		if u == null or u.id == target.id:
			continue
		if u.def.category == EntityDef.Category.INFANTRY:
			boarders.append(id)
		else:
			others.append(id)
	if boarders.is_empty():
		return false
	var cmd := Command.make(Command.Type.BOARD, 0, boarders)
	cmd.target_id = target.id
	game.issue(cmd)
	if not others.is_empty():
		game.issue(Command.make(Command.Type.MOVE, 0, others, cell))
	return true


func _wants_attack(units: Array[int], target: Entity) -> bool:
	var enemy := game.sim.are_enemies(game.local_player, target.owner)
	for id in units:
		var u := game.sim.get_entity(id)
		var bldg := target.is_building()
		if (u.def.is_engineer or (enemy and u.def.is_demolition)) and bldg:
			return true
		var infil := u.def.is_infiltrator and SimCombat.can_infiltrate(target)
		if enemy and (infil or u.def.can_hit(target.def)):
			return true
	return false


func _all_harvesters(units: Array[int]) -> bool:
	for id in units:
		if not game.sim.get_entity(id).def.is_harvester:
			return false
	return true


func _own_units() -> Array[int]:
	var out: Array[int] = []
	for id in selected:
		var e := game.sim.get_entity(id)
		if e != null and e.owner == game.local_player and not e.is_building():
			out.append(id)
	return out


func _single_own_building() -> Entity:
	if selected.size() != 1:
		return null
	var e := game.sim.get_entity(selected[0])
	return e if e != null and e.is_building() and e.owner == game.local_player else null


func _issue_units(type: Command.Type, cell: Vector2i) -> void:
	var units := _own_units()
	if not units.is_empty():
		game.issue(Command.make(type, 0, units, cell))
		world.audio.unit_voice.play_game_voice(game, "order", units)


func _issue_building(type: Command.Type) -> void:
	var b := _single_own_building()
	if b != null:
		game.issue(Command.make(type, 0, [b.id]))
		world.audio.unit_voice.play_game_voice(game, "order", [b.id])


func _mouse_cell() -> Vector2i:
	return WorldSpace.to_cell(rts_camera.ground_point(_mouse))


func _placement_cell() -> Vector2i:
	var def := Rules.get_def(placing)
	var half := Vector2(def.footprint) * WorldSpace.CELL_SIZE / 2.0
	var p := rts_camera.ground_point(_mouse) - Vector3(half.x, 0, half.y)
	return WorldSpace.to_cell(p + Vector3.ONE * WorldSpace.CELL_SIZE / 2.0)


func _update_ghost() -> void:
	if targeting_power != "":
		world.hide_ghost()
		world.show_strike_preview(targeting_power, _mouse_cell())
		return
	world.hide_strike_preview()
	if placing == "":
		world.hide_ghost()
		return
	var cell := _placement_cell()
	var def := Rules.get_def(placing)
	var p := game.local_player
	var ok := game.sim.pathing.can_place(def, cell, game.sim.buildings_of(p), game.sim.fog, p)
	world.show_ghost(def, cell, ok)


func _screen_pos(e: Entity) -> Vector2:
	var at := WorldSpace.lerp_world(e.prev_pos, e.pos, game.alpha)
	at.y = ModelLibrary.height_of(e)
	return rts_camera.camera.unproject_position(at)


func _draw() -> void:
	if game == null or not game.is_running() or (rts_camera != null and rts_camera.is_spectator()):
		return
	StatusOverlay.draw(self, game, rts_camera.camera, _elapsed)
	var viewer := game.fog_viewer()
	var ui_alpha := Presentation.tactical_ui_alpha() * OverlayPolicy.world_labels_alpha()
	var draw_bldg_bars := ui_alpha > 0.02
	var draw_mobile_bars := ui_alpha > 0.02 and ui_alpha <= 0.25
	var sel_set: Dictionary[int, bool] = {}
	for sid: int in selected:
		sel_set[sid] = true
	for e: Entity in game.sim.entities.values():
		if e.dead:
			continue
		var can_bar := draw_bldg_bars if e.is_building() else draw_mobile_bars
		var show_bar := can_bar and (sel_set.has(e.id) or e.hp < e.def.max_hp)
		var show_vet := e.vet_rank > 0
		if not show_bar and not show_vet:
			continue
		if viewer >= 0 and not game.sim.fog.is_entity_visible(viewer, e, game.sim):
			continue
		var at := WorldSpace.lerp_world(e.prev_pos, e.pos, game.alpha)
		at.y = ModelLibrary.height_of(e)
		if rts_camera.camera.is_position_behind(at):
			continue
		var screen := rts_camera.camera.unproject_position(at)
		if show_bar:
			StatusOverlay.draw_health_bar(self, screen, e)
		if show_vet:
			var vet_pos := screen - Vector2(0.0, 38.0 if show_bar else 26.0)
			OrderFeedback.draw_chevrons(self, vet_pos, e.vet_rank)
	if _dragging and _drag_from.distance_to(_mouse) > DRAG_MIN:
		if OverlayPolicy.selection_rings_alpha() > 0.01:
			OrderFeedback.draw_drag_box(self, game, rts_camera, _drag_from, _mouse)
	OrderFeedback.draw_cursor_hint(self, _mouse, attack_move_armed, targeting_power)
