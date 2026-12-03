extends SceneTree
## Run: godot --headless --path . --script res://tests/test_runtime_integration.gd
##
## The mechanics of 0.2 through the real game: a gesture, MatchFinder, the resolver, the
## SUPER system, the state machine, back to READY. No effect is called directly. Also the
## Mechanics Playground, its levels and tools, and that the normal level is untouched.

const S: Dictionary = GameStateMachine.State
const ROW: MoveSystem.Axis = MoveSystem.Axis.HORIZONTAL
const COLUMN: MoveSystem.Axis = MoveSystem.Axis.VERTICAL
const C: Dictionary = Tile.AppleColor
const MECHANICS: String = "res://levels/level_dev_mechanics.json"

var _failures: int = 0
## One row per SUPER for the report: created, activated, effect, chain, normal level.
var _table: Dictionary = {}


func _initialize() -> void:
	_run()


func _run() -> void:
	await _test_every_super_natural()
	await _test_every_super_spawned()
	await _test_cyan_wildcard()
	await _test_chain()
	await _test_freeze_level()
	await _test_stone_level()
	await _test_worm_level()
	await _test_worm_freeze_level()
	await _test_spawned_debuffs()
	await _test_endless()
	await _test_normal_level_untouched()
	await _test_panel()
	_print_table()
	print("RESULT: ", "PASS" if _failures == 0 else "FAIL (%d)" % _failures)
	quit(0 if _failures == 0 else 1)


# ------------------------------------------------------------ SUPER apples

## For every color: a natural match of four makes the SUPER where the gesture went; a
## second natural match activates it; the effect does what it should; the game is READY.
func _test_every_super_natural() -> void:
	var game: Game = await _create_game(MECHANICS)
	for color: int in C.values():
		var row: Dictionary = {"created": false, "activated": false, "effect": false, "how": ""}
		var touch: bool = color % 2 == 1
		# A cascade may take the new SUPER away before it is used: then once more.
		for attempt: int in 3:
			await _stabilize(game)
			# PURPLE turns apples into SUPER apples of any color: a SUPER of this color may be
			# there already, and then the tool would prepare its activation instead.
			if _has_super(game.board, color):
				game.restart()
			var made: MechanicsTools.Outcome = game.dev_setup_match(color)
			var created: Array = []
			var listener: Callable = func(tile: Tile, cell: Vector2i) -> void: created.append([tile.color, cell, tile.id])
			game._resolver.super_system.super_created.connect(listener)
			var target: Vector2i = _moved_cell(made)
			var ids: Array = [-1]
			var first: Dictionary = await _activate(game, made, func(tile: Tile, _cell: Vector2i) -> bool: return tile.id == ids[0],
					touch, func() -> void:
						for entry: Array in created:
							if entry[0] == color and entry[1] == target:
								ids[0] = entry[2])
			game._resolver.super_system.super_created.disconnect(listener)
			for entry: Array in created:
				if entry[0] == color and entry[1] == target:
					ids[0] = entry[2]
			row.created = made.ok and not made.activates and ids[0] != -1
			if not row.created:
				continue
			if first.activated:
				# Used in a cascade of the same move: natural too.
				row.activated = true
				row.effect = _effect_ok(color, first)
				row.how = "in the cascade of its own move"
				break
			if game.state != S.READY or _find_tile(game.board, ids[0]) == Vector2i(-1, -1):
				continue
			_prepare_targets(game, color)
			var use: MechanicsTools.Outcome = game.dev_setup_match(color)
			# The DEV tool may find no room around the SUPER (ice, worms, stones next to it): that
			# is the tool, not the game, so the next attempt starts with a new board.
			if not use.ok:
				continue
			var report: Dictionary = await _activate(game, use, _at_setup(color, use), touch)
			row.activated = use.ok and use.activates and report.activated
			row.effect = row.activated and _effect_ok(color, report)
			row.how = "by a later match"
			break
		_table[Tile.AppleColor.find_key(color)] = row
		_check(row.created and row.activated and row.effect and game.state != S.LEVEL_COMPLETE,
				"%s: a natural match of four makes it, it is activated %s, the effect works (%s)"
				% [Tile.AppleColor.find_key(color), row.how, "touch" if touch else "mouse"])
	game.free()


