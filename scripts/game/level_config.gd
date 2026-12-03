class_name LevelConfig
extends RefCounted
## Settings of one level, read from a JSON file in res://levels/. The only source of the
## parameters of a level: the game code has no values of its own for them and no branch for
## a particular level. The format is described in docs/level_schema.md.
##
## schema_version 2 is the format of the levels. A file without schema_version is the old
## format of 0.1 and 0.2 and is still read, by the rules it had then.

const SCHEMA_VERSION: int = 2
## Debuffs that a level may have (old format).
const SUPPORTED_DEBUFFS: Array[String] = ["FROZEN"]
const MODES: Array[String] = ["prototype", "tutorial", "standard", "dev"]
const MIN_SIZE: int = 3
const MAX_SIZE: int = 12
const MIN_COLORS: int = 3
const MAX_TARGET_SCORE: int = 10000000
## What ends a tutorial step: a move that makes a group, a move that goes back, a group
## that is not a straight line, a new SUPER, a SUPER at work, a SUPER set off by another,
## a try at moving a line that may not move, a move of lines joined by a worm, a try at
## moving joined lines that ice holds.
const TUTORIAL_ACTIONS: Array[String] = ["valid_move", "rollback", "shape_group", "super_created",
		"super_activated", "chain", "line_rejected", "joined_move", "joined_rejected"]
## What a step points at on the board: the first possible move, a move that makes a group of
## another shape, a move that makes a SUPER, a move that uses one; or the stones, the ice,
## the ends of worms, the ice in lines joined by worms (with those ends).
const TUTORIAL_POINTERS: Array[String] = ["none", "hint", "shape", "super_create", "super_use",
		"stones", "ice", "worms", "joined_ice"]
## What a tutorial may introduce.
const TUTORIAL_TOPICS: Array[String] = ["SUPER_RED", "SUPER_CYAN", "SUPER_LIME", "SUPER_GREEN",
		"SUPER_BROWN", "SUPER_BEIGE", "SUPER_BLUE", "SUPER_PURPLE", "SUPER_GOLD", "FREEZE", "STONE", "WORM"]

var schema_version: int = SCHEMA_VERSION
var id: int
## "prototype", "tutorial", "standard" or "dev".
var mode: String
var width: int
var height: int
var colors: Array[Tile.AppleColor] = []
var supers_enabled: Array[Tile.AppleColor] = []
var target_score: int
var debuffs_enabled: Array[String] = []
## How many BLUE apples are frozen at the start.
var start_frozen: int = 0
## Chance that a new BLUE apple comes frozen.
var frozen_blue_chance: float = 0.0
## Stones and worms at the start.
var start_stones: int = 0
var start_worms: int = 0
## Chance that a new tile is a stone.
var stone_spawn_rate: float = 0.0
## 0: every start is a new random board; otherwise every start of the level is the same.
var random_seed: int = 0
## The tutorial of the level: its steps, see TutorialController.
var tutorial: Dictionary = {}
## A fixed starting board for dev levels, see BoardSerializer; empty in real ones.
var test_board: Dictionary = {}
## Shown in the DEV panel and the HUD.
var name: String = ""
## Dev levels only: the level never ends by score, LEVEL_COMPLETE is not decided.
var endless: bool = false


func is_dev_only() -> bool:
	return mode == "dev"


## Returns null and reports an error if the file is missing or wrong.
static func load_from_file(path: String) -> LevelConfig:
	if not FileAccess.file_exists(path):
		push_error("LevelConfig: no file %s" % path)
		return null
	return parse(FileAccess.get_file_as_string(path), path)


