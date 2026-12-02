extends SceneTree
## Run: godot --headless --path . --script res://tests/test_board_view.gd

const REGENERATIONS: int = 20

var _failures: int = 0


func _initialize() -> void:
	_run()


func _run() -> void:
	_test_colors_and_marks()
	await _test_build_and_update()
	await _test_layout()
	await _test_highlight()
	await _test_line_offset()
	await _test_main_scene()
	print("RESULT: ", "PASS" if _failures == 0 else "FAIL (%d)" % _failures)
	quit(0 if _failures == 0 else 1)


func _test_colors_and_marks() -> void:
	var closest: float = INF
	var colors: Array = Tile.AppleColor.values()
	for a: int in colors.size():
		for b: int in range(a + 1, colors.size()):
			var first: Color = TileView.BODY_COLORS[colors[a]]
			var second: Color = TileView.BODY_COLORS[colors[b]]
			closest = minf(closest, Vector3(first.r, first.g, first.b).distance_to(
					Vector3(second.r, second.g, second.b)))
	_check(TileView.BODY_COLORS.size() == Tile.AppleColor.size(), "every color has a body color")
	_check(closest > 0.35, "body colors are apart (closest pair %.2f)" % closest)


func _test_build_and_update() -> void:
	var board: BoardModel = _generated_board()
	var view: BoardView = await _create_view(Vector2(1500, 900))
	view.build(board)
	_check(_view_matches(view, board) and _shown_tiles(view) == 48, "8x6 build")

	board.set_tile(2, 3, Tile.new(Tile.AppleColor.LIME, Tile.TileKind.SUPER))
	var tiles: Array[Tile] = _tiles(board)
	view.build(board)
	view.update_tile(Vector2i(2, 3))
	view.show_highlight([Vector2i(2, 3)] as Array[Vector2i])
	view.clear_highlight()
	view.size = Vector2(800, 600)
	await process_frame
	view.screen_to_cell(view.cell_to_screen(Vector2i(2, 3)))
	_check(_tiles(board) == tiles, "view does not change the model")
	_check(view.get_tile_view(Vector2i(2, 3)).kind == Tile.TileKind.SUPER, "SUPER is passed to the view")
	_check(_view_matches(view, board), "update_tile replaces a tile")
	board.set_tile(2, 3, null)
	view.update_tile(Vector2i(2, 3))
	_check(view.get_tile_view(Vector2i(2, 3)) == null and _view_matches(view, board),
			"update_tile empties a cell")
	board.set_tile(2, 3, Tile.new(Tile.AppleColor.RED))
	view.update_tile(Vector2i(2, 3))
	_check(_view_matches(view, board), "update_tile fills an empty cell")
	view.update_tile(Vector2i(8, 0))
	view.update_tile(Vector2i(0, -1))
	_check(_shown_tiles(view) == 48, "update_tile ignores cells outside the board")

	var small: BoardModel = BoardModel.new(3, 2)
	small.set_tile(1, 1, Tile.new(Tile.AppleColor.BEIGE))
	view.build(small)
	_check(_view_matches(view, small) and _shown_tiles(view) == 1,
			"rebuild with another size drops old tiles")
	view.free()


func _test_layout() -> void:
	var board: BoardModel = _generated_board()
	for view_size: Vector2 in [Vector2(1500, 900), Vector2(700, 900), Vector2(2000, 400)]:
		var view: BoardView = await _create_view(view_size)
		view.position = Vector2(37, 53)
		view.build(board)
		await process_frame
		_check(_board_is_inside(view, board), "board fits into %s" % view_size)
		_check(_round_trip(view, board), "cell <-> screen in %s" % view_size)
		view.size = view_size * 0.5
		await process_frame
		_check(_board_is_inside(view, board) and _round_trip(view, board),
				"board follows a resize of %s" % view_size)
		view.free()


