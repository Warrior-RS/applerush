extends SceneTree
## Run: godot --headless --path . --script res://tests/test_playtest_stats.gd
##
## The local playtest statistics: one run counted right, restarts and abandoned runs apart,
## no effect on the progress or the save, the summary of levels 1-10, debug builds only.

const S: Dictionary = GameStateMachine.State
const CascadeBoard: GDScript = preload("res://tests/cascade_test_board.gd")
const DIR: String = "user://tests"
const KEYS: Array = ["cascades", "level_id", "max_cascade", "moves", "outcome", "rollbacks", "score", "seconds",
		"supers_activated", "supers_created", "target"]

var _failures: int = 0


func _initialize() -> void:
	_run()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	await _test_one_run()
	await _test_restart_and_abandoned()
	await _test_no_moves()
	await _test_progress_untouched()
	await _test_summary_and_file()
	await _test_targets_from_config()
	await _test_debug_only()
	DirAccess.remove_absolute("%s/stats_%d_default.json" % [DIR, OS.get_process_id()])
	var left: Array = Array(DirAccess.get_files_at(DIR)).filter(func(f: String) -> bool: return f.contains("_%d" % OS.get_process_id()))
	_check(left.is_empty(), "no test file is left behind %s" % [left])
	print("RESULT: ", "PASS" if _failures == 0 else "FAIL (%d)" % _failures)
	quit(0 if _failures == 0 else 1)


## Level 3 to its target; everything the run says is counted again here, independently.
func _test_one_run() -> void:
	var game: Game = await _create_game(3)
	var stats: PlaytestStats = game.playtest_stats
	var seen: Dictionary = {"moves": 0, "rollbacks": 0, "created": 0, "activated": 0, "steps": 0, "max": 0}
	var last_step: Array = [0]
	game._resolver.super_system.super_created.connect(func(_t: Tile, _c: Vector2i) -> void: seen.created += 1)
	game._resolver.super_system.super_activated.connect(func(_t: Tile, _c: Vector2i) -> void: seen.activated += 1)
	game.state_changed.connect(func(state: int) -> void:
		if state == S.VALIDATING:
			last_step[0] = 0
		elif state == S.MATCH_REMOVAL and game._resolver.cascade_step > last_step[0]:
			last_step[0] = game._resolver.cascade_step
			seen.steps += 1
			seen.max = maxi(seen.max, last_step[0]))
	_wrong_move(game)
	seen.rollbacks += 1
	while game.state == S.READY:
		_play_any(game)
		seen.moves += 1
	var run: Dictionary = stats.runs[-1]
	var keys: Array = run.keys()
	keys.sort()
	_check(game.state == S.LEVEL_COMPLETE and stats.runs.size() == 1 and run.outcome == "complete" and run.level_id == 3,
			"a won run is recorded once, as complete, for its level")
	_check(run.moves == seen.moves and run.rollbacks == seen.rollbacks and run.score == game.score_system.score
			and run.target == 3400 and run.supers_created == seen.created and run.supers_activated == seen.activated
			and run.cascades == seen.steps and run.max_cascade == seen.max and run.seconds >= 0.0,
			"moves %d, back %d, score, target, %d SUPER created, %d used, %d cascades are counted right"
			% [seen.moves, seen.rollbacks, seen.created, seen.activated, seen.steps])
	_check(keys == KEYS, "a run holds only board data, no names or device data")
	game.free()