## The SUPER at the first cell of a setup: tools build the board anew, so it is known by its
## color and cell, not by its ID.
func _at_setup(color: int, use: MechanicsTools.Outcome) -> Callable:
	return func(tile: Tile, cell: Vector2i) -> bool:
		return use.ok and tile.color == color and cell == use.cells[0]


## The quick way: a spawned SUPER of every color, activated by a natural match.
func _test_every_super_spawned() -> void:
	var game: Game = await _create_game(MECHANICS)
	var ok: Array = []
	for color: int in C.values():
		await _stabilize(game)
		var spawned: MechanicsTools.Outcome = game.dev_spawn_super(color)
		var tile: Tile = game.board.get_tile(spawned.cells[0].x, spawned.cells[0].y) if spawned.ok else null
		if tile == null or tile.kind != Tile.TileKind.SUPER or tile.color != color:
			continue
		_prepare_targets(game, color)
		var use: MechanicsTools.Outcome = game.dev_setup_match(color)
		var report: Dictionary = await _activate(game, use, _at_setup(color, use), false)
		if report.activated and _effect_ok(color, report):
			ok.append(Tile.AppleColor.find_key(color))
	_check(ok.size() == 9, "every SUPER spawned by DEV, then activated by a natural match: %s" % [ok])
	game.free()


## CYAN does nothing when it works: its power is to stand in for any color in a group.
func _test_cyan_wildcard() -> void:
	var game: Game = await _create_game(MECHANICS)
	game.show_board(_board(["G R C* E B", "C B L G R", "L G B E C", "B E G R L"]))
	var activated: Array = []
	game._resolver.super_system.super_activated.connect(func(tile: Tile, _cell: Vector2i) -> void: activated.append(tile.color))
	# Column 4 down by one (it goes around): R into (4, 1), next to C*: R C* R.
	_gesture(game, false, Vector2i(3, 3), Vector2(0, 1))
	var cyan_ok: bool = activated == [C.CYAN] and game.score_system.score > 0
	_table["CYAN"]["effect"] = _table["CYAN"]["effect"] and cyan_ok
	_check(cyan_ok, "CYAN SUPER joins a RED group as a wildcard and goes with it")
	game.free()


## A SUPER of every color hit by another SUPER's effect works in turn, through the real
## game. The trigger is a LIME SUPER that clears its column; for LIME itself the board is
## turned over and a BROWN SUPER clears its row.
func _test_chain() -> void:
	var game: Game = await _create_game(MECHANICS)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 213
	var colors: Array = []
	var phases: Array = []
	game._resolver.super_system.super_activated.connect(func(tile: Tile, _cell: Vector2i) -> void: colors.append(tile.color))
	game.state_changed.connect(func(state: int) -> void: phases.append(state))
	var done: Array = []
	for target: int in C.values():
		var turned: bool = target == C.LIME
		var trigger: int = C.BROWN if turned else C.LIME
		var rows: Array = _chain_board(trigger, target, rng)
		if turned:
			rows = _transposed(rows)
		game.show_board(_board(rows))
		colors.clear()
		phases.clear()
		# Column 3 up by one, or row 3 left by one on the turned board.
		_gesture(game, target % 2 == 0, Vector2i(2, 2), Vector2(-1, 0) if turned else Vector2(0, -1))
		var ok: bool = colors.size() >= 2 and colors[0] == trigger and colors[1] == target and S.SUPER_RESOLUTION in phases
		ok = ok and game.state in [S.READY, S.NO_MOVES]
		_table[Tile.AppleColor.find_key(target)]["chain"] = ok
		if ok:
			done.append(Tile.AppleColor.find_key(target))
	_check(done.size() == 9, "every SUPER is set off by another SUPER's effect (chain), then the board rests: %s" % [done])
	game.free()


