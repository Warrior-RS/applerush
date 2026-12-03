class_name LevelCatalog
extends RefCounted
## The list of levels, res://levels/catalog.json: the game levels in their order, and the
## levels of the DEV panel. The code names no level file of its own, and the next level is
## the next entry here, never level_id + 1.
##     {"schema_version": 1,
##      "levels": [{"level_id": 1, "path": "res://levels/<file>.json"}, ...],
##      "dev_levels": [{"label": "<button>", "path": "res://levels/<dev level>.json"}, ...]}

const PATH: String = "res://levels/catalog.json"
const SCHEMA_VERSION: int = 1
const NO_LEVEL: int = 0


## {"level_id": int, "path": String} for every game level, in order; empty, with an error,
## if the catalog is missing or wrong.
static func entries(path: String = PATH) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for entry: Variant in _load(path).get("levels", []):
		result.append({"level_id": int(entry["level_id"]), "path": entry["path"]})
	return result


## The files of the game levels, in order.
static func levels(path: String = PATH) -> Array[String]:
	var result: Array[String] = []
	for entry: Dictionary in entries(path):
		result.append(entry.path)
	return result


## The file of the level, or "" if the catalog has no such level.
static func path_of(level_id: int, path: String = PATH) -> String:
	for entry: Dictionary in entries(path):
		if entry.level_id == level_id:
			return entry.path
	return ""


## The level after this one in the catalog, or NO_LEVEL after the last one or for a level
## that is not in the catalog.
static func next_after(level_id: int, path: String = PATH) -> int:
	var list: Array[Dictionary] = entries(path)
	for i: int in list.size() - 1:
		if list[i].level_id == level_id:
			return list[i + 1].level_id
	return NO_LEVEL


## [label, path] for every DEV panel level.
static func dev_levels(path: String = PATH) -> Array[Array]:
	var result: Array[Array] = []
	for entry: Variant in _load(path).get("dev_levels", []):
		result.append([entry["label"], entry["path"]])
	return result


## The file of the level a game starts with, or "" if there is none.
static func first_level(path: String = PATH) -> String:
	var list: Array[String] = levels(path)
	return "" if list.is_empty() else list[0]


## The catalog as data; empty, with an error saying what is wrong, if it cannot be used.
static func _load(path: String) -> Dictionary:
	var problem: String = check(path)
	if not problem.is_empty():
		push_error("LevelCatalog: %s: %s" % [path, problem])
		return {}
	return JSON.parse_string(FileAccess.get_file_as_string(path))


## What is wrong with the catalog file, or "". The level files themselves are checked when
## they are loaded.
static func check(path: String = PATH) -> String:
	if not FileAccess.file_exists(path):
		return "no file"
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary:
		return "not a JSON object"
	if data.get("schema_version") != float(SCHEMA_VERSION):
		return "\"schema_version\" must be %d" % SCHEMA_VERSION
	var levels_list: Variant = data.get("levels")
	if not levels_list is Array or levels_list.is_empty():
		return "\"levels\" must be a list of levels, not empty"
	var ids: Dictionary = {}
	for entry: Variant in levels_list:
		var file: Variant = entry.get("path") if entry is Dictionary else null
		if not file is String or not (file.begins_with("res://levels/") or file.begins_with("user://")):
			return "every level needs a \"path\" in res://levels/ or user://: %s" % [entry]
		var id: Variant = entry.get("level_id")
		if not (id is float or id is int) or id != int(id) or id < 1:
			return "every level needs a \"level_id\" from 1: %s" % [entry]
		if ids.has(int(id)):
			return "level_id %d is listed twice" % int(id)
		ids[int(id)] = true
	var dev: Variant = data.get("dev_levels", [])
	if not dev is Array:
		return "\"dev_levels\" must be a list"
	for entry: Variant in dev:
		if not entry is Dictionary or not entry.get("label") is String or not entry.get("path") is String:
			return "every \"dev_levels\" entry needs a \"label\" and a \"path\""
	return ""
