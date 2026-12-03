extends SceneTree
## Run: godot --headless --path . --script res://tests/test_animation.gd
##
## Time is moved by hand (Tween.custom_step), so nothing waits for real seconds.

const CascadeBoard: GDScript = preload("res://tests/cascade_test_board.gd")
const S: Dictionary = GameStateMachine.State
const CELL_TIME: float = 0.1
const COLORS: Dictionary[String, Tile.AppleColor] = {
	"R": Tile.AppleColor.RED,
	"C": Tile.AppleColor.CYAN,
	"L": Tile.AppleColor.LIME,
	"G": Tile.AppleColor.GREEN,
	"B": Tile.AppleColor.BROWN,
	"E": Tile.AppleColor.BEIGE,
}

var _failures: int = 0
var _calls: int = 0


func _initialize() -> void:
	_run()


func _run() -> void:
	_test_find_falls()
	await _test_fall_distances()
	await _test_columns_together()
	await _test_spawn()
	await _test_removal()
	await _test_callbacks()
	await _test_zero_durations()
	await _test_resize()
	await _test_suspend_view()
	await _test_game_phases()
	await _test_game_input()
	await _test_game_model()
	await _test_game_restart()
	await _test_game_suspend()
	await _test_game_long_cascade()
	await _test_game_no_orphans()
	print("RESULT: ", "PASS" if _failures == 0 else "FAIL (%d)" % _failures)
	quit(0 if _failures == 0 else 1)


# ------------------------------------------------------------ the plan of a fall

func _test_find_falls() -> void:
	var resolver: BoardResolver = BoardResolver.new(BoardGenerator.new())
	var board: BoardModel = _board(["R . C", ". L .", "G . .", ". . E"])
	var before: String = board.to_debug_string()
	_check(resolver.find_falls(board) == ({
		Vector2i(0, 2): Vector2i(0, 3), Vector2i(0, 0): Vector2i(0, 2),
		Vector2i(1, 1): Vector2i(1, 3), Vector2i(2, 0): Vector2i(2, 2),
	} as Dictionary[Vector2i, Vector2i]) and board.to_debug_string() == before,
			"find_falls tells where tiles go and changes nothing")
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 4
	var wrong: int = 0
	var longest: int = 0
	for i: int in 300:
		board = BoardModel.new(8, 6)
		for row: int in 6:
			for col: int in 8:
				if rng.randf() < 0.6:
					board.set_tile(col, row, Tile.new(rng.randi_range(0, 5)))
		var falls: Dictionary[Vector2i, Vector2i] = resolver.find_falls(board)
		var expected: Dictionary = {}
		for row: int in 6:
			for col: int in 8:
				var cell: Vector2i = Vector2i(col, row)
				var tile: Tile = board.get_tile(col, row)
				if tile != null:
					expected[falls.get(cell, cell)] = tile
					longest = maxi(longest, falls.get(cell, cell).y - row)
		resolver.apply_gravity(board)
		for row: int in 6:
			for col: int in 8:
				if board.get_tile(col, row) != expected.get(Vector2i(col, row)):
					wrong += 1
	_check(wrong == 0 and longest == 5, "find_falls agrees with apply_gravity on 300 boards")


# ------------------------------------------------------------ the view

func _test_fall_distances() -> void:
	for case: Array in [["1 cell", ["R", "C", "L", "."], 1], ["3 cells", ["R", ".", ".", "."], 3],
			["the whole board", ["R", ".", ".", ".", ".", "."], 5]]:
		var board: BoardModel = _board(case[1])
		var view: BoardView = await _create_view(board)
		var last: int = case[2] + (1 if case[2] == 1 else 0)
		var start: Vector2i = Vector2i(0, 2) if case[2] == 1 else Vector2i(0, 0)
		var end: Vector2i = start + Vector2i(0, case[2])
		var tile_view: TileView = view.get_tile_view(start)
		_fall(view, board)
		_check(view.get_tile_view(end) == tile_view and _rows(view, tile_view) == float(start.y),
				"%s: the same picture starts where it was" % case[0])
		var previous: float = start.y
		var down: bool = true
		var steps: int = 0
		while view.is_playing() and steps < 100:
			_step(0.03)
			var now: float = _rows(view, tile_view)
			down = down and now >= previous - 0.001 and now <= end.y + 0.001
			previous = now
			steps += 1
		_check(down and steps == ceili(case[2] * CELL_TIME / 0.03) or (down and steps <= last * 4 + 1),
				"%s: it only goes down" % case[0])
		_check(_rows(view, tile_view) == float(end.y) and _exact(view, board) and _calls == 1,
				"%s: it ends exactly in its cell" % case[0])
		view.free()


