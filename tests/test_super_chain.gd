extends SceneTree
## Run: godot --headless --path . --script res://tests/test_super_chain.gd
##
## Chains of SUPER apples. LIME clears its column; the other abilities are mocks:
## RED clears its row, GREEN hits the cells given in the test.
## Boards are drawn as text: color symbols, "*" after SUPER, "." for empty.

const COLORS: Dictionary[String, Tile.AppleColor] = {
	"R": Tile.AppleColor.RED,
	"C": Tile.AppleColor.CYAN,
	"L": Tile.AppleColor.LIME,
	"G": Tile.AppleColor.GREEN,
	"B": Tile.AppleColor.BROWN,
	"E": Tile.AppleColor.BEIGE,
}
## Column 2 up by one makes L* L L, then L* -> R* -> L* -> R* -> L* -> R*.
const LONG_CHAIN: Array = [
	"L* L B B E C",
	"R* G L L* B E",
	"E B C R* C L*",
	"G C G E G R*",
]
const LONG_CHAIN_CELLS: Array = [Vector2i(0, 0), Vector2i(0, 1), Vector2i(3, 1), Vector2i(3, 2),
		Vector2i(5, 2), Vector2i(5, 3)]

var _failures: int = 0
var _all_colors: Array[Tile.AppleColor] = []
var _events: Array = []


class RowEffect extends SuperEffect:
	func get_cells(board: BoardModel, super_cell: Vector2i) -> Array[Vector2i]:
		var cells: Array[Vector2i] = []
		for col: int in board.get_width():
			cells.append(Vector2i(col, super_cell.y))
		return cells


## Hits the listed cells, depending on where the SUPER is.
class ListedEffect extends SuperEffect:
	var targets: Dictionary = {}
	var calls: int = 0

	func get_cells(_board: BoardModel, super_cell: Vector2i) -> Array[Vector2i]:
		calls += 1
		var cells: Array[Vector2i] = []
		cells.assign(targets.get(super_cell, []))
		return cells


## Writes down when gravity and spawn begin.
class SpyResolver extends BoardResolver:
	var log: Array = []

	func apply_gravity(board: BoardModel) -> void:
		log.append(["gravity"])
		super(board)

	func fill_empty_cells(board: BoardModel, available_colors: Array[Tile.AppleColor]) -> void:
		log.append(["spawn"])
		super(board, available_colors)


func _initialize() -> void:
	_all_colors.assign(Tile.AppleColor.values().slice(0, 6))
	_run()


func _run() -> void:
	_test_two()
	_test_three()
	_test_back_to_first()
	_test_hit_twice()
	_test_lime_chain()
	_test_without_ability()
	_test_created_super()
	_test_score_once()
	_test_long()
	_test_new_cycle()
	_test_started_over_by_listener()
	_test_random_boards()
	_test_gravity_waits()
	await _test_game_states()
	await _test_game_input()
	await _test_game_restart()
	await _test_game_without_chain()
	print("RESULT: ", "PASS" if _failures == 0 else "FAIL (%d)" % _failures)
	quit(0 if _failures == 0 else 1)


## A (LIME) clears column 1, hits B (RED), B clears row 2.
func _test_two() -> void:
	var board: BoardModel = _board(["C L* L L", "B G C E", "E R* G B", "G C B E"])
	var resolver: BoardResolver = _resolver()
	var a: Tile = board.get_tile(1, 0)
	var b: Tile = board.get_tile(1, 2)
	resolver.begin(board, _all_colors)
	resolver.remove_matches()
	_check(board.to_debug_string() == "C . . .\nB . C E\n. . . .\nG . B E", "A -> B: both effects")
	_check(_events == [["activated", a.id], ["activated", b.id], ["destroyed", a.id], ["destroyed", b.id]],
			"A -> B: B works before it is destroyed")
	_check(resolver.activated_supers == [Vector2i(1, 0), Vector2i(1, 2)], "A -> B: order")


