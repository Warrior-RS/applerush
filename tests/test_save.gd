extends SceneTree
## Run: godot --headless --path . --script res://tests/test_save.gd
##
## The profile on disk. Every file of this test is in user://tests/ and is removed at the
## end; the player's user://save.json is never opened for writing, and the test checks that
## it is exactly as it was.

const S: Dictionary = GameStateMachine.State
const P: Dictionary = ProgressionModel.State
const DIR: String = "user://tests"

var _failures: int = 0
var _player_save: String = ""
var _files: Array[String] = []


func _initialize() -> void:
	_run()


func _run() -> void:
	_player_save = _fingerprint(SaveManager.PLAYER_PATH)
	DirAccess.make_dir_recursive_absolute(DIR)
	await _test_isolation()
	_test_fresh_install()
	_test_round_trip()
	await _test_game_restart()
	_test_broken_json()
	_test_missing_fields()
	_test_wrong_types()
	_test_future_version()
	_test_migrations()
	await _test_reset_progress()
	_test_contents()
	_cleanup()
	_check(_fingerprint(SaveManager.PLAYER_PATH) == _player_save and not _any_left(),
			"the player's save is exactly as before, and no test file is left")
	print("RESULT: ", "PASS" if _failures == 0 else "FAIL (%d)" % _failures)
	quit(0 if _failures == 0 else 1)


func _test_isolation() -> void:
	var game: Game = await _create_game("auto")
	_check(SaveManager.is_test_run() and SaveManager.default_path() == "" and game.save_manager.path == ""
			and not game.save_manager.save(), "in a test run the default save path is empty: nothing is read or written")
	game.free()


func _test_fresh_install() -> void:
	var path: String = _path("fresh")
	var manager: SaveManager = SaveManager.new(path)
	manager.load_profile()
	var data: Dictionary = _read(path)
	_check(manager.recovery == "" and manager.progression.state_of(1) == P.UNLOCKED and manager.progression.state_of(2) == P.LOCKED
			and data.get("save_version") == 1.0 and manager.start_level() == 1 and manager.settings == SaveManager.DEFAULT_SETTINGS,
			"no save: a new profile, written at once with save_version 1")


func _test_round_trip() -> void:
	var path: String = _path("round")
	var first: SaveManager = SaveManager.new(path)
	first.load_profile()
	first.progression.complete(1, 700)
	var autosaved: bool = _read(path).progression.levels["1"].best_score == 700.0
	first.progression.record_attempt(1)
	autosaved = autosaved and _read(path).progression.levels["1"].attempts == 1.0
	_check(autosaved, "a completion and an attempt are saved at once, with no explicit save")
	first.progression.complete(2, 400)
	first.progression.complete(1, 300)
	first.progression.record_attempt(3)
	first.set_current_level(3)
	first.set_setting("sound_volume", 0.4)
	first.set_setting("show_hints", false)
	# Closing the game: nothing but the file is left.
	var expected: Dictionary = first.progression.to_data()
	first = null
	var second: SaveManager = SaveManager.new(path)
	second.load_profile()
	_check(second.recovery == "" and second.progression.to_data() == expected and second.progression.best_score(1) == 700
			and second.progression.state_of(3) == P.UNLOCKED and second.progression.state_of(4) == P.LOCKED
			and second.current_level == 3 and second.highest_unlocked_level() == 3 and second.recommended_level() == 3
			and is_equal_approx(second.settings.sound_volume, 0.4) and second.settings.show_hints == false,
			"save, close, load: levels, best scores, attempts, the current level and settings come back")
	_check(not FileAccess.file_exists(path + ".tmp"), "the file is written through a temporary one, which is gone")


func _test_game_restart() -> void:
	var path: String = _path("game")
	var game: Game = await _create_game(path)
	_complete(game)
	var best: int = game.level_manager.progression.best_score(1)
	game.hud.press_action("Next level")
	var at_two: bool = game.level.id == 2
	game.free()
	game = await _create_game(path)
	var restored: bool = game.level.id == 2 and game.state == S.READY and game.score_system.score == 0
	restored = restored and game.level_manager.progression.state_of(1) == P.COMPLETED
	restored = restored and game.level_manager.progression.best_score(1) == best and best > 0
	game.level_manager.return_to_level_select()
	var listed: bool = game.level_select.is_enabled(2) and not game.level_select.is_enabled(3)
	game.free()
	_check(at_two and restored and listed, "the game closed on level 2 opens on level 2, with level 1 completed and its best score")


