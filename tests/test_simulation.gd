extends SceneTree
## Run: godot --headless --path . --script res://tests/test_simulation.gd
##
## Seeded games through the real game on every level, with independent checks of every
## resolve step. Not a balance study: the numbers only have to follow the rules.

const S: Dictionary = GameStateMachine.State
const LEVELS: Array[String] = [
	"res://levels/level_001.json",
	"res://levels/level_dev_supers.json",
	"res://levels/level_dev_freeze.json",
	"res://levels/level_dev_worm.json",
	"res://levels/level_dev_mixed.json",
]

var _failures: int = 0


func _initialize() -> void:
	_run()


func _run() -> void:
	await _test_seeded_games()
	await _test_same_seed_same_game()
	await _test_stress_with_limit()
	print("RESULT: ", "PASS" if _failures == 0 else "FAIL (%d)" % _failures)
	quit(0 if _failures == 0 else 1)


func _test_seeded_games() -> void:
	for path: String in LEVELS:
		for seed_value: int in [1, 2]:
			var trace: Dictionary = await _play(path, seed_value, 60)
			_check(trace.wrong.is_empty() and trace.steps > 60,
					"%s, seed %d: %d moves, %d steps, %d cascades, %d SUPER, score %d %s" % [path.get_file(), seed_value,
					trace.moves, trace.steps, trace.cascades, trace.supers, trace.score, trace.wrong.slice(0, 3)])


func _test_same_seed_same_game() -> void:
	for path: String in [LEVELS[1], LEVELS[4]]:
		var first: Dictionary = await _play(path, 5, 40)
		var second: Dictionary = await _play(path, 5, 40)
		var other: Dictionary = await _play(path, 6, 40)
		_check(first.log == second.log and first.log != other.log and first.log.size() == 40,
				"%s: the same seed plays the same game, move by move" % path.get_file())


## A low cascade limit, many moves: the limit is always explicit and Restart recovers.
func _test_stress_with_limit() -> void:
	var trace: Dictionary = await _play(LEVELS[1], 9, 300, 1)
	_check(trace.wrong.is_empty() and trace.limits > 5 and trace.moves == 300,
			"300 moves with a limit of 1 cascade: %d times CASCADE_LIMIT, each recovered by Restart" % trace.limits)


## Plays moves chosen by a seeded generator from the finder's list. Checks:
##   every step scores what an independent count of its removed tiles gives;
##   READY, LEVEL_COMPLETE and NO_MOVES only on a stable board;
##   CASCADE_LIMIT only with groups left, and only with a limit set.
func _play(path: String, seed_value: int, move_count: int, limit: int = -1) -> Dictionary:
	var game: Game = load("res://scenes/main.tscn").instantiate()
	game.cascade_diagnostics = false
	game.level = LevelConfig.load_from_file(path)
	root.add_child(game)
	await process_frame
	await process_frame
	game.resolve_pause = 0.0
	game.board_view.snap_duration = 0.0
	game.board_view.rollback_duration = 0.0
	game.board_view.set_resolve_durations(0.0)
	game._generator.set_seed(seed_value)
	game._resolver.super_system.set_seed(seed_value)
	if limit >= 0:
		game._resolver.max_cascade_steps = limit
	game.restart()
	game.score_system.target_score = 1 << 40
	var config: ScoreConfig = game.score_system._config
	var trace: Dictionary = {"wrong": [], "steps": 0, "cascades": 0, "supers": 0, "limits": 0, "moves": 0,
			"score": 0, "log": []}
	var snapshot: Array = [null, []]
	var score_before: Array = [0]
	var listener: Callable = func(state: int) -> void:
		match state:
			S.MATCH_REMOVAL:
				if snapshot[0] == null:
					snapshot[0] = game.board.copy()
					snapshot[1] = game.board.get_worms().map(func(w: WormConnection) -> int: return w.id)
			S.GRAVITY:
				var expected: int = _expected_points(config, snapshot[0], snapshot[1], game)
				var got: int = game.score_system.score - score_before[0]
				if expected != got:
					trace.wrong.append("step %d: %d instead of %d" % [trace.steps, got, expected])
				trace.steps += 1
				trace.cascades = maxi(trace.cascades, game._resolver.cascade_step)
				trace.supers += game._resolver.activated_supers.size()
				score_before[0] = game.score_system.score
				snapshot[0] = null
			S.READY, S.LEVEL_COMPLETE, S.NO_MOVES:
				if not MatchFinder.find_matches(game.board).is_empty():
					trace.wrong.append("%s on an unstable board" % S.find_key(state))
			S.CASCADE_LIMIT:
				trace.limits += 1
				if limit < 0 or MatchFinder.find_matches(game.board).is_empty():
					trace.wrong.append("CASCADE_LIMIT without a reason")
	game.state_changed.connect(listener)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	while trace.moves < move_count:
		if game.state != S.READY:
			game.restart()
			score_before[0] = 0
			continue
		var moves: Array[MoveSystem.Move] = MoveSystem.find_possible_moves(game.board)
		var move: MoveSystem.Move = moves[rng.randi_range(0, moves.size() - 1)]
		game.input_controller.line_released.emit(move.axis, move.line, float(move.offset))
		trace.moves += 1
		trace.log.append([game.score_system.score, S.find_key(game.state), game.board.to_debug_string()])
		if game.state == S.VALIDATING or game.state == S.SNAPPING:
			trace.wrong.append("hung in %s" % S.find_key(game.state))
	trace.score = game.score_system.score
	game.state_changed.disconnect(listener)
	game.free()
	return trace


## Counted from the board before the removal, without ScoreStep.
func _expected_points(config: ScoreConfig, before: BoardModel, worms_before: Array, game: Game) -> int:
	var resolver: BoardResolver = game._resolver
	var group_cells: Dictionary = {}
	var sum: int = 0
	for group: MatchGroup in resolver.matches:
		for cell: Vector2i in group.cells:
			group_cells[cell] = true
		if group.size() >= 5:
			sum += config.group_of_5_or_more_bonus
		elif group.size() == 4:
			sum += config.group_of_4_bonus
	var seen: Dictionary = {}
	for cell: Vector2i in resolver.removed_cells:
		var tile: Tile = before.get_tile(cell.x, cell.y)
		if tile == null or seen.has(tile.id):
			continue
		seen[tile.id] = true
		if tile.kind == Tile.TileKind.STONE:
			sum += config.debuff_removed
			continue
		sum += config.apple if group_cells.has(cell) else config.apple_removed_by_super
		if tile.frozen:
			sum += config.debuff_removed
	var worms_now: Array = game.board.get_worms().map(func(w: WormConnection) -> int: return w.id)
	for id: int in worms_before:
		if id not in worms_now:
			sum += config.debuff_removed
	return ceili(snappedf(sum * (1.0 + config.cascade_factor * resolver.cascade_step), 0.000001))


func _check(ok: bool, label: String) -> void:
	print("ok   " if ok else "FAIL ", label)
	if not ok:
		_failures += 1
