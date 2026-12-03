extends SceneTree
## Run: godot --headless --path . --script res://tests/test_level_schema.gd
##
## LevelConfig schema_version 2, the old format, the catalog, and that the game takes every
## parameter of a level from its config. Errors are read from LevelConfig.read(), which
## returns the text that parse() reports.

const S: Dictionary = GameStateMachine.State
const C: Dictionary = Tile.AppleColor
## The level_001.json of Prototype 0.1, as it was.
const OLD_LEVEL_1: String = '{"id": 1, "mode": "prototype", "width": 8, "height": 6, "colors": ["RED", "CYAN", "LIME", "GREEN", "BROWN", "BEIGE"], "supers_enabled": ["LIME"], "target_score": 1000}'
const GOOD: Dictionary = {
	"schema_version": 2, "level_id": 7, "name": "Test", "mode": "standard",
	"board": {"width": 8, "height": 6},
	"colors": ["RED", "CYAN", "LIME", "GREEN", "BROWN", "BEIGE", "BLUE"],
	"target_score": 2000, "random": {"seed": 0}, "supers_enabled": ["LIME", "RED"],
	"debuffs": {"freeze": {"initial": 2, "spawn_rate": 0.1}, "stone": {"initial": 3, "spawn_rate": 0.05},
			"worm": {"initial": 1, "spawn_rate": 0}},
	"tutorial": {"enabled": true, "text": "Stones do not match.", "introduces": ["STONE"]},
}

var _failures: int = 0


func _initialize() -> void:
	_run()


func _run() -> void:
	_test_old_level_1()
	_test_all_level_files()
	_test_good()
	_test_required()
	_test_sizes()
	_test_colors()
	_test_target()
	_test_debuffs()
	_test_other_errors()
	_test_production()
	_test_catalog()
	_test_no_level_branches()
	await _test_old_level_1_plays()
	await _test_levels_drive_the_game()
	await _test_new_fields_in_game()
	await _test_bad_config_in_game()
	await _test_production_game()
	print("RESULT: ", "PASS" if _failures == 0 else "FAIL (%d)" % _failures)
	quit(0 if _failures == 0 else 1)


# ------------------------------------------------------------ the config

func _test_old_level_1() -> void:
	var old: LevelConfig = LevelConfig.parse(OLD_LEVEL_1, "0.1")
	var now: LevelConfig = LevelConfig.load_from_file("res://levels/level_001.json")
	var same: bool = old != null and now != null
	# 0.3.8: the target was tuned; 0.3.6: no SUPER. The rest is as in 0.1.
	for field: String in ["id", "mode", "width", "height", "colors",
			"start_frozen", "frozen_blue_chance", "start_stones", "start_worms", "stone_spawn_rate",
			"random_seed", "endless", "test_board"]:
		same = same and old.get(field) == now.get(field)
	# 0.3.6: Level 1 has no SUPER any more (owner's decision); all else is as in 0.1.
	_check(same and old.schema_version == 1 and now.schema_version == 2 and old.supers_enabled.size() == 1 and now.supers_enabled.is_empty()
			and old.target_score == 1000 and now.target_score == 1800,
			"the Level 1 file of 0.1 loads as it is, and gives the same level as level_001.json in schema 2")


func _test_all_level_files() -> void:
	var loaded: Array = []
	for file: String in DirAccess.get_files_at("res://levels"):
		if not file.begins_with("level_") or not file.ends_with(".json"):
			continue
		var level: LevelConfig = LevelConfig.load_from_file("res://levels/" + file)
		if level != null and level.schema_version == 2:
			loaded.append(file)
	_check(loaded.size() == 19, "all 19 level files are schema 2 and load: %s" % [loaded])