func _test_broken_json() -> void:
	for text: String in ["{ \"save_version\": 1, \"progr", "[1, 2, 3]", "{\"progression\": {}}", "{\"save_version\": \"1\"}", ""]:
		var path: String = _path("broken")
		_write(path, text)
		var manager: SaveManager = SaveManager.new(path)
		manager.load_profile()
		var copies: Array[String] = _copies_of(path)
		var ok: bool = manager.recovery.contains("a new profile was started") and copies.size() == 1
		ok = ok and FileAccess.get_file_as_string(DIR + "/" + copies[0]) == text if copies.size() == 1 else false
		ok = ok and manager.progression.state_of(2) == P.LOCKED and _read(path).get("save_version") == 1.0
		_check(ok, "a broken save (%s): a copy is kept, a new profile is written, no crash" % text.left(20).c_escape())
		for copy: String in copies:
			DirAccess.remove_absolute(DIR + "/" + copy)


func _test_missing_fields() -> void:
	var path: String = _path("missing")
	var progress: ProgressionModel = ProgressionModel.new(_ids())
	progress.complete(1, 500)
	_write(path, JSON.stringify({"save_version": 1, "progression": progress.to_data()}))
	var manager: SaveManager = SaveManager.new(path)
	manager.load_profile()
	_check(manager.recovery == "" and manager.progression.best_score(1) == 500 and manager.settings == SaveManager.DEFAULT_SETTINGS
			and manager.current_level == LevelCatalog.NO_LEVEL and manager.start_level() == 2 and _copies_of(path).is_empty(),
			"missing settings and current level: defaults, the progress stays, nothing to repair")
	_write(path, JSON.stringify({"save_version": 1, "settings": {"sound_volume": 0.2}}))
	manager.load_profile()
	_check(manager.recovery.contains("progression") and manager.progression.state_of(2) == P.LOCKED
			and is_equal_approx(manager.settings.sound_volume, 0.2) and _copies_of(path).size() == 1,
			"missing progress: a new one, the settings stay, the original is kept as a copy")


func _test_wrong_types() -> void:
	var path: String = _path("types")
	var progress: ProgressionModel = ProgressionModel.new(_ids())
	progress.complete(1, 900)
	_write(path, JSON.stringify({"save_version": 1, "progression": progress.to_data(), "current_level": "two",
			"settings": {"sound_volume": "loud", "music_volume": 0.3, "show_hints": 3}}))
	var manager: SaveManager = SaveManager.new(path)
	manager.load_profile()
	_check(manager.progression.best_score(1) == 900 and manager.settings.sound_volume == 1.0 and is_equal_approx(manager.settings.music_volume, 0.3)
			and manager.settings.show_hints is bool and manager.settings.show_hints == true and manager.current_level == LevelCatalog.NO_LEVEL
			and manager.recovery.contains("settings.sound_volume") and manager.recovery.contains("current_level")
			and _copies_of(path).size() == 1, "wrong types: only those fields get their defaults; the rest stays; a copy is kept")
	var bad_levels: Dictionary = progress.to_data()
	bad_levels.levels["4"] = {"state": "COMPLETED", "best_score": -5, "attempts": "many"}
	_write(path, JSON.stringify({"save_version": 1, "progression": bad_levels}))
	manager.load_profile()
	_check(manager.progression.state_of(4) == P.COMPLETED and manager.progression.best_score(4) == 0
			and manager.progression.state_of(5) == P.UNLOCKED and manager.recovery.contains("progression"),
			"nonsense inside the progress is dropped and reported")
	_check(not manager.set_setting("sound_volume", 2.0) and not manager.set_setting("volume", 0.5)
			and not manager.set_setting("show_hints", "yes") and manager.set_setting("music_volume", 1),
			"settings refuse unknown keys and wrong values")


func _test_future_version() -> void:
	var path: String = _path("future")
	var text: String = JSON.stringify({"save_version": 99, "cloud": {"id": 5}})
	_write(path, text)
	var manager: SaveManager = SaveManager.new(path)
	manager.load_profile()
	manager.progression.complete(1, 300)
	manager.set_setting("sound_volume", 0.1)
	_check(not manager.can_write and manager.recovery.contains("newer version") and FileAccess.get_file_as_string(path) == text
			and _copies_of(path).is_empty() and manager.progression.state_of(2) == P.UNLOCKED,
			"a save of a newer version is never overwritten; the session plays on a profile in memory")


func _test_migrations() -> void:
	var path: String = _path("old")
	var progress: ProgressionModel = ProgressionModel.new(_ids())
	progress.complete(1, 250)
	_write(path, JSON.stringify({"save_version": 0, "progress": progress.to_data()}))
	SaveManager.migrations[0] = func(data: Dictionary) -> Dictionary:
		data["progression"] = data["progress"]
		data.erase("progress")
		return data
	var manager: SaveManager = SaveManager.new(path)
	manager.load_profile()
	SaveManager.migrations.clear()
	var migrated: bool = manager.recovery == "" and manager.progression.best_score(1) == 250 and _read(path).save_version == 1.0
	_write(path, JSON.stringify({"save_version": 0, "progress": {}}))
	manager.load_profile()
	_check(migrated and manager.recovery.contains("cannot be converted") and _copies_of(path).size() == 1,
			"migrations by save_version: a registered one converts an old save; without one it is kept as a copy")