## 5x5. Fixed: the trigger pair at (0, 1) and (1, 1), the trigger's missing apple at
## (2, 2), the target SUPER at (1, 3) in the trigger's column. The rest is random until
## the board has no group and moving column 2 up makes only the trigger's group.
func _chain_board(trigger: int, target: int, rng: RandomNumberGenerator) -> Array:
	var symbol: Dictionary = Tile.COLOR_SYMBOLS
	var others: Array = []
	for color: int in C.values():
		if color != trigger and color != C.CYAN:
			others.append(symbol[color])
	for attempt: int in 500:
		var grid: Array = []
		for row: int in 5:
			var line: Array = []
			for col: int in 5:
				line.append(others[rng.randi_range(0, others.size() - 1)])
			grid.append(line)
		grid[1][0] = symbol[trigger]
		grid[1][1] = symbol[trigger] + "*"
		grid[2][2] = symbol[trigger]
		grid[3][1] = symbol[target] + "*"
		var rows: Array = grid.map(func(line: Array) -> String: return " ".join(PackedStringArray(line)))
		var board: BoardModel = BoardSerializer.from_data({"rows": rows})
		if not MatchFinder.find_matches(board).is_empty():
			continue
		var moved: BoardModel = board.copy()
		MoveSystem.shift_line(moved, COLUMN, 2, -1)
		var groups: Array[MatchGroup] = MatchFinder.find_matches(moved)
		if groups.size() == 1 and groups[0].color == trigger and groups[0].cells.size() == 3 				and Vector2i(1, 3) not in groups[0].cells:
			return rows
	return []


func _transposed(rows: Array) -> Array:
	var grid: Array = rows.map(func(text: String) -> PackedStringArray: return text.split(" "))
	var result: Array = []
	for col: int in grid[0].size():
		var line: PackedStringArray = []
		for row: int in grid.size():
			line.append(grid[row][col])
		result.append(" ".join(line))
	return result


# ------------------------------------------------------------ debuffs

func _test_freeze_level() -> void:
	var game: Game = await _create_game("res://levels/level_test_freeze.json")
	var text: String = game.board.to_debug_string()
	var rejected: Array = [0]
	game.input_controller.line_rejected.connect(func(_a: int, _l: int) -> void: rejected[0] += 1)
	_gesture(game, true, Vector2i(0, 2), Vector2(1, 0))
	_gesture(game, false, Vector2i(3, 0), Vector2(0, 1))
	var held: bool = game.board.to_debug_string() == text and rejected[0] == 2
	_check(held and MoveRules.evaluate(game.board, ROW, 2).verdict == MoveRules.Verdict.FROZEN,
			"TEST FREEZE: the row and the column of the ice do not move, and say so")
	_gesture(game, false, Vector2i(5, 1), Vector2(0, 1))
	_check(game.score_system.score >= 3 * 10 + 2 * 50 and not game.board.to_debug_string().contains("~"),
			"TEST FREEZE: the free column next to it brings BLUE in; the ice goes with the group (+50 each)")
	game.free()


func _test_stone_level() -> void:
	var game: Game = await _create_game("res://levels/level_test_stone.json")
	var board: BoardModel = game.board
	var with_red: BoardModel = board.copy()
	with_red.set_tile(3, 2, Tile.new(C.RED))
	_check(MatchFinder.find_matches(board).is_empty() and MatchFinder.find_matches(with_red).size() == 1,
			"TEST STONE: R R # R R is no group; an R instead of the stone would be five")
	_check(board.get_tile(1, 4).kind == Tile.TileKind.STONE and board.get_tile(3, 4).kind == Tile.TileKind.STONE,
			"TEST STONE: three stones side by side are no group either")
	var moves: Array[MoveSystem.Move] = MoveSystem.find_possible_moves(board, 1)
	game.input_controller.line_released.emit(moves[0].axis, moves[0].line, float(moves[0].offset))
	_check(game.score_system.score > 0 and game.state in [S.READY, S.NO_MOVES], "TEST STONE: the level plays")
	game.free()


