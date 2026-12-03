extends SceneTree
## Run: godot --headless --path . --script res://tests/test_board_resolver.gd

const CascadeBoard: GDScript = preload("res://tests/cascade_test_board.gd")
const ALL_COLORS: Array[Tile.AppleColor] = [
	Tile.AppleColor.RED,
	Tile.AppleColor.CYAN,
	Tile.AppleColor.LIME,
	Tile.AppleColor.GREEN,
	Tile.AppleColor.BROWN,
	Tile.AppleColor.BEIGE,
]
const TWO_COLORS: Array[Tile.AppleColor] = [Tile.AppleColor.LIME, Tile.AppleColor.BEIGE]
const COLORS: Dictionary[String, Tile.AppleColor] = {
	"R": Tile.AppleColor.RED,
	"C": Tile.AppleColor.CYAN,
	"L": Tile.AppleColor.LIME,
	"G": Tile.AppleColor.GREEN,
	"B": Tile.AppleColor.BROWN,
	"E": Tile.AppleColor.BEIGE,
}

var _failures: int = 0
var _resolver: BoardResolver


func _initialize() -> void:
	_run()


func _run() -> void:
	var generator: BoardGenerator = BoardGenerator.new()
	generator.set_seed(11)
	_resolver = BoardResolver.new(generator)
	_test_removal()
	_test_two_groups()
	_test_gravity()
	_test_spawn()
	_test_random_boards()
	await _test_game_step()
	await _test_game_input_and_regenerate()
	print("RESULT: ", "PASS" if _failures == 0 else "FAIL (%d)" % _failures)
	quit(0 if _failures == 0 else 1)


func _test_removal() -> void:
	_expect_removal("row of 3", ["R R R", "C L C"], [". . .", "C L C"])
	_expect_removal("column of 3", ["R C", "R L", "R C"], [". C", ". L", ". C"])
	_expect_removal("L shape", ["R C", "R R"], [". C", ". ."])
	_expect_removal("square", ["R R C", "R R L"], [". . C", ". . L"])
	_expect_removal("two groups", ["R R R L", "C C C L"], [". . . L", ". . . L"])
	_expect_removal("SUPER of the group", ["L L* L", "C R C"], [". . .", "C R C"])
	_expect_removal("SUPER outside the group stays", ["R R R", "C L* C"], [". . .", "C L* C"])
	_expect_removal("no groups", ["R C R", "C L C"], ["R C R", "C L C"])

	var cells: Array[Vector2i] = [Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0)]
	var overlapping: Array[MatchGroup] = [
		MatchGroup.new(Tile.AppleColor.RED, cells),
		MatchGroup.new(Tile.AppleColor.RED, cells),
	]
	_check(_resolver.get_cells_to_remove(overlapping) == cells, "a shared cell is listed once")


func _test_two_groups() -> void:
	var board: BoardModel = _board(["E C B", "L L L", "R R R", "G B G"])
	_check(_resolver.begin(board, ALL_COLORS) and _resolver.matches.size() == 2,
			"two groups belong to one step")
	_resolver.remove_matches()
	_check(_empty_cells(board) == 6, "both are removed at once")


func _test_gravity() -> void:
	_expect_gravity("one gap", ["R", "C", ".", "L"], [".", "R", "C", "L"])
	_expect_gravity("several gaps", ["R", ".", "C", ".", "L", "."], [".", ".", ".", "R", "C", "L"])
	_expect_gravity("gap at the top stays", [".", "R", "C"], [".", "R", "C"])
	_expect_gravity("empty column", [".", ".", "."], [".", ".", "."])
	_expect_gravity("full column", ["R", "C", "R"], ["R", "C", "R"])
	_expect_gravity("columns are independent",
			["R C L", ". G .", "B . E", ". . G"], [". . .", ". . L", "R C E", "B G G"])
	_expect_gravity("SUPER falls too", ["L*", ".", "R", "."], [".", ".", "L*", "R"])

	var board: BoardModel = _board(["R", "R", ".", "R*", "."])
	var order: Array[Tile] = _column(board, 0)
	_resolver.apply_gravity(board)
	_check(_column(board, 0) == order, "same colored tiles keep their order")


