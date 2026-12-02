extends SceneTree
## Run: godot --headless --path . --script res://tests/test_score_rules.gd
##
## Every destroyed tile scores once per resolve step; the cascade multiplier comes after
## the sum of the step and a fraction goes up; the cascade limit is an explicit state.
## Default numbers: apple 10, 4 +50, 5+ +150, by effect 15, debuff 50, cascade 0.5.

const CascadeBoard: GDScript = preload("res://tests/cascade_test_board.gd")
const S: Dictionary = GameStateMachine.State
const GROUP: ScoreStep.Source = ScoreStep.Source.GROUP
const EFFECT: ScoreStep.Source = ScoreStep.Source.EFFECT

var _failures: int = 0


func _initialize() -> void:
	_run()


func _run() -> void:
	_test_registry()
	_test_match_and_super()
	_test_two_supers()
	_test_debuffs_once()
	_test_multiplier()
	_test_order()
	_test_steps_of_a_cascade()
	await _test_level_complete_waits()
	await _test_cascade_limit()
	print("RESULT: ", "PASS" if _failures == 0 else "FAIL (%d)" % _failures)
	quit(0 if _failures == 0 else 1)


func _test_registry() -> void:
	var step: ScoreStep = ScoreStep.new()
	var apple: Tile = Tile.new(Tile.AppleColor.RED)
	var stone: Tile = Tile.new(Tile.AppleColor.RED, Tile.TileKind.STONE)
	var ice: Tile = Tile.new(Tile.AppleColor.BLUE)
	ice.frozen = true
	var first: bool = step.register_tile(apple, EFFECT)
	var again: bool = step.register_tile(apple, GROUP)
	var third: bool = step.register_tile(apple, EFFECT)
	step.register_tile(stone, EFFECT)
	step.register_tile(stone, GROUP)
	step.register_tile(ice, EFFECT)
	var worm_once: bool = step.register_worm(7) and not step.register_worm(7) and not step.register_worm(Tile.NO_WORM)
	_check(first and not again and not third and step.count_tiles() == 3
			and step.count_apples(GROUP) == 1 and step.count_apples(EFFECT) == 1 and step.count_debuffs() == 3
			and worm_once, "a tile once; a group wins over an effect; a stone is a debuff, not an apple")


## The BROWN SUPER of the group clears its row: the group's own three are group apples.
func _test_match_and_super() -> void:
	var resolver: BoardResolver = _resolve(["B B* B R C", "R C L G E", "G E R C L"])
	var points: int = _points(resolver)
	_check(resolver.score_step.count_tiles() == 5 and resolver.score_step.count_apples(GROUP) == 3
			and resolver.score_step.count_apples(EFFECT) == 2 and points == 3 * 10 + 2 * 15,
			"an apple in the group and in the effect scores once, as a group apple: %d" % points)


## Two RED SUPER apples next to each other: their squares share four cells.
func _test_two_supers() -> void:
	var resolver: BoardResolver = _resolve(["G C L E B", "R R* R* G C", "C L G B E"])
	var points: int = _points(resolver)
	_check(resolver.score_step.count_tiles() == 12 and resolver.score_step.count_apples(EFFECT) == 9
			and points == 3 * 10 + 9 * 15, "an apple under two SUPER effects scores once: %d" % points)


func _test_debuffs_once() -> void:
	var resolver: BoardResolver = _resolve(["B B* B U~ C", "R C L G E", "G E R C L"])
	_check(_points(resolver) == 3 * 10 + 2 * 15 + 50, "an ice apple taken by an effect: 15 and 50")
	var board: BoardModel = BoardSerializer.from_data({"rows": ["B B* B R C", "R C L G E", "G E R C L"],
			"worms": [{"source": [3, 0], "target": [4, 0]}]})
	resolver = _resolve_board(board)
	_check(resolver.score_step.count_debuffs() == 1 and _points(resolver) == 3 * 10 + 2 * 15 + 50,
			"both ends of a worm go: one worm, 50 once")


func _test_multiplier() -> void:
	var cases: Array = [
		# factor, sum, cascade step, points
		[0.5, 35, 0, 35], [0.5, 35, 1, 53], [0.5, 35, 2, 70], [0.5, 35, 3, 88], [0.5, 30, 1, 45],
		[0.3, 10, 1, 13], [0.3, 15, 1, 20], [0.3, 7, 3, 14], [0.1, 30, 3, 39],
		# In doubles these are a hair above the whole number: 50 * 1.1 = 55.00000000000001.
		[0.1, 50, 1, 55], [0.1, 100, 1, 110], [0.1, 30, 7, 51],
		[0.25, 10, 1, 13], [0.25, 4, 1, 5], [0.0, 17, 9, 17], [1.0, 9, 2, 27], [0.5, 0, 4, 0],
	]
	var wrong: Array = []
	for case: Array in cases:
		var config: ScoreConfig = ScoreConfig.new()
		config.cascade_factor = case[0]
		if ScoreSystem.new(config, 1).apply_cascade(case[1], case[2]) != case[3]:
			wrong.append(case)
	_check(wrong.is_empty(), "whole and fractional multipliers; .5 and any fraction go up %s" % [wrong])


## Bonuses and debuffs are in the sum before the multiplier.
func _test_order() -> void:
	var system: ScoreSystem = ScoreSystem.new(ScoreConfig.new(), 1)
	var cells: Array[Vector2i] = [Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0), Vector2i(3, 0)]
	var group: MatchGroup = MatchGroup.new(Tile.AppleColor.RED, cells)
	var step: ScoreStep = ScoreStep.new(1, [group] as Array[MatchGroup])
	for i: int in 4:
		step.register_tile(Tile.new(Tile.AppleColor.RED), GROUP)
	step.register_tile(Tile.new(Tile.AppleColor.CYAN), EFFECT)
	step.register_worm(3)
	var points: int = system.add(step)
	# (4 * 10 + 50 + 15 + 50) * 1.5 = 232.5
	_check(points == 233 and system.score == 233, "the sum of the step, then x1.5, then up: %d" % points)
	var old: int = ScoreSystem.new(ScoreConfig.new(), 1).add_step([group] as Array[MatchGroup], 1, 1, 1)
	_check(old == points, "the old counting call gives the same")


