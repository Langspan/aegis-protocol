## Runs every tests/test_*.gd. Usage: godot --headless --path . -s res://tests/run_tests.gd
## Prints one line per test and "TESTS PASSED"/"TESTS FAILED" last; exits 1 on failure.
extends SceneTree

const TEST_DIR := "res://tests"
const TEST_SAVE := "user://test_game_save.json"
## Tests listed here ("file.gd::test_name", one per line) are skipped when AEGIS_QUICK=1.
const SLOW_LIST := "res://tests/slow_tests.txt"


func _initialize() -> void:
	_run_all.call_deferred()


func _run_all() -> void:
	SaveStore.default_path = TEST_SAVE
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	var failed := 0
	var ran := 0
	var skipped := 0
	# WHY: pre-commit sets AEGIS_QUICK=1 to stay under the commit timeout; land runs every test.
	var slow := _slow_tests() if OS.get_environment("AEGIS_QUICK") == "1" else {}
	for file_name in DirAccess.get_files_at(TEST_DIR):
		if not (file_name.begins_with("test_") and file_name.ends_with(".gd")):
			continue
		if file_name == "test_case.gd":
			continue
		var script: GDScript = load(TEST_DIR.path_join(file_name))
		for method in script.get_script_method_list():
			var name: String = method["name"]
			if not name.begins_with("test_"):
				continue
			if slow.has("%s::%s" % [file_name, name]):
				skipped += 1
				continue
			var test: TestCase = script.new()
			test.tree = self
			var started := Time.get_ticks_msec()
			await test.call(name)
			ran += 1
			var ms := Time.get_ticks_msec() - started
			if test.failures.is_empty():
				print("  ok    %s::%s (%d ms)" % [file_name, name, ms])
			else:
				failed += 1
				print("  FAIL  %s::%s" % [file_name, name])
				for failure in test.failures:
					print("          - " + failure)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	print("%d tests, %d failed, %d slow skipped" % [ran, failed, skipped])
	print("TESTS FAILED" if failed > 0 or ran == 0 else "TESTS PASSED")
	quit(1 if failed > 0 or ran == 0 else 0)


func _slow_tests() -> Dictionary:
	var out := {}
	var f := FileAccess.open(SLOW_LIST, FileAccess.READ)
	if f == null:
		return out
	for line in f.get_as_text().split("\n"):
		var entry := line.strip_edges()
		if not entry.is_empty() and not entry.begins_with("#"):
			out[entry] = true
	return out
