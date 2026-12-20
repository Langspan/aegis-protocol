## Support powers (Tomahawk, Kinzhal), Tier-4 superweapons (B-2 Spirit carpet
## bomb, Iskander-M ballistic missile), and Geran-2 one-way kamikaze drones.
class_name SimStrikes
extends RefCounted

const WARNING_TICKS: Array[int] = [
	60 * Rules.TICKS_PER_SECOND,
	30 * Rules.TICKS_PER_SECOND,
	10 * Rules.TICKS_PER_SECOND,
]
const TOMAHAWK_SPEED := 650
const TOMAHAWK_DAMAGE := 520
const TOMAHAWK_PEN := 150
const TOMAHAWK_SPLASH := 3200
const KINZHAL_SPEED := 1350
const KINZHAL_DAMAGE := 560
const KINZHAL_PEN := 160
const KINZHAL_SPLASH := 3000
const ISKANDER_FLIGHT := 60
const ISKANDER_DAMAGE := 1100
const ISKANDER_PEN := 180
const ISKANDER_INNER := 3500
const ISKANDER_SPLASH := 6000
const B2_DROP_SPACING := 2000
const B2_DROP_REACH := 1100


static func is_ready(sim: Sim, player: int, power_id: String) -> bool:
	if player < 0 or player >= sim.players.size():
		return false
	var p := sim.players[player]
	var spec := RulesStrikes.power_def(power_id)
	if spec.is_empty() or str(spec["faction"]) != p.faction:
		return false
	var req := str(spec["building"])
	if int(p.owned.get(req, 0)) <= 0:
		return false
	if not bool(spec["superweapon"]) and not p.has_radar():
		return false
	return p.power_cooldowns.has(power_id) and int(p.power_cooldowns[power_id]) <= 0


static func launch(sim: Sim, player: int, power_id: String, target_cell: Vector2i) -> bool:
	if not is_ready(sim, player, power_id):
		sim.events.append({"type": "power_not_ready", "player": player, "power": power_id})
		return false
	var spec := RulesStrikes.power_def(power_id)
	sim.players[player].power_cooldowns[power_id] = int(spec["cooldown"])
	if bool(spec["superweapon"]):
		sim.players[player].superweapons_used += 1
	var edge := Vector2i(sim.map.width - 1, sim.map.height - 1)
	var clamped := target_cell.clamp(Vector2i.ZERO, edge)
	var target_pos := Fx.cell_center(clamped)
	match power_id:
		"tomahawk":
			_spawn_cruise(sim, player, target_pos)
		"kinzhal":
			_spawn_hypersonic(sim, player, target_pos)
		"iskander":
			_spawn_ballistic(sim, player, target_pos)
		"b2_strike":
			_spawn_b2_run(sim, player, target_pos)
		_:
			return false
	return true


static func step(sim: Sim) -> void:
	_step_cooldowns(sim)
	_step_missiles(sim)
	_step_b2s(sim)
	SimGeran.step(sim)


static func _step_cooldowns(sim: Sim) -> void:
	for p: PlayerState in sim.players:
		if p.defeated:
			continue
		for pid: String in RulesStrikes.powers_for(p.faction):
			var spec := RulesStrikes.power_def(pid)
			var req := str(spec["building"])
			if int(p.owned.get(req, 0)) <= 0:
				p.power_cooldowns.erase(pid)
				continue
			if not p.power_cooldowns.has(pid):
				p.power_cooldowns[pid] = int(spec["cooldown"])
				continue
			var rem: int = int(p.power_cooldowns[pid])
			if rem <= 0:
				continue
			var is_super := bool(spec["superweapon"])
			if not is_super and not p.has_radar():
				continue
			if is_super and p.low_power() and sim.tick % 2 != 0:
				continue
			var next_rem := rem - 1
			p.power_cooldowns[pid] = next_rem
			if is_super:
				_emit_super_milestones(sim, p.id, pid, next_rem)


