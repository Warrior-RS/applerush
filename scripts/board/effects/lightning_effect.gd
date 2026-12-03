class_name LightningEffect
extends SuperEffect
## GOLD: lightning bolts into random cells that nothing has hit yet. Most of them look for
## debuffs; a bolt that finds none goes to a plain apple.

const BOLTS: int = 5
const DEBUFF_BOLTS: int = 4


func resolve(system: SuperSystem, board: BoardModel, _super_cell: Vector2i) -> void:
	for bolt: int in BOLTS:
		# Chosen anew for every bolt: one bolt may take the worm of two apples.
		var targets: Array[Vector2i] = []
		if bolt < DEBUFF_BOLTS:
			targets = _find_targets(system, board, true)
		if targets.is_empty():
			targets = _find_targets(system, board, false)
		if targets.is_empty():
			return
		system.hit(board, system.take_random(targets))


func _find_targets(system: SuperSystem, board: BoardModel, debuffed: bool) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for row: int in board.get_height():
		for col: int in board.get_width():
			var tile: Tile = board.get_tile(col, row)
			if tile == null or system.is_doomed(Vector2i(col, row)):
				continue
			var has_worm: bool = (tile.worm_id != Tile.NO_WORM
					and not system.is_worm_doomed(board, tile.worm_id))
			var is_debuff: bool = tile.kind == Tile.TileKind.STONE or tile.frozen or has_worm
			if is_debuff == debuffed and (debuffed or tile.kind == Tile.TileKind.NORMAL):
				cells.append(Vector2i(col, row))
	return cells
