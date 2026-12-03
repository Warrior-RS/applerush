extends SceneTree
## Run: godot --headless --path . --script res://tests/test_restart.gd
##
## Level config, Restart from every state, NO_MOVES.
## "ERROR: LevelConfig" messages are expected: wrong configs are tried on purpose.

const CascadeBoard: GDScript = preload("res://tests/cascade_test_board.gd")
const GOOD: Dictionary = {
	"id": 2, "mode": "test", "width": 9, "height": 7,
	"colors": ["RED", "CYAN", "GREEN", "BROWN", "BEIGE"],
	"supers_enabled": [], "target_score": 50,
}

var _failures: int = 0


func _initialize() -> void:
	_run()


func _run() -> void:
	_test_level_001()
	_test_wrong_configs()
	await _test_other_level()
	await _test_super_disabled()
	await _test_missing_level()
	await _test_restart_idle()
	await _test_restart_after_score()
	await _test_restart_after_complete()
	await _test_restart_in_motion()
	await _test_restart_by_touch()
	await _test_no_moves()
	await _test_long_session()
	print("RESULT: ", "PASS" if _failures == 0 else "FAIL (%d)" % _failures)
	quit(0 if _failures == 0 else 1)


func _test_level_001() -> void:
	var level: LevelConfig = LevelConfig.load_from_file("res://levels/level_001.json")
	_check(level != null and level.id == 1 and level.mode == "prototype", "level_001 id and mode")
	# 0.3.8: the target of Level 1 was tuned (docs/balance_0.3.8.md).
	_check(level.width == 8 and level.height == 6 and level.target_score == 1800,
			"level_001 size and target")
	_check(level.colors == [Tile.AppleColor.RED, Tile.AppleColor.CYAN, Tile.AppleColor.LIME,
			Tile.AppleColor.GREEN, Tile.AppleColor.BROWN, Tile.AppleColor.BEIGE]
			# 0.3.6: Level 1 teaches moves only; the first SUPER comes on Level 3 (owner's decision).
			and level.supers_enabled.is_empty(), "level_001 colors and no SUPER")


func _test_wrong_configs() -> void:
	_check(LevelConfig.parse(JSON.stringify(GOOD), "test") != null, "good config is accepted")
	_check(LevelConfig.parse("{ nonsense", "test") == null, "broken JSON")
	_check(LevelConfig.parse("[]", "test") == null, "not an object")
	_check(LevelConfig.load_from_file("res://levels/none.json") == null, "missing file")
	for change: Array in [["width", 0], ["height", -1], ["width", 2.5], ["height", "6"],
			["id", null], ["mode", 5], ["target_score", 0], ["colors", []], ["colors", "RED"],
			["colors", ["PINK"]], ["colors", [1]], ["supers_enabled", ["PINK"]],
			["supers_enabled", ["STONE"]], ["supers_enabled", null]]:
		var data: Dictionary = GOOD.duplicate(true)
		data[change[0]] = change[1]
		_check(LevelConfig.parse(JSON.stringify(data), "test") == null, "wrong %s: %s" % change)
	for key: String in GOOD:
		var data: Dictionary = GOOD.duplicate(true)
		data.erase(key)
		_check(LevelConfig.parse(JSON.stringify(data), "test") == null, "no %s" % key)


func _test_other_level() -> void:
	var game: Game = await _create_game(LevelConfig.parse(JSON.stringify(GOOD), "test"))
	game.resolve_pause = 0.0
	_check(game.board.get_width() == 9 and game.board.get_height() == 7, "9x7 from the config")
	_check(game.get_node("%ScoreLabel").text == "Score: 0 / 50", "target from the config")
	var only_allowed: bool = true
	for i: int in 10:
		game.restart()
		while game.state == Game.State.READY:
			_play_any_move(game)
			for tile: Tile in _tiles(game.board):
				only_allowed = only_allowed and tile.color in game.level.colors
	_check(only_allowed, "new apples have only the colors of the config")
	_check(game.state == Game.State.LEVEL_COMPLETE, "the level ends at its own target")
	_check(game.get_global_rect().encloses(Rect2(game.board_view.cell_to_screen(Vector2i.ZERO),
			game.board_view.cell_to_screen(Vector2i(8, 6))
			- game.board_view.cell_to_screen(Vector2i.ZERO))), "9x7 fits the screen")
	game.free()


