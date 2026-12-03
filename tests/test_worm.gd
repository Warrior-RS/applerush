extends SceneTree
## Run: godot --headless --path . --script res://tests/test_worm.gd
##
## Expected messages: "BoardSerializer: ..." and "LevelConfig: ..." for wrong data.
##
## Boards are written as in BoardSerializer.

const CascadeBoard: GDScript = preload("res://tests/cascade_test_board.gd")
const ROW: MoveSystem.Axis = MoveSystem.Axis.HORIZONTAL
const COLUMN: MoveSystem.Axis = MoveSystem.Axis.VERTICAL
const S: Dictionary = GameStateMachine.State
const ROWS: Array = ["R C L G", "C L G B", "L G B E", "G B E R"]

var _failures: int = 0


func _initialize() -> void:
	_run()


func _run() -> void:
	_test_create()
	_test_rejected()
	_test_reused()
	_test_ids()
	_test_remove()
	_test_shift()
	_test_gravity()
	_test_resolver()
	_test_effects()
	_test_serializer()
	_test_wrong_data()
	_test_level()
	_test_movement_unchanged()
	_test_random()
	await _test_view_positions()
	await _test_view_follows_drag()
	await _test_view_follows_fall()
	await _test_view_removal()
	await _test_view_keeps_no_nodes()
	await _test_game_restart()
	await _test_game_restart_in_motion()
	await _test_game_session()
	print("RESULT: ", "PASS" if _failures == 0 else "FAIL (%d)" % _failures)
	quit(0 if _failures == 0 else 1)


# ------------------------------------------------------------ the connection

func _test_create() -> void:
	for case: Array in [["neighbors in a row", 0, 0, 1, 0], ["neighbors in a column", 2, 1, 2, 2],
			["far in a row", 0, 3, 3, 3], ["far in a column", 1, 0, 1, 3], ["far apart", 0, 0, 3, 3],
			["diagonal", 1, 1, 2, 2], ["backwards", 3, 3, 0, 0]]:
		var board: BoardModel = _board(ROWS)
		var source: Tile = board.get_tile(case[1], case[2])
		var target: Tile = board.get_tile(case[3], case[4])
		var worm: WormConnection = board.add_worm(source, target)
		_check(worm != null and worm.source == source and worm.target == target
				and source.worm_id == worm.id and target.worm_id == worm.id
				and board.get_worm(worm.id) == worm and board.get_worms() == _worms([worm])
				and worm.other_end(source) == target and worm.other_end(target) == source
				and worm.has_end(source) and worm.other_end(board.get_tile(1, 2)) == null,
				"a worm between %s" % case[0])
	var board: BoardModel = _board(ROWS)
	var text: String = board.to_debug_string()
	board.add_worm(board.get_tile(0, 0), board.get_tile(3, 3))
	_check(board.to_debug_string() == text and board.get_tile(0, 0).kind == Tile.TileKind.NORMAL,
			"its ends stay ordinary apples")


func _test_rejected() -> void:
	var rows: Array = ["R U C", "U~ L* #", "G . B"]
	for case: Array in [["BLUE", 1, 0], ["frozen BLUE", 0, 1], ["SUPER", 1, 1], ["stone", 2, 1], ["nothing", 1, 2]]:
		for swapped: bool in [false, true]:
			var board: BoardModel = _board(rows)
			var bad: Tile = board.get_tile(case[1], case[2])
			var good: Tile = board.get_tile(0, 0)
			var problem: String = board.find_worm_problem(good if swapped else bad, bad if swapped else good)
			var worm: WormConnection = board.add_worm(good if swapped else bad, bad if swapped else good)
			_check(worm == null and not problem.is_empty() and _has_no_worms(board),
					"%s as a %s is refused" % [case[0], "target" if swapped else "source"])
	var board: BoardModel = _board(rows)
	var good: Tile = board.get_tile(0, 0)
	var stranger: Tile = Tile.new(Tile.AppleColor.RED)
	_check(board.add_worm(good, good) == null and _has_no_worms(board), "both ends the same apple")
	_check(board.add_worm(good, stranger) == null and board.add_worm(stranger, good) == null
			and stranger.worm_id == Tile.NO_WORM and _has_no_worms(board), "an apple that is not on the board")
	var removed: Tile = board.remove_tile(2, 0)
	_check(board.add_worm(good, removed) == null and _has_no_worms(board), "an apple that has left the board")
	for color: Tile.AppleColor in Tile.AppleColor.values():
		for kind: Tile.TileKind in Tile.TileKind.values():
			var expected: bool = kind == Tile.TileKind.NORMAL and color != Tile.AppleColor.BLUE
			if Tile.new(color, kind).can_carry_worm() != expected:
				_check(false, "can_carry_worm %s %s" % [color, kind])
	_check(true, "any ordinary color but BLUE may carry one")


