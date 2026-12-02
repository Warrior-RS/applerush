extends SceneTree
## Run: godot --headless --path . --script res://tests/test_match_preview.gd
##
## Drags lines through the main scene and checks which tiles are highlighted.

const ROW: MoveSystem.Axis = MoveSystem.Axis.HORIZONTAL
const COLUMN: MoveSystem.Axis = MoveSystem.Axis.VERTICAL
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


func _initialize() -> void:
	_run()


func _run() -> void:
	_game = load("res://scenes/main.tscn").instantiate()
	root.add_child(_game)
	await process_frame
	await process_frame
	_view = _game.board_view
	_view.snap_duration = 0.0
	_view.rollback_duration = 0.0
	_game.resolve_pause = 0.0
	_game.board_view.set_resolve_durations(0.0)
	_game.score_system.target_score = 1000000
	for touch: bool in [false, true]:
		_test_row(touch)
		_test_column(touch)
		_test_four_and_super(touch)
	_test_highlight_travels()
	_test_end_of_drag()
	_test_nothing_happens()
	_test_generated_boards()
	print("RESULT: ", "PASS" if _failures == 0 else "FAIL (%d)" % _failures)
	quit(0 if _failures == 0 else 1)


## Appears, changes and disappears while one drag goes on.
func _test_row(touch: bool) -> void:
	var name: String = "touch" if touch else "mouse"
	_show(["R R C L G", "B E R C B", "L G E B C"])
	var start: Vector2i = Vector2i(2, 1)
	_press(touch, start)
	_drag(touch, start, Vector2(-0.4, 0))
	_expect(name + ": nothing before half a cell", [])
	_drag(touch, start, Vector2(-0.6, 0))
	var by_one: Array = [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1),
			Vector2i(3, 1), Vector2i(4, 1), Vector2i(3, 2)]
	_expect(name + ": two groups appear", by_one)
	_drag(touch, start, Vector2(-1.4, 0))
	_expect(name + ": same position, same highlight", by_one)
	_drag(touch, start, Vector2(-2.1, 0))
	_expect(name + ": other groups replace them", [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1),
			Vector2i(2, 1), Vector2i(3, 1), Vector2i(3, 2)])
	_drag(touch, start, Vector2(1, 0))
	_expect(name + ": no groups, no highlight", [])
	_drag(touch, start, Vector2(-1, 0))
	_expect(name + ": the groups come back", by_one)
	_drag(touch, start, Vector2(4, 0))
	_expect(name + ": the same position through the edge", by_one)
	_drag(touch, start, Vector2(-5, 0))
	_expect(name + ": a full circle is the start position", [])
	_drag(touch, start, Vector2.ZERO)
	_expect(name + ": back at the start", [])
	_release(touch, start, Vector2.ZERO)


func _test_column(touch: bool) -> void:
	var name: String = "touch" if touch else "mouse"
	_show(["R B L", "R E G", "C R E", "L G B"])
	var start: Vector2i = Vector2i(1, 2)
	_press(touch, start)
	_drag(touch, start, Vector2(0, -0.8))
	_expect(name + ": column up", [Vector2i(0, 0), Vector2i(0, 1), Vector2i(1, 1)])
	_drag(touch, start, Vector2(0, 0.8))
	_expect(name + ": column down, no groups", [])
	_drag(touch, start, Vector2(0, 2))
	_expect(name + ": column down through the edge", [Vector2i(0, 0), Vector2i(0, 1), Vector2i(1, 0)])
	_release(touch, start, Vector2.ZERO)


func _test_four_and_super(touch: bool) -> void:
	var name: String = "touch" if touch else "mouse"
	_show(["L L* C L", "C G L R", "E B R G"])
	var start: Vector2i = Vector2i(2, 1)
	var tiles: Array[Tile] = _tiles()
	_press(touch, start)
	_drag(touch, start, Vector2(-1, 0))
	_expect(name + ": SUPER in a group, its column is not lit",
			[Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1)])
	_check(_tiles() == tiles, name + ": SUPER is not used")
	_release(touch, start, Vector2.ZERO)

	_show(["L L C L", "C G L R", "E B R G"])
	start = Vector2i(2, 0)
	tiles = _tiles()
	_press(touch, start)
	_drag(touch, start, Vector2(-2, 0))
	_expect(name + ": group of 4 is lit",
			_game_matches(ROW, 0, -2))
	_check(_tiles() == tiles and _no_super(), name + ": SUPER is not created")
	_release(touch, start, Vector2.ZERO)


## The highlighted tiles are the ones of the group, also between two cells.
func _test_highlight_travels() -> void:
	_show(["R R C L G", "B E R C B", "L G E B C"])
	var start: Vector2i = Vector2i(2, 1)
	_press(false, start)
	_drag(false, start, Vector2(-0.75, 0))
	var grabbed: TileView = _view.get_tile_view(start)
	var expected: Vector2 = _view.cell_to_screen(start) - Vector2(0.75 * _view.get_cell_size(), 0)
	_check(grabbed.highlighted and _place(grabbed).distance_to(expected) < 0.1,
			"highlight moves with the grabbed tile")
	var edge_lit: bool = false
	_drag(false, start, Vector2(-1.25, 0))
	for node: Node in _view.find_children("*", "Node2D", true, false):
		if node is TileView and node.visible and node not in _tile_views():
			edge_lit = node.highlighted == _view.get_tile_view(Vector2i(1, 1)).highlighted
	_check(edge_lit, "both halves of a tile on the edge look the same")
	_release(false, start, Vector2.ZERO)


