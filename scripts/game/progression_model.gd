class_name ProgressionModel
extends RefCounted
## The progress of one profile: for every level of the catalog whether it is open and
## completed, its best score and the number of attempts. No scene and no files: the level
## list shows it, LevelManager asks it before a level starts, saving comes later through
## to_data() and from_data().
##
## Rules:
##   a new profile has only the first level of the catalog open;
##   the first completion of a level opens the next one of the catalog, if there is one;
##   nothing open or completed is ever closed again;
##   the best score changes only for a higher one;
##   completing again changes nothing but, maybe, the best score.

## Something was recorded: an attempt, a completion, a better score.
signal changed

enum State { LOCKED, UNLOCKED, COMPLETED }

const DATA_VERSION: int = 1

## The levels in catalog order.
var level_ids: Array[int] = []

var _unlocked: Dictionary[int, bool] = {}
var _completed: Dictionary[int, bool] = {}
var _best: Dictionary[int, int] = {}
var _attempts: Dictionary[int, int] = {}


## A new profile for these levels, in their order.
func _init(ids: Array[int] = []) -> void:
	level_ids = ids.duplicate()
	if not level_ids.is_empty():
		_unlocked[level_ids[0]] = true


static func for_catalog(path: String = LevelCatalog.PATH) -> ProgressionModel:
	var ids: Array[int] = []
	for entry: Dictionary in LevelCatalog.entries(path):
		ids.append(entry.level_id)
	return ProgressionModel.new(ids)


func has_level(level_id: int) -> bool:
	return level_id in level_ids


func state_of(level_id: int) -> State:
	if _completed.has(level_id):
		return State.COMPLETED
	if _unlocked.has(level_id):
		return State.UNLOCKED
	return State.LOCKED


func can_play(level_id: int) -> bool:
	return has_level(level_id) and state_of(level_id) != State.LOCKED


func is_completed(level_id: int) -> bool:
	return _completed.has(level_id)


func best_score(level_id: int) -> int:
	return _best.get(level_id, 0)


func attempts(level_id: int) -> int:
	return _attempts.get(level_id, 0)


## The levels completed so far, as level_id -> true.
func completed_levels() -> Dictionary[int, bool]:
	return _completed.duplicate()


## One more attempt at the level: a start, a Restart, a Retry.
func record_attempt(level_id: int) -> void:
	if has_level(level_id):
		_attempts[level_id] = attempts(level_id) + 1
		changed.emit()


## The level was completed with this score. Returns true if anything changed. Calling it
## again with the same score changes nothing. A locked level counts only with
## allow_locked, which LevelManager passes when its DEV bypass let the level start.
func complete(level_id: int, score: int, allow_locked: bool = false) -> bool:
	if not has_level(level_id) or not (can_play(level_id) or allow_locked):
		return false
	_unlocked[level_id] = true
	var changed: bool = false
	if not _completed.has(level_id):
		_completed[level_id] = true
		changed = true
		var next: int = next_of(level_id)
		if next != LevelCatalog.NO_LEVEL:
			_unlocked[next] = true
	if score > best_score(level_id):
		_best[level_id] = score
		changed = true
	if changed:
		self.changed.emit()
	return changed


## The level after this one, or NO_LEVEL.
func next_of(level_id: int) -> int:
	var index: int = level_ids.find(level_id)
	if index < 0 or index + 1 >= level_ids.size():
		return LevelCatalog.NO_LEVEL
	return level_ids[index + 1]


## Everything as plain data, for saving.
func to_data() -> Dictionary:
	var levels: Dictionary = {}
	for id: int in level_ids:
		levels[str(id)] = {"state": State.find_key(state_of(id)), "best_score": best_score(id),
				"attempts": attempts(id)}
	return {"version": DATA_VERSION, "levels": levels}


## A profile from to_data(). Levels it does not know start as in a new profile; values
## that make no sense are ignored. The first level is always open.
static func from_data(data: Dictionary, ids: Array[int]) -> ProgressionModel:
	var model: ProgressionModel = ProgressionModel.new(ids)
	var levels: Variant = data.get("levels", {})
	if not levels is Dictionary:
		return model
	for id: int in ids:
		var entry: Variant = levels.get(str(id))
		if not entry is Dictionary:
			continue
		match entry.get("state"):
			"COMPLETED":
				model._completed[id] = true
				model._unlocked[id] = true
			"UNLOCKED":
				model._unlocked[id] = true
		var best: Variant = entry.get("best_score", 0)
		if (best is float or best is int) and best > 0:
			model._best[id] = int(best)
		var tries: Variant = entry.get("attempts", 0)
		if (tries is float or tries is int) and tries > 0:
			model._attempts[id] = int(tries)
	# A completed level always has its next one open.
	for id: int in model._completed:
		var next: int = model.next_of(id)
		if next != LevelCatalog.NO_LEVEL:
			model._unlocked[next] = true
	return model
