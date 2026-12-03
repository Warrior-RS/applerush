extends SceneTree
## Run: godot --headless --path . --script res://tests/test_android_ready.gd
##
## What the Android build depends on and a desktop run can check: the export preset, the
## project settings, the safe area margins and the layout inside them.

var _failures: int = 0


func _initialize() -> void:
	_run()


func _run() -> void:
	_test_preset()
	_test_project()
	_test_margins()
	await _test_desktop_keeps_margins()
	await _test_layout_inside_cutouts()
	print("RESULT: ", "PASS" if _failures == 0 else "FAIL (%d)" % _failures)
	quit(0 if _failures == 0 else 1)


func _test_preset() -> void:
	var preset: ConfigFile = ConfigFile.new()
	_check(preset.load("res://export_presets.cfg") == OK, "the export preset is there")
	_check(preset.get_value("preset.0", "platform") == "Android"
			and preset.get_value("preset.0", "exclude_filter") == "tests/*"
			and preset.get_value("preset.0", "export_path") == "build/applerush-%s-debug.apk" % BuildInfo.VERSION,
			"Android, without the tests, to the debug APK named after the build")
	_check(preset.get_value("preset.0.options", "package/unique_name") == "com.example.applerush"
			and preset.get_value("preset.0.options", "package/signed") == true
			and preset.get_value("preset.0.options", "version/name") == BuildInfo.VERSION
			and preset.get_value("preset.0.options", "version/code") == 10,
			"the package ID of 0.1, signed (debug key), version %s / 10" % BuildInfo.VERSION)
	_check(preset.get_value("preset.0.options", "architectures/arm64-v8a") == true
			and preset.get_value("preset.0.options", "screen/immersive_mode") == true, "arm64 and full screen")


func _test_project() -> void:
	_check(ProjectSettings.get_setting("display/window/handheld/orientation") == DisplayServer.SCREEN_SENSOR_LANDSCAPE,
			"landscape both ways: a turn by 180 degrees is followed")
	_check(ProjectSettings.get_setting("display/window/stretch/aspect") == "expand"
			and ProjectSettings.get_setting("display/window/stretch/mode") == "canvas_items", "the canvas fits any screen")


func _test_margins() -> void:
	var screen: Vector2i = Vector2i(2400, 1080)
	var canvas: Vector2 = Vector2(2400, 1080)
	var none: Dictionary[Side, int] = SafeArea.margins(screen, Rect2i(Vector2i.ZERO, screen), canvas)
	var left: Dictionary[Side, int] = SafeArea.margins(screen, Rect2i(100, 0, 2300, 1080), canvas)
	var turned: Dictionary[Side, int] = SafeArea.margins(screen, Rect2i(0, 0, 2300, 1080), canvas)
	var bars: Dictionary[Side, int] = SafeArea.margins(screen, Rect2i(0, 40, 2400, 990), canvas)
	_check(none == SafeArea.BASE, "no cutout: the margins of the scene")
	_check(left[SIDE_LEFT] == 132 and left[SIDE_RIGHT] == 32 and turned[SIDE_RIGHT] == 132 and turned[SIDE_LEFT] == 32,
			"a cutout on the left, and after a turn on the right")
	_check(bars[SIDE_TOP] == 64 and bars[SIDE_BOTTOM] == 74, "bars at the top and the bottom")
	var scaled: Dictionary[Side, int] = SafeArea.margins(screen, Rect2i(100, 0, 2300, 1080), Vector2(1920, 864))
	_check(scaled[SIDE_LEFT] == 32 + 80, "screen pixels become canvas units")
	_check(SafeArea.margins(Vector2i.ZERO, Rect2i(), canvas) == SafeArea.BASE, "nothing known: the base margins")


func _test_desktop_keeps_margins() -> void:
	var game: Game = await _create_game()
	var margin: MarginContainer = game.get_node("Margin")
	_check(not SafeArea.is_used() and margin.get_theme_constant("margin_left") == 32
			and margin.get_theme_constant("margin_top") == 24, "desktop: margins as before")
	game.free()


## The phone case, put on by hand: the board and the buttons stay out of a 150-unit cutout.
func _test_layout_inside_cutouts() -> void:
	var game: Game = await _create_game()
	var view: Vector2 = game.get_viewport_rect().size
	for cutout: Side in [SIDE_LEFT, SIDE_RIGHT]:
		var sides: Dictionary[Side, int] = SafeArea.BASE.duplicate()
		sides[cutout] += 150
		SafeArea.apply(game.get_node("Margin"), sides)
		await process_frame
		await process_frame
		var free: Rect2 = Rect2(Vector2(sides[SIDE_LEFT], sides[SIDE_TOP]),
				view - Vector2(sides[SIDE_LEFT] + sides[SIDE_RIGHT], sides[SIDE_TOP] + sides[SIDE_BOTTOM]))
		var board: Rect2 = Rect2(game.board_view.cell_to_screen(Vector2i(0, 0)), Vector2.ZERO).expand(
				game.board_view.cell_to_screen(Vector2i(game.board.get_width() - 1, game.board.get_height() - 1)))
		board = board.grow(game.board_view.get_cell_size() * 0.5)
		var inside: bool = free.grow(0.5).encloses(board)
		for button: Button in [game.restart_button, game.regenerate_button]:
			inside = inside and free.grow(0.5).encloses(button.get_global_rect())
		_check(inside and game.board_view.get_cell_size() > 40.0,
				"a cutout on the %s: the whole board and the buttons stay in the free part" % ["left", "", "right"][cutout])
	game.free()


func _create_game() -> Game:
	var game: Game = load("res://scenes/main.tscn").instantiate()
	game.cascade_diagnostics = false
	root.add_child(game)
	await process_frame
	await process_frame
	return game


func _check(ok: bool, label: String) -> void:
	print("ok   " if ok else "FAIL ", label)
	if not ok:
		_failures += 1