func _test_three() -> void:
	var first: String = ""
	var same: bool = true
	for i: int in 20:
		var board: BoardModel = _board(["C L* L L", "B G C E", "E R* G L*", "G C B E"])
		var resolver: BoardResolver = _resolver()
		var ids: Array = [board.get_tile(1, 0).id, board.get_tile(1, 2).id, board.get_tile(3, 2).id]
		resolver.begin(board, _all_colors)
		resolver.remove_matches()
		var names: Array = []
		for event: Array in _events:
			names.append([event[0], ids.find(event[1])])
		if i == 0:
			first = str(names) + board.to_debug_string()
			_check(board.to_debug_string() == "C . . .\nB . C .\n. . . .\nG . B .", "A -> B -> C: all effects")
			_check(names == [["activated", 0], ["activated", 1], ["activated", 2], ["destroyed", 0],
					["destroyed", 1], ["destroyed", 2]], "A -> B -> C: order")
		same = same and str(names) + board.to_debug_string() == first
	_check(same, "A -> B -> C: the same in 20 runs")

	# Two branches: the whole first link works before the second one.
	var board: BoardModel = _board(["L* L L*", "R* B C", "C E G", "B C R*", "E L* B"])
	var resolver: BoardResolver = _resolver()
	resolver.begin(board, _all_colors)
	resolver.remove_matches()
	_check(resolver.activated_supers == [Vector2i(0, 0), Vector2i(2, 0), Vector2i(0, 1), Vector2i(2, 3)],
			"two branches go link by link")


func _test_back_to_first() -> void:
	var board: BoardModel = _board(["C L* L L", "B G C E", "E G* R B"])
	var resolver: BoardResolver = _resolver()
	var listed: ListedEffect = _listed(resolver, {Vector2i(1, 2): [Vector2i(1, 0), Vector2i(3, 2)]})
	resolver.begin(board, _all_colors)
	resolver.remove_matches()
	_check(_count("activated") == 2 and listed.calls == 1
			and board.to_debug_string() == "C . . .\nB . C E\nE . R .", "A -> B -> A ends")

	# B and C hit each other and themselves.
	board = _board(["C L* L L", "B G* C E", "E R B G*"])
	resolver = _resolver()
	listed = _listed(resolver, {
		Vector2i(1, 1): [Vector2i(3, 2), Vector2i(1, 1)],
		Vector2i(3, 2): [Vector2i(1, 1), Vector2i(1, 0), Vector2i(3, 2)],
	})
	resolver.begin(board, _all_colors)
	resolver.remove_matches()
	_check(_count("activated") == 3 and listed.calls == 2 and not resolver.has_pending_supers(),
			"A -> B <-> C ends")


func _test_hit_twice() -> void:
	# Two LIME of one group: RED stands in both hit areas only through GREEN.
	var board: BoardModel = _board(["L* L L*", "G* B G*", "C E R*", "B C E"])
	var resolver: BoardResolver = _resolver()
	var listed: ListedEffect = _listed(resolver, {
		Vector2i(0, 1): [Vector2i(2, 2)],
		Vector2i(2, 1): [Vector2i(2, 2)],
	})
	resolver.begin(board, _all_colors)
	resolver.remove_matches()
	var red: int = 0
	for cell: Vector2i in resolver.activated_supers:
		if cell == Vector2i(2, 2):
			red += 1
	_check(red == 1 and listed.calls == 2 and _count("activated") == 5 and _count("destroyed") == 5,
			"B hit by several effects works once")

	# In the very same link.
	board = _board(["L* L L*", "C B G", "R C E", "B G* C"])
	resolver = _resolver()
	listed = ListedEffect.new()
	listed.targets = {Vector2i(0, 0): [Vector2i(1, 3)], Vector2i(2, 0): [Vector2i(1, 3), Vector2i(1, 3)]}
	var target: ListedEffect = _listed(resolver, {})
	resolver.super_system.register_effect(Tile.AppleColor.LIME, listed)
	resolver.begin(board, _all_colors)
	resolver.remove_matches()
	_check(listed.calls == 2 and target.calls == 1 and _count("activated") == 3
			and resolver.effect_cells == [Vector2i(1, 3)], "B hit three times at once works once")


func _test_lime_chain() -> void:
	var board: BoardModel = _board(["L* L L", "C G R", "L* B C", "G L* B"])
	var resolver: BoardResolver = _resolver()
	resolver.begin(board, _all_colors)
	resolver.remove_matches()
	_check(resolver.activated_supers == [Vector2i(0, 0), Vector2i(0, 2)], "LIME -> LIME in its column")
	_check(board.to_debug_string() == ". . .\n. G R\n. B C\n. L* B", "a LIME that is not hit stays")


func _test_without_ability() -> void:
	var board: BoardModel = _board(["L* L L", "B* G R", "C B G"])
	var resolver: BoardResolver = _resolver()
	resolver.begin(board, _all_colors)
	resolver.remove_matches()
	_check(_count("activated") == 1 and _count("destroyed") == 2 and board.get_tile(0, 1) == null,
			"a SUPER without ability is only destroyed")