func _test_reused() -> void:
	var first: String = ""
	var same: bool = true
	for i: int in 10:
		var board: BoardModel = _board(ROWS)
		var a: Tile = board.get_tile(0, 0)
		var b: Tile = board.get_tile(3, 3)
		var c: Tile = board.get_tile(1, 2)
		var worm: WormConnection = board.add_worm(a, b, 5)
		var log: Array = []
		for pair: Array in [[a, c], [c, a], [b, c], [c, b], [a, b], [b, a]]:
			log.append(board.find_worm_problem(pair[0], pair[1]))
			same = same and board.add_worm(pair[0], pair[1]) == null
		same = same and board.get_worms() == _worms([worm]) and worm.source == a and worm.target == b
		same = same and c.worm_id == Tile.NO_WORM and a.worm_id == 5 and b.worm_id == 5
		if i == 0:
			first = str(log)
		same = same and str(log) == first
	_check(same and "already has a worm" in first, "an apple with a worm is refused, always the same way")
	var board: BoardModel = _board(ROWS)
	var worm: WormConnection = board.add_worm(board.get_tile(0, 0), board.get_tile(3, 3))
	board.remove_worm(worm.id)
	_check(board.add_worm(board.get_tile(0, 0), board.get_tile(1, 2)) != null, "a freed apple may be used again")


func _test_ids() -> void:
	var ids: Dictionary = {}
	for i: int in 20:
		var board: BoardModel = _board(ROWS)
		ids[board.add_worm(board.get_tile(0, 0), board.get_tile(1, 0)).id] = true
		ids[board.add_worm(board.get_tile(2, 0), board.get_tile(3, 0)).id] = true
	_check(ids.size() == 40 and not ids.has(Tile.NO_WORM), "IDs do not repeat between boards")
	var board: BoardModel = _board(ROWS)
	_check(board.add_worm(board.get_tile(0, 0), board.get_tile(1, 0), 9000).id == 9000
			and board.add_worm(board.get_tile(2, 0), board.get_tile(3, 0), 9000) == null
			and board.add_worm(board.get_tile(2, 0), board.get_tile(3, 0)).id > 9000,
			"a given ID is kept, not used twice and not given again")


func _test_remove() -> void:
	var board: BoardModel = _board(ROWS)
	var first: WormConnection = board.add_worm(board.get_tile(0, 0), board.get_tile(3, 3))
	var second: WormConnection = board.add_worm(board.get_tile(1, 0), board.get_tile(1, 3))
	_check(board.remove_worm(first.id) and board.get_worms() == _worms([second])
			and board.get_tile(0, 0).worm_id == Tile.NO_WORM and board.get_tile(3, 3).worm_id == Tile.NO_WORM
			and board.get_worm(first.id) == null, "a removed worm frees both apples and no other worm")
	_check(not board.remove_worm(first.id) and not board.remove_worm(Tile.NO_WORM)
			and not board.remove_worm(123456), "there is nothing to remove twice")
	for end: int in 2:
		board = _board(ROWS)
		var worm: WormConnection = board.add_worm(board.get_tile(0, 0), board.get_tile(3, 3))
		var gone: Vector2i = Vector2i(0, 0) if end == 0 else Vector2i(3, 3)
		var kept: Tile = worm.target if end == 0 else worm.source
		var tile: Tile = board.remove_tile(gone.x, gone.y)
		_check(tile.worm_id == Tile.NO_WORM and kept.worm_id == Tile.NO_WORM and _has_no_worms(board)
				and board.find_cell(kept) != Vector2i(-1, -1) and board.find_cell(tile) == Vector2i(-1, -1),
				"removing the %s ends the worm, the other apple stays" % ["source", "target"][end])
	board = _board(ROWS)
	var worm: WormConnection = board.add_worm(board.get_tile(0, 0), board.get_tile(3, 3))
	var ends: Array = [worm.source, worm.target]
	board.clear()
	_check(_has_no_worms(board) and ends[0].worm_id == Tile.NO_WORM and ends[1].worm_id == Tile.NO_WORM,
			"clear frees every apple")
	_check(board.remove_tile(0, 0) == null and board.remove_tile(-1, 9) == null, "removing nothing is harmless")