func _test_super_disabled() -> void:
	for enabled: bool in [false, true]:
		var data: Dictionary = GOOD.duplicate(true)
		data["colors"] = ["RED", "CYAN", "LIME", "GREEN", "BROWN", "BEIGE"]
		data["supers_enabled"] = ["LIME"] if enabled else []
		var game: Game = await _create_game(LevelConfig.parse(JSON.stringify(data), "test"))
		game.show_board(CascadeBoard.from_rows(
				["L L C L", "R G L B", "C E B R"] as Array[String]))
		game.input_controller.line_released.emit(MoveSystem.Axis.VERTICAL, 2, -1.0)
		var supers: int = game.board.to_debug_string().count("*")
		_check(supers == (1 if enabled else 0), "4 LIME with supers_enabled %s" % [data["supers_enabled"]])
		game.free()


func _test_missing_level() -> void:
	var game: Game = load("res://scenes/main.tscn").instantiate()
	game.level_path = "res://levels/none.json"
	root.add_child(game)
	await process_frame
	_press(Vector2(900, 500))
	_check(game.board == null and game.get_node("%StateLabel").text == "LEVEL CONFIG ERROR",
			"game without a level shows an error and does not crash")
	game.free()


func _test_restart_idle() -> void:
	var game: Game = await _create_game()
	var fresh: int = 0
	var different: int = 0
	for i: int in 50:
		var old: BoardModel = game.board
		var text: String = old.to_debug_string()
		_click_restart(game)
		if _is_fresh(game) and old != game.board and _tiles(old).is_empty():
			fresh += 1
		if game.board.to_debug_string() != text:
			different += 1
	_check(fresh == 50, "50 restarts in READY: valid board, old model cleared")
	_check(different == 50, "every time another board")
	_check(game.board_view.find_children("*", "Node2D", true, false).size() == 48,
			"no tiles are left behind")
	game.free()


func _test_restart_after_score() -> void:
	var game: Game = await _create_game()
	game.resolve_pause = 0.0
	var fresh: int = 0
	var scored: int = 0
	for i: int in 20:
		_play_any_move(game)
		if game.score_system.score > 0:
			scored += 1
		_click_restart(game)
		if _is_fresh(game):
			fresh += 1
	_check(scored == 20 and fresh == 20, "20 restarts after a scored move")

	fresh = 0
	for i: int in 20:
		_start_cascade(game)
		var cascaded: bool = game._resolver.cascade_step == 2 and game.score_system.score == 135
		_click_restart(game)
		if cascaded and _is_fresh(game):
			fresh += 1
	_check(fresh == 20, "20 restarts after a cascade")
	game.free()


func _test_restart_after_complete() -> void:
	var game: Game = await _create_game()
	game.resolve_pause = 0.0
	game.score_system.target_score = 100
	var fresh: int = 0
	for i: int in 20:
		_start_cascade(game)
		var complete: bool = game.state == Game.State.LEVEL_COMPLETE and _message(game) == "LEVEL COMPLETE"
		_click_restart(game)
		if complete and _is_fresh(game):
			fresh += 1
	_check(fresh == 20, "20 restarts after LEVEL COMPLETE")
	_play_any_move(game)
	_check(game.score_system.score > 0, "the game can be played again")
	game.free()


## Restart in the middle of every phase; nothing of the old move may come later.
func _test_restart_in_motion() -> void:
	var game: Game = await _create_game()
	game.board_view.snap_duration = 0.12
	for repeat: int in 3:
		for phase: String in ["DRAGGING", "SNAPPING", "ROLLBACK", "gaps", "cascade"]:
			var valid: bool = phase in ["gaps", "cascade"]
			game._resolver = BoardResolver.new(CascadeBoard.ScriptedGenerator.new(CascadeBoard.SPAWN))
			game.show_board(CascadeBoard.create())
			var cell: Vector2i = Vector2i(2, 1) if valid else Vector2i(0, 0)
			var to: Vector2 = Vector2(0, 1.3) if valid else Vector2(1.3, 0)
			if not valid:
				game.show_board(CascadeBoard.from_rows(
						["R C L G", "G B E R", "C L G B"] as Array[String]))
			_press(game.board_view.cell_to_screen(cell))
			_move(game.board_view.cell_to_screen(cell) + to * game.board_view.get_cell_size())
			var reached: bool = game.state == Game.State.DRAGGING
			if phase == "DRAGGING":
				game.restart_button.pressed.emit()
			else:
				_release(game.board_view.cell_to_screen(cell) + to * game.board_view.get_cell_size())
				reached = await _wait_for_phase(game, phase)
				_click_restart(game)
			var ok: bool = reached and _is_fresh(game)
			var tiles: Array[Tile] = _tiles(game.board)
			_release(game.board_view.cell_to_screen(cell))
			await create_timer(0.8).timeout
			_check(ok and _is_fresh(game) and _tiles(game.board) == tiles,
					"restart in %s (%d)" % [phase, repeat + 1])

	var fresh: bool = true
	game.board_view.snap_duration = 0.0
	for i: int in 10:
		_play_any_move(game)
		for j: int in i:
			await process_frame
		_click_restart(game)
		_click_restart(game)
		fresh = fresh and _is_fresh(game)
	_check(fresh, "10 double restarts at different moments of a resolve")
	game.free()


