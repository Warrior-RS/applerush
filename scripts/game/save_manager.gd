class_name SaveManager
extends RefCounted
## The profile on disk: progress, the level to start with, settings. One JSON file, written
## whole after every meaningful change, through a temporary file. No nodes, no Tile IDs, no
## board: an unfinished level starts again.
##
##     {"save_version": 1, "saved_at": <unix time>,
##      "progression": ProgressionModel.to_data(),
##      "current_level": 3, "highest_unlocked_level": 4, "recommended_level": 4,
##      "settings": {"show_hints": true, "sound_volume": 1.0, "music_volume": 1.0}}
##
## Loading never fails:
##   no file: a new profile;
##   unreadable JSON or a file that is not a save: a copy is kept as save.corrupt-<time>.json
##   and a new profile begins;
##   wrong or missing fields: those get their defaults, the original is kept as a copy;
##   a save of a newer version: left as it is, the game runs on a new profile in memory and
##   writes nothing, so that the newer save is not lost.
## recovery says what happened, for the player.
##
## In a test run (a script is the main loop) the default path is empty: nothing is read or
## written unless the test gives a path of its own, so tests never touch the player's save.

signal saved
## Loading had to repair or replace something; the text is in recovery.
signal recovered(message: String)

const SAVE_VERSION: int = 1
const PLAYER_PATH: String = "user://save.json"
const DEFAULT_SETTINGS: Dictionary = {"show_hints": true, "sound_volume": 1.0, "music_volume": 1.0}

## version -> Callable(data: Dictionary) -> Dictionary that turns a save of that version into
## one of the next. Empty while there is only version 1.
static var migrations: Dictionary = {}

## "" keeps everything in memory.
var path: String = ""
var progression: ProgressionModel
var settings: Dictionary = DEFAULT_SETTINGS.duplicate()
## The level that was in play at the last save; NO_LEVEL if none.
var current_level: int = LevelCatalog.NO_LEVEL
## The tutorial steps the player has done, by id.
var tutorial_done: Dictionary[String, bool] = {}
## What loading had to do, or "".
var recovery: String = ""
## False after a newer save was found: it must not be overwritten.
var can_write: bool = true

var _level_ids: Array[int] = []


static func is_test_run() -> bool:
	var loop: MainLoop = Engine.get_main_loop()
	return loop != null and loop.get_script() != null


## The player's save, or "" in a test run.
static func default_path() -> String:
	return "" if is_test_run() else PLAYER_PATH


func _init(save_path: String = default_path(), level_ids: Array[int] = []) -> void:
	path = save_path
	_level_ids = level_ids if not level_ids.is_empty() else _catalog_ids()
	_use_progression(ProgressionModel.new(_level_ids))


## Reads the file. Always ends with a usable profile.
func load_profile() -> void:
	recovery = ""
	can_write = true
	_use_progression(ProgressionModel.new(_level_ids))
	settings = DEFAULT_SETTINGS.duplicate()
	current_level = LevelCatalog.NO_LEVEL
	tutorial_done.clear()
	if path.is_empty():
		return
	if not FileAccess.file_exists(path):
		save()
		return
	var text: String = FileAccess.get_file_as_string(path)
	# A JSON object, not parse_string(): a broken file is expected here, not an engine error.
	var json: JSON = JSON.new()
	var data: Variant = json.data if json.parse(text) == OK else null
	if not data is Dictionary:
		_start_over(text, "the save could not be read")
		return
	var version: Variant = data.get("save_version")
	if not (version is float or version is int) or version != int(version):
		_start_over(text, "the save has no version")
		return
	if int(version) > SAVE_VERSION:
		can_write = false
		_report("the save is from a newer version of the game; it is kept as it is and this session is not saved")
		return
	var migrated: Variant = _migrate(data, int(version))
	if not migrated is Dictionary:
		_start_over(text, "the save of version %d cannot be converted" % int(version))
		return
	var repairs: Array[String] = _read(migrated)
	if not repairs.is_empty():
		var copy: String = _keep_copy(text)
		_report("parts of the save were wrong and were reset (%s); the original is kept as %s"
				% [", ".join(repairs), copy])
	save()


## Writes the profile, if there is a file and it may be written. Returns true if written.
func save() -> bool:
	if path.is_empty() or not can_write:
		return false
	var dir: String = path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var temporary: String = path + ".tmp"
	var file: FileAccess = FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		push_error("SaveManager: cannot write %s: %s" % [temporary, error_string(FileAccess.get_open_error())])
		return false
	file.store_string(JSON.stringify(to_data(), "  "))
	file.close()
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	if DirAccess.rename_absolute(temporary, path) != OK:
		push_error("SaveManager: cannot move %s to %s" % [temporary, path])
		return false
	saved.emit()
	return true


func to_data() -> Dictionary:
	return {
		"save_version": SAVE_VERSION,
		"saved_at": int(Time.get_unix_time_from_system()),
		"progression": progression.to_data(),
		"current_level": current_level,
		"highest_unlocked_level": highest_unlocked_level(),
		"recommended_level": recommended_level(),
		"settings": settings.duplicate(),
		"tutorial": {"done": tutorial_done.keys()},
	}


## The open level with the highest place in the catalog.
func highest_unlocked_level() -> int:
	var highest: int = LevelCatalog.NO_LEVEL
	for id: int in progression.level_ids:
		if progression.can_play(id):
			highest = id
	return highest