func _test_shift() -> void:
	var board: BoardModel = _board(ROWS)
	var worm: WormConnection = board.add_worm(board.get_tile(1, 0), board.get_tile(1, 3))
	var ends: Array = [worm.source, worm.target]
	MoveSystem.shift_line(board, ROW, 0, 2)
	MoveSystem.shift_line(board, COLUMN, 3, -1)
	MoveSystem.shift_line(board, ROW, 2, 3)
	_check([worm.source, worm.target] == ends and board.find_cell(worm.source) == Vector2i(3, 0)
			and board.find_cell(worm.target) == Vector2i(3, 3), "the ends follow a shift (0.2.8: together)")
	MoveSystem.has_possible_move(board)
	MoveSystem.find_matches_after_shift(board, ROW, 0, 1)
	_check(board.get_worms() == _worms([worm]) and [worm.source, worm.target] == ends
			and worm.source.worm_id == worm.id, "searching for moves changes nothing")


func _test_gravity() -> void:
	var board: BoardModel = _board(["R . C L", ". G . .", "B . . E", ". . . ."])
	var worm: WormConnection = board.add_worm(board.get_tile(0, 0), board.get_tile(2, 0))
	var other: WormConnection = board.add_worm(board.get_tile(1, 1), board.get_tile(3, 2))
	var ends: Array = [worm.source, worm.target, other.source, other.target]
	var resolver: BoardResolver = BoardResolver.new(BoardGenerator.new())
	resolver.apply_gravity(board)
	_check([worm.source, worm.target, other.source, other.target] == ends
			and board.find_cell(worm.source) == Vector2i(0, 2) and board.find_cell(worm.target) == Vector2i(2, 3)
			and board.find_cell(other.source) == Vector2i(1, 3) and board.find_cell(other.target) == Vector2i(3, 3),
			"the ends are right after gravity")
	resolver.fill_empty_cells(board, _colors())
	var spawned: bool = true
	for tile: Tile in _tiles(board):
		spawned = spawned and (tile in ends or tile.worm_id == Tile.NO_WORM)
	_check(spawned and board.get_worms().size() == 2, "new apples have no worm")
	# Neighbors that come apart stay joined: distance does not matter.
	board = _board(["R G", "C L", ". B"])
	worm = board.add_worm(board.get_tile(0, 0), board.get_tile(1, 0))
	resolver.apply_gravity(board)
	_check(board.get_worm(worm.id) == worm and board.find_cell(worm.source) == Vector2i(0, 1)
			and board.find_cell(worm.target) == Vector2i(1, 0), "neighbors that come apart stay joined")


func _test_resolver() -> void:
	for case: Array in [["source", 0, 0, 3, 2], ["target", 3, 2, 0, 0]]:
		var board: BoardModel = _board(["R R R C", "L G B E", "G B E L"])
		var worm: WormConnection = board.add_worm(board.get_tile(case[1], case[2]), board.get_tile(case[3], case[4]))
		var other: WormConnection = board.add_worm(board.get_tile(0, 1), board.get_tile(2, 2))
		var resolver: BoardResolver = _resolver(["C", "L", "G"])
		resolver.begin(board, _colors())
		resolver.remove_matches()
		_check(board.get_worm(worm.id) == null and board.get_tile(3, 2).worm_id == Tile.NO_WORM
				and board.get_worms() == _worms([other]) and resolver.debuffs_removed == 1,
				"a match of the %s ends its worm only" % case[0])
	var board: BoardModel = _board(["R R R C", "L G B E", "G B E L"])
	board.add_worm(board.get_tile(0, 0), board.get_tile(2, 0))
	var resolver: BoardResolver = _resolver(["C", "L", "G"])
	resolver.begin(board, _colors())
	resolver.remove_matches()
	_check(_has_no_worms(board) and resolver.debuffs_removed == 1, "both ends in one match: one worm, counted once")

	board = _board(["E R L", "R C R", "G B E", "C G B"])
	var worm: WormConnection = board.add_worm(board.get_tile(0, 0), board.get_tile(2, 3))
	var ends: Array = [worm.source, worm.target]
	MoveSystem.shift_line(board, COLUMN, 1, 1)
	resolver = _resolver(["L", "C", "G"])
	resolver.resolve_all(board, _colors())
	_check(board.get_worms() == _worms([worm]) and [worm.source, worm.target] == ends
			and board.find_cell(worm.source) == Vector2i(0, 1) and board.find_cell(worm.target) == Vector2i(2, 3),
			"a whole move keeps a worm whose apples stay")


func _test_effects() -> void:
	var board: BoardModel = _board(["L* L L C", "R G B E", "G B E R"])
	var worm: WormConnection = board.add_worm(board.get_tile(0, 2), board.get_tile(3, 1))
	var resolver: BoardResolver = _resolver(["C"])
	resolver.begin(board, _colors())
	resolver.remove_matches()
	_check(board.get_worm(worm.id) == null and board.get_tile(3, 1).worm_id == Tile.NO_WORM
			and resolver.debuffs_removed == 1, "an effect that takes an end ends the worm")
	board = _board(["G* G G C", "R L B E", "L B E R"])
	board.add_worm(board.get_tile(0, 1), board.get_tile(3, 2))
	board.add_worm(board.get_tile(1, 2), board.get_tile(2, 1))
	resolver = _resolver(["C"])
	resolver.begin(board, _colors())
	resolver.remove_matches()
	_check(_has_no_worms(board) and resolver.debuffs_removed == 2 and board.to_debug_string()
			== ". . . C\nR L B E\nL B E R", "GREEN ends all worms, far ones too, and keeps the apples")


