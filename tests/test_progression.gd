extends SceneTree
## Run: godot --headless --path . --script res://tests/test_progression.gd
##
## LOCKED, UNLOCKED, COMPLETED, best score and attempts: first the model alone, without
## any scene, then through the game, its level list and the production check.

const S: Dictionary = GameStateMachine.State
const P: Dictionary = ProgressionModel.State
const IDS: Array[int] = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]

var _failures: int = 0


func _initialize() -> void:
	_run()


func _run() -> void:
	_test_new_profile()
	_test_first_completion()
	_test_best_score()
	_test_chain_and_repeats()
	_test_attempts()
	_test_data()
	await _test_game_new_profile()
	await _test_game_chain()
	await _test_game_repeated_signal()
	await _test_game_best_and_attempts()
	await _test_production_and_bypass()
	print("RESULT: ", "PASS" if _failures == 0 else "FAIL (%d)" % _failures)
	quit(0 if _failures == 0 else 1)


# ------------------------------------------------------------ the model alone

func _test_new_profile() -> void:
	var model: ProgressionModel = ProgressionModel.for_catalog()
	var states: Array = IDS.map(func(id: int) -> int: return model.state_of(id))
	_check(model.level_ids == IDS and states == [P.UNLOCKED] + _repeat(P.LOCKED, 9)
			and model.can_play(1) and not model.can_play(2) and not model.can_play(11)
			and IDS.all(func(id: int) -> bool: return model.best_score(id) == 0 and model.attempts(id) == 0),
			"a new profile: level 1 open, levels 2-10 locked, no scores, no attempts")


func _test_first_completion() -> void:
	var model: ProgressionModel = ProgressionModel.new(IDS)
	var changed: bool = model.complete(1, 500)
	_check(changed and model.state_of(1) == P.COMPLETED and model.state_of(2) == P.UNLOCKED and model.state_of(3) == P.LOCKED,
			"completing level 1 opens level 2, and only it")
	var again: bool = model.complete(1, 500)
	var locked: bool = model.complete(5, 900)
	var unknown: bool = model.complete(42, 900, true)
	_check(not again and not locked and not unknown and model.state_of(5) == P.LOCKED and model.best_score(5) == 0
			and model.state_of(3) == P.LOCKED, "the same completion again changes nothing; a locked level cannot be completed")


func _test_best_score() -> void:
	var model: ProgressionModel = ProgressionModel.new(IDS)
	model.complete(1, 500)
	var lower: bool = model.complete(1, 300)
	var after_lower: int = model.best_score(1)
	var higher: bool = model.complete(1, 800)
	var equal: bool = model.complete(1, 800)
	_check(not lower and after_lower == 500 and higher and model.best_score(1) == 800 and not equal,
			"best score: a lower one is ignored, a higher one replaces it, the same one changes nothing")


func _test_chain_and_repeats() -> void:
	var model: ProgressionModel = ProgressionModel.new(IDS)
	for id: int in IDS:
		model.complete(id, id * 100)
	var all_done: bool = IDS.all(func(id: int) -> bool: return model.state_of(id) == P.COMPLETED)
	var before: Dictionary = model.to_data()
	model.complete(3, 50)
	model.complete(1, 100)
	model.complete(10, 1000)
	_check(all_done and model.next_of(10) == LevelCatalog.NO_LEVEL and model.to_data() == before,
			"1 to 10 in a row completes all; completing earlier levels again closes nothing and keeps the scores")
	var partial: ProgressionModel = ProgressionModel.new(IDS)
	for id: int in [1, 2, 3]:
		partial.complete(id, 10)
	partial.complete(1, 10)
	_check(partial.state_of(4) == P.UNLOCKED and partial.state_of(5) == P.LOCKED and partial.state_of(2) == P.COMPLETED,
			"replaying level 1 after 3 leaves 4 open and 5 locked")


func _test_attempts() -> void:
	var model: ProgressionModel = ProgressionModel.new(IDS)
	model.record_attempt(1)
	model.record_attempt(1)
	model.record_attempt(2)
	model.record_attempt(99)
	_check(model.attempts(1) == 2 and model.attempts(2) == 1 and model.attempts(99) == 0, "attempts are counted per level")


func _test_data() -> void:
	var model: ProgressionModel = ProgressionModel.new(IDS)
	model.complete(1, 700)
	model.complete(2, 400)
	model.record_attempt(2)
	var copy: ProgressionModel = ProgressionModel.from_data(JSON.parse_string(JSON.stringify(model.to_data())), IDS)
	_check(copy.to_data() == model.to_data(), "the progress goes to plain data and back unchanged")
	var odd: Dictionary = {"levels": {"5": {"state": "COMPLETED", "best_score": -3, "attempts": "x"},
			"7": "nonsense", "1": {"state": "LOCKED"}}}
	var fixed: ProgressionModel = ProgressionModel.from_data(odd, IDS)
	_check(fixed.state_of(1) == P.UNLOCKED and fixed.state_of(5) == P.COMPLETED and fixed.state_of(6) == P.UNLOCKED
			and fixed.best_score(5) == 0 and fixed.attempts(5) == 0 and fixed.state_of(7) == P.LOCKED
			and ProgressionModel.from_data({"levels": 5}, IDS).to_data() == ProgressionModel.new(IDS).to_data(),
			"odd data: level 1 stays open, a completed level opens the next, nonsense is ignored")


# ------------------------------------------------------------ through the game

