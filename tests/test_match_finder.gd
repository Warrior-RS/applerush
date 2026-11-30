extends SceneTree
## Run: godot --headless --path . --script res://tests/test_match_finder.gd
##
## Boards are drawn as text: color symbols, "*" after SUPER, "." for empty.
## Expected groups are drawn the same way, with "#" on the cells of the group.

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
	_test_lines()
	_test_shapes()
	_test_no_match()
	_test_edges_do_not_wrap()
	_test_several_groups()
	_test_super_and_empty()
	_test_board_is_not_changed()
	_test_random_boards()
	print("RESULT: ", "PASS" if _failures == 0 else "FAIL (%d)" % _failures)
	quit(0 if _failures == 0 else 1)


func _test_lines() -> void:
	_expect("horizontal 3", ["R R R", "C L C", "L C L"], [["# # #", ". . .", ". . ."]])
	_expect("horizontal 4", ["R R R R", "C L C L"], [["# # # #", ". . . ."]])
	_expect("horizontal 5 at the bottom", ["C L C L C", "R R R R R"],
			[[". . . . .", "# # # # #"]])
	_expect("vertical 3", ["R C L", "R L C", "R C L"], [["# . .", "# . .", "# . ."]])
	_expect("vertical 4 at the right edge", ["C R", "L R", "C R", "L R"],
			[[". #", ". #", ". #", ". #"]])


func _test_shapes() -> void:
	_expect("L of 3, corner bottom-left", ["R C", "R R"], [["# .", "# #"]])
	_expect("L of 3, corner bottom-right", ["C R", "R R"], [[". #", "# #"]])
	_expect("L of 3, corner top-left", ["R R", "R C"], [["# #", "# ."]])
	_expect("L of 3, corner top-right", ["R R", "C R"], [["# #", ". #"]])
	_expect("square 2x2", ["R R", "R R"], [["# #", "# #"]])
	_expect("L of 4", ["R C L", "R R R"], [["# . .", "# # #"]])
	_expect("T of 4", ["R R R", "C R L"], [["# # #", ". # ."]])
	_expect("S of 4", ["C R R", "R R L"], [[". # #", "# # ."]])
	_expect("plus of 5", ["C R L", "R R R", "L R C"], [[". # .", "# # #", ". # ."]])
	_expect("crossing lines are one group",
			["R R R R R", "C L R L C", "L C R C L"],
			[["# # # # #", ". . # . .", ". . # . ."]])
	_expect("ring of 8", ["R R R", "R C R", "R R R"], [["# # #", "# . #", "# # #"]])
	_expect("U joined only at the bottom", ["R C R", "R L R", "R R R"],
			[["# . #", "# . #", "# # #"]])
	_expect("whole board", ["R R R", "R R R"], [["# # #", "# # #"]])


func _test_no_match() -> void:
	_expect("diagonal 3", ["R C L", "C R C", "L C R"], [])
	_expect("anti-diagonal 3", ["C L R", "L R C", "R C L"], [])
	_expect("pair plus a diagonal", ["R R C", "C L R"], [])
	_expect("two in a row", ["R R C", "C L L"], [])
	_expect("line broken by another color", ["R R C R R"], [])
	_expect("board smaller than a group", ["R R"], [])


func _test_edges_do_not_wrap() -> void:
	_expect("row: 2 left + 1 right", ["R R C R"], [])
	_expect("column: 2 top + 1 bottom", ["R", "R", "C", "R"], [])
	_expect("row end and next row start", ["C L R R", "R C L C"], [])
	_expect("opposite corners", ["R C R", "C L C", "R C R"], [])
	_expect("a group does not take the opposite edge", ["R R R C R"], [["# # # . ."]])


func _test_several_groups() -> void:
	_expect("two colors", ["R R R", "C C C"], [["# # #", ". . ."], [". . .", "# # #"]])
	_expect("same color apart", ["R R R", "C L C", "R R R"],
			[["# # #", ". . .", ". . ."], [". . .", ". . .", "# # #"]])
	_expect("same color touching by a corner", ["R R R C L C", "C L C R R R"],
			[["# # # . . .", ". . . . . ."], [". . . . . .", ". . . # # #"]])
	var groups: Array[MatchGroup] = MatchFinder.find_matches(_board(["C C C", "L L L"]))
	_check(groups.size() == 2 and groups[0].color == Tile.AppleColor.CYAN
			and groups[1].color == Tile.AppleColor.LIME, "group colors")
	_check(groups.size() == 2 and groups[0].size() == 3, "group size()")


func _test_super_and_empty() -> void:
	_expect("SUPER matches its own color", ["L L* L", "C R C"], [["# # #", ". . ."]])
	_expect("SUPER does not match another color", ["R L* R R"], [])
	_expect("empty cells never match", [". . .", ". . ."], [])
	_expect("empty cell breaks a line", ["R R . R"], [])


