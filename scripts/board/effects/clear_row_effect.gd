class_name ClearRowEffect
extends SuperEffect
## BROWN: the whole row of the SUPER apple, except stones.


func get_cells(board: BoardModel, super_cell: Vector2i) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for col: int in board.get_width():
		var tile: Tile = board.get_tile(col, super_cell.y)
		if tile == null or tile.kind != Tile.TileKind.STONE:
			cells.append(Vector2i(col, super_cell.y))
	return cells