func _test_created_super() -> void:
	# The chain goes through the cell of the new SUPER.
	var board: BoardModel = _board(["L L L* L", "C G R* E", "B C G R"])
	var resolver: BoardResolver = _resolver()
	resolver.begin(board, _all_colors)
	resolver.remove_matches()
	var made: Tile = board.get_tile(2, 0)
	var activated_made: bool = false
	for event: Array in _events:
		activated_made = activated_made or event == ["activated", made.id]
	_check(made.kind == Tile.TileKind.SUPER and not activated_made
			and board.to_debug_string() == ". . L* .\n. . . .\nB C . R", "a new SUPER survives the chain unused")

	board = _board(["L L L L*", "G C E R*", "L L L L"])
	resolver = _resolver()
	var row: ListedEffect = _listed(resolver, {})
	resolver.super_system.register_effect(Tile.AppleColor.RED, row)
	row.targets = {Vector2i(3, 1): [Vector2i(0, 2), Vector2i(1, 2), Vector2i(3, 2)]}
	resolver.begin(board, _all_colors)
	resolver.remove_matches()
	_check(resolver.created_supers == [Vector2i(3, 0), Vector2i(0, 2)]
			and board.get_tile(0, 2).kind == Tile.TileKind.SUPER and _count("activated") == 2,
			"also the new SUPER of another group")

	# Later it may be hit like any other.
	var old_made: Tile = board.get_tile(0, 2)
	board = _board(["L* L L", "C G R", "B C G"])
	board.set_tile(0, 2, old_made)
	resolver = _resolver()
	resolver.begin(board, _all_colors)
	resolver.remove_matches()
	_check(["activated", old_made.id] in _events, "in a later cycle it is activated when hit")


func _test_score_once() -> void:
	# 3 of the group, 3 more in column 1, 3 more in row 2 (one cell is common), 3 in column 3.
	var board: BoardModel = _board(["C L* L L", "B G C E", "E R* G L*", "G C B E"])
	var resolver: BoardResolver = _resolver()
	var before: int = _tiles(board).size()
	resolver.begin(board, _all_colors)
	resolver.remove_matches()
	var removed: int = before - _tiles(board).size()
	_check(removed == 3 + resolver.effect_cells.size(), "every apple is removed once")
	var system: ScoreSystem = ScoreSystem.new(ScoreConfig.new(), 1000)
	_check(system.add_step(resolver.matches, resolver.effect_cells.size(), 0)
			== 3 * 10 + (removed - 3) * 15 and removed == 11, "and counted once (%d apples)" % removed)


## Every cell a SUPER, every SUPER hits its whole row or column.
func _test_long() -> void:
	var board: BoardModel = BoardModel.new(30, 30)
	for row: int in 30:
		for col: int in 30:
			var color: Tile.AppleColor = Tile.AppleColor.RED if (row + col) % 2 == 0 else Tile.AppleColor.LIME
			board.set_tile(col, row, Tile.new(color, Tile.TileKind.SUPER))
	for col: int in 3:
		board.set_tile(col, 0, Tile.new(Tile.AppleColor.LIME, Tile.TileKind.SUPER))
	var resolver: BoardResolver = _resolver()
	resolver.begin(board, _all_colors)
	resolver.remove_matches()
	_check(_count("activated") == 900 and _count("destroyed") == 900 and _tiles(board).size() <= 1
			and not resolver.has_pending_supers(), "900 SUPER in one chain, each once")


func _test_new_cycle() -> void:
	var board: BoardModel = _board(["C L* L L", "B G C E", "E R* G B", "G C B E"])
	var resolver: BoardResolver = _resolver()
	resolver.begin(board, _all_colors)
	resolver.start_removal()
	_check(resolver.has_pending_supers() and board.to_debug_string().count(".") == 0,
			"the board waits for the chain")
	resolver.reset()
	_check(not resolver.has_pending_supers() and resolver.activated_supers.is_empty()
			and resolver.super_system.get_hit_cells().is_empty(), "reset empties the chain")
	resolver.begin(board, _all_colors)
	resolver.remove_matches()
	_check(resolver.activated_supers.size() == 2, "and the same apples can be activated again")


