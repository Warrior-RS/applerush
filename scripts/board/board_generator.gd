class_name BoardGenerator
extends RefCounted
## Creates boards filled with random NORMAL apples: no ready-made matches and
## at least one possible move.

const DEFAULT_MAX_ATTEMPTS: int = 10000

## Protection against an endless loop when no suitable board can be found.
var max_attempts: int = DEFAULT_MAX_ATTEMPTS
## Chance that a new BLUE apple comes frozen. Starting boards do not use it.
var frozen_blue_chance: float = 0.0
## Chance that a new tile is a stone. Starting boards do not use it.
var stone_spawn_rate: float = 0.0

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _init() -> void:
	RandomSeed.seed_rng(_rng)


## Debug mode: after the same seed, the same calls give the same boards.
func set_seed(value: int) -> void:
	_rng.seed = value


## Exactly start_frozen BLUE apples of the board are frozen, start_stones apples are
## stones and start_worms worms join apples in different rows and columns, and there is
## still a move. Returns null if the size is not positive, there are no colors to use, or
## no suitable board was found in max_attempts.
func generate(width: int, height: int, available_colors: Array[Tile.AppleColor],
		start_frozen: int = 0, start_stones: int = 0, start_worms: int = 0) -> BoardModel:
	if width <= 0 or height <= 0 or available_colors.is_empty():
		return null
	for attempt: int in max_attempts:
		var board: BoardModel = _create_random_board(width, height, available_colors)
		if board == null or not MatchFinder.find_matches(board).is_empty() or not _freeze(board, start_frozen):
			continue
		if not _add_stones(board, start_stones) or not _add_worms(board, start_worms):
			continue
		if MoveSystem.has_possible_move(board):
			return board
	push_warning("BoardGenerator: no suitable %dx%d board with %d colors in %d attempts"
			% [width, height, available_colors.size(), max_attempts])
	return null


## A new apple for an empty cell: NORMAL, maybe frozen. There must be at least one color.
func create_random_tile(available_colors: Array[Tile.AppleColor]) -> Tile:
	var tile: Tile = _create_random_apple(available_colors)
	if stone_spawn_rate > 0.0 and _rng.randf() < stone_spawn_rate:
		return Tile.new(tile.color, Tile.TileKind.STONE)
	if frozen_blue_chance > 0.0 and tile.can_freeze():
		tile.frozen = _rng.randf() < frozen_blue_chance
	return tile


func _create_random_apple(available_colors: Array[Tile.AppleColor]) -> Tile:
	var index: int = _rng.randi_range(0, available_colors.size() - 1)
	return Tile.new(available_colors[index])


## Fills the board cell by cell, each with a random color that makes no group with the
## apples already placed. A board without ready-made groups comes out almost at once, also
## where a fully random board would almost never be one (few colors on a large board).
## Null in the rare case that some cell has no such color left.
func _create_random_board(width: int, height: int,
		available_colors: Array[Tile.AppleColor]) -> BoardModel:
	var board: BoardModel = BoardModel.new(width, height)
	var order: Array[Tile.AppleColor] = available_colors.duplicate()
	for row: int in height:
		for col: int in width:
			_shuffle(order)
			var placed: bool = false
			for color: Tile.AppleColor in order:
				if _group_size(board, Vector2i(col, row), color) < MatchFinder.MIN_GROUP_SIZE:
					board.set_tile(col, row, Tile.new(color))
					placed = true
					break
			if not placed:
				return null
	return board


## How many apples of the color would be connected if it were put in the cell.
func _group_size(board: BoardModel, cell: Vector2i, color: Tile.AppleColor) -> int:
	var seen: Dictionary[Vector2i, bool] = {cell: true}
	var queue: Array[Vector2i] = [cell]
	while not queue.is_empty() and seen.size() < MatchFinder.MIN_GROUP_SIZE:
		var current: Vector2i = queue.pop_back()
		for direction: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var next: Vector2i = current + direction
			var tile: Tile = board.get_tile(next.x, next.y) if board.is_inside(next.x, next.y) else null
			if tile != null and tile.color == color and not seen.has(next):
				seen[next] = true
				queue.append(next)
	return seen.size()


func _shuffle(list: Array) -> void:
	for i: int in range(list.size() - 1, 0, -1):
		var j: int = _rng.randi_range(0, i)
		var swap: Variant = list[i]
		list[i] = list[j]
		list[j] = swap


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


## Turns random plain apples into stones. A stone matches nothing, so no group appears.
func _add_stones(board: BoardModel, count: int) -> bool:
	var cells: Array[Vector2i] = _cells_where(board, func(tile: Tile) -> bool: return tile.is_plain())
	if cells.size() < count:
		return false
	for i: int in count:
		var cell: Vector2i = cells.pop_at(_rng.randi_range(0, cells.size() - 1))
		board.set_tile(cell.x, cell.y, Tile.new(board.get_tile(cell.x, cell.y).color, Tile.TileKind.STONE))
	return true


## Joins random apples that may carry a worm, two by two, never in the same row or column.
func _add_worms(board: BoardModel, count: int) -> bool:
	for i: int in count:
		var cells: Array[Vector2i] = _cells_where(board, func(tile: Tile) -> bool: return tile.can_carry_worm())
		var joined: bool = false
		for attempt: int in 50:
			if cells.size() < 2:
				break
			var a: Vector2i = cells[_rng.randi_range(0, cells.size() - 1)]
			var b: Vector2i = cells[_rng.randi_range(0, cells.size() - 1)]
			if a.x == b.x or a.y == b.y:
				continue
			if board.add_worm(board.get_tile(a.x, a.y), board.get_tile(b.x, b.y)) != null:
				joined = true
				break
		if not joined:
			return false
	return true


func _cells_where(board: BoardModel, accepts: Callable) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for row: int in board.get_height():
		for col: int in board.get_width():
			var tile: Tile = board.get_tile(col, row)
			if tile != null and accepts.call(tile):
				cells.append(Vector2i(col, row))
	return cells


## A seed for the next attempt, drawn from this generator: the same seed before gives the
## same seeds after.
func next_seed() -> int:
	return _rng.randi_range(1, 0x7fffffff)
