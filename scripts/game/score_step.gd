class_name ScoreStep
extends RefCounted
## What one resolve step destroyed: the only record the score of the step is made from.
##
## Every tile is registered by its Tile.id when it leaves the board, so a tile that is in a
## group and also hit by a SUPER, or hit by two SUPER apples, or shared by two groups as a
## CYAN wildcard, is counted once. A tile of a group is always a group apple, even if an
## effect also reached it. A worm is counted once, however many of its ends go.
##
## Points of the step (ScoreSystem.points_for):
##     group apples * apple + bonuses of the groups by their size
##     + apples removed only by effects * apple_removed_by_super
##     + debuffs * debuff_removed               (a stone is a debuff, not an apple)
##     then * (1 + cascade_factor * cascade_step), a fraction rounded up.

enum Source { GROUP, EFFECT }

## 0 for the groups of the player's move, then 1, 2, ...
var cascade_step: int = 0
## The groups of the step, for the bonuses by size.
var groups: Array[MatchGroup] = []

var _sources: Dictionary[int, Source] = {}
var _stones: Dictionary[int, bool] = {}
var _ice: Dictionary[int, bool] = {}
var _worms: Dictionary[int, bool] = {}


func _init(step: int = 0, step_groups: Array[MatchGroup] = []) -> void:
	cascade_step = step
	groups = step_groups.duplicate()


## Registers a tile leaving the board. Returns false if it was already registered. A
## group registration turns an effect one into a group one, never the other way.
func register_tile(tile: Tile, source: Source) -> bool:
	if _sources.has(tile.id):
		if source == Source.GROUP:
			_sources[tile.id] = Source.GROUP
		return false
	_sources[tile.id] = source
	if tile.kind == Tile.TileKind.STONE:
		_stones[tile.id] = true
	elif tile.frozen:
		_ice[tile.id] = true
	return true


## Returns false if the worm was already registered.
func register_worm(worm_id: int) -> bool:
	if worm_id == Tile.NO_WORM or _worms.has(worm_id):
		return false
	_worms[worm_id] = true
	return true


func has_tile(tile_id: int) -> bool:
	return _sources.has(tile_id)


## Apples (not stones) registered from the source.
func count_apples(source: Source) -> int:
	var result: int = 0
	for id: int in _sources:
		if _sources[id] == source and not _stones.has(id):
			result += 1
	return result


## Stones, pieces of ice and worms.
func count_debuffs() -> int:
	return _stones.size() + _ice.size() + _worms.size()


func count_tiles() -> int:
	return _sources.size()