func _test_good() -> void:
	var level: LevelConfig = _level(GOOD)
	_check(level.id == 7 and level.width == 8 and level.height == 6 and level.colors.size() == 7
			and level.target_score == 2000 and level.supers_enabled == ([C.LIME, C.RED] as Array[Tile.AppleColor])
			and level.start_frozen == 2 and is_equal_approx(level.frozen_blue_chance, 0.1) and level.start_stones == 3
			and is_equal_approx(level.stone_spawn_rate, 0.05) and level.start_worms == 1 and level.random_seed == 0
			and level.tutorial.introduces == ["STONE"] and not level.is_dev_only() and not level.endless,
			"every field of schema 2 is read")
	var smallest: Dictionary = {"schema_version": 2, "level_id": 1, "mode": "prototype", "board": {"width": 3, "height": 3},
			"colors": ["RED", "CYAN", "LIME"], "target_score": 1, "supers_enabled": []}
	_check(_error(smallest) == "" and _level(smallest).name == "Level 1", "optional fields may be left out")


func _test_required() -> void:
	var missing: Array = []
	for key: String in LevelConfig.V2_REQUIRED:
		var data: Dictionary = GOOD.duplicate(true)
		data.erase(key)
		var error: String = _error(data)
		if key == "schema_version":
			# Without it the file is the old format, which has its own required fields.
			missing.append(error.contains("\"id\""))
		else:
			missing.append(error == "\"%s\" is missing" % key)
	var board: Dictionary = GOOD.duplicate(true)
	board["board"].erase("height")
	_check(not missing.has(false) and _error(board) == "\"board.height\" is missing",
			"every missing required field is named: %s" % [missing])


func _test_sizes() -> void:
	var cases: Array = [[2, 6], [13, 6], [8, 0], [8.5, 6], ["8", 6], [8, -6]]
	var named: int = 0
	for size: Array in cases:
		var data: Dictionary = GOOD.duplicate(true)
		data["board"] = {"width": size[0], "height": size[1]}
		if _error(data).contains("must be a whole number from 3 to 12"):
			named += 1
	var not_object: Dictionary = GOOD.duplicate(true)
	not_object["board"] = [8, 6]
	_check(named == cases.size() and _error(not_object).begins_with("\"board\" must be an object"),
			"wrong sizes: 2, 13, 0, 8.5, \"8\", -6 and a list instead of an object")


func _test_colors() -> void:
	var data: Dictionary = GOOD.duplicate(true)
	data["colors"] = ["RED", "PINK", "LIME"]
	var unknown: String = _error(data)
	data["colors"] = ["RED", "RED", "LIME", "GREEN"]
	var twice: String = _error(data)
	data["colors"] = ["RED", "LIME"]
	var few: String = _error(data)
	data = GOOD.duplicate(true)
	data["supers_enabled"] = ["GOLD"]
	var outside: String = _error(data)
	data["supers_enabled"] = ["STONE"]
	var not_color: String = _error(data)
	_check(unknown.begins_with("unknown color in \"colors\": PINK") and twice == "\"colors\" has RED twice"
			and few == "\"colors\" must have at least 3 colors"
			and outside == "SUPER GOLD is enabled, but GOLD is not in \"colors\""
			and not_color.begins_with("unknown color in \"supers_enabled\": STONE"),
			"unknown color, a color twice, too few colors, a SUPER of a color not in the level")


func _test_target() -> void:
	var named: int = 0
	for target: Variant in [0, -5, 1.5, "1000", 20000000, null]:
		var data: Dictionary = GOOD.duplicate(true)
		data["target_score"] = target
		if _error(data).begins_with("\"target_score\" must be a whole number from 1 to 10000000"):
			named += 1
	_check(named == 6, "target score 0, -5, 1.5, \"1000\", 20 million and null are refused")


