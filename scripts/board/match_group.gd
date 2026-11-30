class_name MatchGroup
extends RefCounted
## One connected area of same-colored apples.

var color: Tile.AppleColor
var cells: Array[Vector2i]  # (col, row), every cell once


func _init(group_color: Tile.AppleColor, group_cells: Array[Vector2i]) -> void:
	color = group_color
	cells = group_cells


func size() -> int:
	return cells.size()


## The smallest row, then the smallest column.
func top_left() -> Vector2i:
	var result: Vector2i = cells[0]
	for cell: Vector2i in cells:
		if cell.y < result.y or (cell.y == result.y and cell.x < result.x):
			result = cell
	return result