func _test_spawn() -> void:
	var board: BoardModel = _board([". . R", ". C L*", "G B E"])
	var kept: Array[Tile] = [board.get_tile(2, 0), board.get_tile(1, 1), board.get_tile(2, 1),
			board.get_tile(0, 2), board.get_tile(1, 2), board.get_tile(2, 2)]
	_resolver.fill_empty_cells(board, TWO_COLORS)
	_check(_empty_cells(board) == 0, "every empty cell is filled")
	_check([board.get_tile(2, 0), board.get_tile(1, 1), board.get_tile(2, 1),
			board.get_tile(0, 2), board.get_tile(1, 2), board.get_tile(2, 2)] == kept,
			"existing tiles stay")
	var allowed: bool = true
	var seen: Dictionary[Tile.AppleColor, bool] = {}
	for i: int in 30:
		var empty: BoardModel = BoardModel.new(8, 6)
		_resolver.fill_empty_cells(empty, TWO_COLORS)
		allowed = allowed and _empty_cells(empty) == 0
		for tile: Tile in _tiles(empty):
			allowed = allowed and tile.color in TWO_COLORS and tile.kind == Tile.TileKind.NORMAL
			seen[tile.color] = true
	_check(allowed and seen.size() == 2, "new tiles are NORMAL and of every available color")


## Full step on boards with groups, checked column by column.
func _test_random_boards() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 5
	var wrong: int = 0
	var removed_total: int = 0
	for i: int in 200:
		var size: Vector2i = Vector2i(8, 6) if i % 2 == 0 else Vector2i(9, 7)
		var board: BoardModel = BoardModel.new(size.x, size.y)
		for row: int in size.y:
			for col: int in size.x:
				board.set_tile(col, row, Tile.new(ALL_COLORS[rng.randi_range(0, 3)]))
		var matches: Array[MatchGroup] = MatchFinder.find_matches(board)
		var matched: Dictionary[Vector2i, bool] = {}
		for group: MatchGroup in matches:
			for cell: Vector2i in group.cells:
				matched[cell] = true
		removed_total += matched.size()
		var survivors: Array = []
		for col: int in size.x:
			var column: Array[Tile] = []
			for row: int in size.y:
				if not matched.has(Vector2i(col, row)):
					column.append(board.get_tile(col, row))
			survivors.append(column)

		_resolver.remove_cells(board, _resolver.get_cells_to_remove(matches))
		if _empty_cells(board) != matched.size():
			wrong += 1
		_resolver.apply_gravity(board)
		for col: int in size.x:
			for row: int in size.y:
				var gap: int = size.y - survivors[col].size()
				var expected: Tile = survivors[col][row - gap] if row >= gap else null
				if board.get_tile(col, row) != expected:
					wrong += 1
		_resolver.fill_empty_cells(board, ALL_COLORS)
		if _empty_cells(board) != 0:
			wrong += 1
		for col: int in size.x:
			var all: Array[Tile] = _column(board, col)
			if all.slice(size.y - survivors[col].size()) != survivors[col]:
				wrong += 1
	_check(wrong == 0 and removed_total > 0,
			"200 random boards (%d tiles removed)" % removed_total)


func _test_game_step() -> void:
	var game: Game = await _create_game()
	var states: Array = []
	game.state_changed.connect(func(state: Game.State) -> void: states.append(state))
	# New apples that make no cascade.
	var spawn: Array[String] = ["L", "B", "R"]
	game._resolver = BoardResolver.new(CascadeBoard.ScriptedGenerator.new(spawn))
	game.show_board(_board(["E R B", "G C R", "R R C", "C B G"]))
	var board: BoardModel = game.board
	var falling: Array[Tile] = [board.get_tile(0, 0), board.get_tile(0, 1),
			board.get_tile(1, 0), board.get_tile(1, 1)]
	var bottom: Array[Tile] = [board.get_tile(0, 3), board.get_tile(1, 3), board.get_tile(2, 3)]
	# Column 2 down by one puts R at (2, 2): row 2 becomes R R R.
	_move_column(game, 2, 1)
	_check(game.state == Game.State.MATCH_REMOVAL and _empty_cells(board) == 3
			and board.get_tile(0, 2) == null and board.get_tile(1, 2) == null
			and board.get_tile(2, 2) == null, "matched tiles are removed first")
	_check(_view_matches(game), "the view shows the gaps")
	await _wait_ready(game)
	_check(_empty_cells(board) == 0 and _view_matches(game), "then the board is full again")
	_check([board.get_tile(0, 1), board.get_tile(0, 2), board.get_tile(1, 1),
			board.get_tile(1, 2)] == falling, "tiles above fell in order")
	_check(board.get_tile(0, 3) == bottom[0] and board.get_tile(1, 3) == bottom[1],
			"tiles below stay")
	_check(states == [Game.State.SNAPPING, Game.State.VALIDATING,
			Game.State.MATCH_REMOVAL, Game.State.GRAVITY, Game.State.SPAWN, Game.State.CASCADE_CHECK,
			Game.State.READY], "states")
	game.free()