func _test_columns_together() -> void:
	var board: BoardModel = _board(["R C L G", ". G B E", ". . R C", ". . . L"])
	var view: BoardView = await _create_view(board)
	var moving: Dictionary[TileView, Vector2i] = {}
	var falls: Dictionary[Vector2i, Vector2i] = BoardResolver.new(BoardGenerator.new()).find_falls(board)
	for from: Vector2i in falls:
		moving[view.get_tile_view(from)] = from
	_fall(view, board)
	var all_move: bool = moving.size() == 6
	for tile_view: TileView in moving:
		all_move = all_move and _rows(view, tile_view) == float(moving[tile_view].y)
	_step(CELL_TIME * 0.5)
	for tile_view: TileView in moving:
		var from: Vector2i = moving[tile_view]
		var now: float = _rows(view, tile_view)
		all_move = all_move and now > from.y and now < falls[from].y
	_check(all_move and _rows(view, view.get_tile_view(Vector2i(3, 0))) == 0.0,
			"all columns start together, a full one stays")
	_step(CELL_TIME * 0.6)
	_check(_rows(view, view.get_tile_view(Vector2i(2, 3))) == 3.0 and view.is_playing()
			and _rows(view, view.get_tile_view(Vector2i(0, 3))) < 3.0, "a short way ends earlier")
	_step(1.0)
	_check(_exact(view, board) and not view.is_playing() and _calls == 1, "and all of them arrive")
	view.free()


func _test_spawn() -> void:
	for rows: int in [1, 2, 6]:
		var board: BoardModel = BoardModel.new(3, 6)
		for row: int in range(rows, 6):
			board.set_tile(0, row, Tile.new(Tile.AppleColor.RED))
		for col: int in [1, 2]:
			for row: int in 6:
				board.set_tile(col, row, Tile.new(Tile.AppleColor.CYAN))
		var view: BoardView = await _create_view(board)
		var kept: TileView = view.get_tile_view(Vector2i(1, 0))
		var cells: Array[Vector2i] = []
		for row: int in rows:
			cells.append(Vector2i(0, row))
			board.set_tile(0, row, Tile.new(Tile.AppleColor.LIME))
		_calls = 0
		view.animate_spawn(cells, _count)
		var above: bool = true
		var top: float = INF
		for cell: Vector2i in cells:
			var start: float = _rows(view, view.get_tile_view(cell))
			above = above and start <= -1.0 and start == float(cell.y - rows)
			top = minf(top, start)
		_check(above and top == -rows, "%d new apples start above the board, in order" % rows)
		_check(view.get_tile_view(Vector2i(0, 0)).get_parent().clip_contents
				and (rows == 6 or _rows(view, view.get_tile_view(Vector2i(0, rows))) == float(rows)),
				"%d new apples: hidden over the edge, the others do not move" % rows)
		_step(CELL_TIME * rows * 0.5)
		var between: float = _rows(view, view.get_tile_view(Vector2i(0, 0)))
		_check(between > -rows and between < 0.0 and kept.position == _cell_position(view, Vector2i(1, 0)),
				"%d new apples come down" % rows)
		_step(CELL_TIME * rows)
		_check(_exact(view, board) and _calls == 1, "%d new apples end exactly in their cells" % rows)
		view.free()


