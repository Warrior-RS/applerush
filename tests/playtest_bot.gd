extends SceneTree
## Run: godot --headless --path . --script res://tests/playtest_bot.gd -- [runs]
##
## Not a test and not a balance proof: two simple players go through levels 1-10 so that
## clearly too short or too long levels show up before people play them. "greedy" takes the
## move that removes most apples right away (ties at random), "random" any possible move.
## Every run is recorded by PlaytestStats, the same as a person's on the phone.

const S: Dictionary = GameStateMachine.State
const MOVE_LIMIT: int = 150


func _initialize() -> void:
	_run()


func _run() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var runs: int = int(args[0]) if args.size() > 0 else 20
	var ids: Array[int] = []
	for entry: Dictionary in LevelCatalog.entries():
		ids.append(entry.level_id)
	for policy: String in ["greedy", "random"]:
		var stats: PlaytestStats = null
		var points: Dictionary = {}
		for id: int in ids:
			for run: int in runs:
				var game: Game = await _create_game(1000 * id + run, id)
				if stats == null:
					stats = game.playtest_stats
				else:
					game.playtest_stats.runs = stats.runs
					stats = game.playtest_stats
				var rng: RandomNumberGenerator = RandomNumberGenerator.new()
				rng.seed = 7919 * run + id
				var moves: int = 0
				while game.state == S.READY and moves < MOVE_LIMIT:
					var move: MoveSystem.Move = _choose(game, policy, rng)
					game.input_controller.line_released.emit(move.axis, move.line, float(move.offset))
					moves += 1
				if game.state == S.READY:
					stats.end_run("abandoned")
				var key: int = id
				points[key] = points.get(key, []) + [float(game.score_system.score) / maxi(moves, 1)]
				game.free()
		print("\n== %s player, %d runs per level" % [policy, runs])
		print(stats.summary_text(ids))
		var per_move: PackedStringArray = []
		for id: int in ids:
			var list: Array = points[id]
			list.sort()
			per_move.append("%d:%d" % [id, int(list[list.size() / 2])])
		print("median points per move: " + " ".join(per_move))
	quit()


func _choose(game: Game, policy: String, rng: RandomNumberGenerator) -> MoveSystem.Move:
	var moves: Array[MoveSystem.Move] = MoveSystem.find_possible_moves(game.board)
	if policy == "random":
		return moves[rng.randi_range(0, moves.size() - 1)]
	var best: Array[MoveSystem.Move] = []
	var best_size: int = -1
	for move: MoveSystem.Move in moves:
		var size: int = 0
		for group: MatchGroup in MoveSystem.find_matches_after_shift(game.board, move.axis, move.line, move.offset):
			size += group.size()
		if size > best_size:
			best = [move]
			best_size = size
		elif size == best_size:
			best.append(move)
	return best[rng.randi_range(0, best.size() - 1)]


func _create_game(seed_value: int, level_id: int) -> Game:
	var game: Game = load("res://scenes/main.tscn").instantiate()
	game.level = LevelConfig.load_from_file(LevelCatalog.path_of(level_id))
	game.cascade_diagnostics = false
	game.fixed_seed = seed_value
	game.save_path = ""
	game.playtest_stats_mode = "on"
	game.playtest_stats_path = ""
	game.start_screen = "game"
	root.add_child(game)
	await process_frame
	game.resolve_pause = 0.0
	game.board_view.snap_duration = 0.0
	game.board_view.rollback_duration = 0.0
	game.board_view.set_resolve_durations(0.0)
	return game