func _test_reset_progress() -> void:
	var path: String = _path("reset")
	var project: String = _project_fingerprint()
	var game: Game = await _create_game(path)
	game.save_manager.set_setting("music_volume", 0.25)
	_complete(game)
	# 0.3.5: Reset progress is in the Settings of the main menu.
	game.show_main_menu()
	var menu: MainMenu = game.main_menu
	menu.press("Settings")
	menu.press("Reset progress")
	var asking: bool = menu.is_asking_reset() and game.level_manager.progression.state_of(1) == P.COMPLETED
	menu.press("Cancel")
	var kept: bool = not menu.is_asking_reset() and game.level_manager.progression.state_of(1) == P.COMPLETED
	menu.press("Reset progress")
	menu.press("Reset")
	var progress: ProgressionModel = game.level_manager.progression
	var reset: bool = progress.state_of(1) == P.UNLOCKED and progress.state_of(2) == P.LOCKED and progress.best_score(1) == 0
	game.show_level_select()
	reset = reset and not game.level_select.is_enabled(2) and is_equal_approx(game.save_manager.settings.music_volume, 0.25)
	reset = reset and _read(path).progression.levels["1"].state == "UNLOCKED" and progress == game.save_manager.progression
	game.free()
	_check(asking and kept, "Reset progress asks first; Cancel changes nothing")
	_check(reset and _project_fingerprint() == project, "Reset forgets progress and best scores, keeps settings, writes only the save")


func _test_contents() -> void:
	var path: String = _path("round")
	var text: String = FileAccess.get_file_as_string(path)
	var data: Dictionary = JSON.parse_string(text)
	var keys: Array = data.keys()
	keys.sort()
	_check(keys == ["current_level", "highest_unlocked_level", "progression", "recommended_level", "save_version",
			"saved_at", "settings", "tutorial"] and not text.contains("Tile") and not text.contains("Node")
			and not text.contains("tile_id") and not text.contains("rows"),
			"the save holds data only: no nodes, no tile IDs, no board")


# ------------------------------------------------------------ helpers

func _path(name: String) -> String:
	var path: String = "%s/save_%d_%s.json" % [DIR, OS.get_process_id(), name]
	if path not in _files:
		_files.append(path)
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	return path


func _copies_of(path: String) -> Array[String]:
	var prefix: String = path.get_file().get_basename() + ".corrupt-"
	var result: Array[String] = []
	for file: String in DirAccess.get_files_at(DIR):
		if file.begins_with(prefix):
			result.append(file)
	return result


func _cleanup() -> void:
	for path: String in _files:
		for copy: String in _copies_of(path):
			DirAccess.remove_absolute(DIR + "/" + copy)
		DirAccess.remove_absolute(path)


func _any_left() -> bool:
	var mine: String = "save_%d_" % OS.get_process_id()
	return Array(DirAccess.get_files_at(DIR)).any(func(file: String) -> bool: return file.begins_with(mine))


func _fingerprint(path: String) -> String:
	if not FileAccess.file_exists(path):
		return "none"
	return "%d:%s" % [FileAccess.get_modified_time(path), FileAccess.get_md5(path)]


func _project_fingerprint() -> String:
	var parts: PackedStringArray = []
	for file: String in DirAccess.get_files_at("res://levels"):
		parts.append(file + FileAccess.get_md5("res://levels/" + file))
	return "".join(parts)


func _ids() -> Array[int]:
	var ids: Array[int] = []
	ids.assign(range(1, 11))
	return ids


func _read(path: String) -> Dictionary:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return data if data is Dictionary else {}


func _write(path: String, text: String) -> void:
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func _complete(game: Game) -> void:
	game.score_system.target_score = 1
	for i: int in 5:
		if game.state != S.READY:
			return
		var moves: Array[MoveSystem.Move] = MoveSystem.find_possible_moves(game.board, 1)
		game.input_controller.line_released.emit(moves[0].axis, moves[0].line, float(moves[0].offset))


func _create_game(path: String) -> Game:
	var game: Game = load("res://scenes/main.tscn").instantiate()
	game.cascade_diagnostics = false
	game.fixed_seed = 44
	game.save_path = path
	root.add_child(game)
	await process_frame
	await process_frame
	game.resolve_pause = 0.0
	game.board_view.snap_duration = 0.0
	game.board_view.rollback_duration = 0.0
	game.board_view.set_resolve_durations(0.0)
	return game


func _check(ok: bool, label: String) -> void:
	print("ok   " if ok else "FAIL ", label)
	if not ok:
		_failures += 1
