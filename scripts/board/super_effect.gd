class_name SuperEffect
extends RefCounted
## What a SUPER apple of one color does when it is activated. One subclass per ability.
##
## An ability that only clears cells overrides get_cells(). One that does something else
## overrides resolve() and tells SuperSystem about it; an effect never changes the board.


func get_cells(_board: BoardModel, _super_cell: Vector2i) -> Array[Vector2i]:
	return []


func resolve(system: SuperSystem, board: BoardModel, super_cell: Vector2i) -> void:
	for cell: Vector2i in get_cells(board, super_cell):
		system.hit(board, cell)
