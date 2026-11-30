class_name LevelConfig
extends RefCounted
## Settings of one level, read from a JSON file in res://levels/.

## Colors whose SUPER exists in the game.
const SUPPORTED_SUPERS: Array[Tile.AppleColor] = [Tile.AppleColor.LIME]

var id: int
var mode: String
var width: int
var height: int
var colors: Array[Tile.AppleColor] = []
var supers_enabled: Array[Tile.AppleColor] = []
var target_score: int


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
		if color not in SUPPORTED_SUPERS:
			return "SUPER %s is not supported" % color_name
		supers_enabled.append(color)
	return ""
