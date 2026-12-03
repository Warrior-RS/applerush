extends SceneTree
## Run: godot --headless --path . --script res://tests/test_levels_6_10.gd
##
## Levels 6-10: stones, ice, the worm, worm and ice, and the exam. Their first appearance
## is controlled, the starts are checked with MoveFinder, every level can be won, and the
## tutorial hints are ended by the actions they talk about.

const S: Dictionary = GameStateMachine.State
const C: Dictionary = Tile.AppleColor
const ROW: MoveSystem.Axis = MoveSystem.Axis.HORIZONTAL
const COLUMN: MoveSystem.Axis = MoveSystem.Axis.VERTICAL

var _failures: int = 0


func _initialize() -> void:
	_run()


func _run() -> void:
	_test_first_appearance()
	_test_exam_uses_known_rules()
	await _test_level_6_stone()
	await _test_level_7_ice()
	await _test_level_8_worm()
	await _test_level_9_worm_and_ice()
	await _test_finder_on_starts()
	await _test_passable()
	await _test_progression()
	print("RESULT: ", "PASS" if _failures == 0 else "FAIL (%d)" % _failures)
	quit(0 if _failures == 0 else 1)


func _level(id: int) -> LevelConfig:
	return LevelConfig.load_from_file(LevelCatalog.path_of(id))


## Stones from 6, ice and BLUE from 7, the worm from 8; nothing earlier, no ice on 8.
func _test_first_appearance() -> void:
	var first: Dictionary = {}
	for id: int in range(1, 11):
		var level: LevelConfig = _level(id)
		for kind: String in ["STONE", "FROZEN", "WORM"]:
			if kind in level.debuffs_enabled and not first.has(kind):
				first[kind] = id
		if C.BLUE in level.colors and not first.has("BLUE"):
			first["BLUE"] = id
	var eight: LevelConfig = _level(8)
	_check(first == {"STONE": 6, "FROZEN": 7, "BLUE": 7, "WORM": 8} and "FROZEN" not in eight.debuffs_enabled
			and eight.frozen_blue_chance == 0.0, "first stone on 6, first ice (and BLUE) on 7, first worm on 8, no ice on 8: %s" % [first])
	var introduced: Array = []
	for id: int in range(6, 11):
		introduced.append(_level(id).tutorial.get("introduces", []))
	_check(introduced == [["STONE", "SUPER_BEIGE"], ["FREEZE"], ["WORM"], [], []], "each level introduces one thing, BEIGE with the stones")


func _test_exam_uses_known_rules() -> void:
	var known_supers: Dictionary = {}
	var known_debuffs: Dictionary = {}
	for id: int in range(1, 10):
		for color: int in _level(id).supers_enabled:
			known_supers[color] = true
		for kind: String in _level(id).debuffs_enabled:
			known_debuffs[kind] = true
	var exam: LevelConfig = _level(10)
	_check(exam.supers_enabled.all(func(c: int) -> bool: return known_supers.has(c)) and exam.supers_enabled.size() <= 3
			and exam.debuffs_enabled.all(func(k: String) -> bool: return known_debuffs.has(k)) and exam.debuffs_enabled.size() == 3,
			"Level 10: stones, ice and a worm, and only SUPER apples seen before (%d of 9)" % exam.supers_enabled.size())


func _test_level_6_stone() -> void:
	var game: Game = await _create_game(6)
	var board: BoardModel = game.board
	var splits: bool = false
	for cell: Vector2i in _cells(board, func(t: Tile) -> bool: return t.kind == Tile.TileKind.STONE):
		for color: int in game.level.colors:
			var copy: BoardModel = board.copy()
			copy.set_tile(cell.x, cell.y, Tile.new(color))
			for group: MatchGroup in MatchFinder.find_matches(copy):
				splits = splits or cell in group.cells
	var tutorial: TutorialController = game.tutorial
	var points: bool = tutorial.current_step().id == "l6_stone" and _sorted(tutorial.pointer_cells) == _sorted(
			_cells(board, func(t: Tile) -> bool: return t.kind == Tile.TileKind.STONE)) and tutorial.pointer_cells.size() == 4
	_check(splits and MatchFinder.find_matches(board).is_empty(),
			"Level 6 starts with a stone that splits a group: an apple in its place would make one")
	_play_any(game)
	_check(points and game.save_manager.is_tutorial_done("l6_stone") and tutorial.current_step().get("id") == "l6_beige",
			"the stone hint lights the 4 stones; after a move the BEIGE step comes")
	game.free()


