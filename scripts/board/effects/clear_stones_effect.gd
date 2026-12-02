class_name ClearStonesEffect
extends SuperEffect
## BEIGE: every stone of the board.


func get_cells(board: BoardModel, _super_cell: Vector2i) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for row: int in board.get_height():
		for col: int in board.get_width():
			var tile: Tile = board.get_tile(col, row)
			if tile != null and tile.kind == Tile.TileKind.STONE:
				cells.append(Vector2i(col, row))
	return cells
