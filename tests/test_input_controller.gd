extends SceneTree
## Run: godot --headless --path . --script res://tests/test_input_controller.gd
##
## Sends real input events through the main scene.

const ROW: MoveSystem.Axis = MoveSystem.Axis.HORIZONTAL
const COLUMN: MoveSystem.Axis = MoveSystem.Axis.VERTICAL
const START: Vector2i = Vector2i(3, 2)

var _failures: int = 0
var _game: Game
var _dragged: Array = []
var _released: Array = []
var _cancelled: int = 0
var _settled: String = ""
var _settled_shown: bool = false
var _snapped: bool = false


func _initialize() -> void:
	_run()


func _run() -> void:
	_game = load("res://scenes/main.tscn").instantiate()
	root.add_child(_game)
	await process_frame
	await process_frame
	_game.input_controller.line_dragged.connect(
			func(axis: int, line: int, offset: float) -> void: _dragged.append([axis, line, offset]))
	_game.input_controller.line_released.connect(
			func(axis: int, line: int, offset: float) -> void: _released.append([axis, line, offset]))
	_game.input_controller.drag_cancelled.connect(func() -> void: _cancelled += 1)

	_game.state_changed.connect(_on_state_changed)
	_game.resolve_pause = 0.0
	_game.board_view.set_resolve_durations(0.0)
	_game.score_system.target_score = 1000000
	# Without the snap animation first, so results are visible at once.
	var snap_duration: float = _game.board_view.snap_duration
	_game.board_view.snap_duration = 0.0
	for touch: bool in [false, true]:
		var device: String = "touch" if touch else "mouse"
		_test_moves(touch, device)
		_test_axis_lock(touch, device)
		_test_line_follows(touch, device)
		_test_wrapping(touch, device)
		_test_no_move(touch, device)
		_test_release_over_button(touch, device)
	_test_no_double_input()
	_test_second_finger()
	_test_cancel()

	_game.board_view.snap_duration = snap_duration
	for touch: bool in [false, true]:
		var device: String = "touch" if touch else "mouse"
		await _test_snap(touch, device)
		await _test_same_position(touch, device)
		await _test_input_during_snap(touch, device)
	print("RESULT: ", "PASS" if _failures == 0 else "FAIL (%d)" % _failures)
	quit(0 if _failures == 0 else 1)


func _test_moves(touch: bool, device: String) -> void:
	for steps: float in [1, -1, 2, -3, 5, 9, -11]:
		_expect_move(touch, Vector2(steps, 0), ROW, START.y, int(steps),
				"%s: row by %d" % [device, steps])
		_expect_move(touch, Vector2(0, steps), COLUMN, START.x, int(steps),
				"%s: column by %d" % [device, steps])
	_expect_move(touch, Vector2(1.4, 0), ROW, START.y, 1, device + ": 1.4 snaps to 1")
	_expect_move(touch, Vector2(1.6, 0), ROW, START.y, 2, device + ": 1.6 snaps to 2")
	_expect_move(touch, Vector2(0, -0.6), COLUMN, START.x, -1, device + ": -0.6 snaps to -1")
	_expect_move(touch, Vector2(0.4, 0), ROW, START.y, 0, device + ": 0.4 snaps back")
	_expect_move(touch, Vector2(2, 1.7), ROW, START.y, 2, device + ": wider diagonal moves a row")
	_expect_move(touch, Vector2(1.7, -2), COLUMN, START.x, -2,
			device + ": taller diagonal moves a column")


## Compares the result with a shift done by MoveSystem itself.
func _expect_move(touch: bool, cells: Vector2, axis: MoveSystem.Axis, line: int, offset: int,
		label: String) -> void:
	_reset()
	var expected: BoardModel = _copy(_game.board)
	MoveSystem.shift_line(expected, axis, line, offset)
	var from: Vector2 = _game.board_view.cell_to_screen(START)
	var delta: Vector2 = cells * _game.board_view.get_cell_size()
	_press(touch, from)
	for i: int in range(1, 11):
		_move(touch, from + delta * i / 10.0)
	_release(touch, from + delta)
	var ok: bool = _released.size() == 1 and _released[0][0] == axis and _released[0][1] == line
	if MoveSystem.normalize_offset(expected, axis, offset) == 0:
		ok = ok and _settled.is_empty() and _view_matches()
		ok = ok and _game.board.to_debug_string() == expected.to_debug_string()
	else:
		ok = ok and _settled == expected.to_debug_string() and _settled_shown
	_check(ok, label)