func _wait_for_phase(game: Game, phase: String) -> bool:
	var started: int = Time.get_ticks_msec()
	while Time.get_ticks_msec() - started < 3000:
		match phase:
			"SNAPPING":
				if game.state == Game.State.SNAPPING:
					return true
			"ROLLBACK":
				if game.state == Game.State.ROLLBACK:
					return true
			"gaps":
				if game.state == Game.State.MATCH_REMOVAL and "." in game.board.to_debug_string():
					return true
			"cascade":
				if game.is_resolving() and game._resolver.cascade_step == 1:
					return true
		await process_frame
	return false


## One finger drags, another presses Restart.
func _test_restart_by_touch() -> void:
	var game: Game = await _create_game()
	var from: Vector2 = game.board_view.cell_to_screen(Vector2i(3, 2))
	var event: InputEvent = InputEventScreenTouch.new()
	event.pressed = true
	event.position = from
	root.push_input(event, true)
	event = InputEventScreenDrag.new()
	event.position = from + Vector2(200, 0)
	root.push_input(event, true)
	_check(game.state == Game.State.DRAGGING, "a finger drags")
	_click_restart(game)
	_check(_is_fresh(game), "Restart during a touch drag")
	var tiles: Array[Tile] = _tiles(game.board)
	event = InputEventScreenDrag.new()
	event.position = from + Vector2(400, 0)
	root.push_input(event, true)
	event = InputEventScreenTouch.new()
	event.position = from + Vector2(400, 0)
	root.push_input(event, true)
	_check(_is_fresh(game) and _tiles(game.board) == tiles, "the old finger does nothing")
	game.free()


func _test_no_moves() -> void:
	var game: Game = await _create_game()
	game.resolve_pause = 0.0
	var spawn: Array[String] = ["L", "E", "G"]
	for i: int in 10:
		game._resolver = BoardResolver.new(CascadeBoard.ScriptedGenerator.new(spawn))
		game.show_board(CascadeBoard.from_rows(["R R C", "L G R", "B E B"] as Array[String]))
		game.input_controller.line_released.emit(MoveSystem.Axis.HORIZONTAL, 1, 1.0)
		var text: String = game.board.to_debug_string()
		var ok: bool = game.state == Game.State.NO_MOVES and _message(game) == "NO MOVES"
		ok = ok and not MoveSystem.has_possible_move(game.board) and game.score_system.score == 30
		ok = ok and game.get_node("%StateLabel").text == "NO MOVES"
		ok = ok and not game.input_controller.enabled
		_press(game.board_view.cell_to_screen(Vector2i(0, 0)))
		_move(game.board_view.cell_to_screen(Vector2i(1, 0)))
		_release(game.board_view.cell_to_screen(Vector2i(1, 0)))
		ok = ok and game.board.to_debug_string() == text and game.state == Game.State.NO_MOVES
		_click_restart(game)
		if i == 0 or not ok or not _is_fresh(game):
			_check(ok, "no moves left: NO MOVES is shown, input is blocked, no shuffle")
			_check(_is_fresh(game), "Restart after NO MOVES")

	game._resolver = BoardResolver.new(CascadeBoard.ScriptedGenerator.new(spawn))
	game.score_system.target_score = 30
	game.show_board(CascadeBoard.from_rows(["R R C", "L G R", "B E B"] as Array[String]))
	game.input_controller.line_released.emit(MoveSystem.Axis.HORIZONTAL, 1, 1.0)
	_check(game.state == Game.State.LEVEL_COMPLETE and _message(game) == "LEVEL COMPLETE",
			"reached target wins even without moves")
	game.free()


