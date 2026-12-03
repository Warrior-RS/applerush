class_name PlaytestStats
extends RefCounted
## Local playtest statistics of debug builds: one record per run (an attempt at a level), in
## a file of its own, never in the player's save and never sent anywhere. No names, no
## device data: only what happened on the board.
##
## A run starts with every new board of a level and ends with:
##   "complete"   LEVEL_COMPLETE
##   "no_moves"   NO_MOVES
##   "limit"      CASCADE_LIMIT
##   "restart"    a new attempt at the same level before the end
##   "abandoned"  the list of levels, another level, or the end of the session
##
##     {"version": 1, "runs": [{"level_id": 3, "outcome": "complete", "moves": 9,
##       "rollbacks": 2, "score": 1650, "target": 1600, "cascades": 4, "max_cascade": 2,
##       "supers_created": 1, "supers_activated": 1, "seconds": 74.2}, ...]}

const DATA_VERSION: int = 1
const PLAYER_PATH: String = "user://playtest_stats.json"
const SUMMARY_PATH: String = "user://playtest_summary.txt"
const OUTCOMES: Array[String] = ["complete", "no_moves", "limit", "restart", "abandoned"]

## "" keeps the runs in memory only.
var path: String = ""
var runs: Array[Dictionary] = []

var _game: Game
var _run: Dictionary = {}
var _started_msec: int = 0


## The default file, or "" in a test run.
static func default_path() -> String:
	return "" if SaveManager.is_test_run() else PLAYER_PATH


func _init(game: Game, stats_path: String = default_path()) -> void:
	_game = game
	path = stats_path
	_load()
	_game.attempt_started.connect(_on_attempt_started)
	_game.state_changed.connect(_on_state_changed)
	_game.tree_exiting.connect(func() -> void: end_run("abandoned"))


## The run going on, or {}.
func current_run() -> Dictionary:
	return _run


func _on_attempt_started() -> void:
	if not _run.is_empty():
		end_run("restart" if _game.level != null and _run.level_id == _game.level.id else "abandoned")
	if _game.level == null:
		return
	var system: SuperSystem = _game._resolver.super_system
	if not system.super_created.is_connected(_on_super_created):
		system.super_created.connect(_on_super_created)
		system.super_activated.connect(_on_super_activated)
	_run = {"level_id": _game.level.id, "outcome": "", "moves": 0, "rollbacks": 0, "score": 0,
			"target": _game.level.target_score, "cascades": 0, "max_cascade": 0,
			"supers_created": 0, "supers_activated": 0, "seconds": 0.0}
	_started_msec = Time.get_ticks_msec()


func _on_state_changed(state: int) -> void:
	if _run.is_empty():
		return
	match state:
		GameStateMachine.State.VALIDATING:
			_run["pending_move"] = true
			_run["step_counted"] = 0
		GameStateMachine.State.MATCH_REMOVAL:
			var step: int = _game._resolver.cascade_step
			if _run.get("pending_move", false):
				_run.moves += 1
				_run["pending_move"] = false
			elif step > _run.get("step_counted", 0):
				# Each new cascade step once; MATCH_REMOVAL comes again after a SUPER chain.
				_run.cascades += 1
				_run["step_counted"] = step
				_run.max_cascade = maxi(_run.max_cascade, step)
		GameStateMachine.State.ROLLBACK:
			_run.rollbacks += 1
			_run["pending_move"] = false
		GameStateMachine.State.LEVEL_COMPLETE:
			end_run("complete")
		GameStateMachine.State.NO_MOVES:
			end_run("no_moves")
		GameStateMachine.State.CASCADE_LIMIT:
			end_run("limit")
		GameStateMachine.State.LEVEL_SELECT:
			end_run("abandoned")


func _on_super_created(_tile: Tile, _cell: Vector2i) -> void:
	if not _run.is_empty():
		_run.supers_created += 1


func _on_super_activated(_tile: Tile, _cell: Vector2i) -> void:
	if not _run.is_empty():
		_run.supers_activated += 1


