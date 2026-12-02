extends SceneTree
## Common part of the tests of one SUPER color: the checks every ability must pass and
## the helpers. A test extends this file, sets color and adds the checks of its ability.
##
## Boards are drawn as text: color symbols (BLUE is U, GOLD is D), "*" after SUPER, "~"
## after frozen, "#" for a stone, "." for empty. X stands for the tested color, x1..x6
## for six other colors.

const CascadeBoard: GDScript = preload("res://tests/cascade_test_board.gd")
const NONE: Vector2i = SuperSystem.NO_CELL
const SYMBOLS: Dictionary[String, Tile.AppleColor] = {
	"R": Tile.AppleColor.RED,
	"C": Tile.AppleColor.CYAN,
	"L": Tile.AppleColor.LIME,
	"G": Tile.AppleColor.GREEN,
	"B": Tile.AppleColor.BROWN,
	"E": Tile.AppleColor.BEIGE,
	"U": Tile.AppleColor.BLUE,
	"P": Tile.AppleColor.PURPLE,
	"D": Tile.AppleColor.GOLD,
}

var color: Tile.AppleColor
var failures: int = 0
## ["activated" | "destroyed" | "created", tile ID, cell] of the last make_resolver().
var events: Array = []


func _initialize() -> void:
	_run()


func _run() -> void:
	setup()
	_check_registered()
	_check_creation()
	_check_position()
	_check_match_activation()
	_check_old_and_new()
	_check_hit_by_other()
	_check_chain()
	_check_cascade()
	_check_score()
	_check_disabled()
	test_ability()
	await test_game()
	print("RESULT: ", "PASS" if failures == 0 else "FAIL (%d)" % failures)
	quit(0 if failures == 0 else 1)


## Sets color.
func setup() -> void:
	pass


## The checks of the ability itself.
func test_ability() -> void:
	pass


# ------------------------------------------------------------ checks for every color

func _check_registered() -> void:
	check(SuperSystem.new().has_effect(color), "the ability is registered")
	var text: String = JSON.stringify({"id": 1, "mode": "test", "width": 8, "height": 6,
			"colors": ["RED"], "supers_enabled": [Tile.AppleColor.find_key(color)], "target_score": 1})
	var level: LevelConfig = LevelConfig.parse(text, "test")
	check(level != null and level.supers_enabled == [color], "a level can enable it")


func _check_creation() -> void:
	for shape: Array in [
		["line", ["X X X X", "x1 x2 x1 x2"]],
		["square", ["X X x1", "X X x2"]],
		["L shape", ["X x1 x2", "X X X"]],
		["snake", ["x1 X X", "X X x2"]],
		["T of 5", ["X X X", "x1 X x2", "x2 X x1"]],
	]:
		var board: BoardModel = make_board(shape[1])
		var resolver: BoardResolver = make_resolver()
		resolver.begin(board, all_colors())
		resolver.remove_matches()
		check(resolver.created_supers.size() == 1 and supers(board) == resolver.created_supers
				and at(board, resolver.created_supers[0]).color == color
				and count("created") == 1 and count("activated") == 0,
				"%s makes one SUPER, not used at once" % shape[0])
	var board: BoardModel = make_board(["X X X", "x1 x2 x1"])
	var resolver: BoardResolver = make_resolver()
	resolver.begin(board, all_colors())
	resolver.remove_matches()
	check(supers(board).is_empty(), "3 make no SUPER")


func _check_position() -> void:
	for case: Array in [[NONE, Vector2i(0, 0)], [Vector2i(2, 0), Vector2i(2, 0)], [Vector2i(1, 1), Vector2i(0, 0)]]:
		var board: BoardModel = make_board(["X X X X", "x1 x2 x1 x2"])
		var resolver: BoardResolver = make_resolver()
		resolver.begin(board, all_colors(), case[0])
		resolver.remove_matches()
		check(resolver.created_supers == [case[1]], "new SUPER with the dragged cell %s" % case[0])


func _check_match_activation() -> void:
	var board: BoardModel = make_board(["x1 X* X X", "x2 x3 x4 x5", "x3 x4 x5 x1"])
	var resolver: BoardResolver = make_resolver()
	var used: int = at(board, Vector2i(1, 0)).id
	resolver.begin(board, all_colors())
	resolver.remove_matches()
	check(events.slice(0, 1) == [["activated", used, Vector2i(1, 0)]] and count("activated") == 1
			and ["destroyed", used, Vector2i(1, 0)] in events and at(board, Vector2i(1, 0)) == null,
			"a match of 3 uses the SUPER and removes it")