func _test_level_7_ice() -> void:
	var game: Game = await _create_game(7)
	var tutorial: TutorialController = game.tutorial
	var ice: Array = _cells(game.board, func(t: Tile) -> bool: return t.frozen)
	var shown: bool = tutorial.current_step().id == "l7_ice" and _sorted(tutorial.pointer_cells) == _sorted(ice) and ice.size() == 3
	var blue_only: bool = ice.all(func(c: Vector2i) -> bool: return game.board.get_tile(c.x, c.y).color == C.BLUE)
	_play_any(game)
	var waits: bool = tutorial.current_step().get("id") == "l7_ice"
	game.restart()
	var text: String = game.board.to_debug_string()
	var cell: Vector2i = _cells(game.board, func(t: Tile) -> bool: return t.frozen)[0]
	_gesture(game, Vector2i(0 if cell.x != 0 else 1, cell.y), Vector2(1, 0))
	var held: bool = game.board.to_debug_string() == text and game.board_view.get_flashed_cells().has(cell)
	var done: bool = game.save_manager.is_tutorial_done("l7_ice") and tutorial.current_step().get("id") == "l7_free"
	_check(shown and blue_only, "Level 7: ice only on BLUE apples, all lit by the hint")
	_check(waits and held and done, "a plain move does not end the ice hint; dragging the frozen row is refused, the ice flashes, and that ends it")
	var with_ice: bool = false
	for move: MoveSystem.Move in MoveSystem.find_possible_moves(game.board):
		var shifted: BoardModel = game.board.copy()
		MoveSystem.shift_line(shifted, move.axis, move.line, move.offset)
		for group: MatchGroup in MatchFinder.find_matches(shifted):
			with_ice = with_ice or group.cells.any(func(c: Vector2i) -> bool: return shifted.get_tile(c.x, c.y).frozen)
	_play_any(game)
	_check(with_ice and game.save_manager.is_tutorial_done("l7_free"), "a free move exists, also one that takes ice away with a group; a move ends the step")
	game.free()


func _test_level_8_worm() -> void:
	var game: Game = await _create_game(8)
	var worm: WormConnection = game.board.get_worms()[0]
	var a: Vector2i = game.board.find_cell(worm.source)
	var b: Vector2i = game.board.find_cell(worm.target)
	var apart: bool = absi(a.x - b.x) >= 2 and absi(a.y - b.y) >= 2 and worm.source.color != C.BLUE and worm.target.color != C.BLUE
	var rows: MoveRules.Options = MoveRules.evaluate(game.board, ROW, a.y)
	var both_ways: bool = rows.back < 0 and rows.forward > 0 and rows.lines == _ints([mini(a.y, b.y), maxi(a.y, b.y)])
	var tutorial: TutorialController = game.tutorial
	var points: bool = tutorial.current_step().id == "l8_worm" and _sorted(tutorial.pointer_cells) == _sorted([a, b])
	# From either end: both rows move, the drag stops where an end meets the edge.
	var seen: Array = []
	for start: Vector2i in [a, b]:
		_press(game, start)
		for part: int in range(1, 11):
			_move(game, start, Vector2(0.9 * part, 0))
		seen.append([game.board_view._moved_lines.duplicate(), game.board_view._moved_offset])
		game.input_controller.cancel()
	var stop: float = float(rows.forward)
	var ends: bool = seen == [[rows.lines, stop], [rows.lines, stop]]
	# A move of one free line first: not what the hint asks for.
	var single: MoveSystem.Move = null
	for move: MoveSystem.Move in MoveSystem.find_possible_moves(game.board):
		if MoveRules.evaluate(game.board, move.axis, move.line).lines.size() == 1 and single == null:
			single = move
	game.input_controller.line_released.emit(single.axis, single.line, float(single.offset))
	var waits: bool = tutorial.current_step().get("id") == "l8_worm"
	game.restart()
	var joined: MoveSystem.Move = null
	for move: MoveSystem.Move in MoveSystem.find_possible_moves(game.board):
		if MoveRules.evaluate(game.board, move.axis, move.line).lines.size() > 1:
			joined = move
	game.input_controller.line_released.emit(joined.axis, joined.line, float(joined.offset))
	_check(apart and both_ways, "Level 8: one worm between non-BLUE apples in rows and columns apart, free to move both ways")
	_check(points and ends, "the hint lights the two ends; from either end both rows move and stop at the edge (%s)" % [seen])
	_check(waits and game.save_manager.is_tutorial_done("l8_worm") and not "FROZEN" in game.level.debuffs_enabled,
			"a move of one line does not end the worm hint, a move of the joined lines does; no ice on this level")
	game.free()


