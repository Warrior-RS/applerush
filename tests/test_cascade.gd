extends SceneTree
## Run: godot --headless --path . --script res://tests/test_cascade.gd
##
## One "ERROR: BoardResolver" message is expected: it is the loop protection.

const CascadeBoard: GDScript = preload("res://tests/cascade_test_board.gd")

var _failures: int = 0
var _all_colors: Array[Tile.AppleColor] = []


func _initialize() -> void:
	_all_colors.assign(Tile.AppleColor.values().slice(0, 6))
	_run()


func _run() -> void:
	_test_known_sequence()
	_test_any_spawn()
	_test_no_cascade()
	_test_loop_protection()
	_test_generated_boards()
	await _test_game()
	await _test_game_regenerate()
	print("RESULT: ", "PASS" if _failures == 0 else "FAIL (%d)" % _failures)
	quit(0 if _failures == 0 else 1)


func _test_known_sequence() -> void:
	var board: BoardModel = CascadeBoard.create()
	_check(MatchFinder.find_matches(board).is_empty(), "test board starts without groups")
	_make_move(board)
	var resolver: BoardResolver = BoardResolver.new(
			CascadeBoard.ScriptedGenerator.new(CascadeBoard.SPAWN))
	var colors: Array = []
	var steps: Array = []
	var full: bool = true
	var more: bool = resolver.begin(board, _all_colors)
	while more:
		steps.append(resolver.cascade_step)
		for group: MatchGroup in resolver.matches:
			colors.append(group.color)
		resolver.remove_matches()
		resolver.refill()
		full = full and "." not in board.to_debug_string()
		more = resolver.advance()
	_check(steps == [0, 1, 2], "cascade_step is 0, 1, 2")
	_check(colors == [Tile.AppleColor.RED, Tile.AppleColor.LIME, Tile.AppleColor.BROWN],
			"groups of the steps")
	_check(full, "board is full after every step")
	_check(board.to_debug_string() == "\n".join(PackedStringArray(CascadeBoard.FINAL_ROWS)),
			"final board")
	_check(resolver.matches.is_empty() and MatchFinder.find_matches(board).is_empty()
			and not resolver.limit_reached, "final board is stable")

	var again: BoardModel = CascadeBoard.create()
	_make_move(again)
	resolver = BoardResolver.new(CascadeBoard.ScriptedGenerator.new(CascadeBoard.SPAWN))
	_check(resolver.resolve_all(again, _all_colors)
			and resolver.cascade_step == CascadeBoard.LAST_CASCADE_STEP
			and again.to_debug_string() == board.to_debug_string(), "resolve_all gives the same result")


func _test_any_spawn() -> void:
	var with_cascade: int = 0
	var stable: int = 0
	for seed_value: int in 200:
		var board: BoardModel = CascadeBoard.create()
		_make_move(board)
		var resolver: BoardResolver = _seeded_resolver(seed_value)
		if resolver.resolve_all(board, _all_colors) and MatchFinder.find_matches(board).is_empty():
			stable += 1
		if resolver.cascade_step >= 1:
			with_cascade += 1
	_check(with_cascade == 200, "test board cascades with any new apples (200 seeds)")
	_check(stable == 200, "and always ends stable")


func _test_no_cascade() -> void:
	var board: BoardModel = CascadeBoard.create()
	var before: String = board.to_debug_string()
	var resolver: BoardResolver = _seeded_resolver(1)
	_check(not resolver.begin(board, _all_colors) and resolver.resolve_all(board, _all_colors)
			and resolver.cascade_step == 0 and board.to_debug_string() == before,
			"board without groups is left alone")

	var spawn: Array[String] = ["G", "B", "E"]
	board = CascadeBoard.from_rows(["R R R", "C L C", "L C L"] as Array[String])
	resolver = BoardResolver.new(CascadeBoard.ScriptedGenerator.new(spawn))
	_check(resolver.resolve_all(board, _all_colors) and resolver.cascade_step == 0
			and board.to_debug_string() == "G B E\nC L C\nL C L", "a move without cascades is step 0")


