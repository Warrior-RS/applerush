class_name RemoveWormsEffect
extends SuperEffect
## GREEN: every worm of the board. Their apples stay.


func resolve(system: SuperSystem, board: BoardModel, _super_cell: Vector2i) -> void:
	for worm: WormConnection in board.get_worms():
		system.doom_worm(worm.id)