func _check_old_and_new() -> void:
	var board: BoardModel = make_board(["X X X* X", "x1 x2 x3 x4", "x2 x3 x4 x1"])
	var resolver: BoardResolver = make_resolver()
	var old: int = at(board, Vector2i(2, 0)).id
	resolver.begin(board, all_colors(), Vector2i(0, 0))
	resolver.remove_matches()
	var made: Tile = at(board, Vector2i(2, 0))
	check(resolver.created_supers == [Vector2i(2, 0)] and made.kind == Tile.TileKind.SUPER
			and made.color == color and made.id != old and count("activated") == 1
			and resolver.activated_supers == [Vector2i(2, 0)],
			"old SUPER in a group of 4: used, the new one takes its cell")
	board = make_board(["X* X X* X", "x1 x2 x3 x4", "x2 x3 x4 x1"])
	resolver = make_resolver()
	resolver.begin(board, all_colors(), Vector2i(1, 0))
	resolver.remove_matches()
	check(resolver.created_supers == [Vector2i(1, 0)] and count("activated") == 2,
			"two old SUPER: both used once, the new one at the dragged cell")


## Another SUPER of the mock kind hits the tested one.
func _check_hit_by_other() -> void:
	var board: BoardModel = make_board(["x1* x1 x1 x2", "x3 x4 x5 x3", "x4 X* x3 x5", "x5 x3 x4 x2"])
	var resolver: BoardResolver = make_resolver()
	_mock(resolver, "x1", {Vector2i(0, 0): [Vector2i(1, 2), Vector2i(1, 2)]})
	var hit: int = at(board, Vector2i(1, 2)).id
	resolver.begin(board, all_colors())
	resolver.remove_matches()
	var times: int = 0
	for event: Array in events:
		if event == ["activated", hit, Vector2i(1, 2)]:
			times += 1
	check(times == 1 and resolver.activated_supers.slice(0, 2) == [Vector2i(0, 0), Vector2i(1, 2)]
			and at(board, Vector2i(1, 2)) == null, "hit by another SUPER it works once")


## First the SUPER of the group, then the tested one, then what it reaches.
func _check_chain() -> void:
	var rows: Array = ["x1* x1 x1 x2", "x3 x4 x5 x3", "x4 X* x3 x5", "x5 x3 x4 x2*"]
	var first: String = ""
	var same: bool = true
	for i: int in 5:
		var board: BoardModel = make_board(rows)
		var resolver: BoardResolver = make_resolver()
		resolver.super_system.set_seed(7)
		_mock(resolver, "x1", {Vector2i(0, 0): [Vector2i(1, 2), Vector2i(3, 3)]})
		_mock(resolver, "x2", {Vector2i(3, 3): [Vector2i(0, 0), Vector2i(1, 2)]})
		resolver.begin(board, all_colors())
		resolver.start_removal()
		var waiting: bool = resolver.has_pending_supers() and "." not in board.to_debug_string()
		resolver.resolve_supers()
		resolver.finish_removal()
		var result: String = str(resolver.activated_supers) + board.to_debug_string()
		if i == 0:
			first = result
			check(waiting and resolver.activated_supers == [Vector2i(0, 0), Vector2i(1, 2), Vector2i(3, 3)],
					"works in a chain, in order, everyone once")
		same = same and result == first
	check(same, "the chain is the same every time")


## The falling SUPER joins two apples of its color.
func _check_cascade() -> void:
	if color == Tile.AppleColor.CYAN:
		return  # A CYAN SUPER matches the first group at once; it has its own check.
	var board: BoardModel = make_board(["X* x2 x3", "x1 x1 x1", "X X x4"])
	var resolver: BoardResolver = make_resolver(["x5", "x6", "x5"])
	resolver.begin(board, all_colors())
	resolver.remove_matches()
	resolver.refill()
	check(count("activated") == 0 and resolver.advance() and resolver.cascade_step == 1, "a cascade follows")
	resolver.remove_matches()
	check(resolver.activated_supers == [Vector2i(0, 1)], "a SUPER is used in a cascade")