static func _emit_super_milestones(sim: Sim, player: int, pid: String, rem: int) -> void:
	if rem == 0:
		sim.events.append({"type": "superweapon_ready", "player": player, "power": pid})
	elif WARNING_TICKS.has(rem):
		var secs := Fx.div(rem, Rules.TICKS_PER_SECOND)
		var ev := {
			"type": "superweapon_countdown",
			"player": player,
			"power": pid,
			"seconds": secs,
		}
		sim.events.append(ev)


static func _spawn_cruise(sim: Sim, player: int, target_pos: Vector2i) -> void:
	var origin := _building_or_edge(sim, player, "radar", target_pos)
	var entry := {
		"id": sim.next_strike_id(),
		"power": "tomahawk",
		"owner": player,
		"superweapon": false,
		"origin": origin,
		"pos": origin,
		"prev_pos": origin,
		"target": target_pos,
		"speed": TOMAHAWK_SPEED,
		"elapsed": 0,
		"total_ticks": maxi(Fx.div(Fx.dist(origin, target_pos), TOMAHAWK_SPEED), 1),
		"damage": TOMAHAWK_DAMAGE,
		"penetration": TOMAHAWK_PEN,
		"splash": TOMAHAWK_SPLASH,
		"inner": TOMAHAWK_SPLASH,
	}
	sim.strikes.append(entry)
	var ev := {
		"type": "strike_launched",
		"power": "tomahawk",
		"player": player,
		"pos": target_pos,
		"from_pos": origin,
	}
	sim.events.append(ev)


static func _spawn_hypersonic(sim: Sim, player: int, target_pos: Vector2i) -> void:
	var origin := _edge_behind(sim, player, target_pos)
	var entry := {
		"id": sim.next_strike_id(),
		"power": "kinzhal",
		"owner": player,
		"superweapon": false,
		"origin": origin,
		"pos": origin,
		"prev_pos": origin,
		"target": target_pos,
		"speed": KINZHAL_SPEED,
		"elapsed": 0,
		"total_ticks": maxi(Fx.div(Fx.dist(origin, target_pos), KINZHAL_SPEED), 1),
		"damage": KINZHAL_DAMAGE,
		"penetration": KINZHAL_PEN,
		"splash": KINZHAL_SPLASH,
		"inner": KINZHAL_SPLASH,
	}
	sim.strikes.append(entry)
	var ev := {
		"type": "strike_launched",
		"power": "kinzhal",
		"player": player,
		"pos": target_pos,
		"from_pos": origin,
	}
	sim.events.append(ev)


static func _spawn_ballistic(sim: Sim, player: int, target_pos: Vector2i) -> void:
	var origin := _building_or_edge(sim, player, "strategic_ru", target_pos)
	var entry := {
		"id": sim.next_strike_id(),
		"power": "iskander",
		"owner": player,
		"superweapon": true,
		"origin": origin,
		"pos": origin,
		"prev_pos": origin,
		"target": target_pos,
		"speed": 0,
		"elapsed": 0,
		"total_ticks": ISKANDER_FLIGHT,
		"damage": ISKANDER_DAMAGE,
		"penetration": ISKANDER_PEN,
		"splash": ISKANDER_SPLASH,
		"inner": ISKANDER_INNER,
	}
	sim.strikes.append(entry)
	var ev := {
		"type": "superweapon_launched",
		"power": "iskander",
		"player": player,
		"pos": target_pos,
		"from_pos": origin,
	}
	sim.events.append(ev)