# ------------------------------------------------------------ data

func _test_serializer() -> void:
	var board: BoardModel = _board(["R U~ C L*", "# U G B", ". E P D"])
	var worm: WormConnection = board.add_worm(board.get_tile(0, 0), board.get_tile(3, 2), 77)
	board.add_worm(board.get_tile(2, 1), board.get_tile(1, 2))
	var text: String = JSON.stringify(BoardSerializer.to_data(board))
	var loaded: BoardModel = BoardSerializer.from_data(JSON.parse_string(text))
	_check(loaded.to_debug_string() == board.to_debug_string()
			and JSON.stringify(BoardSerializer.to_data(loaded)) == text, "a board and its worms survive JSON")
	var copy: WormConnection = loaded.get_worm(77)
	_check(copy != null and copy != worm and copy.source == loaded.get_tile(0, 0) and copy.target == loaded.get_tile(3, 2)
			and copy.source != worm.source and worm.source.worm_id == 77, "ID, direction and cells are the same, objects are new")
	loaded = BoardSerializer.from_data({"rows": ["R C L G", "G B E R"], "worms": [{"source": [1, 0], "target": [1, 1]}]})
	MoveSystem.shift_line(loaded, ROW, 0, 1)
	var written: Dictionary = BoardSerializer.to_data(loaded)["worms"][0]
	_check(written["source"] == [2, 0] and written["target"] == [2, 1], "the present cells are written")
	loaded = BoardSerializer.from_data({"rows": ["R C", "L G"]})
	_check(loaded != null and _has_no_worms(loaded), "worms may be missing")
	loaded = BoardSerializer.from_data({"rows": ["R C", "L G"], "worms": [{"source": [0, 0], "target": [1, 1]}]})
	_check(loaded.get_worms().size() == 1 and loaded.get_worms()[0].id > 77, "so may an ID")


func _test_wrong_data() -> void:
	var good: Dictionary = {"rows": ["R U C", "G L* #"], "worms": [{"id": 3, "source": [0, 0], "target": [2, 0]}]}
	_check(BoardSerializer.from_data(good) != null, "good data")
	for rows: Variant in [null, [], "R C", [1], ["R C", "L"], ["R C", ""], ["R X"], ["R~ C"], ["R** C"], ["#* C"]]:
		_check(BoardSerializer.from_data({"rows": rows}) == null, "wrong rows %s" % [rows])
	_check(BoardSerializer.from_data([]) == null, "not an object")
	for worms: Variant in [
		"none", [1], [{}], [{"source": [0, 0]}], [{"source": [0, 0], "target": [0]}],
		[{"source": [0, 0], "target": [1.5, 0]}], [{"source": [0, 0], "target": ["1", 0]}],
		[{"source": [0, 0], "target": [9, 9]}], [{"source": [0, 0], "target": [-1, 0]}],
		[{"source": [0, 0], "target": [0, 0]}], [{"source": [0, 0], "target": [1, 0]}],
		[{"source": [1, 1], "target": [0, 0]}], [{"source": [0, 0], "target": [2, 1]}],
		[{"id": -1, "source": [0, 0], "target": [2, 0]}], [{"id": "a", "source": [0, 0], "target": [2, 0]}],
		[{"source": [0, 0], "target": [2, 0]}, {"source": [0, 1], "target": [2, 0]}],
		[{"id": 3, "source": [0, 0], "target": [2, 0]}, {"id": 3, "source": [0, 1], "target": [0, 1]}],
	]:
		var data: Dictionary = good.duplicate(true)
		data["worms"] = worms
		_check(BoardSerializer.from_data(data) == null, "wrong worms %s" % [worms])


