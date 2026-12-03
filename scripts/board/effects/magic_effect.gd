class_name MagicEffect
extends SuperEffect
## PURPLE: turns random plain apples that survive the chain into SUPER apples.

const CONVERSIONS: int = 5


func resolve(system: SuperSystem, _board: BoardModel, _super_cell: Vector2i) -> void:
	system.request_conversions(CONVERSIONS)