func _test_removal() -> void:
	var board: BoardModel = _board(["R R R C", "L G B E"])
	var view: BoardView = await _create_view(board)
	var cells: Array[Vector2i] = [Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0)]
	var old: Array = cells.map(func(cell: Vector2i) -> TileView: return view.get_tile_view(cell))
	for cell: Vector2i in cells:
		board.set_tile(cell.x, cell.y, null)
	# A new SUPER stands in one of the cells at once.
	board.set_tile(1, 0, Tile.new(Tile.AppleColor.LIME, Tile.TileKind.SUPER))
	_calls = 0
	view.animate_removal(cells, _count)
	var made: TileView = view.get_tile_view(Vector2i(1, 0))
	_check(view.get_tile_view(Vector2i(0, 0)) == null and made.kind == Tile.TileKind.SUPER
			and made not in old and made.modulate.a == 1.0 and _nodes(view) == 9,
			"removed apples are no longer in the cells, a new SUPER is")
	var previous: float = 1.1
	var fades: bool = true
	for i: int in 4:
		fades = fades and old[0].modulate.a < previous and old[0].modulate.a == old[2].modulate.a
		previous = old[0].modulate.a
		_step(0.02)
	_check(fades and old[0].scale.x < 1.0 and _calls == 0, "they fade together")
	_step(1.0)
	_check(_nodes(view) == 6 and _calls == 1 and not is_instance_valid(old[0])
			and not is_instance_valid(old[2]), "then they are gone")
	view.free()


func _test_callbacks() -> void:
	var board: BoardModel = _board(["R C", ". ."])
	var view: BoardView = await _create_view(board)
	_fall(view, board)
	_step(5.0)
	_step(5.0)
	view.finish_animations()
	_check(_calls == 1, "the end is told once")

	board = _board(["R C", ". ."])
	view.build(board)
	_fall(view, board)
	_step(0.03)
	view.cancel_animations()
	_step(5.0)
	_check(_calls == 0 and _exact(view, board) and _tweens() == 0, "a cancelled one tells nothing and leaves order")

	board = _board(["R C", ". ."])
	view.build(board)
	_fall(view, board)
	view.build(_board(["R C", "L G"]))
	_step(5.0)
	_check(_calls == 0 and _nodes(view) == 4 and _tweens() == 0, "build cancels")

	board = _board(["R C", "L G"])
	view.build(board)
	_calls = 0
	for i: int in 5:
		board.set_tile(i % 2, 0, null)
		view.animate_removal([Vector2i(i % 2, 0)], _count)
		board.set_tile(i % 2, 0, Tile.new(Tile.AppleColor.RED))
		view.animate_spawn([Vector2i(i % 2, 0)], _count)
	_step(5.0)
	_check(_calls == 1 and _nodes(view) == 4 and _exact(view, board) and _tweens() == 0,
			"a new animation replaces the old one")

	# A callback that starts the next one.
	board.set_tile(0, 0, null)
	var order: Array = []
	view.animate_removal([Vector2i(0, 0)], func() -> void:
		order.append("removed")
		board.set_tile(0, 0, Tile.new(Tile.AppleColor.LIME))
		view.animate_spawn([Vector2i(0, 0)], func() -> void: order.append("spawned")))
	_step(1.0)
	_check(order == ["removed"] and view.is_playing(), "the next one starts from the callback")
	_step(1.0)
	_check(order == ["removed", "spawned"] and not view.is_playing(), "and ends by itself")
	view.free()


func _test_zero_durations() -> void:
	var board: BoardModel = _board(["R C", ". ."])
	var view: BoardView = await _create_view(board)
	view.set_resolve_durations(0.0)
	_fall(view, board)
	_check(_calls == 1 and _exact(view, board) and _tweens() == 0, "zero duration: at once")
	_calls = 0
	board.set_tile(0, 1, null)
	view.animate_removal([Vector2i(0, 1)], _count)
	board.set_tile(0, 1, Tile.new(Tile.AppleColor.RED))
	view.animate_spawn([Vector2i(0, 1)], _count)
	_check(_calls == 2 and _nodes(view) == 2, "removal and spawn too")
	view.set_resolve_durations(CELL_TIME)
	_calls = 0
	view.animate_falls({}, _count)
	view.animate_spawn([], _count)
	view.animate_removal([], _count)
	_check(_calls == 3 and _tweens() == 0, "nothing to show takes no time")
	view.free()