func _test_started_over_by_listener() -> void:
	var board: BoardModel = _board(["L* L L*", "R* B C", "C E G"])
	var resolver: BoardResolver = _resolver()
	# Weak, or the lambda would keep the system it is connected to alive.
	var system: WeakRef = weakref(resolver.super_system)
	resolver.super_system.super_activated.connect(
			func(_tile: Tile, _cell: Vector2i) -> void: system.get_ref().begin_step())
	resolver.begin(board, _all_colors)
	resolver.start_removal()
	_check(_count("activated") == 1 and not resolver.has_pending_supers(),
			"starting over inside a signal stops the chain")


## Random SUPER apples against an independent search of everything that can be reached.
func _test_random_boards() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 12
	var wrong: int = 0
	var longest: int = 0
	var boards: int = 0
	for i: int in 400:
		var board: BoardModel = BoardModel.new(8, 6)
		for row: int in 6:
			for col: int in 8:
				var kind: Tile.TileKind = Tile.TileKind.SUPER if rng.randf() < 0.25 else Tile.TileKind.NORMAL
				board.set_tile(col, row, Tile.new(_all_colors[rng.randi_range(0, 5)], kind))
		var resolver: BoardResolver = _resolver()
		if not resolver.begin(board, _all_colors):
			continue
		boards += 1
		var removed: Dictionary = {}
		var works: Dictionary = {}
		for group: MatchGroup in resolver.matches:
			for cell: Vector2i in group.cells:
				removed[cell] = true
				_reach(board, cell, works, removed)
		var expected_removed: int = removed.size()
		var ids: Array = []
		for cell: Vector2i in works:
			ids.append(board.get_tile(cell.x, cell.y).id)
		var group_cells: int = resolver.get_cells_to_remove(resolver.matches).size()
		resolver.remove_matches()
		var activated: Array = []
		for event: Array in _events:
			if event[0] == "activated":
				activated.append(event[1])
		longest = maxi(longest, activated.size())
		ids.sort()
		activated.sort()
		if ids != activated:
			wrong += 1
		if group_cells + resolver.effect_cells.size() != expected_removed:
			wrong += 1
		for cell: Vector2i in removed:
			if cell not in resolver.created_supers and board.get_tile(cell.x, cell.y) != null:
				wrong += 1
		if _tiles(board).size() != 48 - expected_removed + resolver.created_supers.size():
			wrong += 1
	_check(wrong == 0 and longest > 5, "%d random boards (up to %d SUPER in a chain)" % [boards, longest])


func _reach(board: BoardModel, cell: Vector2i, works: Dictionary, removed: Dictionary) -> void:
	var tile: Tile = board.get_tile(cell.x, cell.y)
	if tile.kind != Tile.TileKind.SUPER or works.has(cell):
		return
	if tile.color != Tile.AppleColor.LIME and tile.color != Tile.AppleColor.RED:
		return
	works[cell] = true
	if tile.color == Tile.AppleColor.LIME:
		for row: int in board.get_height():
			removed[Vector2i(cell.x, row)] = true
			_reach(board, Vector2i(cell.x, row), works, removed)
	else:
		for col: int in board.get_width():
			removed[Vector2i(col, cell.y)] = true
			_reach(board, Vector2i(col, cell.y), works, removed)


func _test_gravity_waits() -> void:
	var generator: BoardGenerator = BoardGenerator.new()
	var resolver: SpyResolver = SpyResolver.new(generator)
	_only_lime(resolver.super_system)
	resolver.super_system.register_effect(Tile.AppleColor.RED, RowEffect.new())
	var system: SuperSystem = resolver.super_system
	var events: Array = resolver.log
	system.super_activated.connect(func(_t: Tile, _c: Vector2i) -> void: events.append(["activated"]))
	system.super_destroyed.connect(func(_t: Tile, _c: Vector2i) -> void: events.append(["destroyed"]))
	var board: BoardModel = _board(["C L* L L", "B G C E", "E R* G L*", "G C B E"])
	resolver.begin(board, _all_colors)
	resolver.remove_matches()
	resolver.refill()
	_check(resolver.log == [["activated"], ["activated"], ["activated"], ["destroyed"], ["destroyed"],
			["destroyed"], ["gravity"], ["spawn"]], "chain, then removal, then gravity, then spawn")


