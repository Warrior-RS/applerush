extends SceneTree
## Run: godot --headless --path . --script res://tests/test_level_manager.gd
##
## Levels 1-10 through LevelManager: load, restart, complete, next, the list of levels,
## refused transitions, and that nothing of a level outlives it.

const S: Dictionary = GameStateMachine.State
const NO_LEVEL: int = LevelCatalog.NO_LEVEL

var _failures: int = 0


func _initialize() -> void:
	_run()


func _run() -> void:
	_test_catalog()
	await _test_load_every_level()
	await _test_restart_every_level()
	await _test_chain()
	await _test_last_level()
	await _test_bad_levels()
	await _test_level_select()
	await _test_restart_during_resolve()
	await _test_restart_after_complete()
	await _test_seeds()
	await _test_twenty_transitions()
	print("RESULT: ", "PASS" if _failures == 0 else "FAIL (%d)" % _failures)
	quit(0 if _failures == 0 else 1)


func _test_catalog() -> void:
	var ids: Array = LevelCatalog.entries().map(func(entry: Dictionary) -> int: return entry.level_id)
	var files: bool = true
	for entry: Dictionary in LevelCatalog.entries():
		var level: LevelConfig = LevelConfig.load_from_file(entry.path)
		files = files and level != null and level.id == entry.level_id and not level.is_dev_only()
	_check(ids == range(1, 11) and files and LevelCatalog.next_after(10) == NO_LEVEL and LevelCatalog.next_after(3) == 4,
			"the catalog: levels 1-10, each file valid with its own level_id; nothing after 10")


func _test_load_every_level() -> void:
	var game: Game = await _create_game()
	var wrong: Array = []
	for id: int in range(1, 11):
		var level: LevelConfig = LevelConfig.load_from_file(LevelCatalog.path_of(id))
		var ok: bool = game.level_manager.load_level(id) and game.state == S.READY
		var text: String = game.board.to_debug_string()
		ok = ok and game.level_manager.current_level_id() == id and game.level.id == id
		ok = ok and game.board.get_width() == level.width and game.board.get_height() == level.height
		ok = ok and text.count("#") == level.start_stones and text.count("~") == level.start_frozen
		ok = ok and game.board.get_worms().size() == level.start_worms
		ok = ok and game._resolver.super_system.enabled_colors == level.supers_enabled
		ok = ok and game.score_system.score == 0 and game.score_system.target_score == level.target_score
		ok = ok and MatchFinder.find_matches(game.board).is_empty() and MoveSystem.has_possible_move(game.board)
		ok = ok and game.hud._level_label.text == level.name
		if not ok:
			wrong.append(id)
	_check(wrong.is_empty(), "every level 1-10 loads with its size, debuffs, SUPER, target and name %s" % [wrong])
	game.free()


func _test_restart_every_level() -> void:
	var game: Game = await _create_game()
	var wrong: Array = []
	for id: int in range(1, 11):
		game.level_manager.load_level(id)
		_play_one_move(game)
		var scored: bool = game.score_system.score > 0
		var seed_before: int = game.attempt_seed
		var started: Array = []
		game.level_manager.level_started.connect(func(level_id: int) -> void: started.append(level_id), CONNECT_ONE_SHOT)
		var ok: bool = game.level_manager.restart_current_level()
		ok = ok and scored and game.state == S.READY and game.level.id == id and game.score_system.score == 0
		# 0.3.6: Levels 2-4 have a fixed seed for their lesson: the same start every time.
		var seeded: int = game.level.random_seed
		ok = ok and (game.attempt_seed != seed_before if seeded == 0 else game.attempt_seed == seeded) and started == [id]
		ok = ok and MatchFinder.find_matches(game.board).is_empty() and _view_is_board(game)
		if not ok:
			wrong.append(id)
	_check(wrong.is_empty(), "Restart on every level: the same level, a new attempt, no score %s" % [wrong])
	game.free()


## Through LEVEL COMPLETE and its Next level button, 1 to 10, twice.
func _test_chain() -> void:
	var game: Game = await _create_game()
	var rounds: Array = []
	for round: int in 2:
		game.level_manager.load_level(1)
		var visited: Array = [1]
		for step: int in 9:
			_complete(game)
			if game.state != S.LEVEL_COMPLETE or game.hud.get_action_texts() != (["Next level", "Restart", "Levels"] as Array[String]):
				break
			game.hud.press_action("Next level")
			visited.append(game.level_manager.current_level_id())
		rounds.append(visited)
	_check(rounds == [range(1, 11), range(1, 11)] and game.level_manager.completed.size() == 9,
			"1 to 10 through LEVEL COMPLETE and Next level, twice: %s" % [rounds])
	game.free()


