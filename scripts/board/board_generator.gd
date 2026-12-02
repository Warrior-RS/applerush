class_name BoardGenerator
extends RefCounted
## Creates boards filled with random NORMAL apples: no ready-made matches and
## at least one possible move.

const DEFAULT_MAX_ATTEMPTS: int = 10000

## Protection against an endless loop when no suitable board can be found.
var max_attempts: int = DEFAULT_MAX_ATTEMPTS
## Chance that a new BLUE apple comes frozen. Starting boards do not use it.
var frozen_blue_chance: float = 0.0

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _init() -> void:
	RandomSeed.seed_rng(_rng)


## Debug mode: after the same seed, the same calls give the same boards.
func set_seed(value: int) -> void:
	_rng.seed = value


## Exactly start_frozen BLUE apples of the board are frozen, and there is still a move.
## Returns null if the size is not positive, there are no colors to use, or no
## suitable board was found in max_attempts.
func generate(width: int, height: int, available_colors: Array[Tile.AppleColor],
		start_frozen: int = 0) -> BoardModel:
	if width <= 0 or height <= 0 or available_colors.is_empty():
		return null
	for attempt: int in max_attempts:
		var board: BoardModel = _create_random_board(width, height, available_colors)
		if not MatchFinder.find_matches(board).is_empty() or not _freeze(board, start_frozen):
			continue
		if MoveSystem.has_possible_move(board):
			return board
	push_warning("BoardGenerator: no suitable %dx%d board with %d colors in %d attempts"
			% [width, height, available_colors.size(), max_attempts])
	return null


## A new apple for an empty cell: NORMAL, maybe frozen. There must be at least one color.
func create_random_tile(available_colors: Array[Tile.AppleColor]) -> Tile:
	var tile: Tile = _create_random_apple(available_colors)
	if frozen_blue_chance > 0.0 and tile.can_freeze():
		tile.frozen = _rng.randf() < frozen_blue_chance
	return tile


func _create_random_apple(available_colors: Array[Tile.AppleColor]) -> Tile:
	var index: int = _rng.randi_range(0, available_colors.size() - 1)
	return Tile.new(available_colors[index])


func _create_random_board(width: int, height: int,
		available_colors: Array[Tile.AppleColor]) -> BoardModel:
	var board: BoardModel = BoardModel.new(width, height)
	for row: int in height:
		for col: int in width:
			board.set_tile(col, row, _create_random_apple(available_colors))
	return board


## Freezes random BLUE apples. Returns false if there are not enough of them.
func _freeze(board: BoardModel, count: int) -> bool:
	if count <= 0:
		return true
	var candidates: Array[Tile] = []
	for row: int in board.get_height():
		for col: int in board.get_width():
			if board.get_tile(col, row).can_freeze():
				candidates.append(board.get_tile(col, row))
	if candidates.size() < count:
		return false
	for i: int in count:
		var tile: Tile = candidates.pop_at(_rng.randi_range(0, candidates.size() - 1))
		tile.frozen = true
	return true
