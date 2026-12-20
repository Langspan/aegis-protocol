## Economy and production for one player.
class_name PlayerState
extends RefCounted

const MAX_QUEUE := 5

var id: int = 0
var faction: String = "usa"
var team: int = 0
var is_ai: bool = false
var ai_personality: String = ""
var credits: int = 0
var power_made: int = 0
var power_used: int = 0
var defeated: bool = false
var start_cell := Vector2i.ZERO
## Category -> Array[String] of def ids waiting, front one is building.
var queues: Dictionary[int, Array] = {}
## Category -> progress on the front item, in hundredths of a tick.
var progress: Dictionary[int, int] = {}
## Category -> credits already paid for the front item.
var paid: Dictionary[int, int] = {}
## Structure finished and waiting for the player to place it.
var ready_structure: String = ""
## Building counts by def id, refreshed every tick.
var owned: Dictionary[String, int] = {}
## Remaining ticks of forced low power after Spetsnaz sabotage.
var blackout_ticks: int = 0
## Power id -> remaining recharge ticks (0 = ready to launch).
var power_cooldowns: Dictionary[String, int] = {}
## Optional def-id allowlist for campaign battles (empty = unrestricted skirmish roster).
var allowed_defs: Dictionary[String, bool] = {}
## Count of Tier-4 superweapons launched by this player during the match.
var superweapons_used: int = 0


func low_power() -> bool:
	return blackout_ticks > 0 or power_used > power_made


func has_radar() -> bool:
	return owned.get("radar", 0) > 0 and not low_power()


func queue(category: int) -> Array:
	if not queues.has(category):
		queues[category] = []
	return queues[category]


func front(category: int) -> String:
	var q := queue(category)
	return "" if q.is_empty() else str(q[0])


func meets_requirements(def: EntityDef) -> bool:
	if def == null or not Rules.faction_allows(faction, def):
		return false
	if not allowed_defs.is_empty() and not allowed_defs.has(def.id):
		return false
	for req in def.requires:
		if owned.get(req, 0) <= 0:
			return false
	return def.produced_by == "" or owned.get(def.produced_by, 0) > 0


## Progress 0..100 for the front item of a category.
func progress_percent(category: int) -> int:
	var id_str := front(category)
	if id_str == "":
		return 0
	var total := maxi(Rules.get_def(id_str).build_ticks, 1) * 100
	return mini(Fx.div(progress.get(category, 0) * 100, total), 100)