## Returns null and reports an error if the text is wrong. source is only for messages.
## A dev-only level is refused in a production build.
static func parse(text: String, source: String) -> LevelConfig:
	var json: JSON = JSON.new()
	if json.parse(text) != OK:
		push_error("LevelConfig: %s, line %d: %s"
				% [source, json.get_error_line(), json.get_error_message()])
		return null
	if not json.data is Dictionary:
		push_error("LevelConfig: %s must be an object" % source)
		return null
	var level: LevelConfig = LevelConfig.new()
	var problem: String = level.read(json.data)
	if problem.is_empty() and level.is_dev_only() and not BuildMode.is_dev():
		problem = "a dev-only level, not loaded in a production build"
	if not problem.is_empty():
		push_error("LevelConfig: %s: %s" % [source, problem])
		return null
	return level


## Fills the level from parsed JSON. Returns what is wrong, or an empty string.
func read(data: Dictionary) -> String:
	if not data.has("schema_version"):
		return _read_v1(data)
	var version: Variant = data["schema_version"]
	if not _is_whole(version):
		return "\"schema_version\" must be a whole number, not %s" % _text(version)
	if int(version) != SCHEMA_VERSION:
		return "\"schema_version\" %s is not supported, only %d" % [_text(version), SCHEMA_VERSION]
	return _read_v2(data)


# ------------------------------------------------------------ schema_version 2

const V2_KEYS: Array[String] = ["schema_version", "level_id", "name", "mode", "board", "colors",
		"target_score", "random", "supers_enabled", "debuffs", "tutorial", "dev"]
const V2_REQUIRED: Array[String] = ["schema_version", "level_id", "mode", "board", "colors",
		"target_score", "supers_enabled"]


func _read_v2(data: Dictionary) -> String:
	var problem: String = _check_keys(data, V2_KEYS, "")
	if not problem.is_empty():
		return problem
	for key: String in V2_REQUIRED:
		if not data.has(key):
			return "\"%s\" is missing" % key
	problem = _whole(data, "level_id", 1, 1 << 30)
	if not problem.is_empty():
		return problem
	id = int(data["level_id"])
	if not data["mode"] is String or data["mode"] not in MODES:
		return "\"mode\" must be one of %s" % [MODES]
	mode = data["mode"]
	var level_name: Variant = data.get("name", "Level %d" % id)
	if not level_name is String or level_name.strip_edges().is_empty():
		return "\"name\" must be a text that is not empty"
	name = level_name
	problem = _read_board(data["board"])
	if problem.is_empty():
		problem = _read_colors(data)
	if problem.is_empty():
		problem = _whole(data, "target_score", 1, MAX_TARGET_SCORE)
	if not problem.is_empty():
		return problem
	target_score = int(data["target_score"])
	problem = _read_random(data.get("random", {}))
	if problem.is_empty():
		problem = _read_debuffs_v2(data.get("debuffs", {}))
	if problem.is_empty():
		problem = _read_tutorial(data.get("tutorial", {}))
	if problem.is_empty():
		problem = _read_dev(data)
	return problem


func _read_board(board: Variant) -> String:
	if not board is Dictionary:
		return "\"board\" must be an object with \"width\" and \"height\""
	var problem: String = _check_keys(board, ["width", "height"], "board.")
	for key: String in ["width", "height"]:
		if problem.is_empty() and not board.has(key):
			problem = "\"board.%s\" is missing" % key
		if problem.is_empty():
			problem = _whole(board, key, MIN_SIZE, MAX_SIZE, "board.")
	if not problem.is_empty():
		return problem
	width = int(board["width"])
	height = int(board["height"])
	return ""


func _read_colors(data: Dictionary) -> String:
	for key: String in ["colors", "supers_enabled"]:
		if not data[key] is Array:
			return "\"%s\" must be a list of colors" % key
		var seen: Dictionary = {}
		for color_name: Variant in data[key]:
			if not color_name is String or not Tile.AppleColor.has(color_name):
				return "unknown color in \"%s\": %s; colors are %s" % [key, color_name, Tile.AppleColor.keys()]
			if seen.has(color_name):
				return "\"%s\" has %s twice" % [key, color_name]
			seen[color_name] = true
	if data["colors"].size() < MIN_COLORS:
		return "\"colors\" must have at least %d colors" % MIN_COLORS
	for color_name: String in data["colors"]:
		colors.append(Tile.AppleColor[color_name])
	for color_name: String in data["supers_enabled"]:
		var color: Tile.AppleColor = Tile.AppleColor[color_name]
		if color not in colors:
			return "SUPER %s is enabled, but %s is not in \"colors\"" % [color_name, color_name]
		supers_enabled.append(color)
	return ""


