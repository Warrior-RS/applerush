extends SceneTree
## Run: godot --headless --path . --script res://tests/test_super_system.gd
##
## Boards are drawn as text: color symbols, "*" after SUPER, "." for empty.

const CascadeBoard: GDScript = preload("res://tests/cascade_test_board.gd")
const NONE: Vector2i = SuperSystem.NO_CELL
const COLORS: Dictionary[String, Tile.AppleColor] = {
	"R": Tile.AppleColor.RED,
	"C": Tile.AppleColor.CYAN,
	"L": Tile.AppleColor.LIME,
	"G": Tile.AppleColor.GREEN,
	"B": Tile.AppleColor.BROWN,
	"E": Tile.AppleColor.BEIGE,
}

var _failures: int = 0
var _all_colors: Array[Tile.AppleColor] = []
var _events: Array = []


## Stands for any future ability.
class HitTopRowEffect extends SuperEffect:
	func get_cells(board: BoardModel, _super_cell: Vector2i) -> Array[Vector2i]:
		var cells: Array[Vector2i] = []
		for col: int in board.get_width():
			cells.append(Vector2i(col, 0))
		return cells


func _initialize() -> void:
	_all_colors.assign(Tile.AppleColor.values().slice(0, 6))
	_run()


func _run() -> void:
	_test_ids()
	_test_registry()
	_test_queue()
	_test_shapes()
	_test_position()
	_test_position_every_cell()
	_test_position_in_cascade()
	_test_no_instant_activation()
	_test_old_super()
	_test_events()
	_test_chain()
	_test_new_ability_without_new_branches()
	_test_disabled()
	_test_random_play()
	await _test_game()
	print("RESULT: ", "PASS" if _failures == 0 else "FAIL (%d)" % _failures)
	quit(0 if _failures == 0 else 1)


func _test_ids() -> void:
	var board: BoardModel = _board(["R C L", "G B E", "L* R C"])
	var ids: Dictionary[int, bool] = {}
	for tile: Tile in _tiles(board):
		ids[tile.id] = true
	_check(ids.size() == 9 and not ids.has(0), "every apple has its own ID")

	var before: Dictionary[Tile, int] = {}
	for tile: Tile in _tiles(board):
		before[tile] = tile.id
	MoveSystem.shift_line(board, MoveSystem.Axis.HORIZONTAL, 0, 2)
	MoveSystem.shift_line(board, MoveSystem.Axis.VERTICAL, 1, -1)
	MoveSystem.has_possible_move(board)
	MoveSystem.find_matches_after_shift(board, MoveSystem.Axis.HORIZONTAL, 1, 1)
	board.set_tile(0, 2, null)
	_resolver().apply_gravity(board)
	var same: bool = true
	for tile: Tile in before:
		same = same and tile.id == before[tile]
	_check(same and _tiles(board).size() == 8, "shifts, checks and gravity keep the IDs")

	var generator: BoardGenerator = BoardGenerator.new()
	ids.clear()
	for i: int in 5:
		for tile: Tile in _tiles(generator.generate(8, 6, _all_colors)):
			ids[tile.id] = true
	_check(ids.size() == 240, "IDs do not repeat between boards")


func _test_registry() -> void:
	var system: SuperSystem = SuperSystem.new()
	var registered: Array = []
	for color: Tile.AppleColor in Tile.AppleColor.values():
		if system.has_effect(color):
			registered.append(color)
	var expected: Array = SuperSystem.DEFAULT_EFFECTS.keys()
	expected.sort()
	_check(registered == expected and system.enabled_colors == [Tile.AppleColor.LIME],
			"every ability is registered, only LIME is enabled without a level")
	system = _system()
	system.register_effect(Tile.AppleColor.RED, HitTopRowEffect.new())
	_check(system.has_effect(Tile.AppleColor.RED) and Tile.AppleColor.RED not in system.enabled_colors,
			"an ability can be registered")
	_check(not _system().has_effect(Tile.AppleColor.RED), "registries are independent")
	var board: BoardModel = BoardModel.new(3, 4)
	var column: Array[Vector2i] = [Vector2i(2, 0), Vector2i(2, 1), Vector2i(2, 2), Vector2i(2, 3)]
	_check(ClearColumnEffect.new().get_cells(board, Vector2i(2, 1)) == column, "LIME ability hits its column")