func _test_worm_level() -> void:
	var game: Game = await _create_game("res://levels/level_test_worm.json")
	var worm: WormConnection = game.board.get_worms()[0]
	var seen: Array = []
	for start: Vector2i in [Vector2i(2, 1), Vector2i(5, 4), Vector2i(0, 1)]:
		_press(game, true, start)
		_move(game, true, start, Vector2(0.6, 0))
		seen.append(game.board_view._moved_lines.duplicate())
		game.input_controller.cancel()
	_check(seen == [[1, 4], [1, 4], [1, 4]] and worm.source.color != C.BLUE and worm.target.color != C.BLUE,
			"TEST WORM: rows 1 and 4 move together from either end or any cell; no end is BLUE")
	_press(game, false, Vector2i(5, 4))
	for part: int in range(1, 11):
		_move(game, false, Vector2i(5, 4), Vector2(0.9 * part, 0))
	var offset: float = game.board_view._moved_offset
	game.input_controller.cancel()
	_check(offset == 2.0, "TEST WORM: a long drag stops where the end at column 6 meets the edge")
	var tiles: Array[Tile] = _tiles(game.board)
	game.board_view.rollback_duration = 0.0
	var invalid: MoveSystem.Move = _invalid_move(game.board, COLUMN, 2)
	_gesture(game, false, Vector2i(2, 0), Vector2(0, invalid.offset))
	_check(_tiles(game.board) == tiles and game.state == S.READY, "TEST WORM: an invalid move of columns 3 and 6 rolls both back")
	game.free()


func _test_worm_freeze_level() -> void:
	var game: Game = await _create_game("res://levels/level_test_worm_freeze.json")
	var text: String = game.board.to_debug_string()
	for start: Vector2i in [Vector2i(3, 1), Vector2i(2, 1), Vector2i(5, 4), Vector2i(7, 4)]:
		_gesture(game, start.x % 2 == 0, start, Vector2(1, 0))
	_check(game.board.to_debug_string() == text and game.board_view.get_flashed_cells().has(Vector2i(0, 4)),
			"TEST WORM + FREEZE: neither joined row moves, from either row; the ice flashes")
	_check(MoveRules.evaluate(game.board, COLUMN, 2).can_move() and MoveRules.evaluate(game.board, COLUMN, 5).lines == _ints([2, 5]),
			"TEST WORM + FREEZE: the joined columns, without ice, still move together")
	game.free()


func _test_spawned_debuffs() -> void:
	var game: Game = await _create_game(MECHANICS)
	var blue_ends: int = 0
	var made: Dictionary = {"ice": 0, "stone": 0, "worm": 0}
	for i: int in 6:
		await _stabilize(game)
		if game.run_dev_tool(MechanicsTools.spawn_frozen).ok:
			made.ice += 1
		if game.run_dev_tool(MechanicsTools.spawn_stone).ok:
			made.stone += 1
		if game.run_dev_tool(MechanicsTools.spawn_worm).ok:
			made.worm += 1
		for worm: WormConnection in game.board.get_worms():
			if worm.source.color == C.BLUE or worm.target.color == C.BLUE:
				blue_ends += 1
		var moves: Array[MoveSystem.Move] = MoveSystem.find_possible_moves(game.board)
		if not moves.is_empty():
			game.input_controller.line_released.emit(moves[0].axis, moves[0].line, float(moves[0].offset))
	await _stabilize(game)
	var cleared: MechanicsTools.Outcome = game.dev_clear_debuffs()
	var left: String = game.board.to_debug_string()
	_check(made.ice >= 5 and made.stone >= 5 and made.worm >= 5 and blue_ends == 0,
			"DEV: ice, stones and worms can be added between moves; no worm on BLUE %s" % [made])
	_check(cleared.ok and not left.contains("~") and not left.contains("#") and game.board.get_worms().is_empty()
			and MatchFinder.find_matches(game.board).is_empty(), "DEV: Clear all takes every debuff away and leaves no group")
	var busy: MechanicsTools.Outcome = MechanicsTools.Outcome.new()
	_press(game, false, Vector2i(0, 0))
	_move(game, false, Vector2i(0, 0), Vector2(0.6, 0))
	busy = game.dev_spawn_super(C.RED)
	game.input_controller.cancel()
	_check(not busy.ok, "DEV tools wait for READY: nothing changes during a drag")
	game.free()


