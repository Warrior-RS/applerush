class_name LevelConfig
extends RefCounted
## Settings of one level, read from a JSON file in res://levels/.

## Debuffs that a level may have.
const SUPPORTED_DEBUFFS: Array[String] = ["FROZEN"]

var id: int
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
## A fixed starting board for dev levels, see BoardSerializer; empty in real ones.
var test_board: Dictionary = {}
## Shown in the DEV panel; "name" may be missing.
var name: String = ""
## Dev levels only: the level never ends by score, LEVEL_COMPLETE is not decided.
var endless: bool = false


## Returns null and reports an error if the file is missing or wrong.
static func load_from_file(path: String) -> LevelConfig:
	if not FileAccess.file_exists(path):
		push_error("LevelConfig: no file %s" % path)
		return null
	return parse(FileAccess.get_file_as_string(path), path)


## Returns null and reports an error if the text is wrong. source is only for messages.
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
	var problem: String = level._read(json.data)
	if not problem.is_empty():
		push_error("LevelConfig: %s: %s" % [source, problem])
		return null
	return level


## Returns what is wrong, or an empty string.
func _read(data: Dictionary) -> String:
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
	var board: BoardModel = BoardSerializer.from_data(data["test_board"])
	if board == null:
		return "wrong \"test_board\""
	if board.get_width() != width or board.get_height() != height:
		return "\"test_board\" is not %dx%d" % [width, height]
	if BoardModel.EMPTY_SYMBOL in board.to_debug_string():
		return "\"test_board\" has empty cells"
	if not MatchFinder.find_matches(board).is_empty() or not MoveSystem.has_possible_move(board):
		return "\"test_board\" has a ready-made group or no possible move"
	test_board = data["test_board"]
	return ""