## The first open level not completed yet; the last level once all are completed.
func recommended_level() -> int:
	for id: int in progression.level_ids:
		if progression.state_of(id) == ProgressionModel.State.UNLOCKED:
			return id
	return LevelCatalog.NO_LEVEL if progression.level_ids.is_empty() else progression.level_ids[-1]


## The level Continue starts, and a new session too:
##   the level in play last time, if it is open and not completed yet;
##   otherwise the first open level not completed yet (recommended_level());
##   once every level is completed, the last one.
func continue_level() -> int:
	if progression.state_of(current_level) == ProgressionModel.State.UNLOCKED and progression.has_level(current_level):
		return current_level
	return recommended_level()


## The same as continue_level(); the name of 0.3.4.
func start_level() -> int:
	return continue_level()


func set_current_level(level_id: int) -> void:
	if level_id == current_level or not progression.has_level(level_id):
		return
	current_level = level_id
	save()


## Changes a setting of DEFAULT_SETTINGS and saves. False for an unknown key or a wrong value.
func set_setting(key: String, value: Variant) -> bool:
	if not DEFAULT_SETTINGS.has(key) or not _setting_ok(key, value):
		return false
	settings[key] = float(value) if DEFAULT_SETTINGS[key] is float else value
	save()
	return true


## A new progress: only the first level open, the tutorial from the beginning. Settings
## stay. Only the save file is written.
func reset_progress() -> void:
	_use_progression(ProgressionModel.new(_level_ids))
	current_level = LevelCatalog.NO_LEVEL
	tutorial_done.clear()
	save()


func is_tutorial_done(step_id: String) -> bool:
	return tutorial_done.has(step_id)


## Records a tutorial step as done and saves.
func mark_tutorial_done(step_id: String) -> void:
	if tutorial_done.has(step_id):
		return
	tutorial_done[step_id] = true
	save()


## Replay tutorial: every step shows again; progress stays.
func reset_tutorial() -> void:
	tutorial_done.clear()
	save()


# ------------------------------------------------------------ reading

func _read(data: Dictionary) -> Array[String]:
	var repairs: Array[String] = []
	var progress: Variant = data.get("progression")
	if progress is Dictionary:
		var model: ProgressionModel = ProgressionModel.from_data(progress, _level_ids)
		if not _same_progress(model.to_data(), progress):
			repairs.append("progression")
		_use_progression(model)
	else:
		repairs.append("progression")
	var level: Variant = data.get("current_level", LevelCatalog.NO_LEVEL)
	if (level is float or level is int) and level == int(level):
		current_level = int(level)
	else:
		repairs.append("current_level")
	var stored: Variant = data.get("settings", {})
	if not stored is Dictionary:
		repairs.append("settings")
		stored = {}
	for key: String in DEFAULT_SETTINGS:
		if not stored.has(key):
			continue
		if _setting_ok(key, stored[key]):
			settings[key] = float(stored[key]) if DEFAULT_SETTINGS[key] is float else stored[key]
		else:
			repairs.append("settings.%s" % key)
	# Added in 0.3.6 without a new version: a save without it has done no tutorial step.
	var tutorial: Variant = data.get("tutorial", {})
	var done: Variant = tutorial.get("done", []) if tutorial is Dictionary else null
	if done is Array:
		for id: Variant in done:
			if id is String:
				tutorial_done[id] = true
	else:
		repairs.append("tutorial")
	return repairs


## Whether from_data() kept everything the file said about the known levels.
func _same_progress(kept: Dictionary, stored: Dictionary) -> bool:
	var levels: Variant = stored.get("levels")
	if not levels is Dictionary:
		return false
	for id: String in kept.levels:
		if levels.has(id) and levels[id] != kept.levels[id]:
			var entry: Variant = levels[id]
			if not entry is Dictionary or entry.get("state") != kept.levels[id].state \
					or float(entry.get("best_score", -1)) != kept.levels[id].best_score \
					or float(entry.get("attempts", -1)) != kept.levels[id].attempts:
				return false
	return true


func _setting_ok(key: String, value: Variant) -> bool:
	if DEFAULT_SETTINGS[key] is bool:
		return value is bool
	return (value is float or value is int) and value >= 0.0 and value <= 1.0


func _migrate(data: Dictionary, version: int) -> Variant:
	var result: Dictionary = data.duplicate(true)
	while version < SAVE_VERSION:
		if not migrations.has(version):
			return null
		result = migrations[version].call(result)
		version += 1
		result["save_version"] = version
	return result


func _start_over(text: String, reason: String) -> void:
	var copy: String = _keep_copy(text)
	_report("%s; a new profile was started and the old file is kept as %s" % [reason, copy])
	save()


## A copy of the file as it was, next to it. Returns its name.
func _keep_copy(text: String) -> String:
	var copy: String = "%s.corrupt-%d.json" % [path.get_basename(), Time.get_ticks_usec()]
	var file: FileAccess = FileAccess.open(copy, FileAccess.WRITE)
	if file != null:
		file.store_string(text)
		file.close()
	return copy.get_file()


func _report(message: String) -> void:
	recovery = message
	push_warning("SaveManager: %s" % message)
	recovered.emit(message)


func _use_progression(model: ProgressionModel) -> void:
	if progression != null and progression.changed.is_connected(save):
		progression.changed.disconnect(save)
	progression = model
	progression.changed.connect(save)


static func _catalog_ids() -> Array[int]:
	var ids: Array[int] = []
	for entry: Dictionary in LevelCatalog.entries():
		ids.append(entry.level_id)
	return ids