func _test_game_states() -> void:
	var game: Game = await _create_game()
	var resolver: SpyResolver = _spy(game)
	var events: Array = resolver.log
	resolver.super_system.super_activated.connect(
			func(_t: Tile, cell: Vector2i) -> void: events.append(cell))
	var states: Array = []
	game.state_changed.connect(func(state: Game.State) -> void: states.append(state))
	_start_chain(game)
	var before: String = game.board.to_debug_string()
	var unchanged: bool = true
	var highlighted: bool = true
	var score: bool = true
	var waited: int = 0
	_check(game.state == Game.State.SUPER_RESOLUTION
			and game.get_node("%StateLabel").text == "SUPER RESOLUTION", "SUPER_RESOLUTION during a chain")
	while game.state == Game.State.SUPER_RESOLUTION:
		unchanged = unchanged and game.board.to_debug_string() == before
		unchanged = unchanged and ["gravity"] not in resolver.log
		highlighted = highlighted and not game.board_view.get_highlighted_cells().is_empty()
		score = score and game.score_system.score == 0
		waited += 1
		await process_frame
	_check(unchanged and waited > 5, "nothing is removed and nothing falls during the chain")
	_check(highlighted and game.board_view.get_highlighted_cells().is_empty(), "hit cells are lit only then")
	_check(score and game.score_system.score > 0, "score comes after the chain")
	await _wait_rest(game)
	_check(resolver.log.slice(0, 7) == LONG_CHAIN_CELLS + [["gravity"]],
			"six SUPER in order, gravity after the last one")
	_check(states.slice(0, 6) == [Game.State.SNAPPING, Game.State.VALIDATING, Game.State.MATCH_REMOVAL,
			Game.State.SUPER_RESOLUTION, Game.State.MATCH_REMOVAL, Game.State.GRAVITY], "states of a chain")
	_check("." not in game.board.to_debug_string() and not resolver.has_pending_supers()
			and game.state in [Game.State.READY, Game.State.NO_MOVES], "the move ends normally")

	game.resolve_pause = 0.0
	_start_chain(game)
	_check(game.state in [Game.State.READY, Game.State.NO_MOVES]
			and "." not in game.board.to_debug_string(), "the same without pauses")
	game.free()


func _test_game_input() -> void:
	var game: Game = await _create_game()
	_spy(game)
	_start_chain(game)
	var dragged: Array = []
	game.input_controller.line_dragged.connect(
			func(_a: int, _l: int, _o: float) -> void: dragged.append(true))
	var before: String = game.board.to_debug_string()
	var tries: int = 0
	var enabled: bool = false
	while game.state == Game.State.SUPER_RESOLUTION:
		enabled = enabled or game.input_controller.enabled
		for touch: bool in [false, true]:
			_drag(game, touch)
			tries += 1
		if game.state == Game.State.SUPER_RESOLUTION and game.board.to_debug_string() != before:
			dragged.append(true)
		await process_frame
	_check(dragged.is_empty() and not enabled and tries > 10, "input is blocked during the whole chain")
	game.free()


func _test_game_restart() -> void:
	var game: Game = await _create_game()
	for link: int in range(1, 6):
		var resolver: SpyResolver = _spy(game)
		var signals_before: Array = _connections(game)
		_start_chain(game)
		while resolver.activated_supers.size() < link and game.state == Game.State.SUPER_RESOLUTION:
			await process_frame
		var in_chain: bool = game.state == Game.State.SUPER_RESOLUTION
		_click(game.restart_button.get_global_rect().get_center())
		var board: BoardModel = game.board
		var text: String = board.to_debug_string()
		var fresh: bool = (game.state == Game.State.READY and game.score_system.score == 0
				and game.input_controller.enabled
				and game.board_view.get_highlighted_cells().is_empty()
				and not resolver.has_pending_supers()
				and resolver.activated_supers.is_empty()
				and resolver.super_system.get_hit_cells().is_empty()
				and game._pause_tween == null
				and MatchFinder.find_matches(board).is_empty())
		var tweens: int = 0
		for tween: Tween in get_processed_tweens():
			if tween.is_valid() and tween.is_running():
				tweens += 1
		await create_timer(0.7).timeout
		_check(in_chain and fresh and tweens == 0 and game.board == board
				and board.to_debug_string() == text and game.state == Game.State.READY
				and resolver.log.is_empty(), "Restart at link %d leaves nothing behind" % link)
		_check(_connections(game) == signals_before, "and no signals (link %d)" % link)

	var ok: bool = true
	for i: int in 20:
		_spy(game)
		_start_chain(game)
		ok = ok and game.state == Game.State.SUPER_RESOLUTION
		_click(game.restart_button.get_global_rect().get_center())
		ok = ok and game.state == Game.State.READY
	await create_timer(0.7).timeout
	_check(ok and game.state == Game.State.READY, "20 restarts in a row from SUPER_RESOLUTION")
	_spy(game)
	_start_chain(game)
	await _wait_rest(game)
	_check(game.score_system.score > 0, "the next chain is played to the end")
	game.free()