func _test_board_is_not_changed() -> void:
	var board: BoardModel = _board(["R R R", "C L* C"])
	var before: String = board.to_debug_string()
	MatchFinder.find_matches(board)
	_check(board.to_debug_string() == before, "board is not changed")


## Compares with a deliberately different algorithm on random boards.
func _test_random_boards() -> void:
	var all_colors: Array[Tile.AppleColor] = []
	all_colors.assign(COLORS.values())
	var two_colors: Array[Tile.AppleColor] = [Tile.AppleColor.RED, Tile.AppleColor.CYAN]
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 2024
	var mismatches: int = 0
	var groups_seen: int = 0
	for i: int in 200:
		var colors: Array[Tile.AppleColor] = two_colors if i % 2 == 0 else all_colors
		var board: BoardModel = _random_board(8, 6, colors, rng)
		var found: Array = _found_cells(board)
		groups_seen += found.size()
		if _normalize(found) != _normalize(_groups_by_labels(board)):
			mismatches += 1
	_check(mismatches == 0 and groups_seen > 0,
			"200 random boards agree with label propagation (%d groups)" % groups_seen)


## Unlike BoardGenerator, leaves ready-made groups on the board.
func _random_board(width: int, height: int, colors: Array[Tile.AppleColor],
		rng: RandomNumberGenerator) -> BoardModel:
	var board: BoardModel = BoardModel.new(width, height)
	for row: int in height:
		for col: int in width:
			board.set_tile(col, row, Tile.new(colors[rng.randi_range(0, colors.size() - 1)]))
	return board


## Every cell starts with its own label; neighbors of one color take the smaller
## label until nothing changes.
func _groups_by_labels(board: BoardModel) -> Array:
	var labels: Dictionary[Vector2i, int] = {}
	for row: int in board.get_height():
		for col: int in board.get_width():
			labels[Vector2i(col, row)] = labels.size()
	var changed: bool = true
	while changed:
		changed = false
		for a: Vector2i in labels:
			for b: Vector2i in labels:
				if absi(a.x - b.x) + absi(a.y - b.y) != 1 or labels[b] >= labels[a]:
					continue
				if board.get_tile(a.x, a.y).color == board.get_tile(b.x, b.y).color:
					labels[a] = labels[b]
					changed = true
	var by_label: Dictionary[int, Array] = {}
	for cell: Vector2i in labels:
		if not by_label.has(labels[cell]):
			by_label[labels[cell]] = []
		by_label[labels[cell]].append(cell)
	var result: Array = []
	for cells: Array in by_label.values():
		if cells.size() >= 3:
			result.append(cells)
	return result


func _expect(label: String, rows: Array, masks: Array) -> void:
	var expected: Array = []
	for mask: Array in masks:
		expected.append(_mask_cells(mask))
	var actual: Array = _found_cells(_board(rows))
	var ok: bool = _normalize(actual) == _normalize(expected)
	_check(ok, label)
	if not ok:
		print("     expected ", expected, "\n     actual   ", actual)


func _found_cells(board: BoardModel) -> Array:
	var result: Array = []
	for group: MatchGroup in MatchFinder.find_matches(board):
		result.append(group.cells)
	return result


func _mask_cells(mask: Array) -> Array:
	var cells: Array = []
	for row: int in mask.size():
		var symbols: PackedStringArray = mask[row].split(" ")
		for col: int in symbols.size():
			if symbols[col] == "#":
				cells.append(Vector2i(col, row))
	return cells


## Makes group order and cell order irrelevant; duplicate cells stay visible.
func _normalize(groups: Array) -> PackedStringArray:
	var result: PackedStringArray = []
	for group: Array in groups:
		var cells: Array = group.duplicate()
		cells.sort()
		var names: PackedStringArray = []
		for cell: Vector2i in cells:
			names.append("%d,%d" % [cell.x, cell.y])
		result.append(" ".join(names))
	result.sort()
	return result


func _board(rows: Array) -> BoardModel:
	var width: int = rows[0].split(" ").size()
	var board: BoardModel = BoardModel.new(width, rows.size())
	for row: int in rows.size():
		var symbols: PackedStringArray = rows[row].split(" ")
		for col: int in width:
			if symbols[col] == ".":
				continue
			var kind: Tile.TileKind = Tile.TileKind.NORMAL
			if symbols[col].ends_with("*"):
				kind = Tile.TileKind.SUPER
			board.set_tile(col, row, Tile.new(COLORS[symbols[col][0]], kind))
	return board


func _check(ok: bool, label: String) -> void:
	print("ok   " if ok else "FAIL ", label)
	if not ok:
		_failures += 1
