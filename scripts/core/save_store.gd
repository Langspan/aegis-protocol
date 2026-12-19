## The only code allowed to read or write save files (enforced by tools/check_project.py).
## Writes are atomic: write to a temp file, then rename over the real one.
class_name SaveStore
extends RefCounted

const DEFAULT_PATH := "user://save.json"

## Where load_data/save_data go when no path is given. Tests point this elsewhere
## so they never touch the player's real save.
static var default_path := DEFAULT_PATH


static func load_data(path: String = "") -> SaveData:
	if path.is_empty():
		path = default_path
	if not FileAccess.file_exists(path):
		return SaveData.new()
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK or not json.data is Dictionary:
		return SaveData.new()
	return SaveData.from_dict(json.data)


static func save_data(data: SaveData, path: String = "") -> Error:
	if path.is_empty():
		path = default_path
	var tmp_path := path + ".tmp"
	var file := FileAccess.open(tmp_path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(data.to_dict(), "\t"))
	file.close()
	return DirAccess.rename_absolute(
		ProjectSettings.globalize_path(tmp_path), ProjectSettings.globalize_path(path)
	)
