extends SceneTree
## Run: godot --headless --path . --script res://tests/test_tutorial.gd
##
## Levels 1-5 and their tutorial steps. The tutorial only talks and points; every step is
## ended by a real move of the game. Each step is tried: it shows, a wrong action leaves it
## waiting, the right one ends it, Restart and leaving keep it, done steps stay done.

const S: Dictionary = GameStateMachine.State
const C: Dictionary = Tile.AppleColor
const DIR: String = "user://tests"

var _failures: int = 0


func _initialize() -> void:
	_run()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	_test_configs()
	await _test_level_1()
	await _test_level_2()
	await _test_super_levels()
	await _test_level_5_chain()
	await _test_persistence_and_replay()
	await _test_off()
	await _test_clean_starts()
	await _test_passable()
	await _test_progression()
	print("RESULT: ", "PASS" if _failures == 0 else "FAIL (%d)" % _failures)
	quit(0 if _failures == 0 else 1)


func _test_configs() -> void:
	var ok: bool = true
	var steps: Array = []
	for id: int in range(1, 6):
		var level: LevelConfig = LevelConfig.load_from_file(LevelCatalog.path_of(id))
		ok = ok and level.start_stones == 0 and level.start_worms == 0 and level.start_frozen == 0
		ok = ok and level.stone_spawn_rate == 0.0 and level.frozen_blue_chance == 0.0 and level.debuffs_enabled.is_empty()
		ok = ok and level.width == 8 and level.height == 6 and level.colors.size() == 6
		steps.append(level.tutorial_steps().map(func(step: Dictionary) -> String: return step.id))
	var supers: Array = range(1, 6).map(func(id: int) -> Array:
		return LevelConfig.load_from_file(LevelCatalog.path_of(id)).supers_enabled.map(func(c: int) -> String: return C.find_key(c)))
	_check(ok and supers == [[], [], ["LIME"], ["LIME", "BROWN"], ["LIME", "BROWN"]],
			"levels 1-5: 8x6, 6 colors, no debuffs; SUPER from Level 3 (LIME), BROWN on 4, both on 5")
	_check(steps == [["l1_drag", "l1_back"], ["l2_shapes"], ["l3_create", "l3_use"], ["l4_create", "l4_use"], ["l5_chain"]],
			"every level has its steps")
	var bad: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(LevelCatalog.path_of(3)))
	bad.tutorial.steps[0]["done"] = "fly"
	var color: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(LevelCatalog.path_of(3)))
	color.tutorial.steps[0]["color"] = "GOLD"
	var after: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(LevelCatalog.path_of(3)))
	after.tutorial.steps[0]["after"] = "later"
	_check(LevelConfig.new().read(bad).begins_with("\"tutorial.steps[0].done\" must be one of")
			and LevelConfig.new().read(color) == "\"tutorial.steps[0].color\": SUPER GOLD is not enabled in this level"
			and LevelConfig.new().read(after) == "\"tutorial.steps[0].after\" must be the id of an earlier step",
			"wrong tutorial steps are refused with a clear message")


