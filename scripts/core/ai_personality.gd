## Distinct skirmish AI personalities (rush, boom, tech, turtle).
## Plain deterministic data so matches stay lockstep-identical across machines.
class_name AiPersonality
extends RefCounted

const AUTO := "auto"
const RUSH := "rush"
const BOOM := "boom"
const TECH := "tech"
const TURTLE := "turtle"

const ALL: Array[String] = [RUSH, BOOM, TECH, TURTLE]
const MENU_OPTIONS: Array[String] = [AUTO, RUSH, BOOM, TECH, TURTLE]

const DISPLAY_NAMES := {
	AUTO: "Auto (by map)",
	RUSH: "Rush (Early Pressure)",
	BOOM: "Boom (Fast Expansion)",
	TECH: "Tech (Air & Strikes)",
	TURTLE: "Turtle (Fortress Push)",
}

const BUILD_ORDERS := {
	RUSH:
	[
		"power_plant",
		"refinery",
		"barracks",
		"power_plant",
		"war_factory",
		"radar",
		"power_plant",
		"refinery",
		"war_factory",
		"guard_turret",
		"airfield",
		"power_plant",
		"tech_center",
	],
	BOOM:
	[
		"power_plant",
		"refinery",
		"barracks",
		"power_plant",
		"war_factory",
		"refinery",
		"radar",
		"power_plant",
		"war_factory",
		"guard_turret",
		"power_plant",
		"barracks",
		"airfield",
		"tech_center",
		"refinery",
	],
	TECH:
	[
		"power_plant",
		"refinery",
		"barracks",
		"power_plant",
		"war_factory",
		"radar",
		"guard_turret",
		"power_plant",
		"airfield",
		"helipad",
		"power_plant",
		"tech_center",
		"war_factory",
		"refinery",
		"power_plant",
		"airfield",
	],
	TURTLE:
	[
		"power_plant",
		"refinery",
		"barracks",
		"guard_turret",
		"power_plant",
		"war_factory",
		"bunker",
		"radar",
		"power_plant",
		"war_factory",
		"bunker",
		"point_defense",
		"refinery",
		"power_plant",
		"tech_center",
		"sam_site",
		"airfield",
	],
}


## Picks a deterministic personality for `player_id` from `map_seed`.
## Ensures player 0 and player 1 get distinct personalities in AI-vs-AI matches.
static func from_seed(map_seed: int, player_id: int) -> String:
	var n := ALL.size()
	var base := posmod(map_seed - 1, n)
	var step := 1 + posmod(Fx.div(absi(map_seed - 1), n), n - 1)
	return ALL[posmod(base + player_id * step, n)]


static func normalize(style: String) -> String:
	return style if ALL.has(style) else BOOM


static func display_name(style: String) -> String:
	return str(DISPLAY_NAMES.get(style, style.capitalize()))


static func build_order(style: String) -> Array[String]:
	var raw: Array = BUILD_ORDERS.get(normalize(style), BUILD_ORDERS[BOOM])
	var out: Array[String] = []
	for item: Variant in raw:
		out.append(str(item))
	return out


## Target Fuel Tanker count for this personality and refinery count.
static func target_harvesters(style: String, refineries: int) -> int:
	match normalize(style):
		RUSH:
			return mini(refineries + 1, 3)
		BOOM:
			return mini(refineries * 2, 6)
		TECH:
			return mini(refineries + 1, 4)
		TURTLE:
			return mini(refineries + 2, 5)
	return mini(refineries + 1, 4)


## Army size threshold before committing to an attack wave.
static func wave_size(style: String, aggression: int) -> int:
	var base := 14 - aggression
	match normalize(style):
		RUSH:
			return maxi(6, base - 2)
		BOOM:
			return maxi(7, base - 1)
		TECH:
			return maxi(7, base - 1)
		TURTLE:
			return maxi(9, base + 2)
	return maxi(6, base)


## Base oil percent remaining below which the AI actively seeks an expansion.
static func expand_oil_threshold(style: String) -> int:
	match normalize(style):
		RUSH:
			return 45
		BOOM:
			return 95
		TECH:
			return 60
		TURTLE:
			return 60
	return 55


static func desired_refineries(style: String) -> int:
	return 3 if normalize(style) == BOOM else 2


static func expansion_defenses(style: String) -> int:
	return 2 if normalize(style) == TURTLE else 1


## Credits kept in reserve before queueing extra infantry when War Factory is missing.
static func infantry_reserve(style: String, has_factory: bool) -> int:
	if has_factory:
		return 0
	match normalize(style):
		RUSH:
			return 150
		BOOM:
			return 900
		TECH:
			return 750
		TURTLE:
			return 550
	return 600


## Maximum artillery pieces this personality keeps in its army.
static func max_artillery(style: String) -> int:
	match normalize(style):
		RUSH:
			return 1
		BOOM:
			return 2
		TECH:
			return 3
		TURTLE:
			return 3
	return 2


## Maximum infantry queued concurrently (Rush floods Barracks early).
static func infantry_queue_cap(style: String) -> int:
	return 3 if normalize(style) == RUSH else 2


## Credits kept in reserve while prioritizing Tier-3 buildings.
static func vehicle_reserve(_style: String, _p: PlayerState) -> int:
	return 0


## True when this personality prioritizes an early Helipad right after Radar.
static func fast_air(style: String) -> bool:
	return normalize(style) == TECH


## Picks a combat vehicle aligned with this personality's doctrine.
static func pick_vehicle(
	sim: Sim,
	style: String,
	faction: String,
	options: Array[String],
	artillery: Array[String],
	enemy_air: bool
) -> String:
	var base := Rules.base_faction_of(faction)
	var aa := "mshorad" if base == "usa" else ("zu23_technical" if base == "iran" else "pantsir")
	aa = Rules.resolve_def_id(faction, aa)
	var main_tank := "abrams" if base == "usa" else ("karrar" if base == "iran" else "t90m")
	if base == "iran" and not options.has("karrar"):
		main_tank = "zulfiqar"
	main_tank = Rules.resolve_def_id(faction, main_tank)
	var drone := "reaper" if base == "usa" else ("mohajer6" if base == "iran" else "")
	if base == "iran" and not options.has("mohajer6"):
		drone = "ababil3"
	if drone != "":
		drone = Rules.resolve_def_id(faction, drone)
	var ifv_id := Rules.resolve_def_id(faction, "ifv")
	var norm := normalize(style)
	var aa_chance := 2 if norm == TURTLE else 3
	if enemy_air and options.has(aa) and sim.rng.randi_range(0, aa_chance) == 0:
		return aa
	var arty_denom := 2 if (norm == TECH or norm == TURTLE) else (6 if norm == RUSH else 4)
	if not artillery.is_empty() and sim.rng.randi_range(0, arty_denom) == 0:
		return artillery[sim.rng.randi_range(0, artillery.size() - 1)]
	if norm == TECH and drone != "" and options.has(drone) and sim.rng.randi_range(0, 2) == 0:
		return drone
	var choice := options[sim.rng.randi_range(0, options.size() - 1)]
	var roll := sim.rng.randi_range(0, 4)
	if norm == TURTLE:
		if options.has(main_tank) and roll < 4:
			choice = main_tank
		elif options.has(ifv_id):
			choice = ifv_id
	elif roll < 3 and options.has(main_tank):
		choice = main_tank
	elif (norm == RUSH or roll == 3) and options.has(ifv_id):
		choice = ifv_id
	return choice