## Closes the run going on with the outcome and saves. Nothing if no run is going on.
func end_run(outcome: String) -> void:
	if _run.is_empty():
		return
	_run.outcome = outcome
	_run.score = _game.score_system.score if _game.score_system != null else 0
	_run.seconds = snappedf((Time.get_ticks_msec() - _started_msec) / 1000.0, 0.1)
	_run.erase("pending_move")
	_run.erase("step_counted")
	runs.append(_run)
	_run = {}
	save()


func clear() -> void:
	runs.clear()
	_run = {}
	save()


func save() -> void:
	if path.is_empty():
		return
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify({"version": DATA_VERSION, "runs": runs}, "  "))
		file.close()


## Per level: runs, wins, and the medians and averages a balance needs.
func summary(level_ids: Array[int]) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for id: int in level_ids:
		var mine: Array[Dictionary] = []
		for run: Dictionary in runs:
			if run.level_id == id:
				mine.append(run)
		var wins: Array = mine.filter(func(r: Dictionary) -> bool: return r.outcome == "complete")
		var row: Dictionary = {"level_id": id, "runs": mine.size(), "complete": wins.size()}
		for outcome: String in ["no_moves", "limit", "restart", "abandoned"]:
			row[outcome] = mine.filter(func(r: Dictionary) -> bool: return r.outcome == outcome).size()
		row["median_moves_to_win"] = _median(wins.map(func(r: Dictionary) -> float: return r.moves))
		row["median_seconds_to_win"] = _median(wins.map(func(r: Dictionary) -> float: return r.seconds))
		row["average_score"] = _average(mine.map(func(r: Dictionary) -> float: return r.score))
		row["average_cascades"] = _average(mine.map(func(r: Dictionary) -> float: return r.cascades))
		row["supers_created"] = mine.reduce(func(sum: int, r: Dictionary) -> int: return sum + r.supers_created, 0)
		row["supers_activated"] = mine.reduce(func(sum: int, r: Dictionary) -> int: return sum + r.supers_activated, 0)
		row["target"] = mine[-1].target if not mine.is_empty() else 0
		result.append(row)
	return result


## The summary as text, for the DEV panel, the clipboard and the file.
func summary_text(level_ids: Array[int]) -> String:
	var lines: PackedStringArray = ["AppleRush playtest summary (%s), %d runs" % [BuildInfo.VERSION, runs.size()],
			"lvl target runs win nomv rst aband  moves(med) sec(med) score(avg) casc super c/a"]
	for row: Dictionary in summary(level_ids):
		lines.append("%3d %6d %4d %3d %4d %3d %5d %10s %8s %10d %5.1f %3d/%d" % [row.level_id, row.target, row.runs,
				row.complete, row.no_moves, row.restart, row.abandoned, _text(row.median_moves_to_win),
				_text(row.median_seconds_to_win), int(row.average_score), row.average_cascades,
				row.supers_created, row.supers_activated])
	return "\n".join(lines)


## Writes the summary next to the runs; returns its path, or "" without a file.
func export_summary(level_ids: Array[int]) -> String:
	if path.is_empty():
		return ""
	var target: String = path.get_base_dir().path_join(SUMMARY_PATH.get_file())
	var file: FileAccess = FileAccess.open(target, FileAccess.WRITE)
	if file == null:
		return ""
	file.store_string(summary_text(level_ids) + "\n")
	file.close()
	return target


func _load() -> void:
	runs.clear()
	if path.is_empty() or not FileAccess.file_exists(path):
		return
	var json: JSON = JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK or not json.data is Dictionary:
		push_warning("PlaytestStats: %s could not be read; starting empty" % path)
		return
	for run: Variant in json.data.get("runs", []):
		if run is Dictionary and run.get("outcome") in OUTCOMES:
			runs.append(run)


static func _median(values: Array) -> float:
	if values.is_empty():
		return -1.0
	var sorted: Array = values.duplicate()
	sorted.sort()
	var middle: int = int(sorted.size() / 2.0)
	return sorted[middle] if sorted.size() % 2 == 1 else (sorted[middle - 1] + sorted[middle]) / 2.0


static func _average(values: Array) -> float:
	if values.is_empty():
		return 0.0
	return values.reduce(func(sum: float, v: float) -> float: return sum + v, 0.0) / values.size()


static func _text(value: float) -> String:
	return "-" if value < 0.0 else ("%d" % int(value) if is_equal_approx(value, roundf(value)) else "%.1f" % value)