func _test_level() -> void:
	var level: LevelConfig = LevelConfig.load_from_file("res://levels/level_dev_worm.json")
	_check(level != null and BoardSerializer.from_data(level.test_board).get_worms().size() == 4, "dev level with 4 worms")
	for path: String in ["level_001", "level_dev_supers", "level_dev_freeze"]:
		_check(LevelConfig.load_from_file("res://levels/%s.json" % path).test_board.is_empty(), "%s has no test board" % path)
	# 0.3.1: the level file is schema_version 2: the size is in "board", the test board in "dev".
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://levels/level_dev_worm.json"))
	_check(LevelConfig.parse(JSON.stringify(data), "test") != null, "the dev level as it is loads")
	for change: Array in [["mode", "prototype"], ["board", {"width": 9, "height": 6}], ["dev", {"test_board": {"rows": ["R C"]}}],
			["dev", {"test_board": {"rows": ["R R R R R R R R"]}}], ["dev", {"test_board": 5}]]:
		var wrong: Dictionary = data.duplicate(true)
		wrong[change[0]] = change[1]
		_check(LevelConfig.parse(JSON.stringify(wrong), "test") == null, "wrong %s of a level with a test board" % change[0])
	var broken: Dictionary = data.duplicate(true)
	broken["dev"]["test_board"]["worms"][0]["source"] = [2, 0]
	_check(LevelConfig.parse(JSON.stringify(broken), "test") == null, "a worm on BLUE in a level")
	broken = data.duplicate(true)
	broken["dev"]["test_board"]["rows"][0] = "B L U . G B G G"
	_check(LevelConfig.parse(JSON.stringify(broken), "test") == null, "an empty cell in a level")


## Worms do not matter to lines yet.
func _test_movement_unchanged() -> void:
	# 0.2.8: only lines without worms are as before; the others are in test_worm_move.gd.
	var generator: BoardGenerator = BoardGenerator.new()
	generator.set_seed(17)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 17
	var wrong: int = 0
	var free_lines: int = 0
	for i: int in 10:
		var plain: BoardModel = generator.generate(8, 6, _colors(), i % 3)
		var data: Dictionary = BoardSerializer.to_data(plain)
		var wormy: BoardModel = BoardSerializer.from_data(data)
		_add_random_worms(wormy, rng, 3)
		for axis: MoveSystem.Axis in [ROW, COLUMN]:
			for line: int in MoveRules.line_count(plain, axis):
				if MoveRules.find_moved_lines(wormy, axis, line) != ([line] as Array[int]) or not MoveRules.is_cyclic(wormy, axis, line):
					continue
				free_lines += 1
				if MoveRules.can_move(plain, axis, line) != MoveRules.can_move(wormy, axis, line):
					wrong += 1
				for offset: int in [1, -2, 5, 11]:
					var a: BoardModel = BoardSerializer.from_data(data)
					var b: BoardModel = BoardSerializer.from_data(BoardSerializer.to_data(wormy))
					if (MoveSystem.shift_line(a, axis, line, offset) != MoveSystem.shift_line(b, axis, line, offset)
							or a.to_debug_string() != b.to_debug_string() or b.get_worms().size() != wormy.get_worms().size()):
						wrong += 1
	_check(wrong == 0 and free_lines > 20, "lines without worms move as before (%d lines)" % free_lines)


## The registry against the apples after everything a move does.
func _test_random() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 23
	var generator: BoardGenerator = BoardGenerator.new()
	generator.set_seed(23)
	generator.frozen_blue_chance = 0.2
	var wrong: int = 0
	var ended: int = 0
	var kept: int = 0
	for i: int in 25:
		var board: BoardModel = generator.generate(8, 6, _colors(), 0)
		_add_random_worms(board, rng, 8)
		var resolver: BoardResolver = BoardResolver.new(generator)
		resolver.super_system.set_seed(i)
		resolver.super_system.enabled_colors = _colors()
		for move: int in 8:
			var moves: Array = MoveSystem.find_possible_moves(board)
			if moves.is_empty():
				break
			var picked: MoveSystem.Move = moves[rng.randi_range(0, moves.size() - 1)]
			MoveSystem.shift_line(board, picked.axis, picked.line, picked.offset)
			var more: bool = resolver.begin(board, _colors())
			while more:
				var before: Dictionary = {}
				for worm: WormConnection in board.get_worms():
					before[worm.id] = [worm.source, worm.target]
				resolver.remove_matches()
				for worm_id: int in before:
					var on_board: bool = (board.find_cell(before[worm_id][0]) != Vector2i(-1, -1)
							and board.find_cell(before[worm_id][1]) != Vector2i(-1, -1))
					var worm: WormConnection = board.get_worm(worm_id)
					if worm == null:
						ended += 1
					else:
						kept += 1
						if not on_board or [worm.source, worm.target] != before[worm_id]:
							wrong += 1
				resolver.refill()
				wrong += _problems(board)
				more = resolver.advance()
	_check(wrong == 0 and ended > 50 and kept > 100,
			"random play: registry and apples agree (%d ended, %d kept)" % [ended, kept])


# ------------------------------------------------------------ the view

