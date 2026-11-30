class_name BoardGenerator
extends RefCounted
## Creates boards filled with random NORMAL apples: no ready-made matches and
## at least one possible move.

const DEFAULT_MAX_ATTEMPTS: int = 10000

## Protection against an endless loop when no suitable board can be found.
var max_attempts: int = DEFAULT_MAX_ATTEMPTS

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _init() -> void:
	_rng.randomize()


## Debug mode: after the same seed, the same calls give the same boards.
func set_seed(value: int) -> void:
	_rng.seed = value


## Returns null if the size is not positive, there are no colors to use, or no
## suitable board was found in max_attempts.
func generate(width: int, height: int, available_colors: Array[Tile.AppleColor]) -> BoardModel:
	if width <= 0 or height <= 0 or available_colors.is_empty():
		return null
	for attempt: int in max_attempts:
		var board: BoardModel = _create_random_board(width, height, available_colors)
		if MatchFinder.find_matches(board).is_empty() and MoveSystem.has_possible_move(board):
			return board
	push_warning("BoardGenerator: no suitable %dx%d board with %d colors in %d attempts"
			% [width, height, available_colors.size(), max_attempts])
	return null


## A NORMAL apple. There must be at least one color.
func create_random_tile(available_colors: Array[Tile.AppleColor]) -> Tile:
	var index: int = _rng.randi_range(0, available_colors.size() - 1)
	return Tile.new(available_colors[index])


func _create_random_board(width: int, height: int,
		available_colors: Array[Tile.AppleColor]) -> BoardModel:
	var board: BoardModel = BoardModel.new(width, height)
	for row: int in height:
		for col: int in width:
			board.set_tile(col, row, create_random_tile(available_colors))
	return board