func _test_loop_protection() -> void:
	var only_red: Array[String] = ["R"]
	var board: BoardModel = CascadeBoard.from_rows(["R R R", "C L C"] as Array[String])
	var generator: BoardGenerator = CascadeBoard.ScriptedGenerator.new(only_red)
	var resolver: BoardResolver = BoardResolver.new(generator)
	resolver.max_cascade_steps = 5
	var stable: bool = resolver.resolve_all(board, _all_colors)
	_check(not stable and resolver.limit_reached and resolver.cascade_step == 5,
			"endless cascade stops at the limit")
	_check(generator.used == 18 and "." not in board.to_debug_string(),
			"step 0 and 5 cascades were made, the board is full")
	var calm: BoardModel = CascadeBoard.create()
	_check(resolver.resolve_all(calm, _all_colors) and not resolver.limit_reached,
			"the next move starts clean")


func _test_generated_boards() -> void:
	var generator: BoardGenerator = BoardGenerator.new()
	generator.set_seed(21)
	var resolver: BoardResolver = BoardResolver.new(generator)
	var moves: int = 0
	var cascades: int = 0
	var longest: int = 0
	var wrong: int = 0
	for i: int in 5:
		var start: BoardModel = generator.generate(8, 6, _all_colors)
		for axis: MoveSystem.Axis in MoveSystem.Axis.values():
			var horizontal: bool = axis == MoveSystem.Axis.HORIZONTAL
			for line: int in (6 if horizontal else 8):
				for offset: int in range(1, 8 if horizontal else 6):
					if MoveSystem.find_matches_after_shift(start, axis, line, offset).is_empty():
						continue
					var board: BoardModel = _copy(start)
					MoveSystem.shift_line(board, axis, line, offset)
					var stable: bool = resolver.resolve_all(board, _all_colors)
					moves += 1
					cascades += resolver.cascade_step
					longest = maxi(longest, resolver.cascade_step)
					if not stable or not MatchFinder.find_matches(board).is_empty():
						wrong += 1
					if "." in board.to_debug_string():
						wrong += 1
	_check(wrong == 0 and cascades > 0,
			"%d valid moves on 8x6 end stable (average %.1f cascades, longest %d)"
			% [moves, float(cascades) / moves, longest])


func _test_game() -> void:
	var game: Game = await _create_game()
	game._resolver = BoardResolver.new(CascadeBoard.ScriptedGenerator.new(CascadeBoard.SPAWN))
	var states: Array = []
	game.state_changed.connect(func(state: Game.State) -> void: states.append(state))
	game.show_board(CascadeBoard.create())
	_release_move(game)
	var blocked: bool = true
	var steps: Array = []
	var dragged: Array = []
	game.input_controller.line_dragged.connect(
			func(_axis: int, _line: int, _offset: float) -> void: dragged.append(true))
	var started: int = Time.get_ticks_msec()
	while game.is_resolving() and Time.get_ticks_msec() - started < 5000:
		blocked = blocked and not game.input_controller.enabled
		if game._resolver.cascade_step not in steps:
			steps.append(game._resolver.cascade_step)
			_try_drag(game)
		await process_frame
	_check(steps == [0, 1, 2], "game plays steps 0, 1, 2")
	_check(blocked and dragged.is_empty(), "input is blocked during the whole loop")
	_check(states == [Game.State.SNAPPING, Game.State.VALIDATING,
			Game.State.MATCH_REMOVAL, Game.State.GRAVITY, Game.State.SPAWN, Game.State.CASCADE_CHECK,
			Game.State.MATCH_REMOVAL, Game.State.GRAVITY, Game.State.SPAWN, Game.State.CASCADE_CHECK,
			Game.State.MATCH_REMOVAL, Game.State.GRAVITY, Game.State.SPAWN, Game.State.CASCADE_CHECK,
			Game.State.READY]
			and game.input_controller.enabled, "READY comes once, after the last step")
	_check(game.board.to_debug_string() == "\n".join(PackedStringArray(CascadeBoard.FINAL_ROWS))
			and _view_matches(game), "game ends with the final board")
	_check(game.current_matches.size() == 1
			and game.current_matches[0].color == Tile.AppleColor.RED, "matches of the move are kept")
	_try_drag(game)
	_check(dragged.size() == 1, "dragging works again")

	game.resolve_pause = 0.0
	game._resolver = BoardResolver.new(CascadeBoard.ScriptedGenerator.new(CascadeBoard.SPAWN))
	game.show_board(CascadeBoard.create())
	_release_move(game)
	_check(game.state == Game.State.READY and _view_matches(game)
			and game.board.to_debug_string() == "\n".join(PackedStringArray(CascadeBoard.FINAL_ROWS)),
			"the same without pauses")
	game.free()


