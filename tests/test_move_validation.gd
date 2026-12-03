extends SceneTree
## Run: godot --headless --path . --script res://tests/test_move_validation.gd
##
## Plays moves through the main scene: valid ones stay, invalid ones are rolled back.

const ROW: MoveSystem.Axis = MoveSystem.Axis.HORIZONTAL
const COLUMN: MoveSystem.Axis = MoveSystem.Axis.VERTICAL
const ROWS: Array = ["R R C L* G", "B E R C B", "L G E B C"]
const START: Vector2i = Vector2i(2, 1)
const COLORS: Dictionary[String, Tile.AppleColor] = {
	"R": Tile.AppleColor.RED,
	"C": Tile.AppleColor.CYAN,
	"L": Tile.AppleColor.LIME,
	"G": Tile.AppleColor.GREEN,
	"B": Tile.AppleColor.BROWN,
	"E": Tile.AppleColor.BEIGE,
}

var _failures: int = 0
var _game: Game
var _view: BoardView
var _states: Array = []
var _settled: BoardModel
var _settled_shown: bool = false
var _snapped: bool = false


func _initialize() -> void:
	_run()


func _run() -> void:
	_game = load("res://scenes/main.tscn").instantiate()
	root.add_child(_game)
	await process_frame
	await process_frame
	_view = _game.board_view
	_game.state_changed.connect(_on_state_changed)
	_game.resolve_pause = 0.0
	_game.board_view.set_resolve_durations(0.0)
	_game.score_system.target_score = 1000000
	for touch: bool in [false, true]:
		var name: String = "touch" if touch else "mouse"
		await _test_invalid(touch, name)
		await _test_valid(touch, name)
		await _test_not_a_move(touch, name)
		await _test_gestures_blocked(touch, name)
	await _test_rollback_animation()
	await _test_interrupted()
	_test_generated_boards()
	print("RESULT: ", "PASS" if _failures == 0 else "FAIL (%d)" % _failures)
	quit(0 if _failures == 0 else 1)


## Also keeps the board of a valid move before the resolve step changes it.
## A small board may end in NO_MOVES; here it is as good as READY.
func _on_state_changed(state: Game.State) -> void:
	# Of the resolve states only the first MATCH_REMOVAL belongs to the move itself: what
	# follows depends on random apples.
	if state == Game.State.SNAPPING:
		_snapped = true
	elif _game.is_resolving() and not (state == Game.State.MATCH_REMOVAL and _snapped):
		return
	_states.append(Game.State.READY if state == Game.State.NO_MOVES else state)
	if state == Game.State.MATCH_REMOVAL:
		_snapped = false
		_settled = _copy(_game.board)
		_settled_shown = _view_matches()


func _test_invalid(touch: bool, name: String) -> void:
	for case: Array in [
		[Vector2(1, 0), "row right"],
		[Vector2(1.3, 0), "row right, not on a cell"],
		[Vector2(-4, 0), "row left through the edge"],
		[Vector2(11, 0), "row, two circles and one cell"],
		[Vector2(0, 1), "column down"],
		[Vector2(0, -2), "column up through the edge"],
		[Vector2(0, 4.2), "column, a circle and one cell"],
	]:
		_show(ROWS)
		var before: Array[Tile] = _tiles()
		_gesture(touch, START, case[0])
		await _wait_ready()
		_check(_tiles() == before and _view_matches() and _highlight_is_empty(),
				"%s: INVALID %s, board restored exactly" % [name, case[1]])
		_check(_states == [Game.State.DRAGGING, Game.State.SNAPPING, Game.State.VALIDATING,
				Game.State.ROLLBACK,
				Game.State.READY] and _game.current_matches.is_empty(),
				"%s: INVALID %s, states" % [name, case[1]])


func _test_valid(touch: bool, name: String) -> void:
	for case: Array in [
		[ROWS, START, Vector2(-1, 0), ["R R C L* G", "E R C B B", "L G E B C"], 2],
		[ROWS, START, Vector2(-2.2, 0), ["R R C L* G", "R C B B E", "L G E B C"], 2],
		[ROWS, START, Vector2(4, 0), ["R R C L* G", "E R C B B", "L G E B C"], 2],
		[["R B L", "R E G", "C R E", "L G B"], Vector2i(1, 2), Vector2(0, -1),
				["R E L", "R R G", "C G E", "L B B"], 1],
	]:
		_show(case[0])
		_gesture(touch, case[1], case[2])
		await _wait_ready()
		var label: String = "%s: VALID by %s" % [name, case[2]]
		var expected: String = "\n".join(PackedStringArray(case[3]))
		_check(_settled.to_debug_string() == expected and _settled_shown,
				label + ", new board is kept")
		_check(_game.current_matches.size() == case[4] and _same_groups(_game.current_matches,
				MatchFinder.find_matches(_settled)), label + ", matches are stored")
		_check(_states == [Game.State.DRAGGING, Game.State.SNAPPING, Game.State.VALIDATING,
				Game.State.MATCH_REMOVAL,
				Game.State.READY] and _highlight_is_empty(), label + ", states")