func _check_score() -> void:
	var board: BoardModel = make_board(["X X X X", "x1 x2 x1 x2"])
	var resolver: BoardResolver = make_resolver()
	resolver.begin(board, all_colors())
	resolver.remove_matches()
	check(points(resolver) == 90, "4 of the color give 90")
	resolver.cascade_step = 2
	check(points(resolver) == 180, "and twice as much in cascade 2")


func _check_disabled() -> void:
	var board: BoardModel = make_board(["X X X X", "x1 x2 x1 x2"])
	var resolver: BoardResolver = make_resolver()
	resolver.super_system.enabled_colors = []
	resolver.begin(board, all_colors())
	resolver.remove_matches()
	check(supers(board).is_empty(), "a level without it makes no SUPER")


## Integration: the ability in the main scene, with the level enabling it.
func test_game() -> void:
	var game: Game = load("res://scenes/main.tscn").instantiate()
	game.cascade_diagnostics = false
	game.level = LevelConfig.load_from_file("res://levels/level_001.json")
	game.level.colors = all_colors()
	game.level.supers_enabled = [color]
	root.add_child(game)
	await process_frame
	await process_frame
	game.board_view.snap_duration = 0.0
	game.board_view.set_resolve_durations(0.0)
	game.resolve_pause = 0.05
	game.score_system.target_score = 1000000
	for touch: bool in [false, true]:
		var name: String = "touch" if touch else "mouse"
		# Column 2 up by one makes X X X X in the top row.
		game.show_board(make_board(["X X x1 X", "x2 x3 X x2", "x3 x1 x2 x3"]))
		_drag(game, touch, Vector2i(2, 1))
		check(supers(game.board) == [Vector2i(2, 0)] and at(game.board, Vector2i(2, 0)).color == color
				and game.board_view.get_tile_view(Vector2i(2, 0)).kind == Tile.TileKind.SUPER,
				"%s: a drag makes the SUPER" % name)
		await _wait_rest(game)
		game.show_board(make_board(["X* X x1 x4", "x2 x3 X x2", "x3 x1 x2 x3"]))
		var used: Array = []
		var listener: Callable = func(_tile: Tile, cell: Vector2i) -> void: used.append(cell)
		game._resolver.super_system.super_activated.connect(listener)
		_drag(game, touch, Vector2i(2, 1))
		var enabled: bool = game.input_controller.enabled
		check(used.slice(0, 1) == [Vector2i(0, 0)] and game.score_system.score >= 30 and not enabled,
				"%s: a drag uses the SUPER" % name)
		await _wait_rest(game)
		game._resolver.super_system.super_activated.disconnect(listener)
		check("." not in game.board.to_debug_string() and MatchFinder.find_matches(game.board).is_empty()
				and game.state in [Game.State.READY, Game.State.NO_MOVES], "%s: the move ends normally" % name)
	game.show_board(make_board(["X* X x1 x4", "x2 x3 X x2", "x3 x1 x2 x3"]))
	_drag(game, false, Vector2i(2, 1))
	game.restart()
	var text: String = game.board.to_debug_string()
	await create_timer(0.3).timeout
	check(game.state == Game.State.READY and game.board.to_debug_string() == text
			and game.score_system.score == 0, "Restart right after the effect")
	game.free()


# ------------------------------------------------------------ helpers

func all_colors() -> Array[Tile.AppleColor]:
	var colors: Array[Tile.AppleColor] = []
	colors.assign(Tile.AppleColor.values())
	return colors


## A resolver where all abilities work and only the tested color makes SUPER apples.
## Its new apples are the given ones, in turn.
func make_resolver(spawn: Array = []) -> BoardResolver:
	var result: BoardResolver
	if spawn.is_empty():
		result = BoardResolver.new(BoardGenerator.new())
	else:
		var generator: BoardGenerator = ListGenerator.new()
		for symbol: String in spawn:
			generator.colors.append(_parse(symbol).color)
		result = BoardResolver.new(generator)
	result.super_system.enabled_colors = [color]
	events = []
	var log: Array = events
	result.super_system.super_activated.connect(
			func(t: Tile, cell: Vector2i) -> void: log.append(["activated", t.id, cell]))
	result.super_system.super_destroyed.connect(
			func(t: Tile, cell: Vector2i) -> void: log.append(["destroyed", t.id, cell]))
	result.super_system.super_created.connect(
			func(t: Tile, cell: Vector2i) -> void: log.append(["created", t.id, cell]))
	return result


