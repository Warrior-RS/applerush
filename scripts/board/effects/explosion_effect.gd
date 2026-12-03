class_name ExplosionEffect
extends SuperEffect
## RED: the 3x3 square around the SUPER apple, with everything in it.


func get_cells(board: BoardModel, super_cell: Vector2i) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for row: int in range(super_cell.y - 1, super_cell.y + 2):
		for col: int in range(super_cell.x - 1, super_cell.x + 2):
			if board.is_inside(col, row):
				cells.append(Vector2i(col, row))
	return cells