func _test_axis_lock(touch: bool, device: String) -> void:
	_reset()
	var from: Vector2 = _game.board_view.cell_to_screen(START)
	_press(touch, from)
	_move(touch, from + Vector2(9, 0))
	_check(_dragged.is_empty(), device + ": no axis before 10 px")
	_move(touch, from + Vector2(11, 0))
	_check(_dragged.size() == 1 and _dragged[0][0] == ROW, device + ": axis after 10 px")
	_move(touch, from + Vector2(20, 400))
	_check(_dragged.back()[0] == ROW and _dragged.back()[1] == START.y
			and is_equal_approx(_dragged.back()[2], 20.0 / _game.board_view.get_cell_size()),
			device + ": axis and line stay fixed")
	_release(touch, from)

	_reset()
	_press(touch, from)
	_move(touch, from + Vector2(30, 30))
	_check(_dragged.is_empty(), device + ": exact diagonal waits")
	_move(touch, from + Vector2(30, 31))
	_check(_dragged.size() == 1 and _dragged[0][0] == COLUMN, device + ": then the larger side wins")
	_release(touch, from)


func _test_line_follows(touch: bool, device: String) -> void:
	_reset()
	var view: BoardView = _game.board_view
	var before: String = _game.board.to_debug_string()
	var from: Vector2 = view.cell_to_screen(START)
	var to: Vector2 = from + Vector2(123, 7)
	_press(touch, from)
	_move(touch, to)
	var shown: Vector2 = view.get_tile_view(START).get_global_transform_with_canvas().origin
	_check(shown.distance_to(Vector2(to.x, from.y)) < 0.1, device + ": grabbed tile stays under the pointer")
	_check(_game.board.to_debug_string() == before, device + ": model waits for the release")
	_release(touch, from)


func _test_no_move(touch: bool, device: String) -> void:
	_reset()
	var before: String = _game.board.to_debug_string()
	var from: Vector2 = _game.board_view.cell_to_screen(START)
	_press(touch, from)
	_release(touch, from + Vector2(3, 3))
	_check(_dragged.is_empty() and _released.is_empty(), device + ": a tap is not a move")
	var outside: Vector2 = _game.board_view.cell_to_screen(Vector2i(0, 0)) - Vector2(200, 0)
	_press(touch, outside)
	_move(touch, from)
	_release(touch, from)
	_check(_released.is_empty() and _game.board.to_debug_string() == before,
			device + ": a drag must start on the board")


func _test_release_over_button(touch: bool, device: String) -> void:
	_reset()
	var before: BoardModel = _game.board
	var from: Vector2 = _game.board_view.cell_to_screen(START)
	var button: Vector2 = _game.regenerate_button.get_global_rect().get_center()
	_press(touch, from)
	_move(touch, button)
	_release(touch, button)
	_check(_released.size() == 1 and not _game.input_controller.is_dragging()
			and _game.board == before, device + ": release over a button ends the drag only")


func _test_wrapping(touch: bool, device: String) -> void:
	_reset()
	var view: BoardView = _game.board_view
	var from: Vector2 = view.cell_to_screen(START)
	var size: float = view.get_cell_size()
	for case: Array in [
		[Vector2(1.5, 0), Vector2i(7, 2), Vector2i(0, 2), Vector2(0.5, 0)],
		[Vector2(-2.25, 0), Vector2i(1, 2), Vector2i(7, 2), Vector2(-0.25, 0)],
		[Vector2(0, 1.25), Vector2i(3, 5), Vector2i(3, 0), Vector2(0, 0.25)],
		[Vector2(0, -3.0), Vector2i(3, 0), Vector2i(3, 3), Vector2.ZERO],
	]:
		_press(touch, from)
		_move(touch, from + case[0] * size)
		var shown: Vector2 = view.get_tile_view(case[1]).get_global_transform_with_canvas().origin
		_check(shown.distance_to(view.cell_to_screen(case[2]) + case[3] * size) < 0.1,
				"%s: tile %s wraps when dragged by %s" % [device, case[1], case[0]])
		_release(touch, from)