func _test_last_level() -> void:
	var game: Game = await _create_game()
	game.level_manager.load_level(10)
	_complete(game)
	var text: String = game.board.to_debug_string()
	var actions: Array[String] = game.hud.get_action_texts()
	var next: bool = game.level_manager.load_next_level()
	_check(game.state == S.LEVEL_COMPLETE and actions == (["Restart", "Levels"] as Array[String]) and not next
			and game.level_manager.last_error == "level 10 is the last one" and game.level.id == 10
			and game.board.to_debug_string() == text and game.level_manager.completed.has(10),
			"after level 10 there is no Next level, and load_next_level() looks for no level 11")
	game.free()


func _test_bad_levels() -> void:
	_write("user://bad_level.json", "{ this is not JSON")
	var wrong_id: String = FileAccess.get_file_as_string("res://levels/level_002.json")
	_write("user://wrong_id.json", wrong_id)
	var small: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://levels/level_003.json"))
	small["level_id"] = 6
	_write("user://unbuildable.json", JSON.stringify(small))
	_write("user://catalog.json", JSON.stringify({"schema_version": 1, "levels": [
		{"level_id": 1, "path": "res://levels/level_001.json"},
		{"level_id": 2, "path": "user://bad_level.json"},
		{"level_id": 3, "path": "user://missing.json"},
		{"level_id": 4, "path": "user://wrong_id.json"},
		{"level_id": 6, "path": "user://unbuildable.json"},
	]}))
	var game: Game = await _create_game()
	game.level_manager.catalog_path = "user://catalog.json"
	game.level_manager.load_level(1)
	_play_one_move(game)
	var text: String = game.board.to_debug_string()
	var score: int = game.score_system.score
	var errors: Array = []
	for id: int in [2, 3, 4, 5, 11, 0, -1]:
		var loaded: bool = game.level_manager.load_level(id)
		errors.append([loaded, game.level_manager.last_error])
	game._generator.max_attempts = 0
	errors.append([game.level_manager.load_level(6), game.level_manager.last_error])
	game._generator.max_attempts = BoardGenerator.DEFAULT_MAX_ATTEMPTS
	var untouched: bool = game.level.id == 1 and game.board.to_debug_string() == text and game.score_system.score == score
	untouched = untouched and game.state in [S.READY, S.NO_MOVES]
	var expected: Array = [
		"level 2 is wrong, see the error above: user://bad_level.json",
		"the file of level 3 is missing: user://missing.json",
		"user://wrong_id.json has level_id 2, the catalog says 4",
		"there is no level 5 in the catalog", "there is no level 11 in the catalog",
		"there is no level 0 in the catalog", "there is no level -1 in the catalog",
		"no board can be made for level 6"]
	_check(untouched and errors.all(func(e: Array) -> bool: return not e[0]) and errors.map(func(e: Array) -> String: return e[1]) == expected,
			"broken, missing, mismatched, unknown and unbuildable levels are refused; level 1 stays as it was")
	game.level_manager.catalog_path = LevelCatalog.PATH
	game.free()
	for file: String in ["bad_level", "wrong_id", "unbuildable", "catalog"]:
		DirAccess.remove_absolute("user://%s.json" % file)


func _test_level_select() -> void:
	var game: Game = await _create_game()
	game.level_manager.load_level(2)
	_complete(game)
	game.hud.press_action("Levels")
	var board_text: String = game.board.to_debug_string()
	var listed: Array[int] = game.level_select.get_level_ids()
	var empty: bool = not board_text.contains("R") and game.board.get_worms().is_empty() and game.board_view._tile_views.is_empty()
	_press(game, Vector2i(0, 0))
	_move(game, Vector2i(0, 0), Vector2(1.2, 0))
	var still: bool = game.state == S.LEVEL_SELECT and not game.input_controller.is_dragging()
	game.input_controller.cancel()
	_check(game.state == S.LEVEL_SELECT and game.level_select.visible and listed == ([1, 2, 3, 4, 5, 6, 7, 8, 9, 10] as Array[int])
			and empty and still and game.level_manager.current_level_id() == NO_LEVEL
			and game.level_select._buttons[2].text.contains("✓") and not game.level_select._buttons[3].text.contains("✓"),
			"Levels: the list over everything, level 2 marked done, no board and no input under it")
	game.level_select.choose(7)
	_check(game.state == S.READY and game.level.id == 7 and not game.level_select.visible and _view_is_board(game),
			"choosing level 7 in the list starts it")
	game.free()