func _test_not_a_move(touch: bool, name: String) -> void:
	for cells: Vector2 in [Vector2(0.4, 0), Vector2(5, 0), Vector2(0, -3.1)]:
		_show(ROWS)
		var before: Array[Tile] = _tiles()
		_gesture(touch, START, cells)
		await _wait_ready()
		_check(_tiles() == before and _view_matches()
				and _states == [Game.State.DRAGGING, Game.State.SNAPPING, Game.State.VALIDATING,
				Game.State.READY],
				"%s: %s is not a move" % [name, cells])
	_show(ROWS)
	_press(touch, START)
	_release(touch, START, Vector2.ZERO)
	_check(_states.is_empty() and _game.state == Game.State.READY, name + ": a tap changes no state")


func _test_gestures_blocked(touch: bool, name: String) -> void:
	_show(ROWS)
	var before: Array[Tile] = _tiles()
	_gesture(touch, START, Vector2(1.3, 0))
	_check(_game.state == Game.State.SNAPPING, name + ": SNAPPING after release")
	_gesture(touch, Vector2i(0, 0), Vector2(0, 1))
	while _game.state == Game.State.SNAPPING:
		await process_frame
	_check(_game.state == Game.State.ROLLBACK, name + ": then ROLLBACK")
	_check(_tiles() == before, name + ": model is already restored in ROLLBACK")
	_gesture(touch, Vector2i(0, 0), Vector2(0, 1))
	await _wait_ready()
	_check(_tiles() == before and _states.count(Game.State.DRAGGING) == 1,
			name + ": gestures are ignored until READY")
	_gesture(touch, START, Vector2(-1.2, 0))
	_check(_game.state == Game.State.SNAPPING, name + ": a new gesture works in READY")
	await _wait_ready()


func _test_rollback_animation() -> void:
	_show(ROWS)
	_gesture(false, START, Vector2(1, 0))
	while _game.state == Game.State.SNAPPING:
		await process_frame
	var tile_view: TileView = _view.get_tile_view(START)
	var size: float = _view.get_cell_size()
	var start: float = _place(tile_view).x - _view.cell_to_screen(START).x
	_check(absf(start - size) < size * 0.5, "rollback starts near the released position")
	var previous: float = start
	var monotonic: bool = true
	var between: int = 0
	while _game.state == Game.State.ROLLBACK:
		await process_frame
		var now: float = _place(tile_view).x - _view.cell_to_screen(START).x
		monotonic = monotonic and now <= previous + 0.1 and now > -0.1
		if now > 0.1 and now < size - 0.1:
			between += 1
		previous = now
	_check(monotonic and between > 0 and _view_matches(), "the line goes back smoothly")


func _test_interrupted() -> void:
	for wait_for: Game.State in [Game.State.DRAGGING, Game.State.SNAPPING, Game.State.ROLLBACK]:
		var label: String = Game.State.find_key(wait_for)
		_show(ROWS)
		_press(false, START)
		_drag(false, START, Vector2(1.3, 0))
		if wait_for != Game.State.DRAGGING:
			_release(false, START, Vector2(1.3, 0))
			while _game.state != wait_for:
				await process_frame
		_game.regenerate()
		var tiles: Array[Tile] = _tiles()
		for i: int in 40:
			await process_frame
		_check(_game.state == Game.State.READY and _game.input_controller.enabled
				and _tiles() == tiles and _view_matches(), "Regenerate in %s" % label)
		_release(false, START, Vector2.ZERO)

	_show(ROWS)
	var before: Array[Tile] = _tiles()
	_press(false, START)
	_drag(false, START, Vector2(-1, 0))
	_game.input_controller.cancel()
	_check(_game.state == Game.State.READY and _tiles() == before and _view_matches()
			and _highlight_is_empty(), "cancelled drag returns to READY")
	_release(false, START, Vector2.ZERO)

	_show(ROWS)
	_view.snap_duration = 0.0
	_view.rollback_duration = 0.0
	_gesture(false, START, Vector2(1, 0))
	_check(_game.state == Game.State.READY and _tiles().size() == 15 and _view_matches(),
			"works without animations")