func _test_snap(touch: bool, device: String) -> void:
	for case: Array in [[2.1, 2], [2.8, 3], [-2.1, -2], [-2.8, -3], [0.7, 1]]:
		await _expect_snap(touch, Vector2(case[0], 0), ROW, START.y, case[1],
				"%s: row %.1f -> %d" % [device, case[0], case[1]])
		await _expect_snap(touch, Vector2(0, case[0]), COLUMN, START.x, case[1],
				"%s: column %.1f -> %d" % [device, case[0], case[1]])


## The line starts where it was released and only comes closer until it rests.
func _expect_snap(touch: bool, cells: Vector2, axis: MoveSystem.Axis, line: int, offset: int,
		label: String) -> void:
	# The animation gets the delta of the frame it starts in. After a long one, such as
	# a long cascade of the previous move, it would end in a single step.
	var last_frame: int = Time.get_ticks_msec()
	while true:
		await process_frame
		await process_frame
		if Time.get_ticks_msec() - last_frame < 60:
			break
		last_frame = Time.get_ticks_msec()
	_reset()
	var view: BoardView = _game.board_view
	var expected: BoardModel = _copy(_game.board)
	MoveSystem.shift_line(expected, axis, line, offset)
	var step: Vector2i = Vector2i(offset, 0) if axis == ROW else Vector2i(0, offset)
	var end: Vector2i = START + step
	end = Vector2i(posmod(end.x, 8), posmod(end.y, 6))
	var rest: float = absf(cells.x + cells.y - offset) * view.get_cell_size()
	var from: Vector2 = view.cell_to_screen(START)
	var to: Vector2 = from + cells * view.get_cell_size()
	_press(touch, from)
	_move(touch, to)
	_release(touch, to)
	var ok: bool = _game.board.to_debug_string() == expected.to_debug_string()
	ok = ok and not _game.input_controller.enabled
	ok = ok and absf(_distance(end) - rest) < 0.1
	var previous: float = _distance(end)
	var between: int = 0
	var started: int = Time.get_ticks_msec()
	while not _game.input_controller.enabled and Time.get_ticks_msec() - started < 2000:
		await process_frame
		if _game.state != Game.State.SNAPPING:
			break
		ok = ok and _distance(end) <= previous + 0.1
		previous = _distance(end)
		if previous > 0.1 and previous < rest - 0.1:
			between += 1
	if between == 0 or not ok:
		print("     frames between: %d, moved correctly: %s, took %d ms"
				% [between, ok, Time.get_ticks_msec() - started])
	_check(ok and between > 0 and _game.input_controller.enabled
			and _settled == expected.to_debug_string() and _settled_shown, label)


## From the tile to its cell, the shorter way around the board.
func _distance(cell: Vector2i) -> float:
	var view: BoardView = _game.board_view
	var shown: Vector2 = view.get_tile_view(cell).get_global_transform_with_canvas().origin
	var delta: Vector2 = (shown - view.cell_to_screen(cell)).abs()
	var board_size: Vector2 = Vector2(8, 6) * view.get_cell_size()
	return delta.min(board_size - delta).length()