func _test_restart_and_abandoned() -> void:
	var game: Game = await _create_game(2)
	var stats: PlaytestStats = game.playtest_stats
	# Moving between any levels; the locks are tested elsewhere.
	game.level_manager.dev_bypass = true
	_play_any(game)
	game.restart_button.pressed.emit()
	var restarted: bool = stats.runs.size() == 1 and stats.runs[0].outcome == "restart" and stats.runs[0].moves == 1
	restarted = restarted and stats.current_run().level_id == 2 and stats.current_run().moves == 0
	_play_any(game)
	game.level_manager.return_to_level_select()
	var left: bool = stats.runs.size() == 2 and stats.runs[1].outcome == "abandoned" and stats.current_run().is_empty()
	game.level_select.choose(1)
	game.level_manager.load_level(4)
	var other: bool = stats.runs.size() == 3 and stats.runs[2].outcome == "abandoned" and stats.runs[2].level_id == 1
	var path: String = stats.path
	game.free()
	var reader: Game = await _create_game(1, path)
	var after: PlaytestStats = PlaytestStats.new(reader, path)
	_check(restarted, "Restart closes the run as restart and begins a new one at the same level")
	_check(left and other, "leaving for the list, or for another level, closes the run as abandoned")
	_check(after.runs.size() >= 4 and after.runs[3].outcome == "abandoned" and after.runs[3].level_id == 4,
			"closing the game closes the last run as abandoned, and the file keeps them all")
	reader.free()
	DirAccess.remove_absolute(path)


func _test_no_moves() -> void:
	var game: Game = await _create_game(1)
	game.score_system.target_score = 100000
	game._resolver = BoardResolver.new(CascadeBoard.ScriptedGenerator.new(["L", "E", "G"] as Array[String]))
	game.show_board(CascadeBoard.from_rows(["R R C", "L G R", "B E B"] as Array[String]))
	game.input_controller.line_released.emit(MoveSystem.Axis.HORIZONTAL, 1, 1.0)
	var run: Dictionary = game.playtest_stats.runs[-1] if not game.playtest_stats.runs.is_empty() else {}
	_check(game.state == S.NO_MOVES and run.get("outcome") == "no_moves" and run.get("moves") == 1,
			"NO MOVES closes the run as no_moves")
	game.free()


## The same session played twice, with and without statistics: the same progress, and
## the save file never holds any statistics.
func _test_progress_untouched() -> void:
	var results: Array = []
	for mode: String in ["on", "off"]:
		var save: String = "%s/save_%d_%s.json" % [DIR, OS.get_process_id(), mode]
		DirAccess.remove_absolute(save)
		var game: Game = await _create_game(1, "%s/stats_%d.json" % [DIR, OS.get_process_id()], mode, save)
		for i: int in 2:
			game.score_system.target_score = 1
			while game.state == S.READY:
				_play_any(game)
			game.hud.press_action("Next level")
		results.append([game.level_manager.progression.to_data(), FileAccess.get_file_as_string(save)])
		game.free()
		DirAccess.remove_absolute(save)
	DirAccess.remove_absolute("%s/stats_%d.json" % [DIR, OS.get_process_id()])
	_check(results[0][0] == results[1][0] and not results[0][1].contains("runs") and not results[0][1].contains("rollbacks"),
			"statistics change no progress and stay out of the save")


func _test_summary_and_file() -> void:
	var path: String = "%s/stats_%d_summary.json" % [DIR, OS.get_process_id()]
	var game: Game = await _create_game(1, path)
	var stats: PlaytestStats = game.playtest_stats
	stats.runs.clear()
	for record: Array in [[1, "complete", 4, 1900], [1, "complete", 6, 2100], [1, "restart", 2, 300], [1, "complete", 5, 2000],
			[3, "no_moves", 9, 2500], [3, "complete", 11, 3500], [10, "abandoned", 3, 700]]:
		stats.runs.append({"level_id": record[0], "outcome": record[1], "moves": record[2], "rollbacks": 0, "score": record[3],
				"target": 1800, "cascades": 1, "max_cascade": 1, "supers_created": 0, "supers_activated": 0, "seconds": 10.0 * record[2]})
	var ids: Array[int] = []
	ids.assign(range(1, 11))
	var rows: Array[Dictionary] = stats.summary(ids)
	var text: String = stats.summary_text(ids)
	var written: String = stats.export_summary(ids)
	stats.save()
	var reloaded: PlaytestStats = PlaytestStats.new(game, path)
	_check(rows.size() == 10 and rows[0].runs == 4 and rows[0].complete == 3 and rows[0].restart == 1
			and rows[0].median_moves_to_win == 5.0 and rows[2].no_moves == 1 and rows[2].median_moves_to_win == 11.0
			and rows[9].abandoned == 1 and rows[9].median_moves_to_win == -1.0 and rows[4].runs == 0,
			"the summary of levels 1-10: runs, wins, restarts, NO MOVES, abandoned, median moves to win")
	_check(text.split("\n").size() == 12 and FileAccess.get_file_as_string(written).begins_with("AppleRush playtest summary")
			and reloaded.runs.size() == 7, "the summary as text (10 levels) and as a file; the runs come back from their file")
	game.free()
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(written)


