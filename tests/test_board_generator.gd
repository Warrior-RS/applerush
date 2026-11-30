extends SceneTree
## Run: godot --headless --path . --script res://tests/test_board_generator.gd

const SEED: int = 12345
const ALL_COLORS: Array[Tile.AppleColor] = [
	Tile.AppleColor.RED,
	Tile.AppleColor.CYAN,
	Tile.AppleColor.LIME,
	Tile.AppleColor.GREEN,
	Tile.AppleColor.BROWN,
	Tile.AppleColor.BEIGE,
]
const FIVE_COLORS: Array[Tile.AppleColor] = [
	Tile.AppleColor.CYAN,
	Tile.AppleColor.LIME,
	Tile.AppleColor.GREEN,
	Tile.AppleColor.BROWN,
	Tile.AppleColor.BEIGE,
]
const TWO_COLORS: Array[Tile.AppleColor] = [Tile.AppleColor.LIME, Tile.AppleColor.BEIGE]

var _failures: int = 0


func _initialize() -> void:
	_test_generate_8x6()
	_test_color_subset()
	_test_other_size()
	_test_seed()
	_test_invalid_parameters()
	_test_playable_boards()
	_test_attempt_limit()
	print("RESULT: ", "PASS" if _failures == 0 else "FAIL (%d)" % _failures)
	quit(0 if _failures == 0 else 1)


func _generate(width: int, height: int, colors: Array[Tile.AppleColor],
		seed_value: int) -> BoardModel:
	var generator: BoardGenerator = BoardGenerator.new()
	generator.set_seed(seed_value)
	return generator.generate(width, height, colors)


func _test_generate_8x6() -> void:
	var board: BoardModel = _generate(8, 6, ALL_COLORS, SEED)
	board.debug_print()
	_check(board.get_width() == 8 and board.get_height() == 6, "size is 8x6")
	_check(_tiles(board).size() == 48, "48 filled cells")
	_check(_only_allowed(board, ALL_COLORS), "only allowed colors")
	_check(_all_normal(board), "all tiles are NORMAL")

	var seen: Dictionary[Tile.AppleColor, bool] = {}
	for seed_value: int in 100:
		for tile: Tile in _tiles(_generate(8, 6, ALL_COLORS, seed_value)):
			seen[tile.color] = true
	_check(seen.size() == ALL_COLORS.size(), "every allowed color appears")


func _test_color_subset() -> void:
	var ok: bool = true
	for seed_value: int in 10:
		var board: BoardModel = _generate(8, 6, FIVE_COLORS, seed_value)
		ok = ok and _tiles(board).size() == 48
		ok = ok and _only_allowed(board, FIVE_COLORS) and _all_normal(board)
	_check(ok, "five allowed colors, 10 boards")


func _test_other_size() -> void:
	var board: BoardModel = _generate(9, 7, ALL_COLORS, SEED)
	_check(board.get_width() == 9 and board.get_height() == 7, "size is 9x7")
	_check(_tiles(board).size() == 63, "63 filled cells")


func _test_seed() -> void:
	var first: String = _generate(8, 6, ALL_COLORS, SEED).to_debug_string()
	_check(_generate(8, 6, ALL_COLORS, SEED).to_debug_string() == first,
			"same seed gives the same board")
	_check(_generate(8, 6, ALL_COLORS, SEED + 1).to_debug_string() != first,
			"another seed gives another board")

	var generator: BoardGenerator = BoardGenerator.new()
	generator.set_seed(SEED)
	generator.generate(8, 6, ALL_COLORS)
	generator.set_seed(SEED)
	_check(generator.generate(8, 6, ALL_COLORS).to_debug_string() == first,
			"setting the seed again restarts the sequence")

	var unseeded_a: String = BoardGenerator.new().generate(8, 6, ALL_COLORS).to_debug_string()
	var unseeded_b: String = BoardGenerator.new().generate(8, 6, ALL_COLORS).to_debug_string()
	_check(unseeded_a != unseeded_b, "boards differ without a seed")


func _test_invalid_parameters() -> void:
	var no_colors: Array[Tile.AppleColor] = []
	_check(_generate(0, 6, ALL_COLORS, SEED) == null, "zero width is rejected")
	_check(_generate(8, -1, ALL_COLORS, SEED) == null, "negative height is rejected")
	_check(_generate(8, 6, no_colors, SEED) == null, "empty color list is rejected")


func _test_playable_boards() -> void:
	var existing_matches: int = 0
	var without_moves: int = 0
	var changed: int = 0
	for seed_value: int in 100:
		var board: BoardModel = _generate(8, 6, ALL_COLORS, seed_value)
		var before: Array[Tile] = _tiles(board)
		existing_matches += MatchFinder.find_matches(board).size()
		if not MoveSystem.has_possible_move(board):
			without_moves += 1
		if _tiles(board) != before:
			changed += 1
	_check(existing_matches == 0, "0 existing matches on 100 boards")
	_check(without_moves == 0, "has_possible_move on 100 boards")
	_check(changed == 0, "validation does not change 100 boards")


func _test_attempt_limit() -> void:
	# One color always gives a match; a 2x1 board never has a move.
	var one_color: Array[Tile.AppleColor] = [Tile.AppleColor.RED]
	var generator: BoardGenerator = BoardGenerator.new()
	generator.max_attempts = 20
	_check(generator.generate(8, 6, one_color) == null,
			"gives up when every board has a match")
	_check(generator.generate(2, 1, TWO_COLORS) == null,
			"gives up when no board has a move")


## All non-empty tiles of the board.
func _tiles(board: BoardModel) -> Array[Tile]:
	var tiles: Array[Tile] = []
	for row: int in board.get_height():
		for col: int in board.get_width():
			var tile: Tile = board.get_tile(col, row)
			if tile != null:
				tiles.append(tile)
	return tiles


func _only_allowed(board: BoardModel, colors: Array[Tile.AppleColor]) -> bool:
	for tile: Tile in _tiles(board):
		if tile.color not in colors:
			return false
	return true


func _all_normal(board: BoardModel) -> bool:
	for tile: Tile in _tiles(board):
		if tile.kind != Tile.TileKind.NORMAL:
			return false
	return true


func _check(ok: bool, label: String) -> void:
	print("ok   " if ok else "FAIL ", label)
	if not ok:
		_failures += 1