func _test_same_position(touch: bool, device: String) -> void:
	for cells: Vector2 in [Vector2(0.4, 0), Vector2(-0.4, 0), Vector2(8, 0), Vector2(-8, 0),
			Vector2(7.8, 0), Vector2(-16.3, 0), Vector2(0, 6), Vector2(0, -5.7), Vector2(0, 12.2)]:
		_reset()
		var before: Array[Tile] = _tiles()
		var from: Vector2 = _game.board_view.cell_to_screen(START)
		var to: Vector2 = from + cells * _game.board_view.get_cell_size()
		_press(touch, from)
		_move(touch, to)
		_release(touch, to)
		var ok: bool = _tiles() == before
		await _wait_enabled()
		_check(ok and _released.size() == 1 and _tiles() == before and _view_matches(),
				"%s: %s cells leave the board as it was" % [device, cells])

	_reset()
	var tiles: Array[Tile] = _tiles()
	var start: Vector2 = _game.board_view.cell_to_screen(START)
	_press(touch, start)
	_move(touch, start + Vector2(400, 0))
	_move(touch, start)
	_release(touch, start)
	await _wait_enabled()
	_check(_tiles() == tiles and _view_matches(), device + ": drag there and back changes nothing")


func _test_input_during_snap(touch: bool, device: String) -> void:
	var view: BoardView = _game.board_view
	var from: Vector2 = view.cell_to_screen(START)
	var to: Vector2 = from + Vector2(1.4 * view.get_cell_size(), 0)
	_press(touch, from)
	_move(touch, to)
	_release(touch, to)
	_reset()
	var before: String = _game.board.to_debug_string()
	_press(touch, from)
	_move(touch, from + Vector2(0, 300))
	_release(touch, from + Vector2(0, 300))
	await _wait_enabled()
	_check(_dragged.is_empty() and _released.is_empty() and _settled == before
			and _settled_shown, device + ": input is blocked while the line snaps")

	_press(touch, from)
	_move(touch, to)
	_release(touch, to)
	_game.regenerate()
	_check(_game.input_controller.enabled and _view_matches(),
			device + ": Regenerate during a snap shows the new board")
	for i: int in 30:
		await process_frame
	_check(_view_matches(), device + ": the old snap does not continue")


func _wait_enabled() -> void:
	var started: int = Time.get_ticks_msec()
	while not _game.input_controller.enabled and Time.get_ticks_msec() - started < 2000:
		await process_frame


func _tiles() -> Array[Tile]:
	var tiles: Array[Tile] = []
	for row: int in _game.board.get_height():
		for col: int in _game.board.get_width():
			tiles.append(_game.board.get_tile(col, row))
	return tiles


## Godot sends a mouse copy of every touch; it must not be counted twice.
func _test_no_double_input() -> void:
	_reset()
	var from: Vector2 = _game.board_view.cell_to_screen(START)
	var to: Vector2 = from + Vector2(_game.board_view.get_cell_size(), 0)
	for emulated: bool in [false, true]:
		_press(not emulated, from, 0, emulated)
	for emulated: bool in [false, true]:
		_move(not emulated, to, 0, emulated)
	for emulated: bool in [false, true]:
		_release(not emulated, to, 0, emulated)
	_check(_dragged.size() == 1 and _released.size() == 1, "emulated mouse is ignored")


func _test_second_finger() -> void:
	_reset()
	var from: Vector2 = _game.board_view.cell_to_screen(START)
	var other: Vector2 = _game.board_view.cell_to_screen(Vector2i(6, 5))
	_press(true, from, 0)
	_move(true, from + Vector2(50, 0), 0)
	_press(true, other, 1)
	_move(true, other + Vector2(0, -300), 1)
	_release(true, other, 1)
	_check(_dragged.size() == 1 and _released.is_empty() and _game.input_controller.is_dragging(),
			"second finger is ignored")
	_release(true, from + Vector2(50, 0), 0)
	_check(_released.size() == 1, "first finger still ends its drag")