func _test_resize() -> void:
	var board: BoardModel = _board(["R C L", ". . G", ". . ."])
	var view: BoardView = await _create_view(board)
	_fall(view, board)
	_step(CELL_TIME)
	var tile_view: TileView = view.get_tile_view(Vector2i(0, 2))
	var rows: float = _rows(view, tile_view)
	view.size = Vector2(300, 240)
	_check(is_equal_approx(_rows(view, tile_view), rows) and rows > 0.0 and rows < 2.0,
			"a resize keeps the falling tile on its way")
	_step(5.0)
	_check(_exact(view, board) and _calls == 1, "and it arrives in the new size")
	board.set_tile(0, 2, null)
	view.animate_removal([Vector2i(0, 2)], _count)
	view.size = Vector2(600, 600)
	var fading: TileView = view._fading.keys()[0]
	_check(fading.position == _cell_position(view, Vector2i(0, 2)) and fading.cell_size == view.get_cell_size(),
			"a fading tile follows a resize")
	view.free()


func _test_suspend_view() -> void:
	for what: int in [Node.NOTIFICATION_APPLICATION_PAUSED, Node.NOTIFICATION_APPLICATION_FOCUS_OUT]:
		var board: BoardModel = _board(["R C", ". ."])
		var view: BoardView = await _create_view(board)
		_fall(view, board)
		_step(0.03)
		view.notification(what)
		_check(_calls == 1 and _exact(view, board) and _tweens() == 0, "suspending ends a fall at once")
		view.notification(what)
		_check(_calls == 1, "and only once")
		view.free()


# ------------------------------------------------------------ the game

func _test_game_phases() -> void:
	var game: Game = await _create_game()
	_start_cascade(game)
	var log: Array = []
	var early: Array = []
	game.state_changed.connect(func(state: int) -> void:
		log.append(S.find_key(state))
		# Whatever begins, the previous animation is over.
		if game.board_view.is_playing() or not game.board_view._drops.is_empty():
			early.append(S.find_key(state)))
	var removals: int = 0
	var falling: Dictionary = {}
	var entering: Dictionary = {}
	var fading: int = 0
	var guard: int = 0
	while game.is_resolving() and guard < 2000:
		guard += 1
		var view: BoardView = game.board_view
		match game.state:
			S.MATCH_REMOVAL:
				fading = maxi(fading, view._fading.size())
			S.GRAVITY:
				for tile_view: TileView in view._drops:
					falling[tile_view] = true
			S.SPAWN:
				for tile_view: TileView in view._drops:
					entering[tile_view] = true
		_step(0.01)
	var step: Array = ["GRAVITY", "SPAWN", "CASCADE_CHECK"]
	_check(log == step + ["MATCH_REMOVAL"] + step + ["MATCH_REMOVAL"] + step + ["READY"],
			"phases of a move with two cascades")
	_check(early.is_empty(), "no phase begins before the animation of the previous one ends")
	_check(fading == 3 and falling.size() > 0 and entering.size() == 9,
			"removal, fall and spawn are shown (%d falling)" % falling.size())
	_check(game.board.to_debug_string() == "\n".join(PackedStringArray(CascadeBoard.FINAL_ROWS))
			and _exact(game.board_view, game.board) and _nodes(game.board_view) == 12, "the end is exact")
	game.free()


## No match is looked for until the new apples are in their cells.
func _test_game_input() -> void:
	var game: Game = await _create_game()
	_start_cascade(game)
	var dragged: Array = []
	game.input_controller.line_dragged.connect(
			func(_a: int, _l: int, _o: float) -> void: dragged.append(game.state))
	var open: int = 0
	var tried: Dictionary = {}
	var guard: int = 0
	while game.is_resolving() and guard < 2000:
		guard += 1
		tried[game.state] = true
		if game.input_controller.enabled:
			open += 1
		var step: int = game._resolver.cascade_step
		var playing: bool = game.board_view.is_playing()
		for touch: bool in [false, true]:
			_drag(game, touch)
		if playing and game._resolver.cascade_step != step:
			open += 1
		_step(0.02)
	_check(dragged.is_empty() and open == 0 and tried.size() == 4, "input is closed during every animation")
	_drag(game, false)
	_check(not dragged.is_empty(), "and open afterwards")
	game.free()