func _test_end_of_drag() -> void:
	var start: Vector2i = Vector2i(2, 1)
	_show(["R R C L G", "B E R C B", "L G E B C"])
	_press(false, start)
	_drag(false, start, Vector2(-1, 0))
	_release(false, start, Vector2(-1, 0))
	_expect("release removes the highlight", [])

	_show(["R R C L G", "B E R C B", "L G E B C"])
	_press(false, start)
	_drag(false, start, Vector2(-1, 0))
	_game.input_controller.cancel()
	_expect("cancel removes the highlight", [])
	_press(false, start)
	_drag(false, start, Vector2(-1, 0))
	_check(not _lit_cells().is_empty(), "the same position is shown again in a new drag")
	_game.regenerate()
	_expect("Regenerate removes the highlight", [])


func _test_nothing_happens() -> void:
	_show(["R R C L G", "B E R C B", "L G E B C"])
	var start: Vector2i = Vector2i(2, 1)
	var tiles: Array[Tile] = _tiles()
	_press(false, start)
	for i: int in 41:
		_drag(false, start, Vector2(-5.0 + i * 0.25, 0))
	_check(_tiles() == tiles, "preview does not change the model")
	_release(false, start, Vector2.ZERO)
	_check(_tiles() == tiles, "nor does returning to the start")


## Every line and position of real boards against MatchFinder on a shifted board.
func _test_generated_boards() -> void:
	var wrong: int = 0
	var with_groups: int = 0
	var checked: int = 0
	for i: int in 3:
		_game.regenerate()
		var tiles: Array[Tile] = _tiles()
		for axis: MoveSystem.Axis in MoveSystem.Axis.values():
			var lines: int = 6 if axis == ROW else 8
			var length: int = 8 if axis == ROW else 6
			for line: int in lines:
				var start: Vector2i = Vector2i(0, line) if axis == ROW else Vector2i(line, 0)
				_press(false, start)
				for steps: int in range(1, length):
					var move: float = steps + 0.3
					_drag(false, start, Vector2(move, 0) if axis == ROW else Vector2(0, move))
					var expected: Array = _game_matches(axis, line, steps)
					checked += 1
					if not expected.is_empty():
						with_groups += 1
					if not _same(_lit_cells(), expected):
						wrong += 1
				_release(false, start, Vector2.ZERO)
		if _tiles() != tiles:
			wrong += 1
	_check(wrong == 0 and with_groups > 0,
			"%d positions of generated boards, %d with groups" % [checked, with_groups])


func _game_matches(axis: MoveSystem.Axis, line: int, steps: int) -> Array:
	var shifted: BoardModel = BoardModel.new(_game.board.get_width(), _game.board.get_height())
	for row: int in shifted.get_height():
		for col: int in shifted.get_width():
			shifted.set_tile(col, row, _game.board.get_tile(col, row))
	MoveSystem.shift_line(shifted, axis, line, steps)
	var cells: Array = []
	for group: MatchGroup in MatchFinder.find_matches(shifted):
		cells.append_array(group.cells)
	return cells


func _expect(label: String, cells: Array) -> void:
	var lit: Array = _lit_cells()
	_check(_same(lit, cells), label)
	if not _same(lit, cells):
		print("     expected ", cells, "\n     actual   ", lit)


## Cells nearest to the highlighted tiles on the screen.
func _lit_cells() -> Array:
	var cells: Array = []
	var width: int = _game.board.get_width()
	var height: int = _game.board.get_height()
	for tile_view: TileView in _tile_views():
		if tile_view.highlighted:
			var place: Vector2 = (_place(tile_view) - _view.cell_to_screen(Vector2i.ZERO)) / _view.get_cell_size()
			cells.append(Vector2i(posmod(roundi(place.x), width), posmod(roundi(place.y), height)))
	return cells


func _same(a: Array, b: Array) -> bool:
	var first: Array = a.duplicate()
	var second: Array = b.duplicate()
	first.sort()
	second.sort()
	return first == second


func _tile_views() -> Array[TileView]:
	var result: Array[TileView] = []
	for row: int in _game.board.get_height():
		for col: int in _game.board.get_width():
			result.append(_view.get_tile_view(Vector2i(col, row)))
	return result


func _place(tile_view: TileView) -> Vector2:
	return tile_view.get_global_transform_with_canvas().origin


func _tiles() -> Array[Tile]:
	var tiles: Array[Tile] = []
	for row: int in _game.board.get_height():
		for col: int in _game.board.get_width():
			tiles.append(_game.board.get_tile(col, row))
	return tiles


func _no_super() -> bool:
	for tile: Tile in _tiles():
		if tile.kind == Tile.TileKind.SUPER:
			return false
	return true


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
	_check(MatchFinder.find_matches(board).is_empty(), "test board has no ready-made groups")
	_game.show_board(board)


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