func _test_level_9_worm_and_ice() -> void:
	var game: Game = await _create_game(9)
	var frozen_system: MoveRules.Options = null
	for axis: MoveSystem.Axis in [ROW, COLUMN]:
		for line: int in MoveRules.line_count(game.board, axis):
			var options: MoveRules.Options = MoveRules.evaluate(game.board, axis, line)
			if options.lines.size() > 1 and options.verdict == MoveRules.Verdict.FROZEN:
				frozen_system = options
	var tutorial: TutorialController = game.tutorial
	var lit: bool = tutorial.current_step().id == "l9_both" and not tutorial.pointer_cells.is_empty()
	# Ice outside the joined lines first: refused too, but not what the hint is about.
	var lone: Array = []
	for cell: Vector2i in _cells(game.board, func(t: Tile) -> bool: return t.frozen):
		for axis: MoveSystem.Axis in [ROW, COLUMN]:
			var line: int = cell.y if axis == ROW else cell.x
			if lone.is_empty() and MoveRules.evaluate(game.board, axis, line).lines.size() == 1:
				lone = [axis, line, cell]
	var lone_waits: bool = not lone.is_empty()
	if lone_waits:
		var lone_start: Vector2i = MoveRules.line_cell(lone[0], lone[1], 3 if lone[0] == ROW else 2)
		_gesture(game, lone_start, Vector2(1, 0) if lone[0] == ROW else Vector2(0, 1))
		lone_waits = tutorial.current_step().get("id") == "l9_both" and game.board_view.get_flashed_cells().has(lone[2])
	var text: String = game.board.to_debug_string()
	var refused: Array = []
	for line: int in frozen_system.lines:
		var start: Vector2i = MoveRules.line_cell(frozen_system.axis, line, 3)
		var cells: Vector2 = Vector2(1, 0) if frozen_system.axis == ROW else Vector2(0, 1)
		_gesture(game, start, cells)
		refused.append(game.board.to_debug_string() == text and not game.board_view.get_flashed_cells().is_empty())
	_check(frozen_system != null and lit and lone_waits,
			"Level 9 starts with ice in lines joined by the worm; the hint lights ice and ends; lone ice does not end the hint")
	_check(refused == [true, true] and game.save_manager.is_tutorial_done("l9_both") and MoveSystem.has_possible_move(game.board),
			"dragging either joined line is refused and the ice flashes: no way around it; other moves remain")
	game.free()


## Every start, for several sessions: no group, MoveFinder finds moves, every one of them is
## allowed by MoveRules and makes a group, the first move found is a real one.
func _test_finder_on_starts() -> void:
	var wrong: Array = []
	for seed_value: int in [1, 2, 3, 4, 5]:
		var game: Game = await _create_game(6, seed_value, "off")
		game.level_manager.dev_bypass = true
		for id: int in range(6, 11):
			game.level_manager.load_level(id)
			var board: BoardModel = game.board
			var moves: Array[MoveSystem.Move] = MoveSystem.find_possible_moves(board)
			var ok: bool = MatchFinder.find_matches(board).is_empty() and not moves.is_empty()
			ok = ok and MoveSystem.has_possible_move(board) and not MoveFinder.is_dead(board)
			for move: MoveSystem.Move in moves:
				ok = ok and MoveRules.evaluate(board, move.axis, move.line).allows(move.offset)
				ok = ok and not MoveSystem.find_matches_after_shift(board, move.axis, move.line, move.offset).is_empty()
			ok = ok and board.get_worms().all(func(w: WormConnection) -> bool: return w.source.color != C.BLUE and w.target.color != C.BLUE)
			if not ok:
				wrong.append([seed_value, id])
		game.free()
	_check(wrong.is_empty(), "MoveFinder on the starts of levels 6-10 (5 sessions): moves found, all allowed, all make groups %s" % [wrong])


