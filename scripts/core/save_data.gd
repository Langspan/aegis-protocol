## Everything the game remembers between sessions. Plain data, no nodes.
## To add a field: add the var, write it in to_dict(), read it in from_dict(),
## bump VERSION and add a step in migrate().
class_name SaveData
extends RefCounted

const VERSION := 2

var best_score: int = 0
var campaign_state: Dictionary = {}


func to_dict() -> Dictionary:
	return {
		"version": VERSION,
		"best_score": best_score,
		"campaign_state": campaign_state,
	}


static func from_dict(raw: Dictionary) -> SaveData:
	var d := migrate(raw)
	var data := SaveData.new()
	data.best_score = maxi(as_int(d.get("best_score"), 0), 0)
	var camp: Variant = d.get("campaign_state", {})
	data.campaign_state = camp.duplicate(true) if camp is Dictionary else {}
	return data


static func migrate(raw: Dictionary) -> Dictionary:
	var d := raw.duplicate(true)
	if as_int(d.get("version"), 1) < 2 and not d.has("campaign_state"):
		d["campaign_state"] = {}
	d["version"] = VERSION
	return d


## Safely converts a JSON int or finite float into an int, returning fallback on junk input.
static func as_int(value: Variant, fallback: int) -> int:
	if value is int:
		return value
	if value is float and is_finite(value) and absf(value) < 1e15:
		return int(value)
	return fallback