func _test_steps_of_a_cascade() -> void:
	var resolver: BoardResolver = BoardResolver.new(CascadeBoard.ScriptedGenerator.new(CascadeBoard.SPAWN))
	var system: ScoreSystem = ScoreSystem.new(ScoreConfig.new(), 1)
	var board: BoardModel = CascadeBoard.create()
	MoveSystem.shift_line(board, CascadeBoard.MOVE_AXIS, CascadeBoard.MOVE_LINE, CascadeBoard.MOVE_OFFSET)
	var points: Array = []
	var more: bool = resolver.begin(board, _colors())
	while more:
		resolver.remove_matches()
		points.append(system.add(resolver.score_step))
		resolver.refill()
		more = resolver.advance()
	_check(points == [30, 45, 60] and system.score == 135, "a cascade: 30, 30 x 1.5, 30 x 2")


func _test_level_complete_waits() -> void:
	var game: Game = await _create_game()
	for target: int in [1, 30, 31, 75, 135]:
		game.score_system.target_score = target
		game._resolver = BoardResolver.new(CascadeBoard.ScriptedGenerator.new(CascadeBoard.SPAWN))
		game.show_board(CascadeBoard.create())
		var at_end: Array = []
		var listener: Callable = func(state: int) -> void:
			if state == S.LEVEL_COMPLETE:
				at_end.append([game.score_system.score, MatchFinder.find_matches(game.board).is_empty(),
						game._resolver.cascade_step])
		game.state_changed.connect(listener)
		game.input_controller.line_released.emit(CascadeBoard.MOVE_AXIS, CascadeBoard.MOVE_LINE, 1.0)
		game.state_changed.disconnect(listener)
		_check(at_end == [[135, true, 2]], "target %d: LEVEL COMPLETE only on the stable board, after all 135" % target)
	game.free()


func _test_cascade_limit() -> void:
	var game: Game = await _create_game()
	var states: Array = []
	game.state_changed.connect(func(state: int) -> void: states.append(S.find_key(state)))
	game.score_system.target_score = 1
	game._resolver = BoardResolver.new(CascadeBoard.ScriptedGenerator.new(CascadeBoard.SPAWN))
	game._resolver.max_cascade_steps = 1
	game.show_board(CascadeBoard.create())
	states.clear()
	game.input_controller.line_released.emit(CascadeBoard.MOVE_AXIS, CascadeBoard.MOVE_LINE, 1.0)
	var unstable: bool = not MatchFinder.find_matches(game.board).is_empty()
	_check(game.state == S.CASCADE_LIMIT and unstable and states[-1] == "CASCADE_LIMIT"
			and not states.has("READY") and not states.has("LEVEL_COMPLETE") and not states.has("NO_MOVES"),
			"the limit: CASCADE_LIMIT, not READY, though the target is reached")
	_check(game.hud._message.visible and game.hud._message_label.text.begins_with("CASCADE LIMIT"),
			"the limit is shown over the board")
	var text: String = game.board.to_debug_string()
	game.input_controller.line_released.emit(MoveSystem.Axis.HORIZONTAL, 0, 1.0)
	_press(game, Vector2i(0, 0))
	_move(game, Vector2i(0, 0), Vector2(1.2, 0))
	_check(game.state == S.CASCADE_LIMIT and game.board.to_debug_string() == text, "no move is taken")
	game.input_controller.cancel()
	game._resolver.max_cascade_steps = BoardResolver.DEFAULT_MAX_CASCADE_STEPS
	game.restart()
	_check(game.state == S.READY and game.score_system.score == 0 and not game._resolver.limit_reached
			and MatchFinder.find_matches(game.board).is_empty() and MoveSystem.has_possible_move(game.board),
			"Restart after the limit: a new stable board and READY")
	var moves: Array[MoveSystem.Move] = MoveSystem.find_possible_moves(game.board, 1)
	game.input_controller.line_released.emit(moves[0].axis, moves[0].line, float(moves[0].offset))
	_check(game.score_system.score > 0 and game.state in [S.READY, S.NO_MOVES, S.LEVEL_COMPLETE],
			"and the game goes on")
	game.free()


# ------------------------------------------------------------ helpers

func _resolve(rows: Array) -> BoardResolver:
	return _resolve_board(BoardSerializer.from_data({"rows": rows}))


func _resolve_board(board: BoardModel) -> BoardResolver:
	assert(board != null)
	var resolver: BoardResolver = BoardResolver.new(CascadeBoard.ScriptedGenerator.new(["L"] as Array[String]))
	resolver.super_system.enabled_colors = []
	resolver.begin(board, _colors())
	resolver.remove_matches()
	return resolver


func _points(resolver: BoardResolver) -> int:
	return ScoreSystem.new(ScoreConfig.new(), 1).points_for(resolver.score_step)


func _colors() -> Array[Tile.AppleColor]:
	var colors: Array[Tile.AppleColor] = []
	colors.assign(Tile.AppleColor.values().slice(0, 6))
	return colors


func _create_game() -> Game:
	var game: Game = load("res://scenes/main.tscn").instantiate()
	game.cascade_diagnostics = false
	root.add_child(game)
	await process_frame
	await process_frame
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