## Durations change nothing but the time.
func _test_game_model() -> void:
	var results: Array = []
	for seconds: float in [0.0, 0.02, 0.1, 0.5]:
		var game: Game = await _create_game()
		game.board_view.set_resolve_durations(seconds)
		game.resolve_pause = seconds
		var generator: BoardGenerator = BoardGenerator.new()
		generator.set_seed(77)
		game._resolver = BoardResolver.new(generator)
		var text: String = ""
		game.show_board(generator.generate(8, 6, game.level.colors))
		for move: int in 6:
			var moves: Array = _moves(game.board)
			var picked: Array = moves[(move * 7) % moves.size()]
			game.input_controller.line_released.emit(picked[0], picked[1], float(picked[2]))
			var guard: int = 0
			while game.is_resolving() and guard < 5000:
				guard += 1
				var model: String = game.board.to_debug_string()
				var state: int = game.state
				_step(0.0)
				if game.state == state and game.board.to_debug_string() != model:
					text += "model changed by the view "
				_step(0.05)
			text += game.board.to_debug_string() + str(game.score_system.score)
		results.append(text)
		game.free()
	_check(results[0] == results[1] and results[0] == results[2] and results[0] == results[3]
			and "changed" not in results[0], "the same moves end the same with any durations")


func _test_game_restart() -> void:
	for state: int in [S.MATCH_REMOVAL, S.GRAVITY, S.SPAWN, S.CASCADE_CHECK]:
		var ok: bool = true
		var tries: int = 0
		for cascade: int in 3:
			for part: int in 4:
				var game: Game = await _create_game()
				_start_cascade(game)
				var guard: int = 0
				while guard < 2000 and (game.state != state or game._resolver.cascade_step < cascade):
					guard += 1
					if not game.is_resolving():
						break
					_step(0.01)
				if game.state != state:
					game.free()
					continue
				for i: int in part:
					if game.state == state:
						_step(0.015)
				tries += 1
				_click(game.restart_button.get_global_rect().get_center())
				var board: BoardModel = game.board
				var text: String = board.to_debug_string()
				ok = ok and _is_clean(game)
				for i: int in 20:
					_step(0.1)
				await process_frame
				ok = ok and _is_clean(game) and game.board == board and board.to_debug_string() == text
				game.free()
		_check(ok and tries >= 8, "Restart in %s leaves a clean board (%d moments)" % [S.find_key(state), tries])


func _test_game_suspend() -> void:
	for what: int in [Node.NOTIFICATION_APPLICATION_PAUSED, Node.NOTIFICATION_APPLICATION_FOCUS_OUT]:
		for every: int in [1, 3, 7]:
			var game: Game = await _create_game()
			_start_cascade(game)
			var guard: int = 0
			var checks: Array = [0]
			game.state_changed.connect(func(state: int) -> void:
				if state == S.CASCADE_CHECK:
					checks[0] += 1)
			while game.is_resolving() and guard < 2000:
				guard += 1
				if guard % every == 0:
					game.propagate_notification(what)
				_step(0.01)
			_check(game.state == S.READY and checks[0] == 3 and game.score_system.score == 135
					and _exact(game.board_view, game.board) and _nodes(game.board_view) == 12 and _tweens() == 0
					and game.board.to_debug_string() == "\n".join(PackedStringArray(CascadeBoard.FINAL_ROWS)),
					"suspending every %d steps: every phase once" % every)
			game.free()
	var game: Game = await _create_game()
	game.board_view.snap_duration = 0.2
	game.show_board(CascadeBoard.create())
	game.input_controller.line_released.emit(MoveSystem.Axis.VERTICAL, 2, 1.3)
	_check(game.state == S.SNAPPING, "a line is on its way")
	game.propagate_notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	_check(game.state == S.MATCH_REMOVAL, "suspending ends the snap")
	game.free()