func _test_highlight() -> void:
	var view: BoardView = await _create_view(Vector2(1500, 900))
	view.build(_generated_board())
	var cells: Array[Vector2i] = [Vector2i(0, 0), Vector2i(7, 5)]
	view.show_highlight(cells)
	_check(view.get_highlighted_cells() == cells, "highlight is shown")
	cells.append(Vector2i(1, 1))
	_check(view.get_highlighted_cells().size() == 2, "highlight does not follow the caller's array")
	view.clear_highlight()
	_check(view.get_highlighted_cells().is_empty(), "highlight is removed")
	view.show_highlight(cells)
	view.build(_generated_board())
	_check(view.get_highlighted_cells().is_empty(), "build removes the highlight")
	view.free()


func _test_line_offset() -> void:
	var board: BoardModel = _generated_board()
	var view: BoardView = await _create_view(Vector2(1500, 900))
	view.build(board)
	var tiles: Array[Tile] = _tiles(board)
	for axis: MoveSystem.Axis in MoveSystem.Axis.values():
		var horizontal: bool = axis == MoveSystem.Axis.HORIZONTAL
		var length: int = 8 if horizontal else 6
		var step: Vector2 = Vector2.RIGHT if horizontal else Vector2.DOWN
		for offset: float in [0.0, 0.3, 1.0, 2.6, -0.4, -3.0, 7.9, 20.5, -20.5]:
			view.show_line_offset(axis, 2, offset)
			var ok: bool = true
			for cell: Vector2i in _cells(board):
				var line: int = cell.y if horizontal else cell.x
				var expected: Vector2 = view.cell_to_screen(cell)
				if line == 2:
					var index: int = cell.x if horizontal else cell.y
					var shifted: float = fposmod(index + offset, length)
					expected += step * (shifted - index) * view.get_cell_size()
				var tile_view: TileView = view.get_tile_view(cell)
				var actual: Vector2 = tile_view.get_global_transform_with_canvas().origin
				ok = ok and actual.distance_to(expected) < 0.1
			var whole: bool = is_equal_approx(offset, roundf(offset))
			ok = ok and _shown_tiles(view) == (48 if whole else 49)
			_check(ok, "%s line moved by %.1f" % ["row" if horizontal else "column", offset])

	# Row 2 half a cell to the right: the last tile also shows at the left edge.
	view.show_line_offset(MoveSystem.Axis.HORIZONTAL, 2, 0.5)
	var left_edge: Vector2 = view.cell_to_screen(Vector2i(0, 2)) - Vector2(view.get_cell_size() * 0.5, 0)
	var last: TileView = view.get_tile_view(Vector2i(7, 2))
	var found: bool = false
	for node: Node in view.find_children("*", "Node2D", true, false):
		if node is TileView and node.visible:
			var place: Vector2 = node.get_global_transform_with_canvas().origin
			if place.distance_to(left_edge) < 0.1 and node != last:
				found = node.color == last.color and node.kind == last.kind
	_check(found, "tile crossing the edge is shown at both ends")

	view.clear_line_offset()
	_check(_view_matches(view, board) and _shown_tiles(view) == 48, "offset is removed")
	view.show_line_offset(MoveSystem.Axis.VERTICAL, 0, 0.5)
	view.show_line_offset(MoveSystem.Axis.HORIZONTAL, 6, 0.5)
	view.show_line_offset(MoveSystem.Axis.VERTICAL, -1, 0.5)
	view.clear_line_offset()
	_check(_view_matches(view, board), "lines outside the board are ignored")
	_check(_tiles(board) == tiles, "offset does not change the model")
	view.show_line_offset(MoveSystem.Axis.HORIZONTAL, 1, 2.5)
	view.build(board)
	_check(_view_matches(view, board) and _shown_tiles(view) == 48, "build removes the offset")
	view.free()