func _read_random(random: Variant) -> String:
	if not random is Dictionary:
		return "\"random\" must be an object"
	var problem: String = _check_keys(random, ["seed"], "random.")
	if problem.is_empty() and random.has("seed"):
		problem = _whole(random, "seed", 0, (1 << 31) - 1, "random.")
	if problem.is_empty():
		random_seed = int(random.get("seed", 0))
	return problem


func _read_debuffs_v2(debuffs: Variant) -> String:
	if not debuffs is Dictionary:
		return "\"debuffs\" must be an object"
	var problem: String = _check_keys(debuffs, ["freeze", "stone", "worm"], "debuffs.")
	if not problem.is_empty():
		return problem
	var cells: int = width * height
	var values: Dictionary = {}
	for kind: String in ["freeze", "stone", "worm"]:
		var entry: Variant = debuffs.get(kind, {})
		var path: String = "debuffs.%s." % kind
		if not entry is Dictionary:
			return "\"debuffs.%s\" must be an object" % kind
		problem = _check_keys(entry, ["initial", "spawn_rate"], path)
		if problem.is_empty() and entry.has("initial"):
			problem = _whole(entry, "initial", 0, int(cells / (8.0 if kind == "worm" else 4.0)), path)
		if problem.is_empty() and entry.has("spawn_rate"):
			var rate: Variant = entry["spawn_rate"]
			if not (rate is float or rate is int) or rate < 0.0 or rate > 1.0:
				problem = "\"%sspawn_rate\" must be a number from 0 to 1" % path
		if not problem.is_empty():
			return problem
		values[kind] = [int(entry.get("initial", 0)), float(entry.get("spawn_rate", 0.0))]
	if values.worm[1] > 0.0:
		return "\"debuffs.worm.spawn_rate\" is not supported yet and must be 0"
	start_frozen = values.freeze[0]
	frozen_blue_chance = values.freeze[1]
	start_stones = values.stone[0]
	stone_spawn_rate = values.stone[1]
	start_worms = values.worm[0]
	if (start_frozen > 0 or frozen_blue_chance > 0.0) and Tile.AppleColor.BLUE not in colors:
		return "only BLUE apples can be frozen, and BLUE is not in \"colors\""
	if start_worms > 0 and colors == ([Tile.AppleColor.BLUE] as Array[Tile.AppleColor]):
		return "worms cannot be on BLUE apples, and there are no others"
	if start_frozen > 0 or frozen_blue_chance > 0.0:
		debuffs_enabled.append("FROZEN")
	if start_stones > 0 or stone_spawn_rate > 0.0:
		debuffs_enabled.append("STONE")
	if start_worms > 0:
		debuffs_enabled.append("WORM")
	return ""


func _read_tutorial(entry: Variant) -> String:
	if not entry is Dictionary:
		return "\"tutorial\" must be an object"
	var problem: String = _check_keys(entry, ["enabled", "text", "introduces", "steps"], "tutorial.")
	if not problem.is_empty():
		return problem
	if not entry.get("enabled", false) is bool:
		return "\"tutorial.enabled\" must be true or false"
	if not entry.get("text", "") is String:
		return "\"tutorial.text\" must be a text"
	var topics: Variant = entry.get("introduces", [])
	if not topics is Array or topics.any(func(t: Variant) -> bool: return not t is String or t not in TUTORIAL_TOPICS):
		return "\"tutorial.introduces\" must be a list of %s" % [TUTORIAL_TOPICS]
	var steps: Variant = entry.get("steps", [])
	if not steps is Array:
		return "\"tutorial.steps\" must be a list"
	var ids: Dictionary = {}
	for i: int in steps.size():
		problem = _check_step(steps[i], "tutorial.steps[%d]." % i, ids)
		if not problem.is_empty():
			return problem
	tutorial = entry.duplicate(true)
	return ""