## Without animations everything happens at once and must not eat the stack.
func _test_game_long_cascade() -> void:
	var game: Game = await _create_game()
	game.board_view.set_resolve_durations(0.0)
	game.resolve_pause = 0.0
	var only_red: Array[String] = ["R"]
	game._resolver = BoardResolver.new(CascadeBoard.ScriptedGenerator.new(only_red))
	game._resolver.max_cascade_steps = 1500
	game.show_board(_board(["E R B", "G C R", "R R C", "C B G"]))
	game.input_controller.line_released.emit(MoveSystem.Axis.VERTICAL, 2, 1.0)
	# 0.2.11: the board stays unstable, so the end is CASCADE_LIMIT, not READY.
	_check(game._resolver.cascade_step == 1500 and game.state == S.CASCADE_LIMIT, "1500 cascades in one frame")
	game.free()


func _test_game_no_orphans() -> void:
	var game: Game = await _create_game()
	game.level = LevelConfig.load_from_file("res://levels/level_dev_supers.json")
	game._resolver.super_system.enabled_colors = game.level.supers_enabled
	game.restart()
	var nodes: int = game.get_tree().get_node_count()
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 9
	var wrong: int = 0
	var most_tweens: int = 0
	var restarts: int = 0
	for i: int in 60:
		var moves: Array = _moves(game.board)
		if game.state != S.READY or moves.is_empty():
			game.restart()
			moves = _moves(game.board)
		var picked: Array = moves[rng.randi_range(0, moves.size() - 1)]
		game.input_controller.line_released.emit(picked[0], picked[1], float(picked[2]))
		var stop_at: int = rng.randi_range(1, 60) if i % 3 == 0 else 100000
		var guard: int = 0
		while game.is_resolving() and guard < 5000:
			guard += 1
			# One of removal, fall, spawn or pause, and one flash.
			most_tweens = maxi(most_tweens, _tweens())
			if guard == stop_at:
				game.restart()
				restarts += 1
			_step(0.04)
		_step(2.0)
		if _tweens() != 0 or _nodes(game.board_view) != 63 or not _exact(game.board_view, game.board):
			wrong += 1
		if not game.board_view._fading.is_empty() or not game.board_view._drops.is_empty():
			wrong += 1
	# The picture for the edge of a dragged line may be made once.
	_check(wrong == 0 and restarts > 5 and absi(game.get_tree().get_node_count() - nodes) <= 1,
			"60 moves, %d restarts: no tween and no picture is left behind" % restarts)
	_check(most_tweens <= 2, "never more than one animation and a flash")
	game.free()


# ------------------------------------------------------------ helpers

func _create_view(board: BoardModel) -> BoardView:
	var view: BoardView = BoardView.new()
	root.add_child(view)
	view.size = Vector2(800, 600)
	view.set_resolve_durations(CELL_TIME)
	view.build(board)
	await process_frame
	return view


func _create_game() -> Game:
	var game: Game = load("res://scenes/main.tscn").instantiate()
	game.cascade_diagnostics = false
	root.add_child(game)
	await process_frame
	await process_frame
	game.board_view.snap_duration = 0.0
	game.board_view.set_resolve_durations(CELL_TIME)
	game.resolve_pause = 0.05
	game.score_system.target_score = 1000000
	return game


func _start_cascade(game: Game) -> void:
	game._resolver = BoardResolver.new(CascadeBoard.ScriptedGenerator.new(CascadeBoard.SPAWN))
	game.show_board(CascadeBoard.create())
	game.input_controller.line_released.emit(MoveSystem.Axis.VERTICAL, 2, 1.0)


func _fall(view: BoardView, board: BoardModel) -> void:
	var resolver: BoardResolver = BoardResolver.new(BoardGenerator.new())
	var falls: Dictionary[Vector2i, Vector2i] = resolver.find_falls(board)
	resolver.apply_gravity(board)
	_calls = 0
	view.animate_falls(falls, _count)