func _test_debuffs() -> void:
	var cases: Array = [
		[["stone", "spawn_rate"], -0.1, "\"debuffs.stone.spawn_rate\" must be a number from 0 to 1"],
		[["freeze", "spawn_rate"], 1.5, "\"debuffs.freeze.spawn_rate\" must be a number from 0 to 1"],
		[["stone", "spawn_rate"], "often", "\"debuffs.stone.spawn_rate\" must be a number from 0 to 1"],
		[["worm", "spawn_rate"], 0.2, "\"debuffs.worm.spawn_rate\" is not supported yet and must be 0"],
		[["stone", "initial"], 13, "\"debuffs.stone.initial\" must be a whole number from 0 to 12, not 13"],
		[["stone", "initial"], 2.5, "\"debuffs.stone.initial\" must be a whole number from 0 to 12, not 2.5"],
		[["worm", "initial"], 7, "\"debuffs.worm.initial\" must be a whole number from 0 to 6, not 7"],
		[["freeze", "initial"], -1, "\"debuffs.freeze.initial\" must be a whole number from 0 to 12, not -1"],
		[["stone", "amount"], 1, "unknown field \"debuffs.stone.amount\""],
	]
	var wrong: Array = []
	for case: Array in cases:
		var data: Dictionary = GOOD.duplicate(true)
		data["debuffs"][case[0][0]][case[0][1]] = case[1]
		var error: String = _error(data)
		if not (error == case[2] or (case[2].ends_with("\"") and error.begins_with(case[2] + ";"))):
			wrong.append([case[0], error])
	var no_blue: Dictionary = GOOD.duplicate(true)
	no_blue["colors"] = ["RED", "CYAN", "LIME", "GREEN"]
	no_blue["supers_enabled"] = ["LIME"]
	_check(wrong.is_empty() and _error(no_blue) == "only BLUE apples can be frozen, and BLUE is not in \"colors\"",
			"spawn rates below 0, above 1, not numbers; worm spawning; too many debuffs; ice without BLUE %s" % [wrong])


func _test_other_errors() -> void:
	var cases: Array = [
		["schema_version", 3, "\"schema_version\" 3 is not supported, only 2"],
		["schema_version", "2", "\"schema_version\" must be a whole number, not \"2\""],
		["mode", "hard", "\"mode\" must be one of"],
		["suppers_enabled", ["LIME"], "unknown field \"suppers_enabled\""],
		["random", {"seed": -1}, "\"random.seed\" must be a whole number from 0"],
		["random", {"seed": 3, "salt": 1}, "unknown field \"random.salt\""],
		["tutorial", {"introduces": ["DRAGON"]}, "\"tutorial.introduces\" must be a list of"],
		["name", "", "\"name\" must be a text that is not empty"],
		["level_id", 0, "\"level_id\" must be a whole number from 1"],
		["dev", {"endless": true}, "\"dev\" is only for levels with \"mode\": \"dev\""],
	]
	var wrong: Array = []
	for case: Array in cases:
		var data: Dictionary = GOOD.duplicate(true)
		data[case[0]] = case[1]
		if not _error(data).begins_with(case[2]):
			wrong.append([case[0], _error(data)])
	var dev: Dictionary = GOOD.duplicate(true)
	dev["mode"] = "dev"
	dev["dev"] = {"endless": "yes"}
	var endless: String = _error(dev)
	dev["dev"] = {"test_board": {"rows": ["R C L", "C L R", "L R C"]}}
	var small: String = _error(dev)
	_check(wrong.is_empty() and endless == "\"dev.endless\" must be true or false"
			and small == "\"dev.test_board\" is not 8x6", "versions, modes, typos, seeds, tutorial, dev fields %s" % [wrong])


## A production build refuses dev-only levels; a dev build loads them.
func _test_production() -> void:
	var dev_level: String = FileAccess.get_file_as_string("res://levels/level_dev_mechanics.json")
	BuildMode.force(false)
	var refused: bool = LevelConfig.parse(dev_level, "dev") == null
	var normal: bool = LevelConfig.load_from_file("res://levels/level_001.json") != null
	var old_dev: bool = LevelConfig.parse('{"id": 9, "mode": "dev", "width": 8, "height": 6, "colors": ["RED", "CYAN", "LIME"], "supers_enabled": [], "target_score": 1, "endless": true}', "old") == null
	BuildMode.force(true)
	var allowed: bool = LevelConfig.parse(dev_level, "dev") != null
	BuildMode.force(null)
	_check(refused and old_dev and normal and allowed and BuildMode.is_dev() == OS.is_debug_build(),
			"production: dev-only levels (both formats) are refused, normal ones load; dev: all load")


