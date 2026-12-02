extends SceneTree
## Run: godot --headless --path . --script res://tests/test_project_setup.gd

var _failures: int = 0


func _initialize() -> void:
	_check_setting("display/window/size/viewport_width", 1920)
	_check_setting("display/window/size/viewport_height", 1080)
	_check_setting("display/window/handheld/orientation", DisplayServer.SCREEN_SENSOR_LANDSCAPE)
	_check_setting("display/window/stretch/mode", "canvas_items")
	_check_setting("display/window/stretch/aspect", "expand")
	_check_setting("rendering/textures/vram_compression/import_etc2_astc", true)
	for dir: String in ["scenes", "scripts/board", "scripts/game", "scripts/input",
			"scripts/ui", "levels", "assets", "tests"]:
		_check(DirAccess.dir_exists_absolute("res://" + dir), "directory " + dir)
	_check_main_scene()
	print("RESULT: ", "PASS" if _failures == 0 else "FAIL (%d)" % _failures)
	quit(0 if _failures == 0 else 1)


func _check_main_scene() -> void:
	var path: String = ProjectSettings.get_setting("application/run/main_scene", "")
	_check(ResourceLoader.exists(path), "main scene exists: " + path)
	var packed: PackedScene = load(path) as PackedScene
	_check(packed != null, "main scene loads")
	if packed == null:
		return
	var main: Node = packed.instantiate()
	var title: Label = main.get_node_or_null("%Title") as Label
	var subtitle: Label = main.get_node_or_null("%Subtitle") as Label
	_check(title != null and title.text == "AppleRush", "title text")
	_check(subtitle != null and subtitle.text == "Prototype 0.2", "subtitle text")
	main.free()


func _check_setting(key: String, expected: Variant) -> void:
	var actual: Variant = ProjectSettings.get_setting(key)
	_check(actual == expected, "%s = %s (expected %s)" % [key, actual, expected])


func _check(ok: bool, label: String) -> void:
	print("ok   " if ok else "FAIL ", label)
	if not ok:
		_failures += 1
