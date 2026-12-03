extends SceneTree
## Run: godot --headless --path . --script res://tests/test_super_visuals.gd
##
## Placeholder visuals of the abilities and the level for trying them by hand.

var _failures: int = 0


func _initialize() -> void:
	_run()


func _run() -> void:
	await _test_tile_view()
	await _test_flash()
	await _test_dev_level()
	print("RESULT: ", "PASS" if _failures == 0 else "FAIL (%d)" % _failures)
	quit(0 if _failures == 0 else 1)


func _test_tile_view() -> void:
	var board: BoardModel = BoardModel.new(9, 2)
	for color: Tile.AppleColor in Tile.AppleColor.values():
		board.set_tile(color, 0, Tile.new(color, Tile.TileKind.SUPER))
		board.set_tile(color, 1, Tile.new(color))
	board.set_tile(0, 1, Tile.new(Tile.AppleColor.RED, Tile.TileKind.STONE))
	board.get_tile(Tile.AppleColor.BLUE, 1).frozen = true
	board.add_worm(board.get_tile(1, 1), board.get_tile(2, 1))
	var view: BoardView = BoardView.new()
	root.add_child(view)
	view.size = Vector2(1200, 600)
	view.build(board)
	await process_frame
	await process_frame
	_check(view.get_tile_view(Vector2i(0, 1)).kind == Tile.TileKind.STONE
			and view.get_tile_view(Vector2i(Tile.AppleColor.BLUE, 1)).frozen
			and view.get_tile_view(Vector2i(1, 1)).has_worm and view.get_tile_view(Vector2i(2, 1)).has_worm
			and not view.get_tile_view(Vector2i(3, 1)).has_worm, "stone, ice and worm reach the view")
	board.remove_worm(board.get_tile(1, 1).worm_id)
	view.update_all_tiles()
	_check(not view.get_tile_view(Vector2i(1, 1)).has_worm, "a removed worm disappears")
	view.free()


func _test_flash() -> void:
	var game: Game = load("res://scenes/main.tscn").instantiate()
	game.cascade_diagnostics = false
	root.add_child(game)
	await process_frame
	await process_frame
	game.board_view.snap_duration = 0.0
	game.board_view.set_resolve_durations(0.0)
	game.resolve_pause = 0.05
	var board: BoardModel = BoardModel.new(4, 3)
	var colors: Array = [[2, 2, 0, 1], [0, 3, 2, 4], [1, 5, 4, 0]]
	for row: int in 3:
		for col: int in 4:
			board.set_tile(col, row, Tile.new(colors[row][col]))
	board.get_tile(0, 0).kind = Tile.TileKind.SUPER
	game.show_board(board)
	game.input_controller.line_released.emit(MoveSystem.Axis.VERTICAL, 2, -1.0)
	var cells: Array[Vector2i] = game.board_view.get_flashed_cells()
	cells.sort()
	_check(cells == [Vector2i(0, 0), Vector2i(0, 1), Vector2i(0, 2)], "cells hit by the effect flash")
	game.restart()
	_check(game.board_view.get_flashed_cells().is_empty(), "Restart removes the flash")
	game.show_board(board)
	game.board_view.flash_cells([Vector2i(1, 1)], Color.RED)
	await create_timer(0.8).timeout
	_check(game.board_view.get_flashed_cells().is_empty(), "the flash ends by itself")
	game.free()


func _test_dev_level() -> void:
	var level: LevelConfig = LevelConfig.load_from_file("res://levels/level_dev_supers.json")
	_check(level != null and level.colors.size() == 9 and level.supers_enabled.size() == 9,
			"dev level has every color and SUPER")
	var game: Game = load("res://scenes/main.tscn").instantiate()
	game.cascade_diagnostics = false
	game.level = level
	root.add_child(game)
	await process_frame
	await process_frame
	game.board_view.snap_duration = 0.0
	game.board_view.set_resolve_durations(0.0)
	game.resolve_pause = 0.0
	game.score_system.target_score = 100000000
	game._generator.set_seed(2)
	game._resolver.super_system.set_seed(2)
	game.restart()
	var created: Dictionary = {}
	var used: Dictionary = {}
	game._resolver.super_system.super_created.connect(
			func(tile: Tile, _cell: Vector2i) -> void: created[tile.color] = true)
	game._resolver.super_system.super_activated.connect(
			func(tile: Tile, _cell: Vector2i) -> void: used[tile.color] = true)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 2
	var wrong: int = 0
	for move: int in 250:
		if game.state == Game.State.NO_MOVES:
			game.restart()
		var moves: Array = []
		for axis: MoveSystem.Axis in MoveSystem.Axis.values():
			for line: int in (7 if axis == MoveSystem.Axis.HORIZONTAL else 9):
				for offset: int in [1, 2, 3, 4, 5, 6]:
					if not MoveSystem.find_matches_after_shift(game.board, axis, line, offset).is_empty():
						moves.append([axis, line, offset])
		if moves.is_empty():
			game.restart()
			continue
		var picked: Array = moves[rng.randi_range(0, moves.size() - 1)]
		game.input_controller.line_released.emit(picked[0], picked[1], float(picked[2]))
		if game.state not in [Game.State.READY, Game.State.NO_MOVES]:
			wrong += 1
		if "." in game.board.to_debug_string() or not MatchFinder.find_matches(game.board).is_empty():
			wrong += 1
	_check(wrong == 0, "250 moves on the dev level")
	_check(created.size() == 9 and used.size() == 9, "every SUPER was made (%d) and used (%d)"
			% [created.size(), used.size()])
	game.free()


func _check(ok: bool, label: String) -> void:
	print("ok   " if ok else "FAIL ", label)
	if not ok:
		_failures += 1