func _test_passable() -> void:
	var results: Array = []
	for id: int in range(6, 11):
		var game: Game = await _create_game(id, 200 + id, "off")
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		rng.seed = id
		var moves: int = 0
		var blue_worm: bool = false
		while game.state != S.LEVEL_COMPLETE and moves < 600:
			if game.state != S.READY:
				game.restart()
			var possible: Array[MoveSystem.Move] = MoveSystem.find_possible_moves(game.board)
			var move: MoveSystem.Move = possible[rng.randi_range(0, possible.size() - 1)]
			game.input_controller.line_released.emit(move.axis, move.line, float(move.offset))
			moves += 1
			blue_worm = blue_worm or game.board.get_worms().any(func(w: WormConnection) -> bool: return w.source.color == C.BLUE or w.target.color == C.BLUE)
		results.append([id, game.state == S.LEVEL_COMPLETE, moves, blue_worm])
		game.free()
	_check(results.all(func(r: Array) -> bool: return r[1] and not r[3]), "levels 6-10 can be won by ordinary moves: %s" % [results])


func _test_progression() -> void:
	var game: Game = await _create_game(6)
	for id: int in range(1, 6):
		game.level_manager.progression.complete(id, 100)
	game.level_manager.load_level(6)
	var visited: Array = [game.level.id]
	for step: int in 4:
		_complete(game)
		game.hud.press_action("Next level")
		visited.append(game.level.id)
	_complete(game)
	var done: bool = range(1, 11).all(func(id: int) -> bool: return game.level_manager.progression.is_completed(id))
	_check(visited == [6, 7, 8, 9, 10] and done and game.hud.get_action_texts() == (["Restart", "Levels"] as Array[String])
			and game.hud._detail_label.text.ends_with("mini-campaign complete: the last level"),
			"progression 6 to 10; Level 10 ends the mini-campaign")
	game.free()


# ------------------------------------------------------------ helpers

func _cells(board: BoardModel, accepts: Callable) -> Array:
	var result: Array = []
	for row: int in board.get_height():
		for col: int in board.get_width():
			var tile: Tile = board.get_tile(col, row)
			if tile != null and accepts.call(tile):
				result.append(Vector2i(col, row))
	return result


func _sorted(cells: Array) -> Array:
	var result: Array = cells.duplicate()
	result.sort()
	return result


func _ints(list: Array) -> Array[int]:
	var result: Array[int] = []
	result.assign(list)
	return result


func _play_any(game: Game) -> void:
	var moves: Array[MoveSystem.Move] = MoveSystem.find_possible_moves(game.board, 1)
	game.input_controller.line_released.emit(moves[0].axis, moves[0].line, float(moves[0].offset))


func _complete(game: Game) -> void:
	game.score_system.target_score = 1
	for i: int in 5:
		if game.state != S.READY:
			return
		_play_any(game)


func _create_game(level_id: int, seed_value: int = 77, tutorial: String = "on") -> Game:
	var game: Game = load("res://scenes/main.tscn").instantiate()
	game.cascade_diagnostics = false
	game.fixed_seed = seed_value
	game.save_path = ""
	game.tutorial_enabled = tutorial
	game.start_screen = "game"
	game.level = _level(level_id)
	root.add_child(game)
	await process_frame
	await process_frame
	game.resolve_pause = 0.0
	game.board_view.snap_duration = 0.0
	game.board_view.rollback_duration = 0.0
	game.board_view.set_resolve_durations(0.0)
	return game


func _gesture(game: Game, cell: Vector2i, cells: Vector2) -> void:
	_press(game, cell)
	_move(game, cell, cells * 0.5)
	_move(game, cell, cells)
	var event: InputEventMouseButton = InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = game.board_view.cell_to_screen(cell) + cells * game.board_view.get_cell_size()
	event.pressed = false
	root.push_input(event, true)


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