## Every possible move of real boards, from the same start each time.
func _test_generated_boards() -> void:
	var wrong: int = 0
	var valid: int = 0
	var invalid: int = 0
	for i: int in 3:
		_game.regenerate()
		var original: BoardModel = _game.board
		for axis: MoveSystem.Axis in MoveSystem.Axis.values():
			for line: int in (6 if axis == ROW else 8):
				for steps: int in range(1, 8 if axis == ROW else 6):
					_game.show_board(_copy(original))
					_states.clear()
					var before: Array[Tile] = _tiles()
					var expected: BoardModel = _copy(original)
					MoveSystem.shift_line(expected, axis, line, steps)
					var is_valid: bool = not MatchFinder.find_matches(expected).is_empty()
					var start: Vector2i = Vector2i(0, line) if axis == ROW else Vector2i(line, 0)
					_gesture(false, start, Vector2(steps, 0) if axis == ROW else Vector2(0, steps))
					if is_valid:
						valid += 1
						if (_settled.to_debug_string() != expected.to_debug_string()
								or not _settled_shown or Game.State.MATCH_REMOVAL not in _states):
							wrong += 1
					else:
						invalid += 1
						if _tiles() != before or Game.State.ROLLBACK not in _states:
							wrong += 1
					if not _view_matches() or _game.state != Game.State.READY:
						wrong += 1
	_check(wrong == 0 and valid > 0 and invalid > 0,
			"all moves of 3 generated boards (%d valid, %d invalid)" % [valid, invalid])


func _show(rows: Array) -> void:
	var width: int = rows[0].split(" ").size()
	var board: BoardModel = BoardModel.new(width, rows.size())
	for row: int in rows.size():
		var symbols: PackedStringArray = rows[row].split(" ")
		for col: int in width:
			var kind: Tile.TileKind = Tile.TileKind.NORMAL
			if symbols[col].ends_with("*"):
				kind = Tile.TileKind.SUPER
			board.set_tile(col, row, Tile.new(COLORS[symbols[col][0]], kind))
	assert(MatchFinder.find_matches(board).is_empty())
	_game.show_board(board)
	_states.clear()


func _wait_ready() -> void:
	var started: int = Time.get_ticks_msec()
	while (_game.state not in [Game.State.READY, Game.State.NO_MOVES]) and Time.get_ticks_msec() - started < 3000:
		await process_frame


func _copy(board: BoardModel) -> BoardModel:
	var result: BoardModel = BoardModel.new(board.get_width(), board.get_height())
	for row: int in board.get_height():
		for col: int in board.get_width():
			result.set_tile(col, row, board.get_tile(col, row))
	return result


func _tiles() -> Array[Tile]:
	var tiles: Array[Tile] = []
	for row: int in _game.board.get_height():
		for col: int in _game.board.get_width():
			tiles.append(_game.board.get_tile(col, row))
	return tiles


func _same_groups(a: Array[MatchGroup], b: Array[MatchGroup]) -> bool:
	if a.size() != b.size():
		return false
	for i: int in a.size():
		if a[i].color != b[i].color or a[i].cells != b[i].cells:
			return false
	return true


func _view_matches() -> bool:
	for row: int in _game.board.get_height():
		for col: int in _game.board.get_width():
			var cell: Vector2i = Vector2i(col, row)
			var tile: Tile = _game.board.get_tile(col, row)
			var tile_view: TileView = _view.get_tile_view(cell)
			if tile_view == null or tile_view.color != tile.color or tile_view.kind != tile.kind:
				return false
			if _place(tile_view).distance_to(_view.cell_to_screen(cell)) > 0.1:
				return false
	return true


func _highlight_is_empty() -> bool:
	return _view.get_highlighted_cells().is_empty()


func _place(tile_view: TileView) -> Vector2:
	return tile_view.get_global_transform_with_canvas().origin


func _gesture(touch: bool, cell: Vector2i, cells: Vector2) -> void:
	_press(touch, cell)
	_drag(touch, cell, cells * 0.5)
	_drag(touch, cell, cells)
	_release(touch, cell, cells)


func _press(touch: bool, cell: Vector2i) -> void:
	_button(touch, _view.cell_to_screen(cell), true)


func _release(touch: bool, cell: Vector2i, cells: Vector2) -> void:
	_button(touch, _view.cell_to_screen(cell) + cells * _view.get_cell_size(), false)


func _button(touch: bool, position: Vector2, pressed: bool) -> void:
	if touch:
		var event: InputEventScreenTouch = InputEventScreenTouch.new()
		event.position = position
		event.pressed = pressed
		root.push_input(event, true)
	else:
		var event: InputEventMouseButton = InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = position
		event.pressed = pressed
		root.push_input(event, true)


func _drag(touch: bool, cell: Vector2i, cells: Vector2) -> void:
	var position: Vector2 = _view.cell_to_screen(cell) + cells * _view.get_cell_size()
	if touch:
		var event: InputEventScreenDrag = InputEventScreenDrag.new()
		event.position = position
		root.push_input(event, true)
	else:
		var event: InputEventMouseMotion = InputEventMouseMotion.new()
		event.button_mask = MOUSE_BUTTON_MASK_LEFT
		event.position = position
		root.push_input(event, true)


func _check(ok: bool, label: String) -> void:
	print("ok   " if ok else "FAIL ", label)
	if not ok:
		_failures += 1