func points(from: BoardResolver) -> int:
	return ScoreSystem.new(ScoreConfig.new(), 1000).add_step(from.matches, from.effect_apples,
			from.cascade_step, from.debuffs_removed, from.shared_cells)


## Plays one removal and returns the board as text.
func play(target: BoardModel, with: BoardResolver, dragged: Vector2i = NONE) -> String:
	with.begin(target, all_colors(), dragged)
	with.remove_matches()
	return target.to_debug_string()


func expect(label: String, rows: Array, expected: Array, expected_points: int = -1) -> void:
	var target: BoardModel = make_board(rows)
	var with: BoardResolver = make_resolver()
	var text: String = play(target, with)
	var wanted: String = "\n".join(PackedStringArray(expected))
	check(text == wanted, label)
	if text != wanted:
		print(text)
	if expected_points >= 0:
		check(points(with) == expected_points, "%s: %d points (expected %d)"
				% [label, points(with), expected_points])


func make_board(rows: Array) -> BoardModel:
	var width: int = rows[0].split(" ", false).size()
	var result: BoardModel = BoardModel.new(width, rows.size())
	for row: int in rows.size():
		var symbols: PackedStringArray = rows[row].split(" ", false)
		for col: int in width:
			if symbols[col] != ".":
				result.set_tile(col, row, _parse(symbols[col]))
	return result


func _parse(symbol: String) -> Tile:
	if symbol == "#":
		return Tile.new(Tile.AppleColor.RED, Tile.TileKind.STONE)
	var kind: Tile.TileKind = Tile.TileKind.SUPER if symbol.ends_with("*") else Tile.TileKind.NORMAL
	var result: Tile
	if symbol.begins_with("X"):
		result = Tile.new(color, kind)
	elif symbol.begins_with("x"):
		result = Tile.new(_other(symbol[1].to_int()), kind)
	else:
		result = Tile.new(SYMBOLS[symbol[0]], kind)
	result.frozen = symbol.ends_with("~")
	return result


## The n-th color that is neither the tested one nor CYAN, whose SUPER matches everything.
func _other(n: int) -> Tile.AppleColor:
	var others: Array = all_colors()
	others.erase(color)
	others.erase(Tile.AppleColor.CYAN)
	return others[n - 1]


## Gives the color of the symbol an ability that hits the listed cells.
func _mock(target: BoardResolver, symbol: String, cells: Dictionary) -> void:
	var effect: ListedEffect = ListedEffect.new()
	effect.targets = cells
	target.super_system.register_effect(_other(symbol[1].to_int()), effect)


func at(target: BoardModel, cell: Vector2i) -> Tile:
	return target.get_tile(cell.x, cell.y)


func supers(target: BoardModel) -> Array:
	var cells: Array = []
	for row: int in target.get_height():
		for col: int in target.get_width():
			var found: Tile = target.get_tile(col, row)
			if found != null and found.kind == Tile.TileKind.SUPER:
				cells.append(Vector2i(col, row))
	return cells


func count(event_name: String) -> int:
	var result: int = 0
	for event: Array in events:
		if event[0] == event_name:
			result += 1
	return result


func _drag(game: Game, touch: bool, cell: Vector2i) -> void:
	var from: Vector2 = game.board_view.cell_to_screen(cell)
	var to: Vector2 = from - Vector2(0, game.board_view.get_cell_size())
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


func _wait_rest(game: Game) -> void:
	var started: int = Time.get_ticks_msec()
	while (game.is_resolving()
			and Time.get_ticks_msec() - started < 10000):
		await process_frame


func check(ok: bool, label: String) -> void:
	print("ok   " if ok else "FAIL ", label)
	if not ok:
		failures += 1


class ListedEffect extends SuperEffect:
	var targets: Dictionary = {}

	func get_cells(_board: BoardModel, super_cell: Vector2i) -> Array[Vector2i]:
		var cells: Array[Vector2i] = []
		cells.assign(targets.get(super_cell, []))
		return cells


class ListGenerator extends BoardGenerator:
	var colors: Array = []
	var used: int = 0

	func create_random_tile(_available_colors: Array[Tile.AppleColor]) -> Tile:
		used += 1
		return Tile.new(colors[(used - 1) % colors.size()])
