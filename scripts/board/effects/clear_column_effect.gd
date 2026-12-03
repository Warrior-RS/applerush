class_name ClearColumnEffect
extends SuperEffect
## LIME: the whole column of the SUPER apple, except stones.


func get_cells(board: BoardModel, super_cell: Vector2i) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for row: int in board.get_height():
		var tile: Tile = board.get_tile(super_cell.x, row)
		if tile == null or tile.kind != Tile.TileKind.STONE:
			cells.append(Vector2i(super_cell.x, row))
	return cells