## With animations on, at every phase of a move: Restart, Next level or Levels.
func _test_restart_during_resolve() -> void:
	var results: Array = []
	for action: String in ["restart", "next", "levels"]:
		for phase: int in [S.MATCH_REMOVAL, S.GRAVITY, S.SPAWN]:
			var game: Game = await _create_game(true)
			game.level_manager.load_level(4)
			var fired: Array = [false]
			var manager: LevelManager = game.level_manager
			var listener: Callable = func(state: int) -> void:
				if state != phase or fired[0]:
					return
				fired[0] = true
				if action == "restart":
					manager.restart_current_level()
				elif action == "next":
					manager.load_next_level()
				else:
					manager.return_to_level_select()
			game.state_changed.connect(listener)
			_play_one_move(game)
			# Animations run on real time; headless frames are almost instant.
			var started: int = Time.get_ticks_msec()
			while (not fired[0] or game.is_resolving()) and Time.get_ticks_msec() - started < 5000:
				await process_frame
			await create_timer(0.3).timeout
			game.state_changed.disconnect(listener)
			var expected_state: int = S.LEVEL_SELECT if action == "levels" else S.READY
			var expected_level: int = 5 if action == "next" else 4
			var ok: bool = fired[0] and game.state == expected_state and game.level.id == expected_level
			ok = ok and game.score_system.score == 0 and not game._resolver.super_system.has_pending()
			ok = ok and _running_tweens() == 0 and _view_is_board(game)
			results.append(ok)
			game.free()
	_check(not results.has(false), "Restart, Next level and Levels in MATCH_REMOVAL, GRAVITY and SPAWN: clean %s" % [results])


func _test_restart_after_complete() -> void:
	var game: Game = await _create_game()
	game.level_manager.load_level(5)
	_complete(game)
	var done: bool = game.state == S.LEVEL_COMPLETE and game.level_manager.completed.has(5)
	game.restart_button.pressed.emit()
	_check(done and game.state == S.READY and game.level.id == 5 and game.score_system.score == 0
			and not game.hud._message.visible and game.hud.get_action_texts().is_empty(),
			"Restart after LEVEL COMPLETE: the same level again, no message, no buttons")
	game.free()


func _test_seeds() -> void:
	var a: Game = await _create_game(false, 777)
	var b: Game = await _create_game(false, 777)
	var same: bool = true
	for id: int in [3, 6, 9]:
		a.level_manager.load_level(id)
		b.level_manager.load_level(id)
		a.level_manager.restart_current_level()
		b.level_manager.restart_current_level()
		same = same and a.attempt_seed == b.attempt_seed and a.board.to_debug_string() == b.board.to_debug_string()
	_check(same, "the same session seed: the same attempts, level after level and Restart after Restart")
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://levels/level_009.json"))
	data["random"] = {"seed": a.attempt_seed}
	var replay: LevelConfig = LevelConfig.parse(JSON.stringify(data), "replay")
	var text: String = a.board.to_debug_string()
	a.load_level(replay)
	var replayed: bool = a.board.to_debug_string() == text
	a.restart()
	_check(replayed and a.board.to_debug_string() == text, "the attempt seed put into random.seed replays the attempt, every Restart")
	a.free()
	b.free()