func _test_view_positions() -> void:
	for case: Array in [[0, 0, 1, 0], [0, 0, 0, 1], [0, 0, 3, 3], [3, 0, 0, 3], [2, 3, 2, 0]]:
		var board: BoardModel = _board(ROWS)
		var view: BoardView = await _create_view(board)
		var worm: WormConnection = board.add_worm(board.get_tile(case[1 - 1], case[1]), board.get_tile(case[2], case[3]))
		view.update_all_tiles()
		var ends: PackedVector2Array = view.get_worm_ends(worm.id)
		_check(ends.size() == 2 and ends[0] == _center(view, Vector2i(case[0], case[1]))
				and ends[1] == _center(view, Vector2i(case[2], case[3])),
				"worm from %s to %s is drawn between its apples" % [Vector2i(case[0], case[1]), Vector2i(case[2], case[3])])
		view.size = Vector2(300, 420)
		_check(view.get_worm_ends(worm.id)[1] == _center(view, Vector2i(case[2], case[3])), "and after a resize")
		await process_frame
		view.free()
	var board: BoardModel = _board(ROWS)
	var view: BoardView = await _create_view(board)
	_check(view.get_worm_ends(1234567).is_empty(), "an unknown worm is not drawn")
	view.free()
	view = BoardView.new()
	_check(view.get_worm_ends(1).is_empty(), "nor without a board")
	view.free()


func _test_view_follows_drag() -> void:
	var board: BoardModel = _board(ROWS)
	var worm: WormConnection = board.add_worm(board.get_tile(0, 0), board.get_tile(3, 3))
	var view: BoardView = await _create_view(board)
	var step: float = view.get_cell_size()
	for offset: float in [0.3, 1.0, 2.6, -0.4]:
		view.show_line_offset(ROW, 0, offset)
		var ends: PackedVector2Array = view.get_worm_ends(worm.id)
		_check(absf(ends[0].x - (fposmod(offset, 4.0) + 0.5) * step) < 0.1 and ends[1] == _center(view, Vector2i(3, 3)),
				"the source end follows its row by %.1f" % offset)
	view.show_line_offset(COLUMN, 3, 0.4)
	_check(absf(view.get_worm_ends(worm.id)[1].y - 3.9 * step) < 0.1 and view.get_worm_ends(worm.id)[0]
			== _center(view, Vector2i(0, 0)), "the target end follows its column")
	view.clear_line_offset()
	board.remove_worm(worm.id)
	worm = board.add_worm(board.get_tile(1, 0), board.get_tile(1, 3))
	view.update_all_tiles()
	MoveSystem.shift_line(board, ROW, 0, 2)
	view.update_lines(ROW, MoveRules.find_moved_lines(board, ROW, 0))
	_check(view.get_worm_ends(worm.id) == PackedVector2Array([_center(view, Vector2i(3, 0)), _center(view, Vector2i(3, 3))]),
			"and stays at the new cells")
	view.free()


func _test_view_follows_fall() -> void:
	var board: BoardModel = _board(["R . C", ". . L", ". G B", ". E E"])
	var worm: WormConnection = board.add_worm(board.get_tile(0, 0), board.get_tile(2, 0))
	var view: BoardView = await _create_view(board)
	view.set_resolve_durations(0.1)
	var resolver: BoardResolver = BoardResolver.new(BoardGenerator.new())
	var falls: Dictionary[Vector2i, Vector2i] = resolver.find_falls(board)
	resolver.apply_gravity(board)
	view.animate_falls(falls, Callable())
	_check(view.get_worm_ends(worm.id) == PackedVector2Array([_center(view, Vector2i(0, 0)), _center(view, Vector2i(2, 0))]),
			"at the start of a fall the worm is where it was")
	_step(0.15)
	var between: float = view.get_worm_ends(worm.id)[0].y
	_check(between > _center(view, Vector2i(0, 0)).y and between < _center(view, Vector2i(0, 3)).y,
			"it falls with its apple")
	_step(1.0)
	_check(view.get_worm_ends(worm.id)[0] == _center(view, Vector2i(0, 3)), "and ends with it")
	view.free()


func _test_view_removal() -> void:
	for end: Vector2i in [Vector2i(0, 0), Vector2i(3, 3)]:
		var board: BoardModel = _board(ROWS)
		var worm: WormConnection = board.add_worm(board.get_tile(0, 0), board.get_tile(3, 3))
		var other: WormConnection = board.add_worm(board.get_tile(1, 0), board.get_tile(2, 3))
		var view: BoardView = await _create_view(board)
		view.set_resolve_durations(0.1)
		board.remove_tile(end.x, end.y)
		view.animate_removal([end] as Array[Vector2i], Callable())
		var free_end: Vector2i = Vector2i(3, 3) - end
		_check(view.get_worm_ends(worm.id).is_empty() and view.get_worm_ends(other.id).size() == 2
				and not view.get_tile_view(free_end).has_worm and view.get_tile_view(Vector2i(1, 0)).has_worm,
				"removing %s: its worm is no longer drawn, the other is" % end)
		await process_frame
		_step(1.0)
		view.free()


