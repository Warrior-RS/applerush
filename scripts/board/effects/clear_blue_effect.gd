class_name ClearBlueEffect
extends SuperEffect
## BLUE: every BLUE apple of the board: normal, frozen and SUPER.


func get_cells(board: BoardModel, _super_cell: Vector2i) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for row: int in board.get_height():
		for col: int in board.get_width():
			var tile: Tile = board.get_tile(col, row)
			if tile == null or tile.kind == Tile.TileKind.STONE:
				continue
			if tile.color == Tile.AppleColor.BLUE:
				cells.append(Vector2i(col, row))
	return cells