func _test_main_scene() -> void:
	var game: Game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	await process_frame
	_check(game.board != null and _view_matches(game.board_view, game.board),
			"main scene shows a board at start")
	_check(game.board.get_width() == 8 and game.board.get_height() == 6, "main board is 8x6")

	var valid: bool = true
	var repeated: int = 0
	var previous: String = game.board.to_debug_string()
	for i: int in REGENERATIONS:
		game.regenerate_button.pressed.emit()
		await process_frame
		valid = valid and MatchFinder.find_matches(game.board).is_empty()
		valid = valid and MoveSystem.has_possible_move(game.board)
		valid = valid and _view_matches(game.board_view, game.board)
		valid = valid and _shown_tiles(game.board_view) == 48
		if game.board.to_debug_string() == previous:
			repeated += 1
		previous = game.board.to_debug_string()
	_check(valid, "%d regenerations give correct, fully shown boards" % REGENERATIONS)
	_check(repeated == 0, "every regeneration gives another board")

	var kept: BoardModel = game.board
	game.level.colors = []
	game.regenerate()
	_check(game.board == kept and _view_matches(game.board_view, kept),
			"failed generation keeps the old board")
	game.free()


func _create_view(view_size: Vector2) -> BoardView:
	var view: BoardView = BoardView.new()
	root.add_child(view)
	view.size = view_size
	await process_frame
	return view


func _generated_board() -> BoardModel:
	var colors: Array[Tile.AppleColor] = []
	colors.assign(Tile.AppleColor.values().slice(0, 6))
	var generator: BoardGenerator = BoardGenerator.new()
	generator.set_seed(5)
	return generator.generate(8, 6, colors)


func _view_matches(view: BoardView, board: BoardModel) -> bool:
	for cell: Vector2i in _cells(board):
		var tile: Tile = board.get_tile(cell.x, cell.y)
		var tile_view: TileView = view.get_tile_view(cell)
		if (tile == null) != (tile_view == null):
			return false
		if tile == null:
			continue
		if tile_view.color != tile.color or tile_view.kind != tile.kind:
			return false
		if tile_view.cell_size != view.get_cell_size():
			return false
		if not tile_view.get_global_transform_with_canvas().origin.is_equal_approx(view.cell_to_screen(cell)):
			return false
	return true


func _board_is_inside(view: BoardView, board: BoardModel) -> bool:
	var half: Vector2 = Vector2.ONE * view.get_cell_size() * 0.5
	var last: Vector2i = Vector2i(board.get_width() - 1, board.get_height() - 1)
	var top_left: Vector2 = view.cell_to_screen(Vector2i.ZERO) - half
	var bottom_right: Vector2 = view.cell_to_screen(last) + half
	return view.get_cell_size() > 0.0 and view.get_global_rect().encloses(
			Rect2(top_left, bottom_right - top_left))


func _round_trip(view: BoardView, board: BoardModel) -> bool:
	var near_edge: float = view.get_cell_size() * 0.5 - 0.5
	for cell: Vector2i in _cells(board):
		var center: Vector2 = view.cell_to_screen(cell)
		for offset: Vector2 in [Vector2.ZERO, Vector2(-1, -1), Vector2(1, 1)]:
			if view.screen_to_cell(center + offset * near_edge) != cell:
				return false
	var before: Vector2 = view.cell_to_screen(Vector2i.ZERO)
	var after: Vector2 = view.cell_to_screen(Vector2i(board.get_width() - 1, board.get_height() - 1))
	var step: float = view.get_cell_size() * 0.5 + 1.0
	return (view.screen_to_cell(before - Vector2(step, 0)) == BoardView.NO_CELL
			and view.screen_to_cell(before - Vector2(0, step)) == BoardView.NO_CELL
			and view.screen_to_cell(after + Vector2(step, 0)) == BoardView.NO_CELL
			and view.screen_to_cell(after + Vector2(0, step)) == BoardView.NO_CELL)


## Visible TileView nodes, including any left behind by mistake.
func _shown_tiles(view: BoardView) -> int:
	var count: int = 0
	for node: Node in view.find_children("*", "Node2D", true, false):
		if node is TileView and node.visible:
			count += 1
	return count


func _tiles(board: BoardModel) -> Array[Tile]:
	var tiles: Array[Tile] = []
	for cell: Vector2i in _cells(board):
		tiles.append(board.get_tile(cell.x, cell.y))
	return tiles


func _cells(board: BoardModel) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for row: int in board.get_height():
		for col: int in board.get_width():
			cells.append(Vector2i(col, row))
	return cells


func _check(ok: bool, label: String) -> void:
	print("ok   " if ok else "FAIL ", label)
	if not ok:
		_failures += 1