func _test_catalog() -> void:
	var levels: Array[String] = LevelCatalog.levels()
	var dev: Array[Array] = LevelCatalog.dev_levels()
	var loadable: bool = LevelCatalog.check() == "" and levels.size() == 10 and levels[0] == "res://levels/level_001.json"
	for entry: Array in dev:
		loadable = loadable and LevelConfig.load_from_file(entry[1]) != null
	var problems: Array = []
	var one: String = '{"level_id": 1, "path": "res://levels/level_001.json"}'
	for text: String in ['{"schema_version": 1, "levels": []}', '{"levels": [%s]}' % one,
			'{"schema_version": 1, "levels": [{"level_id": 1, "path": "C:/level.json"}]}', '[1]',
			'{"schema_version": 1, "levels": [{"path": "res://levels/level_001.json"}]}',
			'{"schema_version": 1, "levels": [%s, %s]}' % [one, one],
			'{"schema_version": 1, "levels": [%s], "dev_levels": [{"path": "x"}]}' % one]:
		var file: FileAccess = FileAccess.open("user://catalog_test.json", FileAccess.WRITE)
		file.store_string(text)
		file.close()
		problems.append(LevelCatalog.check("user://catalog_test.json"))
	DirAccess.remove_absolute("user://catalog_test.json")
	_check(loadable and dev.size() == 6 and DevPanel.LEVELS == dev, "the catalog lists levels 1-10 and the 6 DEV levels, all loadable")
	_check(not problems.has("") and LevelCatalog.check("user://none.json") == "no file", "wrong catalogs are refused: %s" % [problems])


## No branch of the game code is about one particular level, and no level file is named.
func _test_no_level_branches() -> void:
	var found: Array = []
	# A branch for one level compares with a number or a name; looking a level up by its
	# level_id is not one.
	var regex: RegEx = RegEx.create_from_string("level\\.(id|name|mode)\\s*[!=]=\\s*[\"0-9]|level_id\\s*[!=]=\\s*[0-9]|res://levels/level_")
	for folder: String in ["board", "board/effects", "game", "input", "ui", "dev"]:
		for file: String in DirAccess.get_files_at("res://scripts/" + folder):
			if file.ends_with(".gd") and regex.search(FileAccess.get_file_as_string("res://scripts/%s/%s" % [folder, file])) != null:
				found.append(file)
	_check(found.is_empty(), "no level-specific branch and no level file in the code %s" % [found])


# ------------------------------------------------------------ the game

func _test_old_level_1_plays() -> void:
	var game: Game = await _create_game(LevelConfig.parse(OLD_LEVEL_1, "0.1"))
	var normal: bool = game.board.get_width() == 8 and game.board.get_height() == 6 and game.score_system.target_score == 1000
	game.score_system.target_score = 40
	var completed: bool = false
	for i: int in 20:
		if game.state != S.READY:
			break
		var moves: Array[MoveSystem.Move] = MoveSystem.find_possible_moves(game.board, 1)
		game.input_controller.line_released.emit(moves[0].axis, moves[0].line, float(moves[0].offset))
	completed = game.state == S.LEVEL_COMPLETE
	_check(normal and completed, "the old Level 1 plays to LEVEL COMPLETE")
	game.free()


## Size, colors, SUPER and target of every level come from its config.
func _test_levels_drive_the_game() -> void:
	var game: Game = await _create_game(null)
	var wrong: Array = []
	for entry: Array in LevelCatalog.dev_levels():
		var level: LevelConfig = LevelConfig.load_from_file(entry[1])
		game.load_level(level)
		var colors: Dictionary = {}
		for row: int in game.board.get_height():
			for col: int in game.board.get_width():
				colors[game.board.get_tile(col, row).color] = true
		var ok: bool = game.board.get_width() == level.width and game.board.get_height() == level.height
		ok = ok and game._resolver.super_system.enabled_colors == level.supers_enabled
		ok = ok and game.score_system.target_score == level.target_score
		ok = ok and colors.keys().all(func(color: int) -> bool: return color in level.colors)
		if not ok:
			wrong.append(entry[0])
	_check(wrong.is_empty(), "every level sets the board size, colors, SUPER and target of the game %s" % [wrong])
	game.free()