# ------------------------------------------------------------ levels

func _test_endless() -> void:
	var game: Game = await _create_game(MECHANICS)
	game.score_system.target_score = 1
	var states: Array = []
	game.state_changed.connect(func(state: int) -> void: states.append(state))
	for i: int in 10:
		await _stabilize(game)
		var moves: Array[MoveSystem.Move] = MoveSystem.find_possible_moves(game.board, 1)
		game.input_controller.line_released.emit(moves[0].axis, moves[0].line, float(moves[0].offset))
	_check(game.score_system.score > 1 and S.LEVEL_COMPLETE not in states and game.hud._score_label.text.ends_with("(no target)"),
			"Mechanics Test never ends by score, whatever the score")
	game.free()


func _test_normal_level_untouched() -> void:
	var game: Game = await _create_game("")
	var normal: bool = game.level.name == "Level 1: First moves" and not game.level.endless and game.level.target_score == 1800
	normal = normal and game._resolver.super_system.enabled_colors == ([] as Array[Tile.AppleColor])
	normal = normal and game.level.colors.size() == 6 and game.level.test_board.is_empty()
	_check(normal and game.hud._score_label.text == "Score: 0 / 1800", "a normal start is Level 1: 8x6, 6 colors, no SUPER (0.3.6), 1800 to win (0.3.8)")
	game.dev_panel.press("Mechanics")
	var mechanics: bool = game.level.endless and game._resolver.super_system.enabled_colors.size() == 9
	game.dev_panel.press("Normal")
	_check(mechanics and not game.level.endless and game._resolver.super_system.enabled_colors == ([] as Array[Tile.AppleColor])
			and game.score_system.target_score == 1800, "Mechanics and back: level 1 is the same again")
	game.score_system.target_score = 30
	await _stabilize(game)
	var completed: Array = [false]
	game.state_changed.connect(func(state: int) -> void: completed[0] = completed[0] or state == S.LEVEL_COMPLETE)
	for i: int in 20:
		if game.state != S.READY:
			break
		var moves: Array[MoveSystem.Move] = MoveSystem.find_possible_moves(game.board, 1)
		game.input_controller.line_released.emit(moves[0].axis, moves[0].line, float(moves[0].offset))
	_check(completed[0], "and level 1 still ends by score")
	# 0.3.1: level_001.json is schema_version 2 now; its values must be those of the 0.1 file.
	var old: LevelConfig = LevelConfig.parse(JSON.stringify({"id": 1, "mode": "prototype", "width": 8, "height": 6,
			"colors": ["RED", "CYAN", "LIME", "GREEN", "BROWN", "BEIGE"], "supers_enabled": ["LIME"], "target_score": 1000}), "0.1")
	var now: LevelConfig = LevelConfig.load_from_file("res://levels/level_001.json")
	_check(now.schema_version == 2 and old.schema_version == 1 and now.id == old.id and now.width == old.width
			and now.height == old.height and now.colors == old.colors and now.supers_enabled.is_empty()
			and now.target_score == 1800 and now.mode == old.mode and now.random_seed == 0
			and now.start_frozen == 0 and now.start_stones == 0 and now.start_worms == 0 and not now.endless,
			"level_001.json gives the level of 0.1, without its SUPER since 0.3.6")
	game.free()