func _test_game_regenerate() -> void:
	var game: Game = await _create_game()
	game._resolver = BoardResolver.new(CascadeBoard.ScriptedGenerator.new(CascadeBoard.SPAWN))
	game.show_board(CascadeBoard.create())
	_release_move(game)
	while game._resolver.cascade_step < 1:
		await process_frame
	game.regenerate()
	var text: String = game.board.to_debug_string()
	await create_timer(1.0).timeout
	_check(game.state == Game.State.READY and game.board.to_debug_string() == text
			and _view_matches(game), "Regenerate during a cascade stops it")
	game.free()


func _create_game() -> Game:
	var game: Game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	await process_frame
	game.board_view.snap_duration = 0.0
	game.board_view.set_resolve_durations(0.0)
	game.score_system.target_score = 1000000
	return game


## The same signal the InputController sends at the end of a drag.
func _release_move(game: Game) -> void:
	game.input_controller.line_released.emit(CascadeBoard.MOVE_AXIS, CascadeBoard.MOVE_LINE,
			float(CascadeBoard.MOVE_OFFSET))


func _make_move(board: BoardModel) -> void:
	MoveSystem.shift_line(board, CascadeBoard.MOVE_AXIS, CascadeBoard.MOVE_LINE,
			CascadeBoard.MOVE_OFFSET)


## A drag that comes back, so that it makes no move.
func _try_drag(game: Game) -> void:
	var from: Vector2 = game.board_view.cell_to_screen(Vector2i(0, 0))
	_mouse(from, true)
	var motion: InputEventMouseMotion = InputEventMouseMotion.new()
	motion.position = from + Vector2(50, 0)
	root.push_input(motion, true)
	_mouse(from, false)


func _mouse(position: Vector2, pressed: bool) -> void:
	var event: InputEventMouseButton = InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.position = position
	root.push_input(event, true)


func _seeded_resolver(seed_value: int) -> BoardResolver:
	var generator: BoardGenerator = BoardGenerator.new()
	generator.set_seed(seed_value)
	return BoardResolver.new(generator)


func _copy(board: BoardModel) -> BoardModel:
	var result: BoardModel = BoardModel.new(board.get_width(), board.get_height())
	for row: int in board.get_height():
		for col: int in board.get_width():
			result.set_tile(col, row, board.get_tile(col, row))
	return result


func _view_matches(game: Game) -> bool:
	for row: int in game.board.get_height():
		for col: int in game.board.get_width():
			var tile: Tile = game.board.get_tile(col, row)
			var tile_view: TileView = game.board_view.get_tile_view(Vector2i(col, row))
			if tile == null or tile_view == null or tile_view.color != tile.color:
				return false
	return true


func _check(ok: bool, label: String) -> void:
	print("ok   " if ok else "FAIL ", label)
	if not ok:
		_failures += 1
