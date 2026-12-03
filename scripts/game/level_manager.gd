class_name LevelManager
extends RefCounted
## Which level is played, and moving between levels: load, restart, complete, next, back
## to the list. Every change is checked first and happens at once: a level that is not in
## the catalog, a file that is missing or wrong, or a level whose board cannot be made
## leave the level in play untouched, and last_error says why.
##
## The levels come from LevelCatalog; the next level is the next entry there.

## A level began: by load, restart or next.
signal level_started(level_id: int)
signal level_completed(level_id: int)
## Something was refused; the message is also in last_error.
signal transition_refused(message: String)

var last_error: String = ""
## The catalog the levels come from; tests point it elsewhere.
var catalog_path: String = LevelCatalog.PATH
## Levels completed in this session. Saving is a later stage.
var completed: Dictionary[int, bool] = {}

var _game: Game


func _init(game: Game) -> void:
	_game = game
	_game.state_changed.connect(_on_state_changed)


## The level in play; LevelCatalog.NO_LEVEL in the list of levels or with no level.
func current_level_id() -> int:
	if _game.level == null or _game.state == GameStateMachine.State.LEVEL_SELECT:
		return LevelCatalog.NO_LEVEL
	return _game.level.id


## Loads a level of the catalog. False, changing nothing, if it cannot be played.
func load_level(level_id: int) -> bool:
	var path: String = LevelCatalog.path_of(level_id, catalog_path)
	if path.is_empty():
		return _refuse("there is no level %d in the catalog" % level_id)
	if not FileAccess.file_exists(path):
		return _refuse("the file of level %d is missing: %s" % [level_id, path])
	var level: LevelConfig = LevelConfig.load_from_file(path)
	if level == null:
		return _refuse("level %d is wrong, see the error above: %s" % [level_id, path])
	if level.id != level_id:
		return _refuse("%s has level_id %d, the catalog says %d" % [path, level.id, level_id])
	if not _game.load_level(level):
		return _refuse("no board can be made for level %d" % level_id)
	last_error = ""
	level_started.emit(level_id)
	return true


## A new attempt at the level in play: a new board, or the same one for a level with a
## seed; no score.
func restart_current_level() -> bool:
	if current_level_id() == LevelCatalog.NO_LEVEL:
		return _refuse("no level is in play")
	_game.restart()
	level_started.emit(_game.level.id)
	return true


## Marks the level in play as completed. Called by itself when LEVEL_COMPLETE begins.
func complete_current_level() -> void:
	var id: int = current_level_id()
	if id == LevelCatalog.NO_LEVEL or completed.has(id):
		return
	completed[id] = true
	level_completed.emit(id)


## The level after the one in play, or NO_LEVEL after the last one.
func next_level_id() -> int:
	return LevelCatalog.next_after(current_level_id(), catalog_path)


func has_next_level() -> bool:
	return next_level_id() != LevelCatalog.NO_LEVEL


## Loads the next level of the catalog. After the last one there is nothing to load: false,
## and the level in play stays.
func load_next_level() -> bool:
	var next: int = next_level_id()
	if next == LevelCatalog.NO_LEVEL:
		return _refuse("level %d is the last one" % current_level_id())
	return load_level(next)


## Drops the level in play, everything about it included, and shows the list of levels.
func return_to_level_select() -> bool:
	if not _game.show_level_select():
		return _refuse("the list of levels cannot be shown now")
	last_error = ""
	return true


func _on_state_changed(state: int) -> void:
	if state == GameStateMachine.State.LEVEL_COMPLETE:
		complete_current_level()


func _refuse(message: String) -> bool:
	last_error = message
	push_warning("LevelManager: %s" % message)
	transition_refused.emit(message)
	return false
