## Plays headless AI-vs-AI matches and prints how long each took and why.
## Usage: godot --headless --path . -s res://tools/balance_report.gd -- [aggression] [seeds...]
## Pairs: godot --headless --path . -s res://tools/balance_report.gd -- pairs [agg] [seeds...]
extends SceneTree

const MAX_TICKS := 27000


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0 and args[0] == "pairs":
		var pair_agg := int(args[1]) if args.size() > 1 else 5
		var pair_seeds: Array[int] = [1, 2]
		if args.size() > 2:
			pair_seeds.clear()
			for a: String in args.slice(2):
				pair_seeds.append(int(a))
		_run_pairs(pair_agg, pair_seeds)
		quit()
		return
	var aggression := int(args[0]) if args.size() > 0 else 5
	var seeds: Array[int] = [1, 2, 3]
	if args.size() > 1:
		seeds.clear()
		for a in args.slice(1):
			seeds.append(int(a))
	for map_seed in seeds:
		var sim := Sim.new()
		sim.tuning.ai_aggression = aggression
		sim.setup(map_seed, ["usa", "russia"], [true, true])
		var started := Time.get_ticks_msec()
		while sim.winner < 0 and sim.tick < MAX_TICKS:
			sim.step()
		var line := (
			"seed %d: winner %d at %d:%02d game time"
			% [map_seed, sim.winner, Fx.div(sim.tick, 900), Fx.div(sim.tick, 15) % 60]
		)
		for p in sim.players:
			line += (
				" | p%d %s $%d bld %d units %d"
				% [
					p.id,
					p.faction,
					p.credits,
					sim.buildings_of(p.id).size(),
					sim.units_of(p.id).size()
				]
			)
		print(line + " | %d ms" % (Time.get_ticks_msec() - started))
	quit()


func _run_pairs(aggression: int, seeds: Array[int]) -> void:
	var wins := {}
	var games := {}
	for style: String in AiPersonality.ALL:
		wins[style] = 0
		games[style] = 0
	var stalemates := 0
	var total_games := 0
	var min_ticks := MAX_TICKS
	var max_ticks := 0
	var styles := AiPersonality.ALL
	for i: int in styles.size():
		for j: int in range(i + 1, styles.size()):
			var a := styles[i]
			var b := styles[j]
			for map_seed: int in seeds:
				for swap: int in 2:
					var pair: Array[String] = [a, b]
					if swap == 1:
						pair = [b, a]
					var res := _run_one(map_seed, aggression, pair)
					total_games += 1
					games[a] = int(games[a]) + 1
					games[b] = int(games[b]) + 1
					var t := int(res["tick"])
					min_ticks = mini(min_ticks, t)
					max_ticks = maxi(max_ticks, t)
					var w := int(res["winner"])
					if w < 0:
						stalemates += 1
					else:
						var w_style := pair[w]
						wins[w_style] = int(wins[w_style]) + 1
	print("--- PERSONALITY SWEEP SUMMARY (%d games, %d stalemates) ---" % [total_games, stalemates])
	print("time range: %s .. %s" % [_fmt_time(min_ticks), _fmt_time(max_ticks)])
	for style: String in styles:
		var w := int(wins[style])
		var g := int(games[style])
		var pct := Fx.div(w * 100, maxi(g, 1))
		print("  %-7s %d/%d wins (%d%%)" % [style, w, g, pct])


func _run_one(map_seed: int, aggression: int, personalities: Array[String]) -> Dictionary:
	var sim := Sim.new()
	sim.tuning.ai_aggression = aggression
	sim.tuning.ai_personalities = personalities
	sim.setup(map_seed, ["usa", "russia"], [true, true])
	var started := Time.get_ticks_msec()
	var base_dry_tick: Array[int] = [-1, -1]
	var expanded: Array[bool] = [false, false]
	while sim.winner < 0 and sim.tick < MAX_TICKS:
		sim.step()
		if sim.tick % 45 == 0:
			for pid: int in 2:
				if base_dry_tick[pid] < 0:
					if sim.map.oil_near(sim.players[pid].start_cell, 16) == 0:
						base_dry_tick[pid] = sim.tick
				if not expanded[pid]:
					for b: Entity in sim.buildings_of(pid):
						if (
							(b.def.id == "refinery" or b.def.id == "construction_yard")
							and Fx.dist_sq(b.center_cell(), sim.players[pid].start_cell) >= 196
						):
							expanded[pid] = true
							break
	var line := "seed %d: winner %d at %s" % [map_seed, sim.winner, _fmt_time(sim.tick)]
	for p: PlayerState in sim.players:
		var dry := _fmt_time(base_dry_tick[p.id]) if base_dry_tick[p.id] >= 0 else "no"
		var exp_tag := "exp" if expanded[p.id] else "-"
		line += (
			" | p%d %s/%s $%d bld %d u %d dry:%s %s"
			% [
				p.id,
				p.faction,
				p.ai_personality,
				p.credits,
				sim.buildings_of(p.id).size(),
				sim.units_of(p.id).size(),
				dry,
				exp_tag,
			]
		)
	print(line + " | %d ms" % (Time.get_ticks_msec() - started))
	return {
		"winner": sim.winner,
		"tick": sim.tick,
		"base_dry_tick": base_dry_tick,
		"expanded": expanded,
	}


func _fmt_time(ticks: int) -> String:
	return "%d:%02d" % [Fx.div(ticks, 900), Fx.div(ticks, 15) % 60]
