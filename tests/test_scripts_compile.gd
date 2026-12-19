## Compiles every project script, so strict-typing errors surface even in files no scene uses yet.
extends TestCase

const SKIP_DIRS: Array[String] = [".godot", ".claude", ".git", "addons"]


func test_every_script_compiles() -> void:
	var paths: Array[String] = []
	_collect("res://", paths)
	check(not paths.is_empty(), "found scripts to compile")
	for path in paths:
		var script := load(path) as GDScript
		check(script != null and script.can_instantiate(), "%s compiles" % path)


func _collect(dir: String, out: Array[String]) -> void:
	for sub in DirAccess.get_directories_at(dir):
		if not SKIP_DIRS.has(sub):
			_collect(dir.path_join(sub), out)
	for file in DirAccess.get_files_at(dir):
		if file.ends_with(".gd"):
			out.append(dir.path_join(file))