func _test_panel() -> void:
	var game: Game = await _create_game("")
	var panel: DevPanel = game.dev_panel
	_check(panel != null and panel.info_label.text.contains(BuildInfo.VERSION) and panel.info_label.text.contains("seed: %d (session %d)" % [game.attempt_seed, game.session_seed]),
			"DEV: the build %s and the seed are shown" % BuildInfo.VERSION)
	var preset: ConfigFile = ConfigFile.new()
	preset.load("res://export_presets.cfg")
	_check(preset.get_value("preset.0.options", "version/name") == BuildInfo.VERSION,
			"the APK carries the same version name")
	panel.toggle()
	var open: bool = panel.tools.visible and not game.restart_button.visible
	panel.toggle()
	_check(open and not panel.tools.visible and game.restart_button.visible, "DEV opens and closes; Restart comes back")
	var loaded: Array = []
	for entry: Array in DevPanel.LEVELS:
		panel.press(entry[0])
		await process_frame
		if game.state == S.READY and game.level.name != "" and MatchFinder.find_matches(game.board).is_empty():
			loaded.append(entry[0])
	_check(loaded.size() == DevPanel.LEVELS.size(), "every level of the panel loads from the app: %s" % [loaded])
	game.state_changed.connect(func(_state: int) -> void: pass)
	_check(game.hud._state_label.text == "READY", "the state is on the screen")
	var text: String = panel.info_label.text
	var free_one: Game = await _create_game("", 0)
	var other: Game = await _create_game("", 0)
	_check(other.session_seed != free_one.session_seed or OS.get_environment("APPLERUSH_SEED") != "",
			"every session has its own seed")
	var fixed: Game = load("res://scenes/main.tscn").instantiate()
	fixed.fixed_seed = 4242
	root.add_child(fixed)
	await process_frame
	var again: Game = load("res://scenes/main.tscn").instantiate()
	again.fixed_seed = 4242
	root.add_child(again)
	await process_frame
	_check(fixed.session_seed == 4242 and fixed.board.to_debug_string() == again.board.to_debug_string() and text != "",
			"a fixed seed gives the same board again")
	for node: Game in [game, free_one, other, fixed, again]:
		node.free()


# ------------------------------------------------------------ helpers

## Stones for BEIGE, a worm for GREEN, so that their effects have something to take.
func _prepare_targets(game: Game, color: int) -> void:
	if color == C.BEIGE:
		game.run_dev_tool(MechanicsTools.spawn_stone)
		game.run_dev_tool(MechanicsTools.spawn_stone)
	elif color == C.GREEN:
		game.run_dev_tool(MechanicsTools.spawn_worm)
	elif color == C.BLUE:
		game.run_dev_tool(MechanicsTools.spawn_frozen)


## Plays the prepared move and reports what the first SUPER that is_it() accepts did.
## during() runs on every SUPER signal, before is_it() is asked.
func _activate(game: Game, use: MechanicsTools.Outcome, is_it: Callable, touch: bool,
		during: Callable = Callable()) -> Dictionary:
	var report: Dictionary = {"activated": false, "hits": [], "group": [], "before": null, "worms_before": 0, "converted": [],
			"cell": Vector2i(-1, -1), "after": null}
	if not use.ok:
		return report
	report.worms_before = game.board.get_worms().size()
	var on_effect: Callable = func(tile: Tile, cell: Vector2i, hits: Array[Vector2i]) -> void:
		if during.is_valid():
			during.call()
		if is_it.call(tile, cell) and not report.activated:
			report.activated = true
			report.cell = cell
			report.hits = hits.duplicate()
			report.before = game.board.copy()
			for group: MatchGroup in game._resolver.matches:
				report.group.append_array(group.cells)
	var on_state: Callable = func(state: int) -> void:
		if state == S.GRAVITY and report.activated and report.after == null:
			report.converted = game._resolver.converted_supers.duplicate()
			report.after = game.board.copy()
	game._resolver.super_system.super_effect_resolved.connect(on_effect)
	game.state_changed.connect(on_state)
	_play(game, use, touch)
	game._resolver.super_system.super_effect_resolved.disconnect(on_effect)
	game.state_changed.disconnect(on_state)
	report.worms_after = game.board.get_worms().size()
	report.ready = game.state in [S.READY, S.NO_MOVES]
	return report