func _test_level_1() -> void:
	var game: Game = await _create_game()
	var tutorial: TutorialController = game.tutorial
	var shown: bool = tutorial.current_step().get("id") == "l1_drag" and game.hud.get_tutorial_text().begins_with("Drag a row")
	shown = shown and game.hud.get_tutorial_text().contains("Try: drag") and tutorial.pointer_cells.size() >= 3
	shown = shown and _sorted(game.board_view.get_highlighted_cells()) == _sorted(tutorial.pointer_cells)
	_wrong_move(game)
	var waits: bool = game.state == S.READY and tutorial.current_step().id == "l1_drag" and not game.save_manager.is_tutorial_done("l1_drag")
	waits = waits and _sorted(game.board_view.get_highlighted_cells()) == _sorted(tutorial.pointer_cells)
	game.restart()
	var after_restart: bool = tutorial.current_step().id == "l1_drag" and game.hud.get_tutorial_text() != ""
	game.level_manager.return_to_level_select()
	var hidden: bool = game.hud.get_tutorial_text() == "" and tutorial.pointer_cells.is_empty()
	game.level_select.choose(1)
	var back: bool = tutorial.current_step().id == "l1_drag" and game.hud.get_tutorial_text() != ""
	game.hud.press_got_it()
	var dismissed: bool = game.hud.get_tutorial_text() == "" and tutorial.current_step().id == "l1_drag"
	_check(shown, "Level 1, step 1 shows at the start and lights a real move")
	_check(waits, "a move that makes no group does not end it; the light comes back")
	_check(after_restart and hidden and back, "Restart keeps it; leaving hides it; coming back shows it again")
	_play_pointer(game)
	var done: bool = game.save_manager.is_tutorial_done("l1_drag") and tutorial.current_step().id == "l1_back"
	_check(dismissed and done, "Got it only hides the text; the suggested move ends the step, and step 2 follows")
	_play_any(game)
	var still: bool = tutorial.current_step().get("id") == "l1_back"
	_wrong_move(game)
	_check(still and game.save_manager.is_tutorial_done("l1_back") and tutorial.current_step().is_empty()
			and game.hud.get_tutorial_text() == "", "step 2 waits for a move that slides back, then the tutorial of Level 1 is over")
	game.free()


func _test_level_2() -> void:
	var game: Game = await _create_game(2)
	var tutorial: TutorialController = game.tutorial
	var pointer: Array[Vector2i] = tutorial.pointer_cells
	var bent: bool = not pointer.is_empty() and not _straight(pointer)
	var straight: MoveSystem.Move = _straight_move(game)
	if straight != null:
		game.input_controller.line_released.emit(straight.axis, straight.line, float(straight.offset))
	var waits: bool = straight != null and tutorial.current_step().get("id") == "l2_shapes"
	game.restart()
	_play_pointer(game)
	_check(bent and waits and game.save_manager.is_tutorial_done("l2_shapes"),
			"Level 2 points at an L, square or snake; a straight group does not end the step, the shape does")
	game.free()


func _test_super_levels() -> void:
	for case: Array in [[3, C.LIME, "l3"], [4, C.BROWN, "l4"]]:
		var game: Game = await _create_game(case[0])
		var tutorial: TutorialController = game.tutorial
		var created: Array = []
		game._resolver.super_system.super_created.connect(func(tile: Tile, _c: Vector2i) -> void: created.append(tile.color))
		var points: bool = tutorial.current_step().id == case[2] + "_create" and tutorial.pointer_cells.size() >= 4
		_wrong_move(game)
		var waits: bool = tutorial.current_step().id == case[2] + "_create"
		_play_pointer(game)
		var made: bool = case[1] in created and game.save_manager.is_tutorial_done(case[2] + "_create")
		made = made and tutorial.current_step().get("id") == case[2] + "_use"
		var used: bool = await _use_super(game, case[1])
		_check(points and waits and made, "Level %d: the step points at a %s group of four; it makes the SUPER" % [case[0], C.find_key(case[1])])
		_check(used and game.save_manager.is_tutorial_done(case[2] + "_use") and tutorial.current_step().is_empty(),
				"Level %d: using the SUPER ends the last step" % case[0])
		game.free()


func _test_level_5_chain() -> void:
	var game: Game = await _create_game(5)
	var tutorial: TutorialController = game.tutorial
	var waits: bool = tutorial.current_step().id == "l5_chain"
	# The LIME SUPER works by a plain match, with no other SUPER in its column: no chain yet.
	game.show_board(BoardSerializer.from_data({"rows": ["E G R B C", "L L* B C E", "C B L E R", "G R C R G", "B C E G L"]}))
	game.input_controller.line_released.emit(MoveSystem.Axis.VERTICAL, 2, -1.0)
	waits = waits and tutorial.current_step().get("id") == "l5_chain" and game.score_system.score > 0
	# A LIME SUPER in a group clears its column, where a BROWN SUPER waits: a chain.
	game.show_board(BoardSerializer.from_data({"rows": ["E G R B C", "L L* B C E", "C B L E R", "G B* C R G", "B C E G L"]}))
	game.input_controller.line_released.emit(MoveSystem.Axis.VERTICAL, 2, -1.0)
	_check(waits and game.save_manager.is_tutorial_done("l5_chain") and tutorial.current_step().is_empty(),
			"Level 5: a SUPER set off by another ends the chain step")
	game.free()