func _test_queue() -> void:
	var board: BoardModel = _board(["L* C L*", "R* L G", "B E C"])
	var system: SuperSystem = _system()
	_listen(system)
	var first: Tile = board.get_tile(2, 0)
	var second: Tile = board.get_tile(0, 0)
	_check(system.activate(first, Vector2i(2, 0)) and system.activate(second, Vector2i(0, 0)),
			"SUPER apples are queued")
	_check(not system.activate(first, Vector2i(2, 0)), "the same ID is queued once")
	_check(not system.activate(board.get_tile(1, 1), Vector2i(1, 1))
			and not system.activate(board.get_tile(0, 1), Vector2i(0, 1))
			and not system.activate(null, Vector2i(1, 1)),
			"NORMAL, a color without ability and an empty cell are refused")
	_check(_events.is_empty(), "queuing is not yet an activation")
	var cells: Array[Vector2i] = system.resolve_activations(board)
	_check(_events == [["activated", first.id, Vector2i(2, 0)], ["activated", second.id, Vector2i(0, 0)]],
			"first in, first out")
	_check(cells.size() == 6 and system.resolve_activations(board).is_empty(),
			"the queue is empty afterwards")
	_check(not system.activate(first, Vector2i(2, 0)), "still once in the same step")
	system.begin_step()
	_check(system.activate(first, Vector2i(2, 0)), "a new step starts clean")
	var same_column: BoardModel = _board(["L* C", "L* G"])
	system.begin_step()
	system.activate(same_column.get_tile(0, 0), Vector2i(0, 0))
	system.activate(same_column.get_tile(0, 1), Vector2i(0, 1))
	_check(system.resolve_activations(same_column).size() == 2, "a cell hit twice is listed once")


func _test_shapes() -> void:
	for shape: Array in [
		["line", ["L L L L"]],
		["column", ["L C", "L G", "L C", "L G"]],
		["square 2x2", ["L L C", "L L G"]],
		["L shape", ["L C G", "L L L"]],
		["L shape turned", ["L L", "C L", "G L"]],
		["L shape upside down", ["L L L", "L C G"]],
		["L shape mirrored", ["C G L", "L L L"]],
		["snake", ["C L L", "L L G"]],
		["snake mirrored", ["L L C", "G L L"]],
		["snake upright", ["L C", "L L", "G L"]],
		["long snake", ["L L C G", "R L L C", "G R L L"]],
		["T shape", ["L L L", "C L G"]],
		["plus", ["C L G", "L L L", "G L C"]],
		["ring", ["L L L", "L C L", "L L L"]],
	]:
		var board: BoardModel = _board(shape[1])
		var resolver: BoardResolver = _resolver()
		resolver.begin(board, _all_colors)
		var size: int = resolver.matches[0].size()
		var kept: int = _tiles(board).size() - size
		resolver.remove_matches()
		_check(resolver.created_supers.size() == 1 and _super_cells(board) == resolver.created_supers
				and _tiles(board).size() == kept + 1 and resolver.activated_supers.is_empty(),
				"%s of %d makes one SUPER" % [shape[0], size])
	for shape: Array in [
		["3 in a line", ["L L L C"]],
		["L shape of 3", ["L C", "L L"]],
		["3 and a diagonal one", ["L L L C", "C G C L"]],
		["two pairs touching by corners", ["L L C C", "G G L L"]],
		["2 + 2 over the edges", ["L L C L L"]],
	]:
		var board: BoardModel = _board(shape[1])
		var resolver: BoardResolver = _resolver()
		if resolver.begin(board, _all_colors):
			resolver.remove_matches()
		_check(_super_cells(board).is_empty(), "%s makes no SUPER" % shape[0])


