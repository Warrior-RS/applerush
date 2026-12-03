class_name MatchFinder
extends RefCounted
## Finds groups of 3+ same-colored apples touching by sides.
## Diagonals do not connect and the board does not wrap around its edges.
## A SUPER apple matches as an apple of its color. A CYAN SUPER matches any color, so it
## may be in several groups at once, but a group needs a real apple of its color.
## A STONE matches nothing. Ice does not matter.

const MIN_GROUP_SIZE: int = 3
const DIRECTIONS: Array[Vector2i] = [
	Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT,
]


## Returns groups ordered by their first real apple: top to bottom, then left to right.
static func find_matches(board: BoardModel) -> Array[MatchGroup]:
	var groups: Array[MatchGroup] = []
	var visited: Dictionary[Vector2i, bool] = {}
	for row: int in board.get_height():
		for col: int in board.get_width():
			var start: Vector2i = Vector2i(col, row)
			var tile: Tile = board.get_tile(col, row)
			if tile == null or tile.kind == Tile.TileKind.STONE or visited.has(start):
				continue
			var cells: Array[Vector2i] = _flood_fill(board, start, tile.color, visited)
			if cells.size() >= MIN_GROUP_SIZE:
				groups.append(MatchGroup.new(tile.color, cells))
	return groups


## True for a CYAN SUPER, which stands for an apple of any color.
static func is_wildcard(tile: Tile) -> bool:
	return tile.kind == Tile.TileKind.SUPER and tile.color == Tile.AppleColor.CYAN


## Breadth-first search. Marks every real apple of the area in visited; wildcards stay
## free for other groups.
static func _flood_fill(board: BoardModel, start: Vector2i, color: Tile.AppleColor,
		visited: Dictionary[Vector2i, bool]) -> Array[Vector2i]:
	var cells: Array[Vector2i] = [start]
	var seen: Dictionary[Vector2i, bool] = {start: true}
	visited[start] = true
	var next: int = 0
	while next < cells.size():
		for direction: Vector2i in DIRECTIONS:
			var neighbor: Vector2i = cells[next] + direction
			if seen.has(neighbor):
				continue
			# get_tile returns null outside the board, so edges never wrap.
			var tile: Tile = board.get_tile(neighbor.x, neighbor.y)
			if tile == null or tile.kind == Tile.TileKind.STONE:
				continue
			if tile.color == color:
				visited[neighbor] = true
			elif not is_wildcard(tile):
				continue
			seen[neighbor] = true
			cells.append(neighbor)
		next += 1
	return cells