## What every effect must have done, judged from the board the effect saw.
func _effect_ok(color: int, report: Dictionary) -> bool:
	if not report.ready:
		return false
	var board: BoardModel = report.before
	var cell: Vector2i = report.cell
	var hits: Array = report.hits
	match color:
		C.RED:
			var square: Array = []
			for row: int in range(cell.y - 1, cell.y + 2):
				for col: int in range(cell.x - 1, cell.x + 2):
					if board.is_inside(col, row):
						square.append(Vector2i(col, row))
			# The effect reports only cells nothing has hit yet: the group's own are not repeated.
			return not hits.is_empty() and hits.all(func(c: Vector2i) -> bool: return c in square) 					and square.all(func(c: Vector2i) -> bool: return c in hits or c in report.group)
		# The effect reports only cells nothing has hit yet: the group's own cells in the same
		# line are not repeated. Every cell of the line is hit, in the group, or a stone.
		C.LIME:
			return not hits.is_empty() and hits.all(func(c: Vector2i) -> bool: return c.x == cell.x) 					and _line_covered(board, report, range(board.get_height()).map(func(r: int) -> Vector2i: return Vector2i(cell.x, r)))
		C.BROWN:
			return not hits.is_empty() and hits.all(func(c: Vector2i) -> bool: return c.y == cell.y) 					and _line_covered(board, report, range(board.get_width()).map(func(c: int) -> Vector2i: return Vector2i(c, cell.y)))
		C.BLUE:
			var blues: Array = []
			for row: int in board.get_height():
				for col: int in board.get_width():
					var tile: Tile = board.get_tile(col, row)
					if tile != null and tile.color == C.BLUE and Vector2i(col, row) != cell and tile.kind != Tile.TileKind.STONE:
						blues.append(Vector2i(col, row))
			return not blues.is_empty() and blues.all(func(c: Vector2i) -> bool: return c in hits)
		C.BEIGE:
			return not hits.is_empty() and hits.all(func(c: Vector2i) -> bool: return board.get_tile(c.x, c.y).kind == Tile.TileKind.STONE)
		C.GREEN:
			return report.worms_before > 0 and report.worms_after == 0
		C.CYAN:
			return hits.is_empty()
		C.PURPLE:
			return not report.converted.is_empty()
		C.GOLD:
			return not hits.is_empty()
	return false


func _line_covered(board: BoardModel, report: Dictionary, line: Array) -> bool:
	return line.all(func(c: Vector2i) -> bool:
		return c in report.hits or c in report.group or board.get_tile(c.x, c.y).kind == Tile.TileKind.STONE)


func _play(game: Game, outcome: MechanicsTools.Outcome, touch: bool) -> void:
	if not outcome.ok:
		return
	var cells: Vector2 = Vector2(outcome.offset, 0) if outcome.axis == ROW else Vector2(0, outcome.offset)
	_gesture(game, touch, outcome.start_cell, cells)


func _moved_cell(outcome: MechanicsTools.Outcome) -> Vector2i:
	return outcome.start_cell + (Vector2i(outcome.offset, 0) if outcome.axis == ROW else Vector2i(0, outcome.offset))


func _stabilize(game: Game) -> void:
	if game.state != S.READY:
		game.restart()
	await process_frame


func _invalid_move(board: BoardModel, axis: MoveSystem.Axis, line: int) -> MoveSystem.Move:
	var options: MoveRules.Options = MoveRules.evaluate(board, axis, line)
	for offset: int in range(options.back, options.forward + 1):
		if offset != 0 and MoveSystem.find_matches_after_shift(board, axis, line, offset).is_empty():
			return MoveSystem.Move.new(axis, line, offset)
	return MoveSystem.Move.new(axis, line, 0)