## A tutorial step: what to say, what to point at, which action of the player ends it.
##     {"id": "l1_drag", "text": "...", "done": "valid_move", "pointer": "hint"}
## optional "color" for the SUPER actions, "after" for a step that waits for another.
func _check_step(step: Variant, path: String, ids: Dictionary) -> String:
	if not step is Dictionary:
		return "\"%s\" must be an object" % path.trim_suffix(".")
	var problem: String = _check_keys(step, ["id", "text", "done", "pointer", "color", "after"], path)
	if not problem.is_empty():
		return problem
	var id: Variant = step.get("id")
	if not id is String or id.is_empty() or ids.has(id):
		return "\"%sid\" must be a text, different for every step" % path
	if not step.get("text") is String or step.text.strip_edges().is_empty():
		return "\"%stext\" must be a text that is not empty" % path
	if step.get("done") not in TUTORIAL_ACTIONS:
		return "\"%sdone\" must be one of %s" % [path, TUTORIAL_ACTIONS]
	if step.get("pointer", "none") not in TUTORIAL_POINTERS:
		return "\"%spointer\" must be one of %s" % [path, TUTORIAL_POINTERS]
	if step.has("color"):
		if not step.color is String or not Tile.AppleColor.has(step.color):
			return "\"%scolor\" must be a color" % path
		if Tile.AppleColor[step.color] not in supers_enabled:
			return "\"%scolor\": SUPER %s is not enabled in this level" % [path, step.color]
	if step.has("after") and not ids.has(step.after):
		return "\"%safter\" must be the id of an earlier step" % path
	ids[id] = true
	return ""


## "dev" belongs only to dev-only levels.
func _read_dev(data: Dictionary) -> String:
	if not data.has("dev"):
		return ""
	if not is_dev_only():
		return "\"dev\" is only for levels with \"mode\": \"dev\""
	var dev: Variant = data["dev"]
	if not dev is Dictionary:
		return "\"dev\" must be an object"
	var problem: String = _check_keys(dev, ["endless", "test_board"], "dev.")
	if not problem.is_empty():
		return problem
	if not dev.get("endless", false) is bool:
		return "\"dev.endless\" must be true or false"
	endless = dev.get("endless", false)
	if dev.has("test_board"):
		return _check_test_board(dev["test_board"], "dev.test_board")
	return ""


func _check_keys(data: Dictionary, known: Array, path: String) -> String:
	for key: Variant in data:
		if not key in known:
			return "unknown field \"%s%s\"; known: %s" % [path, key, known]
	return ""


## A value as it was written in the file: 13, not 13.0; "8" with its quotes.
static func _text(value: Variant) -> String:
	return str(int(value)) if _is_whole(value) else JSON.stringify(value)


static func _is_whole(value: Variant) -> bool:
	return (value is float or value is int) and value == int(value)


func _whole(data: Dictionary, key: String, low: int, high: int, path: String = "") -> String:
	var value: Variant = data[key]
	if not _is_whole(value) or value < low or value > high:
		return "\"%s%s\" must be a whole number from %d to %d, not %s" % [path, key, low, high, _text(value)]
	return ""


# ------------------------------------------------------------ the old format