## 20 changes of level of every kind, with moves between them; nothing of an old level is
## left: no tiles, worms, views, tweens, queued SUPER, history, or extra connections.
func _test_twenty_transitions() -> void:
	var game: Game = await _create_game()
	game.level_manager.load_level(1)
	# The game connects to the SUPER system at its first resolve, once for good: the
	# picture is taken after that, so that any growth from level to level shows.
	_play_one_move(game)
	var connections: Dictionary = _connections(game)
	var orphans: int = Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20
	var wrong: Array = []
	var kinds: Array = []
	for i: int in 20:
		var kind: int = i % 5
		match kind:
			0:
				game.level_manager.load_level(rng.randi_range(1, 10))
			1:
				if not game.level_manager.load_next_level():
					game.level_manager.load_level(1)
			2:
				game.level_manager.restart_current_level()
			3:
				game.level_manager.return_to_level_select()
				game.level_select.choose(rng.randi_range(1, 10))
			4:
				_complete(game)
				if game.hud.get_action_texts().has("Next level"):
					game.hud.press_action("Next level")
				else:
					game.hud.press_action("Levels")
					game.level_select.choose(1)
		kinds.append(game.level_manager.current_level_id())
		await process_frame
		var problems: Array = []
		if game.state != S.READY:
			problems.append(S.find_key(game.state))
		if not _view_is_board(game):
			problems.append("view")
		if game.board.get_worms().size() != game.level.start_worms:
			problems.append("worms")
		if game._resolver.super_system.has_pending() or not game._resolver.score_step.count_tiles() == 0:
			problems.append("resolver")
		# A new level starts a new history; Restart is a new attempt at the same level.
		if kind != 2 and game.state_machine.history.size() > 3:
			problems.append("history %d" % game.state_machine.history.size())
		if _connections(game) != connections:
			problems.append("connections")
		if _running_tweens() != 0:
			problems.append("tweens")
		if not problems.is_empty():
			wrong.append([i, problems])
		_play_one_move(game)
	await process_frame
	var left: int = Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT) - orphans
	_check(wrong.is_empty() and left <= 0, "20 changes of level: nothing of an old level is left %s, orphans %d, levels %s" % [wrong, left, kinds])
	game.free()


# ------------------------------------------------------------ helpers

func _connections(game: Game) -> Dictionary:
	var result: Dictionary = {}
	var sources: Dictionary = {"game": game, "machine": game.state_machine, "input": game.input_controller,
			"view": game.board_view, "supers": game._resolver.super_system, "manager": game.level_manager,
			"select": game.level_select}
	for name: String in sources:
		for item: Dictionary in sources[name].get_signal_list():
			result["%s.%s" % [name, item.name]] = sources[name].get_signal_connection_list(item.name).size()
	return result


## Every tile of the board has its view in its cell, and there are no other views.
func _view_is_board(game: Game) -> bool:
	var tiles: int = 0
	for row: int in game.board.get_height():
		for col: int in game.board.get_width():
			var tile: Tile = game.board.get_tile(col, row)
			if tile == null:
				continue
			tiles += 1
			var view: TileView = game.board_view.get_tile_view(Vector2i(col, row))
			if view == null or view.tile_id != tile.id:
				return false
	return game.board_view._tile_views.size() == tiles


func _complete(game: Game) -> void:
	game.score_system.target_score = 1
	for i: int in 5:
		if game.state != S.READY:
			return
		_play_one_move(game)


func _play_one_move(game: Game) -> void:
	if game.state != S.READY:
		return
	var moves: Array[MoveSystem.Move] = MoveSystem.find_possible_moves(game.board, 1)
	if not moves.is_empty():
		game.input_controller.line_released.emit(moves[0].axis, moves[0].line, float(moves[0].offset))


func _running_tweens() -> int:
	var count: int = 0
	for tween: Tween in get_processed_tweens():
		if tween.is_valid() and tween.is_running():
			count += 1
	return count


func _write(path: String, text: String) -> void:
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func _create_game(animated: bool = false, seed_value: int = 99) -> Game:
	var game: Game = load("res://scenes/main.tscn").instantiate()
	game.cascade_diagnostics = false
	game.fixed_seed = seed_value
	root.add_child(game)
	await process_frame
	await process_frame
	# 0.3.3: levels open one by one now. These tests are about moving between any levels,
	# so they use the DEV bypass (debug only); the locks are tested in test_progression.gd.
	game.level_manager.dev_bypass = true
	if not animated:
		game.resolve_pause = 0.0
		game.board_view.snap_duration = 0.0
		game.board_view.rollback_duration = 0.0
		game.board_view.set_resolve_durations(0.0)
	return game


func _press(game: Game, cell: Vector2i) -> void:
	var event: InputEventMouseButton = InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = game.board_view.cell_to_screen(cell)
	event.pressed = true
	root.push_input(event, true)


func _move(game: Game, cell: Vector2i, cells: Vector2) -> void:
	var event: InputEventMouseMotion = InputEventMouseMotion.new()
	event.button_mask = MOUSE_BUTTON_MASK_LEFT
	event.position = game.board_view.cell_to_screen(cell) + cells * game.board_view.get_cell_size()
	root.push_input(event, true)


func _check(ok: bool, label: String) -> void:
	print("ok   " if ok else "FAIL ", label)
	if not ok:
		_failures += 1