func _test_targets_from_config() -> void:
	var game: Game = await _create_game(1)
	game.level_manager.dev_bypass = true
	var targets: Array = []
	var wrong: Array = []
	for id: int in range(1, 11):
		game.level_manager.load_level(id)
		var config: int = LevelConfig.load_from_file(LevelCatalog.path_of(id)).target_score
		targets.append(config)
		if game.score_system.target_score != config or game.playtest_stats.current_run().target != config:
			wrong.append(id)
	var individual: bool = true
	for i: int in range(1, targets.size()):
		individual = individual and targets[i] > targets[i - 1]
	_check(wrong.is_empty() and individual, "every target comes from its level file, each its own and growing: %s" % [targets])
	game.free()


func _test_debug_only() -> void:
	BuildMode.force(false)
	var production: Game = await _create_game(1, "", "on")
	var none: bool = production.playtest_stats == null and production.dev_panel == null
	production.free()
	BuildMode.force(null)
	var plain: Game = await _create_game(1, "", "auto")
	var off_in_tests: bool = plain.playtest_stats == null
	plain.free()
	_check(none and off_in_tests and PlaytestStats.default_path() == "",
			"statistics exist only in debug builds; in a test run only when asked; never at the player's path in tests")


# ------------------------------------------------------------ helpers

func _play_any(game: Game) -> void:
	var moves: Array[MoveSystem.Move] = MoveSystem.find_possible_moves(game.board, 1)
	game.input_controller.line_released.emit(moves[0].axis, moves[0].line, float(moves[0].offset))


func _wrong_move(game: Game) -> void:
	for axis: MoveSystem.Axis in [MoveSystem.Axis.HORIZONTAL, MoveSystem.Axis.VERTICAL]:
		for line: int in MoveRules.line_count(game.board, axis):
			for offset: int in [1, -1, 2]:
				if MoveRules.evaluate(game.board, axis, line).allows(offset) \
						and MoveSystem.find_matches_after_shift(game.board, axis, line, offset).is_empty():
					game.input_controller.line_released.emit(axis, line, float(offset))
					return


func _create_game(level_id: int, stats_path: String = "", mode: String = "on", save: String = "") -> Game:
	var game: Game = load("res://scenes/main.tscn").instantiate()
	game.cascade_diagnostics = false
	game.fixed_seed = 88
	game.save_path = save
	game.playtest_stats_mode = mode
	game.playtest_stats_path = stats_path if not stats_path.is_empty() else "%s/stats_%d_default.json" % [DIR, OS.get_process_id()]
	game.start_screen = "game"
	if level_id != 1:
		game.level = LevelConfig.load_from_file(LevelCatalog.path_of(level_id))
	root.add_child(game)
	await process_frame
	await process_frame
	game.resolve_pause = 0.0
	game.board_view.snap_duration = 0.0
	game.board_view.rollback_duration = 0.0
	game.board_view.set_resolve_durations(0.0)
	if stats_path.is_empty() and game.playtest_stats != null:
		game.playtest_stats.runs.clear()
	return game


func _check(ok: bool, label: String) -> void:
	print("ok   " if ok else "FAIL ", label)
	if not ok:
		_failures += 1
