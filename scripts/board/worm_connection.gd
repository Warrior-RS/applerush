class_name WormConnection
extends RefCounted
## Joins two apples, however far apart. BoardModel keeps all connections of a board and is
## the only one to make and remove them.
##
## The ends are apples, not cells, so a connection follows them wherever they move. An
## apple knows only the ID of its connection, so nothing is kept alive in a circle.

static var _last_id: int = 0

## Unique among all connections of this run, unless it was loaded with an ID of its own.
var id: int
var source: Tile
var target: Tile


func _init(worm_id: int, source_tile: Tile, target_tile: Tile) -> void:
	id = worm_id
	source = source_tile
	target = target_tile


static func new_id() -> int:
	_last_id += 1
	return _last_id


## Keeps new IDs away from a loaded one.
static func reserve_id(worm_id: int) -> void:
	_last_id = maxi(_last_id, worm_id)


func has_end(tile: Tile) -> bool:
	return tile == source or tile == target


## The other end, or null if the tile is not an end.
func other_end(tile: Tile) -> Tile:
	if tile == source:
		return target
	return source if tile == target else null
