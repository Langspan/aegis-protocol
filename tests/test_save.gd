## Property-style checks: any data round-trips, and junk input never crashes or corrupts.
extends TestCase

const PATH := "user://test_save.json"
const RUNS := 200


func test_round_trip_random_data() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1234
	for i in RUNS:
		var data := SaveData.new()
		data.best_score = rng.randi_range(0, 1_000_000)
		check_eq(SaveStore.save_data(data, PATH), OK, "save succeeds")
		var loaded := SaveStore.load_data(PATH)
		check_eq(loaded.best_score, data.best_score, "best score survives")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))


func test_junk_input_gives_safe_defaults() -> void:
	var junk: Array = [
		{},
		{"best_score": "lots"},
		{"best_score": null},
		{"best_score": -5},
		{"best_score": INF},
		{"best_score": NAN},
		{"best_score": [1, 2]},
		{"version": 999, "surprise": true},
	]
	for raw: Dictionary in junk:
		var data := SaveData.from_dict(raw)
		check(data.best_score >= 0, "best score never negative for %s" % raw)


func test_corrupt_or_missing_file_loads_defaults() -> void:
	var file := FileAccess.open(PATH, FileAccess.WRITE)
	file.store_string("{not json")
	file.close()
	check_eq(SaveStore.load_data(PATH).best_score, 0, "corrupt file gives fresh save")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))
	check_eq(SaveStore.load_data(PATH).best_score, 0, "missing file gives fresh save")


func test_default_path_is_not_the_players_save() -> void:
	check(SaveStore.default_path != SaveStore.DEFAULT_PATH, "tests use their own save file")