func _test_persistence_and_replay() -> void:
	var path: String = "%s/save_%d_tutorial.json" % [DIR, OS.get_process_id()]
	DirAccess.remove_absolute(path)
	var game: Game = await _create_game(1, path)
	_play_pointer(game)
	game.free()
	game = await _create_game(1, path)
	var resumed: bool = game.tutorial.current_step().get("id") == "l1_back" and game.save_manager.is_tutorial_done("l1_drag")
	game.show_main_menu()
	game.main_menu.press("Settings")
	game.main_menu.press("Replay tutorial")
	game.main_menu.press("Back")
	game.continue_game()
	var replayed: bool = game.tutorial.current_step().get("id") == "l1_drag"
	game.free()
	game = await _create_game(1, path)
	var saved_replay: bool = game.tutorial.current_step().get("id") == "l1_drag"
	game.free()
	DirAccess.remove_absolute(path)
	_check(resumed, "done steps are saved: after a restart of the app Level 1 goes on with step 2")
	_check(replayed and saved_replay, "Replay tutorial in Settings shows every step again, and that is saved too")


func _test_off() -> void:
	var game: Game = await _create_game()
	game.save_manager.set_setting("show_hints", false)
	game.restart()
	var off: bool = game.tutorial.current_step().is_empty() and game.hud.get_tutorial_text() == ""
	game.free()
	var plain: Game = await _create_game(1, "", "auto")
	var tests_off: bool = plain.tutorial == null and plain.hud.get_tutorial_text() == ""
	plain.free()
	var later: Game = await _create_game(1)
	# 0.3.7: levels 6-10 have steps now; the Mechanics dev level has none.
	later.load_level(LevelConfig.load_from_file("res://levels/level_dev_mechanics.json"))
	var none: bool = later.tutorial.current_step().is_empty()
	later.free()
	_check(off and tests_off and none, "no tutorial with Show hints off, in a test run unless asked, or on levels without steps")


## Many session seeds: levels 1-5 start without groups, with moves; levels 2-4 always have
## the move of their lesson at the start.
func _test_clean_starts() -> void:
	var wrong: Array = []
	for seed_value: int in [1, 2, 3, 4, 5, 6, 7, 8]:
		var game: Game = await _create_game(1, "", "on", seed_value)
		game.level_manager.dev_bypass = true
		for id: int in range(1, 6):
			game.level_manager.load_level(id)
			if not MatchFinder.find_matches(game.board).is_empty() or not MoveSystem.has_possible_move(game.board):
				wrong.append([seed_value, id, "start"])
			if id in [2, 3, 4] and game.tutorial.pointer_cells.is_empty():
				wrong.append([seed_value, id, "pointer"])
		game.free()
	_check(wrong.is_empty(), "levels 1-5 start without groups and with moves; the lessons of 2-4 always have their move %s" % [wrong])


## Each level to its target with moves of the finder, for fixed session seeds; no debuff ever
## shows up.
func _test_passable() -> void:
	var results: Array = []
	for id: int in range(1, 6):
		var game: Game = await _create_game(1, "", "off", 100 + id)
		game.level_manager.dev_bypass = true
		game.level_manager.load_level(id)
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		rng.seed = id
		var moves: int = 0
		var debuffs: bool = false
		while game.state != S.LEVEL_COMPLETE and moves < 400:
			if game.state != S.READY:
				game.restart()
			var possible: Array[MoveSystem.Move] = MoveSystem.find_possible_moves(game.board)
			var move: MoveSystem.Move = possible[rng.randi_range(0, possible.size() - 1)]
			game.input_controller.line_released.emit(move.axis, move.line, float(move.offset))
			moves += 1
			var text: String = game.board.to_debug_string()
			debuffs = debuffs or text.contains("#") or text.contains("~") or not game.board.get_worms().is_empty()
		results.append([id, game.state == S.LEVEL_COMPLETE, moves, debuffs])
		game.free()
	_check(results.all(func(r: Array) -> bool: return r[1] and not r[3]),
			"levels 1-5 can be won by ordinary moves, with no debuff on the way: %s" % [results])