## Pictures are found by tile ID, so they may be replaced freely.
func _test_view_keeps_no_nodes() -> void:
	var board: BoardModel = _board(ROWS)
	var worm: WormConnection = board.add_worm(board.get_tile(0, 0), board.get_tile(3, 3))
	var view: BoardView = await _create_view(board)
	var before: PackedVector2Array = view.get_worm_ends(worm.id)
	view.build(board)
	_check(view.get_worm_ends(worm.id) == before, "a rebuilt view finds the ends again")
	view.build(_board(ROWS))
	_check(view.get_worm_ends(worm.id).is_empty(), "another board does not show old worms")
	var text: String = FileAccess.get_file_as_string("res://scripts/board/worm_connection.gd")
	_check("Node" not in text and "TileView" not in text, "a connection knows no nodes")
	_check(_abandoned_worm(view).get_ref() == null, "an abandoned board takes its worms with it")
	view.free()


## Shown, drawn over by another board and forgotten. Without await: it keeps locals alive.
func _abandoned_worm(view: BoardView) -> WeakRef:
	var board: BoardModel = _board(ROWS)
	var weak: WeakRef = weakref(board.add_worm(board.get_tile(0, 0), board.get_tile(3, 3)))
	view.build(board)
	view.get_worm_ends(weak.get_ref().id)
	view.build(_board(ROWS))
	board = null
	return weak


# ------------------------------------------------------------ the game

func _test_game_restart() -> void:
	var game: Game = await _create_game(LevelConfig.load_from_file("res://levels/level_dev_worm.json"))
	var wrong: int = 0
	var old: Array = []
	for i: int in 15:
		var worms: Array[WormConnection] = game.board.get_worms()
		if worms.size() != 4 or _problems(game.board) > 0:
			wrong += 1
		for worm: WormConnection in worms:
			if game.board_view.get_worm_ends(worm.id).size() != 2:
				wrong += 1
		var board: BoardModel = game.board
		game.restart()
		if not _has_no_worms(board):
			wrong += 1
		for worm: WormConnection in worms:
			if worm.source.worm_id != Tile.NO_WORM or worm in game.board.get_worms() or worm in old:
				wrong += 1
		old.append_array(worms)
	_check(wrong == 0, "15 restarts: 4 new worms, no old ones")
	game.free()

	game = await _create_game()
	game.show_board(BoardSerializer.from_data(LevelConfig.load_from_file("res://levels/level_dev_worm.json").test_board))
	var ids: Array = game.board.get_worms().map(func(worm: WormConnection) -> int: return worm.id)
	game.restart()
	var drawn: int = 0
	for worm_id: int in ids:
		drawn += game.board_view.get_worm_ends(worm_id).size()
	_check(ids.size() == 4 and _has_no_worms(game.board) and drawn == 0, "Restart of a level without worms leaves none")
	game.free()


func _test_game_restart_in_motion() -> void:
	for state: int in [S.DRAGGING, S.SNAPPING, S.MATCH_REMOVAL, S.GRAVITY, S.SPAWN]:
		var game: Game = await _create_game()
		game.board_view.set_resolve_durations(0.1)
		game.board_view.snap_duration = 0.1
		game.resolve_pause = 0.05
		game._resolver = _resolver(CascadeBoard.SPAWN)
		game.show_board(CascadeBoard.create())
		var board: BoardModel = game.board
		# One worm that is lost with the first match and one that falls.
		# 0.2.8: neither joins column 2, the moved one.
		var lost: WormConnection = board.add_worm(board.get_tile(0, 2), board.get_tile(1, 0))
		var falling: WormConnection = board.add_worm(board.get_tile(0, 0), board.get_tile(0, 1))
		game.board_view.update_all_tiles()
		if state == S.DRAGGING:
			game.input_controller.line_dragged.emit(COLUMN, 2, 0.6)
		else:
			game.input_controller.line_released.emit(COLUMN, 2, 1.3)
		var guard: int = 0
		while game.state != state and guard < 500:
			guard += 1
			_step(0.01)
		_step(0.02)
		var reached: bool = game.state == state
		game.restart()
		_check(reached and _has_no_worms(game.board) and _has_no_worms(board)
				and game.board_view.get_worm_ends(lost.id).is_empty() and game.board_view.get_worm_ends(falling.id).is_empty()
				and falling.source.worm_id == Tile.NO_WORM, "Restart in %s leaves no worm" % S.find_key(state))
		for i: int in 10:
			_step(0.1)
		await process_frame
		game.free()