func _test_position() -> void:
	_expect_cell("no old SUPER, dragged apple", ["L L L L"], Vector2i(2, 0), Vector2i(2, 0))
	_expect_cell("no old SUPER, dragged elsewhere", ["L L L L", "C G C G"], Vector2i(2, 1), Vector2i(0, 0))
	_expect_cell("no old SUPER, nothing dragged", ["G C L", "L L L"], NONE, Vector2i(2, 0))
	_expect_cell("one old SUPER, nothing dragged", ["L L L* L"], NONE, Vector2i(2, 0))
	_expect_cell("one old SUPER beats the dragged apple", ["L L L* L"], Vector2i(1, 0), Vector2i(2, 0))
	_expect_cell("one old SUPER is the dragged apple", ["L L L* L"], Vector2i(2, 0), Vector2i(2, 0))
	_expect_cell("one old SUPER in a square", ["L L", "L L*"], Vector2i(0, 1), Vector2i(1, 1))
	_expect_cell("one old SUPER in a snake", ["C L L", "L* L G"], NONE, Vector2i(0, 1))
	_expect_cell("two old SUPER, dragged apple", ["L* L L* L"], Vector2i(3, 0), Vector2i(3, 0))
	_expect_cell("two old SUPER, one is dragged", ["L L* L* L"], Vector2i(2, 0), Vector2i(2, 0))
	_expect_cell("two old SUPER, dragged elsewhere", ["L L* L* L", "C G C G"], Vector2i(1, 1), Vector2i(0, 0))
	_expect_cell("two old SUPER, nothing dragged", ["C L L*", "L* L G"], NONE, Vector2i(1, 0))
	_expect_cell("all are old SUPER", ["L* L*", "L* L*"], NONE, Vector2i(0, 0))
	_expect_cell("SUPER of another group does not count",
			["L L L L", "C G C G", "L* L L R"], NONE, Vector2i(0, 0))


## The whole rule for every dragged cell, several times: always the same answer.
func _test_position_every_cell() -> void:
	var wrong: int = 0
	var checked: int = 0
	for rows: Array in [
		["C L L R", "L L G B", "L R C E"], ["C L* L R", "L L G B", "L R C E"],
		["C L L R", "L L* G B", "L* R C E"], ["C L* L* R", "L* L G B", "L R C E"],
	]:
		var board: BoardModel = _board(rows)
		var group: MatchGroup = MatchFinder.find_matches(board)[0]
		var old: Array = _super_cells(board)
		for row: int in range(-1, 4):
			for col: int in range(-1, 5):
				var dragged: Vector2i = Vector2i(col, row)
				var expected: Vector2i = Vector2i(1, 0)
				if old.size() == 1:
					expected = old[0]
				elif dragged in group.cells:
					expected = dragged
				for repeat: int in 3:
					checked += 1
					if SuperSystem.new().choose_cell(_board(rows), group, dragged) != expected:
						wrong += 1
	_check(wrong == 0, "position with 0, 1, 2 and 3 old SUPER for every dragged cell (%d)" % checked)


func _test_position_in_cascade() -> void:
	for case: Array in [[["L L L L"], Vector2i(0, 0)], [["L L L* L"], Vector2i(2, 0)],
			[["L L* L* L"], Vector2i(0, 0)]]:
		var board: BoardModel = _board(case[0])
		var resolver: BoardResolver = _resolver()
		resolver.begin(board, _all_colors, Vector2i(3, 0))
		resolver.cascade_step = 1
		resolver.remove_matches()
		_check(resolver.created_supers == [case[1]], "cascade ignores the dragged apple: %s" % case[0][0])


func _test_no_instant_activation() -> void:
	var board: BoardModel = _board(["L L L L", "C G C G", "R B R B"])
	var resolver: BoardResolver = BoardResolver.new(
			CascadeBoard.ScriptedGenerator.new(["B", "R", "E"] as Array[String]))
	_listen(resolver.super_system)
	resolver.resolve_all(board, _all_colors)
	var made: Tile = board.get_tile(0, 0)
	_check(_events == [["created", made.id, Vector2i(0, 0)]], "a new SUPER is only created")
	_check(board.to_debug_string() == "L* B R E\nC G C G\nR B R B", "its column is untouched")

	# A column of another SUPER and a new SUPER in it.
	board = _board(["C L G", "R L* B", "B L R", "G L C", "C E G"])
	resolver = _resolver()
	_listen(resolver.super_system)
	var old: Tile = board.get_tile(1, 1)
	resolver.begin(board, _all_colors)
	resolver.remove_matches()
	made = board.get_tile(1, 1)
	var activated: Array = _events.filter(func(event: Array) -> bool: return event[0] == "activated")
	_check(activated == [["activated", old.id, Vector2i(1, 1)]] and made.id != old.id
			and made.kind == Tile.TileKind.SUPER, "the effect of the old one does not touch the new one")

	# It works later, when it is an old one.
	board = _board(["L* L L", "C G R", "R B C"])
	resolver = _resolver()
	resolver.begin(board, _all_colors)
	resolver.remove_matches()
	_check(resolver.activated_supers == [Vector2i(0, 0)] and resolver.created_supers.is_empty(),
			"a group of 3 uses an old SUPER and makes none")