## The old format, without "schema_version": read as in 0.2, so that its files and
## tests keep working. Returns what is wrong, or an empty string.
func _read_v1(data: Dictionary) -> String:
	schema_version = 1
	for key: String in ["id", "width", "height", "target_score"]:
		var value: Variant = data.get(key)
		if not (value is float or value is int) or value != int(value) or value < 1:
			return "\"%s\" must be a whole number from 1" % key
	if not data.get("mode") is String:
		return "\"mode\" must be a string"
	for key: String in ["colors", "supers_enabled"]:
		if not data.get(key) is Array:
			return "\"%s\" must be a list" % key
		for color_name: Variant in data[key]:
			if not color_name is String or not Tile.AppleColor.has(color_name):
				return "unknown color in \"%s\": %s" % [key, color_name]
	if data["colors"].is_empty():
		return "\"colors\" must not be empty"
	id = int(data["id"])
	mode = data["mode"]
	width = int(data["width"])
	height = int(data["height"])
	target_score = int(data["target_score"])
	for color_name: String in data["colors"]:
		colors.append(Tile.AppleColor[color_name])
	for color_name: String in data["supers_enabled"]:
		var color: Tile.AppleColor = Tile.AppleColor[color_name]
		if not SuperSystem.DEFAULT_EFFECTS.has(color):
			return "SUPER %s is not supported" % color_name
		supers_enabled.append(color)
	var level_name: Variant = data.get("name", "Level %d" % id)
	if not level_name is String:
		return "\"name\" must be a string"
	name = level_name
	var level_endless: Variant = data.get("endless", false)
	if not level_endless is bool:
		return "\"endless\" must be true or false"
	if level_endless and mode != "dev":
		return "\"endless\" is only for the mode \"dev\""
	endless = level_endless
	return _read_debuffs(data)


## "debuffs_enabled", "start" and "spawn" may be missing: then there are no debuffs.
func _read_debuffs(data: Dictionary) -> String:
	var enabled: Variant = data.get("debuffs_enabled", [])
	if not enabled is Array:
		return "\"debuffs_enabled\" must be a list"
	for debuff: Variant in enabled:
		if not debuff is String or debuff not in SUPPORTED_DEBUFFS:
			return "debuff %s is not supported" % [debuff]
		debuffs_enabled.append(debuff)
	var start: Variant = data.get("start", {})
	var spawn: Variant = data.get("spawn", {})
	if not start is Dictionary or not spawn is Dictionary:
		return "\"start\" and \"spawn\" must be objects"
	for key: Variant in start:
		if not (start[key] is float or start[key] is int) or start[key] != int(start[key]) or start[key] < 0:
			return "\"start.%s\" must be a whole number from 0" % key
		if key != "frozen" and start[key] > 0:
			return "\"start.%s\" is not supported" % key
	for key: Variant in spawn:
		if not (spawn[key] is float or spawn[key] is int) or spawn[key] < 0 or spawn[key] > 1:
			return "\"spawn.%s\" must be a number from 0 to 1" % key
		if key != "frozen_blue" and spawn[key] > 0:
			return "\"spawn.%s\" is not supported" % key
	start_frozen = int(start.get("frozen", 0))
	frozen_blue_chance = float(spawn.get("frozen_blue", 0))
	if start_frozen > 0 or frozen_blue_chance > 0.0:
		if "FROZEN" not in debuffs_enabled:
			return "FROZEN is not in \"debuffs_enabled\""
		if Tile.AppleColor.BLUE not in colors:
			return "only BLUE can be frozen, and it is not in \"colors\""
	return _read_test_board(data)


func _read_test_board(data: Dictionary) -> String:
	if not data.has("test_board"):
		return ""
	if mode != "dev":
		return "\"test_board\" is only for the mode \"dev\""
	return _check_test_board(data["test_board"], "test_board")


func _check_test_board(data: Variant, path: String) -> String:
	var board: BoardModel = BoardSerializer.from_data(data)
	if board == null:
		return "wrong \"%s\"" % path
	if board.get_width() != width or board.get_height() != height:
		return "\"%s\" is not %dx%d" % [path, width, height]
	if BoardModel.EMPTY_SYMBOL in board.to_debug_string():
		return "\"%s\" has empty cells" % path
	if not MatchFinder.find_matches(board).is_empty() or not MoveSystem.has_possible_move(board):
		return "\"%s\" has a ready-made group or no possible move" % path
	test_board = data
	return ""


## The tutorial steps of the level, in order; empty without a tutorial.
func tutorial_steps() -> Array:
	return tutorial.get("steps", []) if tutorial.get("enabled", false) else []