static func _spawn_b2_run(sim: Sim, player: int, target_pos: Vector2i) -> void:
	var base := _building_or_edge(sim, player, "strategic_us", target_pos)
	var dir := target_pos - base
	if dir == Vector2i.ZERO:
		dir = Vector2i(1000, 1000)
	var length := maxi(Fx.isqrt(dir.x * dir.x + dir.y * dir.y), 1)
	var unit_dir := Vector2i(Fx.div(dir.x * Fx.ONE, length), Fx.div(dir.y * Fx.ONE, length))
	var entry_pos := _ray_to_edge(sim, target_pos, -unit_dir)
	var exit_pos := _ray_to_edge(sim, target_pos, unit_dir)
	var b2 := sim.spawn_unit("b2", player, Fx.to_cell(entry_pos))
	b2.pos = entry_pos
	b2.prev_pos = entry_pos
	b2.facing = unit_dir
	b2.ammo = b2.def.max_ammo
	b2.goal = Fx.to_cell(exit_pos)
	b2.strike_line.clear()
	var max_pos := Vector2i(sim.map.width * Fx.ONE - 1, sim.map.height * Fx.ONE - 1)
	for idx: int in range(-2, 3):
		var offset := Vector2i(
			Fx.div(unit_dir.x * idx * B2_DROP_SPACING, Fx.ONE),
			Fx.div(unit_dir.y * idx * B2_DROP_SPACING, Fx.ONE)
		)
		var drop := (target_pos + offset).clamp(Vector2i.ZERO, max_pos)
		b2.strike_line.append(drop)
	b2.strike_line.append(exit_pos)
	var ev := {
		"type": "superweapon_launched",
		"power": "b2_strike",
		"player": player,
		"pos": target_pos,
		"from_pos": entry_pos,
		"bomber_id": b2.id,
	}
	sim.events.append(ev)


static func _step_missiles(sim: Sim) -> void:
	var active: Array[Dictionary] = []
	for s: Dictionary in sim.strikes:
		var pos: Vector2i = s["pos"]
		s["prev_pos"] = pos
		var target: Vector2i = s["target"]
		var elapsed := int(s["elapsed"]) + 1
		s["elapsed"] = elapsed
		var hit := false
		if int(s["speed"]) <= 0:
			var total := maxi(int(s["total_ticks"]), 1)
			var origin: Vector2i = s["origin"]
			var frac := mini(elapsed, total)
			var nx := origin.x + Fx.div((target.x - origin.x) * frac, total)
			var ny := origin.y + Fx.div((target.y - origin.y) * frac, total)
			s["pos"] = Vector2i(nx, ny)
			hit = elapsed >= total
		else:
			var next_pos := Fx.step_toward(pos, target, int(s["speed"]))
			s["pos"] = next_pos
			hit = next_pos == target
		if hit:
			_detonate_missile(sim, s)
		else:
			active.append(s)
	sim.strikes = active


static func _detonate_missile(sim: Sim, s: Dictionary) -> void:
	var at: Vector2i = s["target"]
	var owner := int(s["owner"])
	var splash := int(s["splash"])
	var inner := int(s["inner"])
	var w := WeaponDef.new()
	w.damage = int(s["damage"])
	w.penetration = int(s["penetration"])
	w.warhead = EntityDef.Warhead.BOMB
	w.splash = splash
	w.suppression = 600
	for other: Entity in sim.entities.values():
		if other.dead or other.def.is_air() or not sim.are_enemies(owner, other.owner):
			continue
		var reach := splash + SimCombat.half_size(other)
		var d_sq := Fx.dist_sq(other.pos, at)
		if d_sq > reach * reach:
			continue
		var dmg := RulesWeapons.damage_for_weapon(w, other.def, sim.tuning.damage_percent)
		var inner_reach := inner + SimCombat.half_size(other)
		if d_sq > inner_reach * inner_reach:
			dmg = maxi(Fx.div(dmg, 2), 1)
		if dmg > 0:
			sim.damage(other, dmg)
		SimWeapons.apply_suppression(sim, other, w.suppression)
	var ev := {
		"type": "strike_impact",
		"power": str(s["power"]),
		"player": owner,
		"pos": at,
		"superweapon": bool(s["superweapon"]),
	}
	sim.events.append(ev)