func _test_old_super() -> void:
	_expect_board("one old SUPER: used and replaced in place", ["L L L* L", "C G R E", "R C B G"],
			Vector2i(0, 0), [". . L* .", "C G . E", "R C . G"])
	_expect_board("two old SUPER: both used, new one at the dragged apple",
			["L* L L* L", "C G R E", "R C B G"], Vector2i(1, 0), [". L* . .", ". G . E", ". C . G"])
	_expect_board("two old SUPER: new one at the top-left, in a cleared column",
			["L* L L* L", "C G R E", "R C B G"], NONE, ["L* . . .", ". G . E", ". C . G"])
	_expect_board("every apple an old SUPER", ["L* L*", "L* L*", "C G"], NONE, ["L* .", ". .", ". ."])
	_expect_board("two groups, each by its own rule",
			["L L L* L", "C G R E", "L L L L"], Vector2i(3, 2), [". . L* .", "C G . E", ". . . L*"])


func _test_events() -> void:
	var board: BoardModel = _board(["L L L* L", "C G R E", "R C L* G"])
	var resolver: BoardResolver = _resolver()
	_listen(resolver.super_system)
	var used: Tile = board.get_tile(2, 0)
	var hit: Tile = board.get_tile(2, 2)
	resolver.begin(board, _all_colors)
	resolver.remove_matches()
	var made: Tile = board.get_tile(2, 0)
	_check(_events == [
		["activated", used.id, Vector2i(2, 0)],
		["activated", hit.id, Vector2i(2, 2)],
		["destroyed", used.id, Vector2i(2, 0)],
		["destroyed", hit.id, Vector2i(2, 2)],
		["created", made.id, Vector2i(2, 0)],
	], "activated, destroyed and created are separate events")

	board = _board(["R* R R", "C G B"])
	resolver = _resolver()
	_listen(resolver.super_system)
	var unknown: Tile = board.get_tile(0, 0)
	resolver.begin(board, _all_colors)
	resolver.remove_matches()
	_check(_events == [["destroyed", unknown.id, Vector2i(0, 0)]],
			"a SUPER without ability is destroyed without activation")

	board = _board(["R R R", "C G B"])
	_listen(resolver.super_system)
	resolver.begin(board, _all_colors)
	resolver.remove_matches()
	_check(_events.is_empty(), "NORMAL apples give no SUPER events")


## 0.2.2: a SUPER hit by an effect works before it is destroyed.
func _test_chain() -> void:
	var board: BoardModel = _board(["B L* L L", "C G R E", "R L* B G", "E B R C"])
	var resolver: BoardResolver = _resolver()
	resolver.super_system.register_effect(Tile.AppleColor.RED, HitTopRowEffect.new())
	board.set_tile(1, 3, Tile.new(Tile.AppleColor.RED, Tile.TileKind.SUPER))
	_listen(resolver.super_system)
	resolver.begin(board, _all_colors)
	resolver.remove_matches()
	var names: Array = _events.map(func(event: Array) -> String: return event[0])
	_check(names == ["activated", "activated", "activated", "destroyed", "destroyed", "destroyed"]
			and board.get_tile(0, 0) == null, "chain activation")