func _test_game_new_profile() -> void:
	var game: Game = await _create_game()
	var manager: LevelManager = game.level_manager
	var loaded: bool = manager.load_level(2)
	var refused: String = manager.last_error
	manager.return_to_level_select()
	var enabled: Array = IDS.filter(func(id: int) -> bool: return game.level_select.is_enabled(id))
	game.level_select.choose(4)
	var still_select: bool = game.state == S.LEVEL_SELECT
	game.level_select.choose(1)
	_check(not loaded and refused == "level 2 is locked" and enabled == [1] and still_select
			and game.state == S.READY and game.level.id == 1,
			"a new game: only level 1 can start, from the API or the list")
	game.free()


func _test_game_chain() -> void:
	var game: Game = await _create_game()
	var manager: LevelManager = game.level_manager
	var visited: Array = [manager.current_level_id()]
	for step: int in 9:
		_complete(game)
		if not game.hud.get_action_texts().has("Next level"):
			break
		game.hud.press_action("Next level")
		visited.append(manager.current_level_id())
	_complete(game)
	var states: Array = IDS.map(func(id: int) -> int: return manager.progression.state_of(id))
	_check(visited == range(1, 11) and states == _repeat(P.COMPLETED, 10) and game.hud.get_action_texts() == (["Restart", "Levels"] as Array[String])
			and game.hud._message_label.text == "LEVEL COMPLETE" and game.hud._detail_label.text.ends_with("the last level"),
			"without any bypass: every completion opens the next level, 1 to 10")
	manager.return_to_level_select()
	game.level_select.choose(3)
	_complete(game)
	_check(IDS.all(func(id: int) -> bool: return manager.progression.state_of(id) == P.COMPLETED) and game.hud.get_action_texts().has("Next level"),
			"replaying level 3 closes nothing")
	game.free()


## LEVEL_COMPLETE counted once per attempt, however often it is announced.
func _test_game_repeated_signal() -> void:
	var game: Game = await _create_game()
	var manager: LevelManager = game.level_manager
	var counted: Array = [0]
	manager.level_completed.connect(func(_id: int) -> void: counted[0] += 1)
	_complete(game)
	var data: Dictionary = manager.progression.to_data()
	game.score_system.score += 5000
	manager.complete_current_level()
	game.state_changed.emit(S.LEVEL_COMPLETE)
	game._on_state_changed(S.LEVEL_COMPLETE)
	_check(counted[0] == 1 and manager.progression.to_data() == data,
			"a second LEVEL_COMPLETE signal in the same attempt changes nothing, not even with a higher score")
	game.restart()
	manager.complete_current_level()
	var progression: ProgressionModel = manager.progression
	_check(counted[0] == 1 and progression.best_score(1) == data.levels["1"].best_score
			and progression.state_of(2) == P.UNLOCKED and progression.state_of(3) == P.LOCKED,
			"and outside LEVEL_COMPLETE nothing is counted (Restart only adds an attempt)")
	game.free()


func _test_game_best_and_attempts() -> void:
	var game: Game = await _create_game()
	var manager: LevelManager = game.level_manager
	var scores: Array = []
	for attempt: int in 3:
		_complete(game)
		scores.append(game.score_system.score)
		if attempt < 2:
			game.restart_button.pressed.emit()
	_check(manager.progression.best_score(1) == scores.max() and game.hud._detail_label.text.contains("best %d" % scores.max()),
			"the best of 3 completed attempts is kept and shown: %s" % [scores])
	_check(manager.progression.attempts(1) == 3, "3 attempts of level 1: the start and 2 Restarts")
	manager.load_next_level()
	manager.restart_current_level()
	_check(manager.progression.attempts(2) == 2 and manager.progression.attempts(1) == 3, "level 2: its start and a Restart")
	game.free()


func _test_production_and_bypass() -> void:
	BuildMode.force(false)
	var game: Game = await _create_game()
	var manager: LevelManager = game.level_manager
	manager.dev_bypass = true
	var production: bool = not manager.load_level(6) and manager.last_error == "level 6 is locked" and not manager.can_start(6)
	manager.return_to_level_select()
	var enabled: Array = IDS.filter(func(id: int) -> bool: return game.level_select.is_enabled(id))
	production = production and enabled == [1] and game.dev_panel == null
	game.free()
	BuildMode.force(true)
	game = await _create_game()
	manager = game.level_manager
	var locked_first: bool = not manager.load_level(6)
	manager.dev_bypass = true
	var debug: bool = locked_first and manager.load_level(6) and game.level.id == 6
	manager.return_to_level_select()
	debug = debug and IDS.all(func(id: int) -> bool: return game.level_select.is_enabled(id))
	debug = debug and manager.progression.state_of(6) == P.LOCKED
	game.level_select.choose(6)
	_complete(game)
	debug = debug and manager.progression.state_of(6) == P.COMPLETED and manager.progression.state_of(7) == P.UNLOCKED
	game.free()
	BuildMode.force(null)
	_check(production, "production: a locked level is refused even with the bypass flag set; only level 1 in the list")
	_check(debug, "debug: the DEV bypass starts any level without changing the progress; completing it counts")


# ------------------------------------------------------------ helpers

func _repeat(value: int, count: int) -> Array:
	var result: Array = []
	for i: int in count:
		result.append(value)
	return result


func _complete(game: Game) -> void:
	game.score_system.target_score = 1
	for i: int in 5:
		if game.state != S.READY:
			return
		var moves: Array[MoveSystem.Move] = MoveSystem.find_possible_moves(game.board, 1)
		game.input_controller.line_released.emit(moves[0].axis, moves[0].line, float(moves[0].offset))


func _create_game() -> Game:
	var game: Game = load("res://scenes/main.tscn").instantiate()
	game.cascade_diagnostics = false
	game.fixed_seed = 33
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