func _count() -> void:
	_calls += 1


## Moves the running tweens on by the given seconds.
func _step(seconds: float) -> void:
	for tween: Tween in get_processed_tweens():
		if tween.is_valid() and tween.is_running():
			tween.custom_step(seconds)


func _tweens() -> int:
	var result: int = 0
	for tween: Tween in get_processed_tweens():
		if tween.is_valid() and tween.is_running():
			result += 1
	return result


func _cell_position(view: BoardView, cell: Vector2i) -> Vector2:
	return (Vector2(cell) + Vector2(0.5, 0.5)) * view.get_cell_size()


## Row of the picture on the board, fractional on the way.
func _rows(view: BoardView, tile_view: TileView) -> float:
	return snappedf(tile_view.position.y / view.get_cell_size() - 0.5, 0.0001)


## Every tile has one picture, exactly in its cell.
func _exact(view: BoardView, board: BoardModel) -> bool:
	for row: int in board.get_height():
		for col: int in board.get_width():
			var tile: Tile = board.get_tile(col, row)
			var tile_view: TileView = view.get_tile_view(Vector2i(col, row))
			if (tile == null) != (tile_view == null):
				return false
			if tile == null:
				continue
			if tile_view.color != tile.color or tile_view.kind != tile.kind:
				return false
			if tile_view.position != _cell_position(view, Vector2i(col, row)):
				return false
			if tile_view.modulate.a != 1.0 or tile_view.scale != Vector2.ONE:
				return false
	return true


## Visible pictures, including any left behind.
func _nodes(view: BoardView) -> int:
	var result: int = 0
	for node: Node in view.find_children("*", "Node2D", true, false):
		if node is TileView and node.visible:
			result += 1
	return result


func _is_clean(game: Game) -> bool:
	return (game.state == S.READY and game.score_system.score == 0 and game.input_controller.enabled
			and _tweens() == 0 and not game.board_view.is_playing() and game._pause_tween == null
			and game.board_view._fading.is_empty() and game.board_view._drops.is_empty()
			and _nodes(game.board_view) == 48 and _exact(game.board_view, game.board)
			and MatchFinder.find_matches(game.board).is_empty()
			and game.board_view.get_flashed_cells().is_empty())


func _moves(board: BoardModel) -> Array:
	var moves: Array = []
	for axis: MoveSystem.Axis in MoveSystem.Axis.values():
		var horizontal: bool = axis == MoveSystem.Axis.HORIZONTAL
		for line: int in (board.get_height() if horizontal else board.get_width()):
			for offset: int in range(1, board.get_width() if horizontal else board.get_height()):
				if not MoveSystem.find_matches_after_shift(board, axis, line, offset).is_empty():
					moves.append([axis, line, offset])
	return moves


func _board(rows: Array) -> BoardModel:
	var width: int = rows[0].split(" ").size()
	var board: BoardModel = BoardModel.new(width, rows.size())
	for row: int in rows.size():
		var symbols: PackedStringArray = rows[row].split(" ")
		for col: int in width:
			if symbols[col] != ".":
				board.set_tile(col, row, Tile.new(COLORS[symbols[col][0]]))
	return board


func _drag(game: Game, touch: bool) -> void:
	var from: Vector2 = game.board_view.cell_to_screen(Vector2i(0, 0))
	for phase: int in 3:
		var event: InputEvent
		if phase == 1:
			event = InputEventScreenDrag.new() if touch else InputEventMouseMotion.new()
		elif touch:
			event = InputEventScreenTouch.new()
			event.pressed = phase == 0
		else:
			event = InputEventMouseButton.new()
			event.button_index = MOUSE_BUTTON_LEFT
			event.pressed = phase == 0
		event.position = from if phase == 0 else from + Vector2(40, 0)
		root.push_input(event, true)


func _click(position: Vector2) -> void:
	for pressed: bool in [true, false]:
		var event: InputEventMouseButton = InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = position
		root.push_input(event, true)


func _check(ok: bool, label: String) -> void:
	print("ok   " if ok else "FAIL ", label)
	if not ok:
		_failures += 1