## Another color works with one registration and no changes in the resolver.
func _test_new_ability_without_new_branches() -> void:
	var resolver: BoardResolver = _resolver()
	resolver.super_system.register_effect(Tile.AppleColor.GREEN, HitTopRowEffect.new())
	resolver.super_system.enabled_colors.append(Tile.AppleColor.GREEN)
	var board: BoardModel = _board(["C R B E", "G G G G"])
	resolver.begin(board, _all_colors, Vector2i(1, 1))
	resolver.remove_matches()
	_check(board.to_debug_string() == "C R B E\n. G* . .", "another color makes its SUPER")
	board = _board(["C R B E", "G* G G R"])
	resolver.begin(board, _all_colors)
	resolver.remove_matches()
	_check(board.to_debug_string() == ". . . .\n. . . R" and resolver.effect_cells.size() == 4,
			"and its own effect")
	board = _board(["L L L* L", "C E R B", "G* G G B"])
	resolver.begin(board, _all_colors)
	resolver.remove_matches()
	_check(board.to_debug_string() == ". . L* .\nC E . B\n. . . B", "two abilities in one step")


func _test_disabled() -> void:
	var resolver: BoardResolver = _resolver()
	resolver.super_system.enabled_colors = []
	var board: BoardModel = _board(["L L L L", "C G C G"])
	resolver.begin(board, _all_colors)
	resolver.remove_matches()
	_check(_super_cells(board).is_empty(), "a disabled color makes no SUPER")
	board = _board(["L* L L", "C G R"])
	resolver.begin(board, _all_colors)
	resolver.remove_matches()
	_check(board.get_tile(0, 1) == null, "but an existing one works, as in 0.1")
	_check(SuperSystem.new().enabled_colors.size() == 1, "defaults are not changed by instances")


## Events must always agree with the board.
func _test_random_play() -> void:
	var generator: BoardGenerator = BoardGenerator.new()
	generator.set_seed(31)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 31
	var resolver: BoardResolver = BoardResolver.new(generator)
	_listen(resolver.super_system)
	var wrong: int = 0
	var created: int = 0
	var activated: int = 0
	var destroyed: int = 0
	for i: int in 15:
		var board: BoardModel = generator.generate(8, 6, _all_colors)
		for move: int in 25:
			var moves: Array = _valid_moves(board)
			if moves.is_empty():
				break
			var picked: Array = moves[rng.randi_range(0, moves.size() - 1)]
			MoveSystem.shift_line(board, picked[0], picked[1], picked[2])
			var more: bool = resolver.begin(board, _all_colors, Vector2i(rng.randi_range(0, 7), rng.randi_range(0, 5)))
			while more:
				var expected: Dictionary[int, bool] = _super_ids(board)
				_events.clear()
				resolver.remove_matches()
				var made_now: Dictionary[int, bool] = {}
				for event: Array in _events:
					match event[0]:
						"created":
							created += 1
							made_now[event[1]] = true
							if expected.has(event[1]):
								wrong += 1
							expected[event[1]] = true
						"activated":
							activated += 1
							if made_now.has(event[1]) or not expected.has(event[1]):
								wrong += 1
						"destroyed":
							destroyed += 1
							if not expected.erase(event[1]):
								wrong += 1
				if _super_ids(board) != expected:
					wrong += 1
				resolver.refill()
				if _super_ids(board) != expected:
					wrong += 1
				more = resolver.advance()
	_check(wrong == 0 and created > 0 and activated > 0 and destroyed >= activated,
			"events match the board in random play (%d created, %d activated, %d destroyed)"
			% [created, activated, destroyed])


## The same rules through a real drag in the main scene.
func _test_game() -> void:
	var game: Game = load("res://scenes/main.tscn").instantiate()
	game.cascade_diagnostics = false
	# 0.3.6: Level 1 has no SUPER any more (owner's decision); the SUPER rules are tested on
	# the level of Prototype 0.1, given here in its old format.
	game.level = LevelConfig.parse('{"id": 1, "mode": "prototype", "width": 8, "height": 6, "colors": ["RED", "CYAN", "LIME", "GREEN", "BROWN", "BEIGE"], "supers_enabled": ["LIME"], "target_score": 1000}', "level of 0.1")
	root.add_child(game)
	await process_frame
	await process_frame
	game.board_view.snap_duration = 0.0
	game.board_view.set_resolve_durations(0.0)
	game.score_system.target_score = 1000000
	_check(game._resolver.super_system.enabled_colors == game.level.supers_enabled,
			"level config reaches SuperSystem")
	for touch: bool in [false, true]:
		for case: Array in [
			["no old SUPER", ["L L C L", "R G L B", "C E B R"], Vector2i(2, 0), []],
			["one old SUPER", ["L* L C L", "R G L B", "C E B R"], Vector2i(0, 0), [0]],
			["two old SUPER", ["L* L C L*", "R G L B", "C E B R"], Vector2i(2, 0), [0, 3]],
		]:
			game.show_board(_board(case[1]))
			_listen(game._resolver.super_system)
			_drag(game, touch, Vector2i(2, 1), Vector2(0, -1))
			var ok: bool = _super_cells(game.board) == [case[2]]
			var activated: int = 0
			for event: Array in _events:
				if event[0] == "activated":
					activated += 1
			ok = ok and activated == case[3].size()
			for col: int in case[3]:
				ok = ok and game.board.get_tile(col, 1) == null and game.board.get_tile(col, 2) == null
			_check(ok, "drag by %s, %s" % ["touch" if touch else "mouse", case[0]])
	game.free()


