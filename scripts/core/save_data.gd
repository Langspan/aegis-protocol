## Everything the game remembers between sessions. Plain data, no nodes.
## To add a field: add the var, write it in to_dict(), read it in from_dict(),
## bump VERSION and add a step in migrate().
class_name SaveData
extends RefCounted

const VERSION := 1

var best_score: int = 0


func to_dict() -> Dictionary:
	return {
		"version": VERSION,
		"best_score": best_score,
	}


static func from_dict(raw: Dictionary) -> SaveData:
	var d := migrate(raw)
	var data := SaveData.new()
	data.best_score = maxi(_as_int(d.get("best_score"), 0), 0)
	return data


static func migrate(raw: Dictionary) -> Dictionary:
	var d := raw.duplicate(true)
	d["version"] = VERSION
	return d


static func _as_int(value: Variant, fallback: int) -> int:
	if value is int:
		return value
	if value is float and is_finite(value) and absf(value) < 1e15:
		return int(value)
	return fallback