func _test_game_input_and_regenerate() -> void:
	var game: Game = await _create_game()
	game.show_board(_board(["E R B", "G C R", "R R C", "C B G"]))
	_move_column(game, 2, 1)
	var gaps: String = game.board.to_debug_string()
	_check(game.state == Game.State.MATCH_REMOVAL and not game.input_controller.enabled,
			"input is blocked in MATCH_REMOVAL")
	var dragged: Array = []
	game.input_controller.line_dragged.connect(
			func(_axis: int, _line: int, _offset: float) -> void: dragged.append(true))
	var from: Vector2 = game.board_view.cell_to_screen(Vector2i(0, 0))
	for pressed: bool in [true, false]:
		var event: InputEventMouseButton = InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = from
		root.push_input(event, true)
		var motion: InputEventMouseMotion = InputEventMouseMotion.new()
		motion.position = from + Vector2(300, 0)
		root.push_input(motion, true)
	_check(dragged.is_empty() and game.board.to_debug_string() == gaps,
			"a drag in MATCH_REMOVAL does nothing")
	game.regenerate()
	var tiles: Array[Tile] = _tiles(game.board)
	await create_timer(1.0).timeout
	_check(game.state == Game.State.READY and _tiles(game.board) == tiles and _view_matches(game)
			and game.input_controller.enabled, "Regenerate in MATCH_REMOVAL drops the step")
	game.free()


func _create_game() -> Game:
	var game: Game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	await process_frame
	game.board_view.snap_duration = 0.0
	game.board_view.set_resolve_durations(0.0)
	game.score_system.target_score = 1000000
	return game


## The same signal the InputController sends at the end of a drag.
func _move_column(game: Game, col: int, steps: int) -> void:
	game.input_controller.line_released.emit(MoveSystem.Axis.VERTICAL, col, float(steps))


func _wait_ready(game: Game) -> void:
	var started: int = Time.get_ticks_msec()
	while game.is_resolving() and Time.get_ticks_msec() - started < 3000:
		await process_frame


func _view_matches(game: Game) -> bool:
	for row: int in game.board.get_height():
		for col: int in game.board.get_width():
			var tile: Tile = game.board.get_tile(col, row)
			var tile_view: TileView = game.board_view.get_tile_view(Vector2i(col, row))
			if (tile == null) != (tile_view == null):
				return false
			if tile != null and (tile_view.color != tile.color or tile_view.kind != tile.kind):
				return false
	return true


func _expect_removal(label: String, rows: Array, expected: Array) -> void:
	var board: BoardModel = _board(rows)
	_resolver.remove_cells(board, _resolver.get_cells_to_remove(MatchFinder.find_matches(board)))
	_check(board.to_debug_string() == "\n".join(PackedStringArray(expected)), "removal: " + label)


func _expect_gravity(label: String, rows: Array, expected: Array) -> void:
	var board: BoardModel = _board(rows)
	_resolver.apply_gravity(board)
	_check(board.to_debug_string() == "\n".join(PackedStringArray(expected)), "gravity: " + label)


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


## Non-empty tiles of a column, top to bottom.
func _column(board: BoardModel, col: int) -> Array[Tile]:
	var tiles: Array[Tile] = []
	for row: int in board.get_height():
		if board.get_tile(col, row) != null:
			tiles.append(board.get_tile(col, row))
	return tiles


func _tiles(board: BoardModel) -> Array[Tile]:
	var tiles: Array[Tile] = []
	for col: int in board.get_width():
		tiles.append_array(_column(board, col))
	return tiles


func _empty_cells(board: BoardModel) -> int:
	return board.get_width() * board.get_height() - _tiles(board).size()


func _check(ok: bool, label: String) -> void:
	print("ok   " if ok else "FAIL ", label)
	if not ok:
		_failures += 1
