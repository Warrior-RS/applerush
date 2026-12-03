class_name BoardSerializer
extends RefCounted
## Boards as plain data for test and dev configurations:
##     {
##       "rows": ["R C L", "G U~ #"],
##       "worms": [{"id": 1, "source": [0, 0], "target": [2, 0]}]
##     }
## A row has the same symbols as BoardModel.to_debug_string(); cells are [col, row]. "worms"
## and "id" may be missing.

const EMPTY: String = "."
const STONE: String = "#"


static func to_data(board: BoardModel) -> Dictionary:
	var worms: Array = []
	for worm: WormConnection in board.get_worms():
		var source: Vector2i = board.find_cell(worm.source)
		var target: Vector2i = board.find_cell(worm.target)
		worms.append({
			"id": worm.id,
			"source": [source.x, source.y],
			"target": [target.x, target.y],
		})
	return {"rows": Array(board.to_debug_string().split("\n")), "worms": worms}


## Returns null and reports an error if anything in the data is wrong.
static func from_data(data: Variant) -> BoardModel:
	var board: BoardModel = BoardModel.new(1, 1)
	var problem: String = "must be an object"
	if data is Dictionary:
		problem = _find_rows_problem(data.get("rows"))
		if problem.is_empty():
			board = _read_rows(data["rows"])
			problem = _read_worms(board, data.get("worms", []))
	if not problem.is_empty():
		push_error("BoardSerializer: %s" % problem)
		return null
	return board


static func _find_rows_problem(rows: Variant) -> String:
	if not rows is Array or rows.is_empty():
		return "\"rows\" must be a list of lines"
	var width: int = -1
	for row: int in rows.size():
		if not rows[row] is String:
			return "row %d must be text" % row
		var symbols: PackedStringArray = rows[row].split(" ", false)
		if symbols.is_empty() or (width >= 0 and symbols.size() != width):
			return "row %d has a wrong number of cells" % row
		width = symbols.size()
		for symbol: String in symbols:
			if not _is_known(symbol):
				return "unknown symbol %s in row %d" % [symbol, row]
	return ""


static func _is_known(symbol: String) -> bool:
	if symbol == EMPTY or symbol == STONE:
		return true
	if Tile.COLOR_SYMBOLS.find_key(symbol[0]) == null:
		return false
	if symbol.length() == 1 or symbol.substr(1) == "*":
		return true
	return symbol == Tile.COLOR_SYMBOLS[Tile.AppleColor.BLUE] + "~"


static func _read_rows(rows: Array) -> BoardModel:
	var board: BoardModel = BoardModel.new(rows[0].split(" ", false).size(), rows.size())
	for row: int in rows.size():
		var symbols: PackedStringArray = rows[row].split(" ", false)
		for col: int in symbols.size():
			if symbols[col] == EMPTY:
				continue
			var tile: Tile = Tile.new(Tile.AppleColor.RED, Tile.TileKind.STONE)
			if symbols[col] != STONE:
				tile = Tile.new(Tile.COLOR_SYMBOLS.find_key(symbols[col][0]),
						Tile.TileKind.SUPER if symbols[col].ends_with("*") else Tile.TileKind.NORMAL)
				tile.frozen = symbols[col].ends_with("~")
			board.set_tile(col, row, tile)
	return board


static func _read_worms(board: BoardModel, worms: Variant) -> String:
	if not worms is Array:
		return "\"worms\" must be a list"
	for index: int in worms.size():
		var entry: Variant = worms[index]
		if not entry is Dictionary:
			return "worm %d must be an object" % index
		var ends: Array[Tile] = []
		for key: String in ["source", "target"]:
			var cell: Variant = entry.get(key)
			if not cell is Array or cell.size() != 2 or not _is_whole(cell[0]) or not _is_whole(cell[1]):
				return "worm %d: \"%s\" must be [col, row]" % [index, key]
			ends.append(board.get_tile(int(cell[0]), int(cell[1])))
		var worm_id: int = Tile.NO_WORM
		if entry.has("id"):
			if not _is_whole(entry["id"]) or entry["id"] < 0:
				return "worm %d: \"id\" must be a whole number from 0" % index
			worm_id = int(entry["id"])
		var problem: String = board.find_worm_problem(ends[0], ends[1], worm_id)
		if not problem.is_empty():
			return "worm %d: %s" % [index, problem]
		board.add_worm(ends[0], ends[1], worm_id)
	return ""


static func _is_whole(value: Variant) -> bool:
	return (value is int or value is float) and value == int(value)
