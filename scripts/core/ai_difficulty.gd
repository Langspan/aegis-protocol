## Deterministic AI difficulty settings (Easy / Normal / Hard) that gate
## early attack waves, air/special raids, support strikes and think tempo.
## Pure integer ticks in scripts/core so lockstep matches stay identical.
class_name AiDifficulty
extends RefCounted

const EASY := "easy"
const NORMAL := "normal"
const HARD := "hard"

const ALL: Array[String] = [EASY, NORMAL, HARD]

const DISPLAY_NAMES := {
	EASY: "Easy",
	NORMAL: "Normal",
	HARD: "Hard",
}

const THINK_INTERVAL_EASY := 45
const THINK_INTERVAL_NORMAL := 30
const THINK_INTERVAL_HARD := 15

const ATTACK_START_EASY := 7 * 60 * Rules.TICKS_PER_SECOND
const ATTACK_START_NORMAL := 6 * 60 * Rules.TICKS_PER_SECOND
const ATTACK_START_HARD := 0

const FULL_ATTACK_EASY := 10 * 60 * Rules.TICKS_PER_SECOND
const FULL_ATTACK_NORMAL := 8 * 60 * Rules.TICKS_PER_SECOND
const FULL_ATTACK_HARD := 0

const STRIKE_START_EASY := 10 * 60 * Rules.TICKS_PER_SECOND
const STRIKE_START_NORMAL := 8 * 60 * Rules.TICKS_PER_SECOND
const STRIKE_START_HARD := 0

const WAVE_COOLDOWN_EASY := 120 * Rules.TICKS_PER_SECOND
const WAVE_COOLDOWN_EASY_LATE := 45 * Rules.TICKS_PER_SECOND
const WAVE_COOLDOWN_NORMAL := 90 * Rules.TICKS_PER_SECOND


static func normalize(diff: String) -> String:
	return diff if ALL.has(diff) else NORMAL


static func display_name(diff: String) -> String:
	return str(DISPLAY_NAMES.get(normalize(diff), "Normal"))


## Infers a difficulty tier from an aggression slider value when none was set explicitly.
static func from_aggression(aggression: int) -> String:
	if aggression <= 3:
		return EASY
	if aggression >= 8:
		return HARD
	return NORMAL


## Default ai_aggression paired with each menu difficulty preset.
static func default_aggression(diff: String) -> int:
	match normalize(diff):
		EASY:
			return 2
		HARD:
			return 9
	return 5


## Effective difficulty for a match: explicit tuning.ai_difficulty, or inferred from ai_aggression.
static func effective(tuning: SimTuning) -> String:
	if ALL.has(tuning.ai_difficulty):
		return tuning.ai_difficulty
	return from_aggression(tuning.ai_aggression)


## Ticks between AI think passes (Hard = 15 / 1 s, Normal = 30 / 2 s, Easy = 45 / 3 s).
static func think_interval(diff: String) -> int:
	match normalize(diff):
		EASY:
			return THINK_INTERVAL_EASY
		HARD:
			return THINK_INTERVAL_HARD
	return THINK_INTERVAL_NORMAL


## Earliest sim tick the AI may launch ground attack waves.
static func attack_start_ticks(diff: String) -> int:
	match normalize(diff):
		EASY:
			return ATTACK_START_EASY
		HARD:
			return ATTACK_START_HARD
	return ATTACK_START_NORMAL


## Earliest sim tick the AI lifts probing wave caps and launches air/specialist raids.
static func full_attack_ticks(diff: String) -> int:
	match normalize(diff):
		EASY:
			return FULL_ATTACK_EASY
		HARD:
			return FULL_ATTACK_HARD
	return FULL_ATTACK_NORMAL


## Earliest sim tick the AI may fire support strikes (Tomahawk/Kinzhal) or superweapons.
static func strike_start_ticks(diff: String) -> int:
	match normalize(diff):
		EASY:
			return STRIKE_START_EASY
		HARD:
			return STRIKE_START_HARD
	return STRIKE_START_NORMAL


static func can_attack(sim: Sim) -> bool:
	if sim.tuning.ai_aggression <= 0:
		return false
	return sim.tick >= attack_start_ticks(effective(sim.tuning))


static func can_air_strike(sim: Sim) -> bool:
	if sim.tuning.ai_aggression <= 0:
		return false
	return sim.tick >= full_attack_ticks(effective(sim.tuning))


static func can_use_strikes(sim: Sim) -> bool:
	if sim.tuning.ai_aggression <= 0:
		return false
	return sim.tick >= strike_start_ticks(effective(sim.tuning))


## Maximum units sent in one attack wave (0 = uncapped). Keeps early Normal/Easy probes fair.
static func wave_unit_cap(sim: Sim) -> int:
	var diff := effective(sim.tuning)
	if diff == HARD:
		return 0
	if diff == EASY:
		return 2 if sim.tick < FULL_ATTACK_EASY else 8
	return 3 if sim.tick < FULL_ATTACK_NORMAL else 0


## True during the early probing window where Normal/Easy send light patrols, not heavy armor.
static func probe_light_only(sim: Sim) -> bool:
	var diff := effective(sim.tuning)
	if diff == HARD:
		return false
	return sim.tick < full_attack_ticks(diff)


## Filters and caps an offensive wave according to the active difficulty's pacing rules.
static func select_wave(sim: Sim, idle: Array[int]) -> Array[int]:
	var pool: Array[int] = idle
	if probe_light_only(sim):
		var light: Array[int] = []
		for uid: int in idle:
			var u := sim.get_entity(uid)
			if u != null and u.def.category == EntityDef.Category.INFANTRY:
				light.append(uid)
		pool = light
	var cap := wave_unit_cap(sim)
	if cap > 0 and pool.size() > cap:
		return pool.slice(0, cap)
	return pool


## Minimum ticks between offensive waves (0 = continuous pressure).
static func wave_cooldown_ticks(sim: Sim) -> int:
	var diff := effective(sim.tuning)
	if diff == HARD:
		return 0
	if diff == EASY:
		return WAVE_COOLDOWN_EASY if sim.tick < FULL_ATTACK_EASY else WAVE_COOLDOWN_EASY_LATE
	return WAVE_COOLDOWN_NORMAL if sim.tick < FULL_ATTACK_NORMAL else 0