## Plays, restarts now and then; every state must agree with the board.
func _test_long_session() -> void:
	var game: Game = await _create_game()
	game.resolve_pause = 0.0
	var wrong: int = 0
	var complete: int = 0
	for i: int in 150:
		if game.state != Game.State.READY or i % 13 == 0:
			_click_restart(game)
			if not _is_fresh(game):
				wrong += 1
		_play_any_move(game)
		match game.state:
			Game.State.READY:
				if not MoveSystem.has_possible_move(game.board) or game.score_system.is_target_reached():
					wrong += 1
			Game.State.LEVEL_COMPLETE:
				complete += 1
				if not game.score_system.is_target_reached():
					wrong += 1
			Game.State.NO_MOVES:
				if MoveSystem.has_possible_move(game.board):
					wrong += 1
			_:
				wrong += 1
		if not MatchFinder.find_matches(game.board).is_empty() or not _view_matches(game):
			wrong += 1
	_check(wrong == 0 and complete > 0, "150 moves with restarts (%d levels completed)" % complete)
	game.free()


func _create_game(level: LevelConfig = null) -> Game:
	var game: Game = load("res://scenes/main.tscn").instantiate()
	game.level = level
	game.cascade_diagnostics = false
	root.add_child(game)
	await process_frame
	await process_frame
	game.board_view.snap_duration = 0.0
	game.board_view.set_resolve_durations(0.0)
	return game


## Everything Restart promises.
func _is_fresh(game: Game) -> bool:
	return (game.state == Game.State.READY and game.input_controller.enabled
			and not game.input_controller.is_dragging()
			and game.board.get_width() == game.level.width
			and game.board.get_height() == game.level.height
			and MatchFinder.find_matches(game.board).is_empty()
			and MoveSystem.has_possible_move(game.board)
			and game.score_system.score == 0
			and game.get_node("%ScoreLabel").text
					== "Score: 0 / %d" % game.score_system.target_score
			and game.get_node("%StateLabel").text == "READY"
			and _message(game).is_empty()
			and game._resolver.cascade_step == 0 and game._resolver.matches.is_empty()
			and game.current_matches.is_empty()
			and game.board_view.get_highlighted_cells().is_empty()
			and _view_matches(game))


func _view_matches(game: Game) -> bool:
	for row: int in game.board.get_height():
		for col: int in game.board.get_width():
			var cell: Vector2i = Vector2i(col, row)
			var tile: Tile = game.board.get_tile(col, row)
			var tile_view: TileView = game.board_view.get_tile_view(cell)
			if tile == null or tile_view == null or tile_view.highlighted:
				return false
			if tile_view.color != tile.color or tile_view.kind != tile.kind:
				return false
			var place: Vector2 = tile_view.get_global_transform_with_canvas().origin
			if place.distance_to(game.board_view.cell_to_screen(cell)) > 0.1:
				return false
	return true


func _message(game: Game) -> String:
	return game.get_node("%MessageLabel").text if game.get_node("%Message").is_visible_in_tree() else ""


func _tiles(board: BoardModel) -> Array[Tile]:
	var tiles: Array[Tile] = []
	for row: int in board.get_height():
		for col: int in board.get_width():
			if board.get_tile(col, row) != null:
				tiles.append(board.get_tile(col, row))
	return tiles


func _start_cascade(game: Game) -> void:
	game._resolver = BoardResolver.new(CascadeBoard.ScriptedGenerator.new(CascadeBoard.SPAWN))
	game.show_board(CascadeBoard.create())
	game.input_controller.line_released.emit(CascadeBoard.MOVE_AXIS, CascadeBoard.MOVE_LINE,
			float(CascadeBoard.MOVE_OFFSET))


func _play_any_move(game: Game) -> void:
	for axis: MoveSystem.Axis in MoveSystem.Axis.values():
		var horizontal: bool = axis == MoveSystem.Axis.HORIZONTAL
		for line: int in (game.board.get_height() if horizontal else game.board.get_width()):
			for offset: int in range(1, game.board.get_width() if horizontal else game.board.get_height()):
				if not MoveSystem.find_matches_after_shift(game.board, axis, line, offset).is_empty():
					game.input_controller.line_released.emit(axis, line, float(offset))
					return


func _click_restart(game: Game) -> void:
	var position: Vector2 = game.restart_button.get_global_rect().get_center()
	_press(position)
	_release(position)


func _press(position: Vector2) -> void:
	_button(position, true)


func _release(position: Vector2) -> void:
	_button(position, false)


func _button(position: Vector2, pressed: bool) -> void:
	var event: InputEventMouseButton = InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.position = position
	root.push_input(event, true)


func _move(position: Vector2) -> void:
	var event: InputEventMouseMotion = InputEventMouseMotion.new()
	event.button_mask = MOUSE_BUTTON_MASK_LEFT
	event.position = position
	root.push_input(event, true)


func _check(ok: bool, label: String) -> void:
	print("ok   " if ok else "FAIL ", label)
	if not ok:
		_failures += 1
