extends SceneTree
## Run: godot --headless --path . --script res://tests/test_board_model.gd

const ROWS: Array[String] = [
	"R C L G B E R C",
	"C L G B E R C L",
	"L G B E R C L G",
	"G B E L* C L G B",
	"B E R C L G B E",
	"E R C L G B E R",
]
const COLORS: Dictionary[String, Tile.AppleColor] = {
	"R": Tile.AppleColor.RED,
	"C": Tile.AppleColor.CYAN,
	"L": Tile.AppleColor.LIME,
	"G": Tile.AppleColor.GREEN,
	"B": Tile.AppleColor.BROWN,
	"E": Tile.AppleColor.BEIGE,
}

var _failures: int = 0


func _initialize() -> void:
	_test_fill_read_print()
	_test_bounds()
	_test_clear()
	_test_other_size()
	print("RESULT: ", "PASS" if _failures == 0 else "FAIL (%d)" % _failures)
	quit(0 if _failures == 0 else 1)


func _make_board() -> BoardModel:
	var board: BoardModel = BoardModel.new(8, 6)
	for row: int in ROWS.size():
		var symbols: PackedStringArray = ROWS[row].split(" ")
		for col: int in symbols.size():
			var kind: Tile.TileKind = Tile.TileKind.NORMAL
			if symbols[col].ends_with("*"):
				kind = Tile.TileKind.SUPER
			board.set_tile(col, row, Tile.new(COLORS[symbols[col][0]], kind))
	return board


func _test_fill_read_print() -> void:
	var board: BoardModel = _make_board()
	board.debug_print()
	_check(board.get_width() == 8 and board.get_height() == 6, "size is 8x6")
	_check_tile(board, 0, 0, Tile.AppleColor.RED, Tile.TileKind.NORMAL)
	_check_tile(board, 7, 0, Tile.AppleColor.CYAN, Tile.TileKind.NORMAL)
	_check_tile(board, 0, 5, Tile.AppleColor.BEIGE, Tile.TileKind.NORMAL)
	_check_tile(board, 7, 5, Tile.AppleColor.RED, Tile.TileKind.NORMAL)
	_check_tile(board, 2, 1, Tile.AppleColor.GREEN, Tile.TileKind.NORMAL)
	_check_tile(board, 3, 3, Tile.AppleColor.LIME, Tile.TileKind.SUPER)
	_check_tile(board, 4, 0, Tile.AppleColor.BROWN, Tile.TileKind.NORMAL)
	_check(board.to_debug_string() == "\n".join(ROWS), "debug output format")


func _test_bounds() -> void:
	var board: BoardModel = _make_board()
	var before: String = board.to_debug_string()
	_check(board.is_inside(0, 0) and board.is_inside(7, 5), "corners are inside")
	for cell: Vector2i in [Vector2i(-1, 0), Vector2i(0, -1), Vector2i(8, 0), Vector2i(0, 6)]:
		_check(not board.is_inside(cell.x, cell.y), "%s is outside" % cell)
		_check(board.get_tile(cell.x, cell.y) == null, "%s reads null" % cell)
		_check(not board.set_tile(cell.x, cell.y, Tile.new(Tile.AppleColor.RED)),
				"%s rejects write" % cell)
	_check(board.to_debug_string() == before, "rejected writes change nothing")


func _test_clear() -> void:
	var board: BoardModel = _make_board()
	board.set_tile(1, 1, null)
	_check(board.get_tile(1, 1) == null, "null empties a cell")
	board.clear()
	var all_empty: bool = true
	for row: int in board.get_height():
		for col: int in board.get_width():
			all_empty = all_empty and board.get_tile(col, row) == null
	_check(all_empty, "clear empties every cell")
	_check(board.get_width() == 8 and board.get_height() == 6, "clear keeps the size")


func _test_other_size() -> void:
	var board: BoardModel = BoardModel.new(3, 2)
	board.set_tile(2, 1, Tile.new(Tile.AppleColor.LIME, Tile.TileKind.SUPER))
	_check(board.to_debug_string() == ". . .\n. . L*", "size comes from outside")


func _check_tile(board: BoardModel, col: int, row: int, color: Tile.AppleColor,
		kind: Tile.TileKind) -> void:
	var tile: Tile = board.get_tile(col, row)
	_check(tile != null and tile.color == color and tile.kind == kind,
			"tile (%d, %d)" % [col, row])


func _check(ok: bool, label: String) -> void:
	print("ok   " if ok else "FAIL ", label)
	if not ok:
		_failures += 1