func _has_super(board: BoardModel, color: int) -> bool:
	for row: int in board.get_height():
		for col: int in board.get_width():
			var tile: Tile = board.get_tile(col, row)
			if tile != null and tile.kind == Tile.TileKind.SUPER and tile.color == color:
				return true
	return false


func _find_tile(board: BoardModel, id: int) -> Vector2i:
	for row: int in board.get_height():
		for col: int in board.get_width():
			var tile: Tile = board.get_tile(col, row)
			if tile != null and tile.id == id:
				return Vector2i(col, row)
	return Vector2i(-1, -1)


func _same_cells(a: Array, b: Array) -> bool:
	var x: Array = a.duplicate()
	var y: Array = b.duplicate()
	x.sort()
	y.sort()
	return x == y


func _board(rows: Array) -> BoardModel:
	var board: BoardModel = BoardSerializer.from_data({"rows": rows})
	assert(board != null)
	return board


func _tiles(board: BoardModel) -> Array[Tile]:
	var tiles: Array[Tile] = []
	for row: int in board.get_height():
		for col: int in board.get_width():
			tiles.append(board.get_tile(col, row))
	return tiles


func _ints(list: Array) -> Array[int]:
	var result: Array[int] = []
	result.assign(list)
	return result


## The same session every time unless seed_value is 0: a random seed would make every run
## a different test.
func _create_game(path: String, seed_value: int = 2013) -> Game:
	var game: Game = load("res://scenes/main.tscn").instantiate()
	game.cascade_diagnostics = false
	game.fixed_seed = seed_value
	if not path.is_empty():
		game.level = LevelConfig.load_from_file(path)
	root.add_child(game)
	await process_frame
	await process_frame
	game.resolve_pause = 0.0
	game.board_view.snap_duration = 0.0
	game.board_view.rollback_duration = 0.0
	game.board_view.set_resolve_durations(0.0)
	return game


func _print_table() -> void:
	print("     SUPER   | created | activates | effect | chain | normal level | activated")
	for color: String in _table:
		var row: Dictionary = _table[color]
		print("     %-7s | %-7s | %-9s | %-6s | %-5s | %-12s | %s" % [color, row.created, row.activated, row.effect,
				row.get("chain", "-"), "yes" if color == "LIME" else "no", row.how])


func _gesture(game: Game, touch: bool, cell: Vector2i, cells: Vector2) -> void:
	_press(game, touch, cell)
	_move(game, touch, cell, cells * 0.5)
	_move(game, touch, cell, cells)
	_release(game, touch, cell, cells)


func _press(game: Game, touch: bool, cell: Vector2i) -> void:
	_button(touch, game.board_view.cell_to_screen(cell), true)


func _release(game: Game, touch: bool, cell: Vector2i, cells: Vector2) -> void:
	_button(touch, game.board_view.cell_to_screen(cell) + cells * game.board_view.get_cell_size(), false)


func _button(touch: bool, position: Vector2, pressed: bool) -> void:
	if touch:
		var event: InputEventScreenTouch = InputEventScreenTouch.new()
		event.position = position
		event.pressed = pressed
		root.push_input(event, true)
	else:
		var event: InputEventMouseButton = InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = position
		event.pressed = pressed
		root.push_input(event, true)


func _move(game: Game, touch: bool, cell: Vector2i, cells: Vector2) -> void:
	var position: Vector2 = game.board_view.cell_to_screen(cell) + cells * game.board_view.get_cell_size()
	if touch:
		var event: InputEventScreenDrag = InputEventScreenDrag.new()
		event.position = position
		root.push_input(event, true)
	else:
		var event: InputEventMouseMotion = InputEventMouseMotion.new()
		event.button_mask = MOUSE_BUTTON_MASK_LEFT
		event.position = position
		root.push_input(event, true)


func _check(ok: bool, label: String) -> void:
	print("ok   " if ok else "FAIL ", label)
	if not ok:
		_failures += 1