func _test_new_fields_in_game() -> void:
	var data: Dictionary = GOOD.duplicate(true)
	data["random"] = {"seed": 4242}
	var game: Game = await _create_game(_level(data))
	var text: String = game.board.to_debug_string()
	var stones: int = text.count("#")
	var frozen: int = text.count("~")
	var worms: int = game.board.get_worms().size()
	game.restart()
	var same: bool = game.board.to_debug_string() == text
	_check(stones == 3 and frozen == 2 and worms == 1 and MatchFinder.find_matches(game.board).is_empty()
			and MoveSystem.has_possible_move(game.board), "the start has the level's 3 stones, 2 ice and 1 worm, and a move")
	_check(same, "a level with a seed starts the same way every time")
	data["random"] = {"seed": 0}
	data["debuffs"]["stone"]["spawn_rate"] = 1.0
	game.load_level(_level(data))
	var first: String = game.board.to_debug_string()
	var moves: Array[MoveSystem.Move] = MoveSystem.find_possible_moves(game.board, 1)
	game.input_controller.line_released.emit(moves[0].axis, moves[0].line, float(moves[0].offset))
	var new_stones: int = game.board.to_debug_string().count("#")
	game.restart()
	_check(new_stones > 3 and game.board.to_debug_string() != first,
			"a stone spawn rate of 1 makes every new tile a stone; without a seed every start is new")
	game.free()


func _test_bad_config_in_game() -> void:
	var game: Game = load("res://scenes/main.tscn").instantiate()
	game.level_path = "res://levels/missing.json"
	root.add_child(game)
	await process_frame
	_check(game.state == S.LEVEL_CONFIG_ERROR and game.hud._message.visible
			and game.hud._message_label.text.begins_with("LEVEL CONFIG ERROR"), "a missing level file: LEVEL CONFIG ERROR on the screen")
	game.free()
	game = load("res://scenes/main.tscn").instantiate()
	game.level = _level(GOOD)
	game._generator.max_attempts = 0
	root.add_child(game)
	await process_frame
	_check(game.state == S.LEVEL_CONFIG_ERROR and game.board == null,
			"a level whose board cannot be made: LEVEL CONFIG ERROR, not LOADING for ever")
	game.free()
	game = await _create_game(null)
	var text: String = game.board.to_debug_string()
	game._generator.max_attempts = 0
	var refused: bool = not game.load_level(_level(GOOD))
	game._generator.max_attempts = BoardGenerator.DEFAULT_MAX_ATTEMPTS
	_check(refused and game.state == S.READY and game.board.to_debug_string() == text and game.level.id == 1,
			"loading such a level from the DEV panel keeps the level in play")
	game.free()


func _test_production_game() -> void:
	BuildMode.force(false)
	var game: Game = await _create_game(null)
	# Restart, Regenerate, Levels, the state and the tutorial box; no DEV button.
	var production: bool = game.dev_panel == null and game.restart_button.get_parent().get_child_count() == 5
	game.free()
	BuildMode.force(true)
	game = await _create_game(null)
	var dev: bool = game.dev_panel != null
	game.free()
	BuildMode.force(null)
	_check(production and dev, "the DEV panel exists only in a dev build")


# ------------------------------------------------------------ helpers

func _error(data: Dictionary) -> String:
	return LevelConfig.new().read(JSON.parse_string(JSON.stringify(data)))


func _level(data: Dictionary) -> LevelConfig:
	var level: LevelConfig = LevelConfig.parse(JSON.stringify(data), "test")
	assert(level != null)
	return level


func _create_game(level: LevelConfig) -> Game:
	var game: Game = load("res://scenes/main.tscn").instantiate()
	game.cascade_diagnostics = false
	game.fixed_seed = 31
	game.level = level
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
