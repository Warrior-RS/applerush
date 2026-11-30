class_name MatchFinder
extends RefCounted
## Finds groups of 3+ same-colored apples touching by sides.
## Diagonals do not connect and the board does not wrap around its edges.
## Tile kind is ignored: a SUPER apple matches as an apple of its color.

const MIN_GROUP_SIZE: int = 3
const DIRECTIONS: Array[Vector2i] = [
	Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT,
]


## Returns groups ordered by their first cell: top to bottom, then left to right.
static func find_matches(board: BoardModel) -> Array[MatchGroup]:
	var groups: Array[MatchGroup] = []
	var visited: Dictionary[Vector2i, bool] = {}
	for row: int in board.get_height():
		for col: int in board.get_width():
			var start: Vector2i = Vector2i(col, row)
			var tile: Tile = board.get_tile(col, row)
			if tile == null or visited.has(start):
				continue
			var cells: Array[Vector2i] = _flood_fill(board, start, tile.color, visited)
			if cells.size() >= MIN_GROUP_SIZE:
				groups.append(MatchGroup.new(tile.color, cells))
	return groups


## Breadth-first search. Marks every cell of the area in visited.
static func _flood_fill(board: BoardModel, start: Vector2i, color: Tile.AppleColor,
		visited: Dictionary[Vector2i, bool]) -> Array[Vector2i]:
	var cells: Array[Vector2i] = [start]
	visited[start] = true
	var next: int = 0
	while next < cells.size():
		for direction: Vector2i in DIRECTIONS:
			var neighbor: Vector2i = cells[next] + direction
			if visited.has(neighbor):
				continue
			# get_tile returns null outside the board, so edges never wrap.
			var tile: Tile = board.get_tile(neighbor.x, neighbor.y)
			if tile != null and tile.color == color:
				visited[neighbor] = true
				cells.append(neighbor)
		next += 1
	return cells