func _test_progression() -> void:
	var game: Game = await _create_game()
	var visited: Array = [game.level.id]
	for step: int in 4:
		_complete(game)
		game.hud.press_action("Next level")
		visited.append(game.level.id)
	_complete(game)
	var states: Array = range(1, 7).map(func(id: int) -> int: return game.level_manager.progression.state_of(id))
	_check(visited == [1, 2, 3, 4, 5] and states == [2, 2, 2, 2, 2, 1],
			"progression 1 to 5 with the tutorial on: each level opens the next, 6 is open")
	game.free()


# ------------------------------------------------------------ helpers

## Uses a SUPER of the color: the tutorial's own suggestion if there is one, else a match
## prepared by the DEV tool. True if the tutorial saw it.
func _use_super(game: Game, color: int) -> bool:
	for attempt: int in 3:
		if game.state != S.READY:
			return false
		if game.tutorial.pointer_move != null:
			_play_pointer(game)
		else:
			var setup: MechanicsTools.Outcome = game.dev_setup_match(color)
			if not setup.ok or not setup.activates:
				return false
			game.input_controller.line_released.emit(setup.axis, setup.line, float(setup.offset))
		if game.tutorial.current_step().is_empty():
			return true
	return false


func _play_pointer(game: Game) -> void:
	var move: MoveSystem.Move = game.tutorial.pointer_move
	game.input_controller.line_released.emit(move.axis, move.line, float(move.offset))


func _play_any(game: Game) -> void:
	var moves: Array[MoveSystem.Move] = MoveSystem.find_possible_moves(game.board, 1)
	game.input_controller.line_released.emit(moves[0].axis, moves[0].line, float(moves[0].offset))


## A shift that makes no group: it slides back.
func _wrong_move(game: Game) -> void:
	for axis: MoveSystem.Axis in [MoveSystem.Axis.HORIZONTAL, MoveSystem.Axis.VERTICAL]:
		for line: int in MoveRules.line_count(game.board, axis):
			for offset: int in [1, -1, 2]:
				if MoveRules.evaluate(game.board, axis, line).allows(offset) \
						and MoveSystem.find_matches_after_shift(game.board, axis, line, offset).is_empty():
					game.input_controller.line_released.emit(axis, line, float(offset))
					return


func _straight_move(game: Game) -> MoveSystem.Move:
	for move: MoveSystem.Move in MoveSystem.find_possible_moves(game.board):
		var groups: Array[MatchGroup] = MoveSystem.find_matches_after_shift(game.board, move.axis, move.line, move.offset)
		if groups.all(func(g: MatchGroup) -> bool: return _straight(g.cells)):
			return move
	return null


func _complete(game: Game) -> void:
	game.score_system.target_score = 1
	for i: int in 5:
		if game.state != S.READY:
			return
		_play_any(game)


func _straight(cells: Array) -> bool:
	return cells.all(func(c: Vector2i) -> bool: return c.y == cells[0].y) or cells.all(func(c: Vector2i) -> bool: return c.x == cells[0].x)


func _sorted(cells: Array) -> Array:
	var result: Array = cells.duplicate()
	result.sort()
	return result


func _create_game(level_id: int = 1, save: String = "", tutorial: String = "on", seed_value: int = 66) -> Game:
	var game: Game = load("res://scenes/main.tscn").instantiate()
	game.cascade_diagnostics = false
	game.fixed_seed = seed_value
	game.save_path = save
	game.tutorial_enabled = tutorial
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
	return game


func _check(ok: bool, label: String) -> void:
	print("ok   " if ok else "FAIL ", label)
	if not ok:
		_failures += 1