static func _step_b2s(sim: Sim) -> void:
	var exited: Array[int] = []
	for e: Entity in sim.entities.values():
		if e.dead or not e.def.is_super_bomber:
			continue
		if e.strike_line.is_empty():
			exited.append(e.id)
			continue
		var exit_pos := e.strike_line[e.strike_line.size() - 1]
		var moved := Fx.step_toward(e.pos, exit_pos, e.def.speed)
		if moved != e.pos:
			e.facing = moved - e.pos
		e.pos = moved
		while e.strike_line.size() > 1 and e.ammo > 0:
			var drop := e.strike_line[0]
			if Fx.dist_sq(e.pos, drop) <= B2_DROP_REACH * B2_DROP_REACH:
				e.strike_line.remove_at(0)
				_b2_drop_bomb(sim, e, drop)
			else:
				break
		if e.pos == exit_pos:
			while e.strike_line.size() > 1 and e.ammo > 0:
				var rem_drop := e.strike_line[0]
				e.strike_line.remove_at(0)
				_b2_drop_bomb(sim, e, rem_drop)
			exited.append(e.id)
	for id: int in exited:
		sim.entities.erase(id)


static func _b2_drop_bomb(sim: Sim, b2: Entity, at: Vector2i) -> void:
	b2.ammo = maxi(b2.ammo - 1, 0)
	sim.events.append({"type": "bomb", "from": b2.id, "pos": at, "super": true})
	var bomb: WeaponDef = b2.def.weapons[0] if not b2.def.weapons.is_empty() else null
	var pct := sim.tuning.damage_percent
	for other: Entity in sim.entities.values():
		if other.dead or other.def.is_air() or not sim.are_enemies(b2.owner, other.owner):
			continue
		var reach := b2.def.splash + SimCombat.half_size(other)
		if Fx.dist_sq(other.pos, at) > reach * reach:
			continue
		if bomb != null:
			var dmg := RulesWeapons.damage_for_weapon(bomb, other.def, pct)
			if dmg > 0:
				sim.damage(other, dmg)
			SimWeapons.apply_suppression(sim, other, bomb.suppression)


static func _building_or_edge(
	sim: Sim, player: int, def_id: String, target_pos: Vector2i
) -> Vector2i:
	for b: Entity in sim.buildings_of(player):
		if b.def.id == def_id:
			return b.pos
	return _edge_behind(sim, player, target_pos)


static func _edge_behind(sim: Sim, player: int, target_pos: Vector2i) -> Vector2i:
	var start := Fx.cell_center(sim.players[player].start_cell)
	var dir := target_pos - start
	if dir == Vector2i.ZERO:
		dir = Vector2i(Fx.ONE, Fx.ONE)
	var length := maxi(Fx.isqrt(dir.x * dir.x + dir.y * dir.y), 1)
	var unit_dir := Vector2i(Fx.div(dir.x * Fx.ONE, length), Fx.div(dir.y * Fx.ONE, length))
	return _ray_to_edge(sim, start, -unit_dir)


static func _ray_to_edge(sim: Sim, from: Vector2i, dir: Vector2i) -> Vector2i:
	var max_x := sim.map.width * Fx.ONE - 1
	var max_y := sim.map.height * Fx.ONE - 1
	var best_t := 999999
	if dir.x > 0:
		best_t = mini(best_t, Fx.div((max_x - from.x) * Fx.ONE, dir.x))
	elif dir.x < 0:
		best_t = mini(best_t, Fx.div(-from.x * Fx.ONE, dir.x))
	if dir.y > 0:
		best_t = mini(best_t, Fx.div((max_y - from.y) * Fx.ONE, dir.y))
	elif dir.y < 0:
		best_t = mini(best_t, Fx.div(-from.y * Fx.ONE, dir.y))
	best_t = maxi(best_t, 0)
	var rx := from.x + Fx.div(dir.x * best_t, Fx.ONE)
	var ry := from.y + Fx.div(dir.y * best_t, Fx.ONE)
	return Vector2i(clampi(rx, 0, max_x), clampi(ry, 0, max_y))