func _test_game_session() -> void:
	var game: Game = await _create_game(LevelConfig.load_from_file("res://levels/level_dev_worm.json"))
	game._generator.set_seed(4)
	game._resolver.super_system.set_seed(4)
	game.score_system.target_score = 1000000000
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 4
	var wrong: int = 0
	var ended: int = 0
	var moved: int = 0
	for i: int in 80:
		if game.state != S.READY or game.board.get_worms().is_empty():
			game.restart()
		var moves: Array = MoveSystem.find_possible_moves(game.board)
		var move: MoveSystem.Move = moves[rng.randi_range(0, moves.size() - 1)]
		var before: int = game.board.get_worms().size()
		game.input_controller.line_released.emit(move.axis, move.line, float(move.offset))
		moved += 1
		ended += before - game.board.get_worms().size()
		wrong += _problems(game.board)
		for worm: WormConnection in game.board.get_worms():
			if game.board_view.get_worm_ends(worm.id) != PackedVector2Array([
					_center(game.board_view, game.board.find_cell(worm.source)),
					_center(game.board_view, game.board.find_cell(worm.target))]):
				wrong += 1
	await process_frame
	_check(wrong == 0 and ended > 20, "%d moves with worms (%d ended): model and view agree" % [moved, ended])
	game.free()


# ------------------------------------------------------------ helpers

## How much the registry and the apples of the board disagree.
func _problems(board: BoardModel) -> int:
	var result: int = 0
	var carried: Dictionary = {}
	for tile: Tile in _tiles(board):
		if tile.worm_id != Tile.NO_WORM:
			carried[tile] = true
			var worm: WormConnection = board.get_worm(tile.worm_id)
			if worm == null or not worm.has_end(tile) or tile.kind != Tile.TileKind.NORMAL or tile.frozen \
					or tile.color == Tile.AppleColor.BLUE:
				result += 1
	for worm: WormConnection in board.get_worms():
		if board.find_cell(worm.source) == Vector2i(-1, -1) or board.find_cell(worm.target) == Vector2i(-1, -1):
			result += 1
	if carried.size() != board.get_worms().size() * 2:
		result += 1
	return result


func _has_no_worms(board: BoardModel) -> bool:
	for tile: Tile in _tiles(board):
		if tile.worm_id != Tile.NO_WORM:
			return false
	return board.get_worms().is_empty()


func _add_random_worms(board: BoardModel, rng: RandomNumberGenerator, count: int) -> void:
	for i: int in count:
		board.add_worm(
				board.get_tile(rng.randi_range(0, board.get_width() - 1), rng.randi_range(0, board.get_height() - 1)),
				board.get_tile(rng.randi_range(0, board.get_width() - 1), rng.randi_range(0, board.get_height() - 1)))


func _create_view(board: BoardModel) -> BoardView:
	var view: BoardView = BoardView.new()
	view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(view)
	view.size = Vector2(800, 600)
	view.build(board)
	await process_frame
	return view


func _create_game(level: LevelConfig = null) -> Game:
	var game: Game = load("res://scenes/main.tscn").instantiate()
	game.cascade_diagnostics = false
	game.level = level
	root.add_child(game)
	await process_frame
	await process_frame
	game.resolve_pause = 0.0
	game.board_view.snap_duration = 0.0
	game.board_view.rollback_duration = 0.0
	game.board_view.set_resolve_durations(0.0)
	game.score_system.target_score = 1000000
	return game


func _resolver(spawn: Array) -> BoardResolver:
	var symbols: Array[String] = []
	symbols.assign(spawn)
	return BoardResolver.new(CascadeBoard.ScriptedGenerator.new(symbols))


func _center(view: BoardView, cell: Vector2i) -> Vector2:
	return (Vector2(cell) + Vector2(0.5, 0.5)) * view.get_cell_size()


func _step(seconds: float) -> void:
	for tween: Tween in get_processed_tweens():
		if tween.is_valid() and tween.is_running():
			tween.custom_step(seconds)


func _board(rows: Array) -> BoardModel:
	return BoardSerializer.from_data({"rows": rows})


func _colors() -> Array[Tile.AppleColor]:
	var colors: Array[Tile.AppleColor] = []
	colors.assign(Tile.AppleColor.values().slice(0, 7))
	return colors


func _worms(list: Array) -> Array[WormConnection]:
	var result: Array[WormConnection] = []
	result.assign(list)
	return result


func _tiles(board: BoardModel) -> Array[Tile]:
	var tiles: Array[Tile] = []
	for row: int in board.get_height():
		for col: int in board.get_width():
			if board.get_tile(col, row) != null:
				tiles.append(board.get_tile(col, row))
	return tiles


func _check(ok: bool, label: String) -> void:
	print("ok   " if ok else "FAIL ", label)
	if not ok:
		_failures += 1