func _expect_cell(label: String, rows: Array, dragged: Vector2i, expected: Vector2i) -> void:
	var board: BoardModel = _board(rows)
	var resolver: BoardResolver = _resolver()
	resolver.begin(board, _all_colors, dragged)
	resolver.remove_matches()
	_check(not resolver.created_supers.is_empty() and resolver.created_supers[0] == expected
			and board.get_tile(expected.x, expected.y).kind == Tile.TileKind.SUPER, label)


func _expect_board(label: String, rows: Array, dragged: Vector2i, expected: Array) -> void:
	var board: BoardModel = _board(rows)
	var resolver: BoardResolver = _resolver()
	resolver.begin(board, _all_colors, dragged)
	resolver.remove_matches()
	var ok: bool = board.to_debug_string() == "\n".join(PackedStringArray(expected))
	_check(ok, label)
	if not ok:
		print(board.to_debug_string())


func _listen(system: SuperSystem) -> void:
	_events.clear()
	if system.super_created.is_connected(_on_created):
		return
	system.super_created.connect(_on_created)
	system.super_activated.connect(_on_activated)
	system.super_destroyed.connect(_on_destroyed)


func _on_created(tile: Tile, cell: Vector2i) -> void:
	_events.append(["created", tile.id, cell])


func _on_activated(tile: Tile, cell: Vector2i) -> void:
	_events.append(["activated", tile.id, cell])


func _on_destroyed(tile: Tile, cell: Vector2i) -> void:
	_events.append(["destroyed", tile.id, cell])


func _drag(game: Game, touch: bool, cell: Vector2i, cells: Vector2) -> void:
	var from: Vector2 = game.board_view.cell_to_screen(cell)
	var to: Vector2 = from + cells * game.board_view.get_cell_size()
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
		event.position = from if phase == 0 else to
		root.push_input(event, true)


## Only LIME, so that the other abilities do not mix with the mocks.
func _system() -> SuperSystem:
	var system: SuperSystem = SuperSystem.new()
	for color: Tile.AppleColor in Tile.AppleColor.values():
		if color != Tile.AppleColor.LIME:
			system.unregister_effect(color)
	return system


func _resolver() -> BoardResolver:
	var resolver: BoardResolver = BoardResolver.new(BoardGenerator.new())
	resolver.super_system = _system()
	return resolver


func _valid_moves(board: BoardModel) -> Array:
	var moves: Array = []
	for axis: MoveSystem.Axis in MoveSystem.Axis.values():
		var horizontal: bool = axis == MoveSystem.Axis.HORIZONTAL
		for line: int in (board.get_height() if horizontal else board.get_width()):
			for offset: int in range(1, board.get_width() if horizontal else board.get_height()):
				if not MoveSystem.find_matches_after_shift(board, axis, line, offset).is_empty():
					moves.append([axis, line, offset])
	return moves


func _super_cells(board: BoardModel) -> Array:
	var cells: Array = []
	for row: int in board.get_height():
		for col: int in board.get_width():
			var tile: Tile = board.get_tile(col, row)
			if tile != null and tile.kind == Tile.TileKind.SUPER:
				cells.append(Vector2i(col, row))
	return cells


func _super_ids(board: BoardModel) -> Dictionary[int, bool]:
	var ids: Dictionary[int, bool] = {}
	for cell: Vector2i in _super_cells(board):
		ids[board.get_tile(cell.x, cell.y).id] = true
	return ids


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
