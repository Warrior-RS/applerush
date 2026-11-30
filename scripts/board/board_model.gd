class_name BoardModel
extends RefCounted
## Logical board: a width x height grid of Tile. (0, 0) is the top-left cell.
## An empty cell is null. Knows nothing about visuals.

const EMPTY_SYMBOL: String = "."

var _width: int
var _height: int
var _cells: Array[Tile] = []  # row by row


func _init(board_width: int, board_height: int) -> void:
	assert(board_width > 0 and board_height > 0, "Board size must be positive")
	_width = board_width
	_height = board_height
	clear()


func get_width() -> int:
	return _width


func get_height() -> int:
	return _height


func is_inside(col: int, row: int) -> bool:
	return col >= 0 and col < _width and row >= 0 and row < _height


## Returns null for an empty cell and for coordinates outside the board.
func get_tile(col: int, row: int) -> Tile:
	if not is_inside(col, row):
		return null
	return _cells[_index(col, row)]


## Pass null to empty the cell. Returns false, changing nothing, outside the board.
func set_tile(col: int, row: int, tile: Tile) -> bool:
	if not is_inside(col, row):
		return false
	_cells[_index(col, row)] = tile
	return true


func clear() -> void:
	_cells.clear()
	_cells.resize(_width * _height)


func to_debug_string() -> String:
	var lines: PackedStringArray = []
	for row: int in _height:
		var symbols: PackedStringArray = []
		for col: int in _width:
			var tile: Tile = get_tile(col, row)
			symbols.append(EMPTY_SYMBOL if tile == null else tile.to_debug_string())
		lines.append(" ".join(symbols))
	return "\n".join(lines)


func debug_print() -> void:
	print(to_debug_string())


func _index(col: int, row: int) -> int:
	return row * _width + col
