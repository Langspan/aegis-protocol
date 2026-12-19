## Base class for tests. Methods named test_* run in file order; they may await.
class_name TestCase
extends RefCounted

var tree: SceneTree
var failures: Array[String] = []


func check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


func check_eq(actual: Variant, expected: Variant, message: String) -> void:
	if actual != expected:
		failures.append("%s: expected %s, got %s" % [message, expected, actual])


func physics_frames(count: int) -> void:
	for i in count:
		await tree.physics_frame