func _test_game_without_chain() -> void:
	var game: Game = await _create_game()
	var states: Array = []
	game.state_changed.connect(func(state: Game.State) -> void: states.append(state))
	game.show_board(_board(["L* L C B", "R G L B", "C E B R"]))
	states.clear()
	game.input_controller.line_released.emit(MoveSystem.Axis.VERTICAL, 2, -1.0)
	_check(states == [Game.State.SNAPPING, Game.State.VALIDATING, Game.State.MATCH_REMOVAL] and game.board.get_tile(0, 2) == null,
			"a SUPER without a chain works at once, as before")
	game.free()


func _create_game() -> Game:
	var game: Game = load("res://scenes/main.tscn").instantiate()
	game.cascade_diagnostics = false
	root.add_child(game)
	await process_frame
	await process_frame
	game.board_view.snap_duration = 0.0
	game.board_view.set_resolve_durations(0.0)
	game.resolve_pause = 0.1
	game.score_system.target_score = 1000000
	return game


## Gives the game a resolver with the mock RED ability.
func _spy(game: Game) -> SpyResolver:
	var resolver: SpyResolver = SpyResolver.new(BoardGenerator.new())
	_only_lime(resolver.super_system)
	resolver.super_system.register_effect(Tile.AppleColor.RED, RowEffect.new())
	game._resolver = resolver
	return resolver


func _start_chain(game: Game) -> void:
	game.show_board(_board(LONG_CHAIN))
	game.input_controller.line_released.emit(MoveSystem.Axis.VERTICAL, 2, -1.0)


func _wait_rest(game: Game) -> void:
	var started: int = Time.get_ticks_msec()
	while (game.is_resolving()
			and Time.get_ticks_msec() - started < 10000):
		await process_frame


func _connections(game: Game) -> Array:
	var system: SuperSystem = game._resolver.super_system
	return [system.super_activated.get_connections().size(),
			system.super_created.get_connections().size(),
			system.super_destroyed.get_connections().size(),
			game.board_view.line_settled.get_connections().size(),
			game.input_controller.line_released.get_connections().size(),
			game.input_controller.line_dragged.get_connections().size(),
			game.restart_button.pressed.get_connections().size()]


func _drag(game: Game, touch: bool) -> void:
	var from: Vector2 = game.board_view.cell_to_screen(Vector2i(1, 1))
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
		event.position = from if phase == 0 else from + Vector2(300, 0)
		root.push_input(event, true)


func _click(position: Vector2) -> void:
	for pressed: bool in [true, false]:
		var event: InputEventMouseButton = InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = position
		root.push_input(event, true)


## A resolver with the mock RED ability; its events go to _events.
func _resolver() -> BoardResolver:
	var resolver: BoardResolver = BoardResolver.new(BoardGenerator.new())
	_only_lime(resolver.super_system)
	resolver.super_system.register_effect(Tile.AppleColor.RED, RowEffect.new())
	_events = []
	var events: Array = _events
	resolver.super_system.super_activated.connect(
			func(tile: Tile, _cell: Vector2i) -> void: events.append(["activated", tile.id]))
	resolver.super_system.super_destroyed.connect(
			func(tile: Tile, _cell: Vector2i) -> void: events.append(["destroyed", tile.id]))
	return resolver


## The other abilities of the game would mix with the mocks.
func _only_lime(system: SuperSystem) -> void:
	for color: Tile.AppleColor in Tile.AppleColor.values():
		if color != Tile.AppleColor.LIME:
			system.unregister_effect(color)


func _listed(resolver: BoardResolver, targets: Dictionary) -> ListedEffect:
	var effect: ListedEffect = ListedEffect.new()
	effect.targets = targets
	resolver.super_system.register_effect(Tile.AppleColor.GREEN, effect)
	return effect


func _count(event_name: String) -> int:
	var count: int = 0
	for event: Array in _events:
		if event[0] == event_name:
			count += 1
	return count


func _tiles(board: BoardModel) -> Array[Tile]:
	var tiles: Array[Tile] = []
	for row: int in board.get_height():
		for col: int in board.get_width():
			if board.get_tile(col, row) != null:
				tiles.append(board.get_tile(col, row))
	return tiles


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