func _test_cancel() -> void:
	_reset()
	var before: String = _game.board.to_debug_string()
	var from: Vector2 = _game.board_view.cell_to_screen(START)
	_press(false, from)
	_move(false, from + Vector2(300, 0))
	_game.input_controller.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	_release(false, from + Vector2(300, 0))
	_check(_cancelled == 1 and _released.is_empty() and _game.board.to_debug_string() == before
			and _view_matches(), "losing focus cancels the drag")

	_reset()
	_press(true, from)
	_move(true, from + Vector2(300, 0))
	var event: InputEventScreenTouch = InputEventScreenTouch.new()
	event.position = from
	event.canceled = true
	root.push_input(event)
	_check(_cancelled == 1 and _released.is_empty() and _view_matches(),
			"cancelled touch cancels the drag")

	_reset()
	_press(true, from)
	_move(true, from + Vector2(300, 0))
	_game.input_controller.enabled = false
	_release(true, from + Vector2(300, 0))
	_press(true, from)
	_move(true, from + Vector2(300, 0))
	_release(true, from + Vector2(300, 0))
	_game.input_controller.enabled = true
	_check(_cancelled == 1 and _dragged.size() == 1 and _released.is_empty() and _view_matches(),
			"disabling the controller cancels and blocks drags")

	_reset()
	_press(false, from)
	_move(false, from + Vector2(300, 0))
	_game.regenerate()
	_release(false, from + Vector2(300, 0))
	_check(_cancelled == 1 and _released.is_empty() and _view_matches(),
			"Regenerate during a drag cancels it")


func _press(touch: bool, position: Vector2, index: int = 0, emulated: bool = false) -> void:
	_button(touch, position, index, emulated, true)


func _release(touch: bool, position: Vector2, index: int = 0, emulated: bool = false) -> void:
	_button(touch, position, index, emulated, false)


func _button(touch: bool, position: Vector2, index: int, emulated: bool, pressed: bool) -> void:
	if touch:
		var event: InputEventScreenTouch = InputEventScreenTouch.new()
		event.index = index
		event.position = position
		event.pressed = pressed
		_send(event, emulated)
	else:
		var event: InputEventMouseButton = InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = position
		event.pressed = pressed
		_send(event, emulated)


func _move(touch: bool, position: Vector2, index: int = 0, emulated: bool = false) -> void:
	if touch:
		var event: InputEventScreenDrag = InputEventScreenDrag.new()
		event.index = index
		event.position = position
		_send(event, emulated)
	else:
		var event: InputEventMouseMotion = InputEventMouseMotion.new()
		event.button_mask = MOUSE_BUTTON_MASK_LEFT
		event.position = position
		_send(event, emulated)


## Positions are already in viewport coordinates.
func _send(event: InputEvent, emulated: bool) -> void:
	if emulated:
		event.device = InputEvent.DEVICE_ID_EMULATION
	root.push_input(event, true)


## Also puts a group away from the dragged lines, so that every move is valid.
func _reset() -> void:
	for col: int in [5, 6, 7]:
		_game.board.set_tile(col, 5, Tile.new(Tile.AppleColor.RED))
		_game.board_view.update_tile(Vector2i(col, 5))
	_dragged.clear()
	_released.clear()
	_cancelled = 0
	_settled = ""


## The board as the snap left it, before the resolve step changes it.
func _on_state_changed(state: Game.State) -> void:
	# MATCH_REMOVAL comes again in cascades and after chains; only the first one counts.
	if state == Game.State.SNAPPING:
		_snapped = true
	elif state == Game.State.MATCH_REMOVAL and _snapped:
		_snapped = false
		_settled = _game.board.to_debug_string()
		_settled_shown = _view_matches()


func _copy(board: BoardModel) -> BoardModel:
	var result: BoardModel = BoardModel.new(board.get_width(), board.get_height())
	for row: int in board.get_height():
		for col: int in board.get_width():
			result.set_tile(col, row, board.get_tile(col, row))
	return result


func _view_matches() -> bool:
	for row: int in _game.board.get_height():
		for col: int in _game.board.get_width():
			var cell: Vector2i = Vector2i(col, row)
			var tile: Tile = _game.board.get_tile(col, row)
			var tile_view: TileView = _game.board_view.get_tile_view(cell)
			if tile_view == null or tile_view.color != tile.color or tile_view.kind != tile.kind:
				return false
			var shown: Vector2 = tile_view.get_global_transform_with_canvas().origin
			if shown.distance_to(_game.board_view.cell_to_screen(cell)) > 0.1:
				return false
	return true


func _check(ok: bool, label: String) -> void:
	print("ok   " if ok else "FAIL ", label)
	if not ok:
		_failures += 1
