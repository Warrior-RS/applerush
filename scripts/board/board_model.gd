class_name BoardModel
extends RefCounted
## Logical board: a width x height grid of Tile. (0, 0) is the top-left cell.
## An empty cell is null. Knows nothing about visuals.

const EMPTY_SYMBOL: String = "."

var _width: int
var _height: int
var _cells: Array[Tile] = []  # row by row
var _worms: Dictionary[int, WormConnection] = {}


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


## A board for trying things: the same tiles and worms, its own cells. Moving tiles on it
## leaves this board as it is; changing a tile or a worm changes both.
func copy() -> BoardModel:
	var result: BoardModel = BoardModel.new(_width, _height)
	result._cells = _cells.duplicate()
	result._worms = _worms.duplicate()
	return result


## Where the tile is now, or (-1, -1) if it is not on the board.
func find_cell(tile: Tile) -> Vector2i:
	var index: int = _cells.find(tile) if tile != null else -1
	return Vector2i(-1, -1) if index < 0 else Vector2i(index % _width, index / _width)


## Pass null to empty the cell. Returns false, changing nothing, outside the board.
func set_tile(col: int, row: int, tile: Tile) -> bool:
	if not is_inside(col, row):
		return false
	_cells[_index(col, row)] = tile
	return true


## Takes the tile off the board together with its worm. Returns it, or null.
func remove_tile(col: int, row: int) -> Tile:
	var tile: Tile = get_tile(col, row)
	if tile != null:
		remove_worm(tile.worm_id)
		set_tile(col, row, null)
	return tile


func clear() -> void:
	for worm_id: int in _worms.keys():
		remove_worm(worm_id)
	_cells.clear()
	_cells.resize(_width * _height)


## Why the two apples may not be joined, or an empty string. Nothing is changed. worm_id is
## for loading; without it a new one is given.
func find_worm_problem(source: Tile, target: Tile, worm_id: int = Tile.NO_WORM) -> String:
	for end: Tile in [source, target]:
		if end == null or not _cells.has(end):
			return "an end is not on the board"
		if end.worm_id != Tile.NO_WORM:
			return "an end already has a worm"
		if end.kind != Tile.TileKind.NORMAL:
			return "an end is not an ordinary apple"
		if end.color == Tile.AppleColor.BLUE:
			return "a BLUE apple cannot have a worm"
		if not end.can_carry_worm():
			return "an end cannot have a worm"
	if source == target:
		return "both ends are the same apple"
	if worm_id != Tile.NO_WORM and _worms.has(worm_id):
		return "the ID is already used"
	return ""


## Joins two apples of the board. Returns null, changing nothing, if find_worm_problem()
## has something against it.
func add_worm(source: Tile, target: Tile, worm_id: int = Tile.NO_WORM) -> WormConnection:
	if not find_worm_problem(source, target, worm_id).is_empty():
		return null
	if worm_id == Tile.NO_WORM:
		worm_id = WormConnection.new_id()
	else:
		WormConnection.reserve_id(worm_id)
	var worm: WormConnection = WormConnection.new(worm_id, source, target)
	_worms[worm.id] = worm
	source.worm_id = worm.id
	target.worm_id = worm.id
	return worm


## Frees both apples. Returns false if there is no such worm.
func remove_worm(worm_id: int) -> bool:
	if not _worms.has(worm_id):
		return false
	var worm: WormConnection = _worms[worm_id]
	worm.source.worm_id = Tile.NO_WORM
	worm.target.worm_id = Tile.NO_WORM
	_worms.erase(worm_id)
	return true


## Null if there is no such worm.
func get_worm(worm_id: int) -> WormConnection:
	return _worms.get(worm_id)


## In the order they were made.
func get_worms() -> Array[WormConnection]:
	return _worms.values()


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
