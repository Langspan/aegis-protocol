## Plays headless AI-vs-AI matches and prints how long each took and why.
## Usage: godot --headless --path . -s res://tools/balance_report.gd -- [aggression] [seeds...]
extends SceneTree

const MAX_TICKS := 27000


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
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
