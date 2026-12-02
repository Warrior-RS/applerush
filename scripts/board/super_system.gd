class_name SuperSystem
extends RefCounted
## Everything common to SUPER apples of any color: when one is created and where,
## which effect belongs to a color, and which apples are activated in a step.
##
## One resolve cycle (from a match to the gravity after it), driven by BoardResolver:
##     begin_step()               forgets the activations of the previous cycle
##     plan_creations()           before removal, while the old SUPER apples are in place
##     activate_groups()          puts the old SUPER apples of the groups into the queue
##     resolve_wave()             while has_pending(): runs the queued effects; a SUPER
##                                apple they hit goes to the end of the queue
##     take_hit_cells()           the cells to clear
##     notify_destroyed()         for every SUPER apple removed from the board
##     create()                   after removal, so that a new SUPER apple can be neither
##                                queued nor cleared by the step that made it
##
## The board does not change until the queue is empty, so every effect of a chain sees
## the same board. A chain is a loop over the queue, not a recursion, and it always ends:
## an apple enters the queue at most once in a cycle.

## Reports a new SUPER apple already standing on the board: created or converted.
signal super_created(tile: Tile, cell: Vector2i)
## Reports a SUPER apple whose effect is being resolved. It is destroyed later in the
## same step, after the whole chain.
signal super_activated(tile: Tile, cell: Vector2i)
## Follows super_activated: what the effect has hit and nothing had hit before it.
signal super_effect_resolved(tile: Tile, cell: Vector2i, hit_cells: Array[Vector2i])
## Reports a SUPER apple that has left the board, activated or not.
signal super_destroyed(tile: Tile, cell: Vector2i)

## Position that is in no group.
const NO_CELL: Vector2i = Vector2i(-1, -1)
const MIN_GROUP_SIZE: int = 4

## Colors that have an ability in the game. A new ability is one more line here.
const DEFAULT_EFFECTS: Dictionary[Tile.AppleColor, GDScript] = {
	Tile.AppleColor.LIME: preload("res://scripts/board/effects/clear_column_effect.gd"),
	Tile.AppleColor.BROWN: preload("res://scripts/board/effects/clear_row_effect.gd"),
	Tile.AppleColor.RED: preload("res://scripts/board/effects/explosion_effect.gd"),
	Tile.AppleColor.BLUE: preload("res://scripts/board/effects/clear_blue_effect.gd"),
	Tile.AppleColor.BEIGE: preload("res://scripts/board/effects/clear_stones_effect.gd"),
	Tile.AppleColor.GREEN: preload("res://scripts/board/effects/remove_worms_effect.gd"),
	Tile.AppleColor.CYAN: preload("res://scripts/board/effects/wildcard_effect.gd"),
	Tile.AppleColor.PURPLE: preload("res://scripts/board/effects/magic_effect.gd"),
	Tile.AppleColor.GOLD: preload("res://scripts/board/effects/lightning_effect.gd"),
}

## Colors whose groups make SUPER apples and that a conversion may choose. Existing SUPER
## apples work regardless of it. A level sets its own list.
var enabled_colors: Array[Tile.AppleColor] = [Tile.AppleColor.LIME]
## Source of every random choice of the abilities.
var rng: RandomNumberGenerator = RandomNumberGenerator.new()

var _effects: Dictionary[Tile.AppleColor, SuperEffect] = {}
var _queue: Array[Activation] = []
# Runtime IDs of the apples queued or already resolved in this cycle.
var _activated_this_cycle: Dictionary[int, bool] = {}
# Cells of the resolved activations, in order.
var _activated_cells: Array[Vector2i] = []
var _hit_cells: Dictionary[Vector2i, bool] = {}
var _group_cells: Dictionary[Vector2i, bool] = {}
var _doomed_worms: Dictionary[int, bool] = {}
var _pending_conversions: int = 0


## An apple waiting for its effect, with the cell it was activated in.
class Activation extends RefCounted:
	var tile: Tile
	var cell: Vector2i

	func _init(activated_tile: Tile, activated_cell: Vector2i) -> void:
		tile = activated_tile
		cell = activated_cell


## A SUPER apple that will be created in this step.
class Creation extends RefCounted:
	var color: Tile.AppleColor
	var cell: Vector2i

	func _init(super_color: Tile.AppleColor, super_cell: Vector2i) -> void:
		color = super_color
		cell = super_cell


func _init() -> void:
	for color: Tile.AppleColor in DEFAULT_EFFECTS:
		register_effect(color, DEFAULT_EFFECTS[color].new())
	RandomSeed.seed_rng(rng)


## Makes the random choices reproducible.
func set_seed(value: int) -> void:
	rng.seed = value


## Adds or replaces the ability of a color.
func register_effect(color: Tile.AppleColor, effect: SuperEffect) -> void:
	_effects[color] = effect


func unregister_effect(color: Tile.AppleColor) -> void:
	_effects.erase(color)


func has_effect(color: Tile.AppleColor) -> bool:
	return _effects.has(color)


func begin_step() -> void:
	_queue.clear()
	_activated_this_cycle.clear()
	_activated_cells = []
	_hit_cells.clear()
	_group_cells.clear()
	_doomed_worms.clear()
	_pending_conversions = 0


## One creation for every group that is large enough, in the order of the groups.
## drag_cell is NO_CELL in cascades.
func plan_creations(board: BoardModel, groups: Array[MatchGroup],
		drag_cell: Vector2i) -> Array[Creation]:
	var creations: Array[Creation] = []
	for group: MatchGroup in groups:
		if group.size() < MIN_GROUP_SIZE:
			continue
		if group.color in enabled_colors and has_effect(group.color):
			creations.append(Creation.new(group.color, choose_cell(board, group, drag_cell)))
	return creations


## The cell of the only old SUPER apple of the group; otherwise (none or several) the
## dragged apple, if it is in the group; otherwise the top-left cell of the group.
## Wildcards of another color do not take part, so two groups never choose one cell.
func choose_cell(board: BoardModel, group: MatchGroup, drag_cell: Vector2i) -> Vector2i:
	var old_supers: Array[Vector2i] = find_supers(board, group)
	if old_supers.size() == 1:
		return old_supers[0]
	var own: MatchGroup = _without_wildcards(board, group)
	if drag_cell in own.cells:
		return drag_cell
	return own.top_left()


## Cells of the SUPER apples of the color of the group, in the order of its cells.
func find_supers(board: BoardModel, group: MatchGroup) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for cell: Vector2i in _without_wildcards(board, group).cells:
		if board.get_tile(cell.x, cell.y).kind == Tile.TileKind.SUPER:
			cells.append(cell)
	return cells


## Queues every SUPER apple of the groups, wildcards included.
func activate_groups(board: BoardModel, groups: Array[MatchGroup]) -> void:
	for group: MatchGroup in groups:
		for cell: Vector2i in group.cells:
			_group_cells[cell] = true
	for group: MatchGroup in groups:
		for cell: Vector2i in group.cells:
			activate(board.get_tile(cell.x, cell.y), cell)


func _without_wildcards(board: BoardModel, group: MatchGroup) -> MatchGroup:
	var cells: Array[Vector2i] = []
	for cell: Vector2i in group.cells:
		if board.get_tile(cell.x, cell.y).color == group.color:
			cells.append(cell)
	return MatchGroup.new(group.color, cells)


## Queues one apple. Returns false if it is not a SUPER apple with an ability or has
## already been activated in this cycle.
func activate(tile: Tile, cell: Vector2i) -> bool:
	if tile == null or tile.kind != Tile.TileKind.SUPER or not has_effect(tile.color):
		return false
	if _activated_this_cycle.has(tile.id):
		return false
	_activated_this_cycle[tile.id] = true
	_queue.append(Activation.new(tile, cell))
	return true


func has_pending() -> bool:
	return not _queue.is_empty()


## Runs the effects that are in the queue now, first in first out. SUPER apples they hit
## wait for the next wave.
func resolve_wave(board: BoardModel) -> void:
	var wave_size: int = _queue.size()
	for i: int in wave_size:
		# A listener of super_activated may have started over.
		if _queue.is_empty():
			return
		_resolve_first(board)


## Runs the whole queue, chains included. Returns the cells hit, each once.
func resolve_activations(board: BoardModel) -> Array[Vector2i]:
	while has_pending():
		resolve_wave(board)
	return take_hit_cells()


## Cells of the SUPER apples resolved in this cycle, in the order of their activation.
func get_activated_cells() -> Array[Vector2i]:
	return _activated_cells.duplicate()


## Cells hit so far in this cycle, each once.
func get_hit_cells() -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	cells.assign(_hit_cells.keys())
	return cells


## The same, and forgets them.
func take_hit_cells() -> Array[Vector2i]:
	var cells: Array[Vector2i] = get_hit_cells()
	_hit_cells.clear()
	return cells


func _resolve_first(board: BoardModel) -> void:
	var activation: Activation = _queue.pop_front()
	_activated_cells.append(activation.cell)
	var hit_before: int = _hit_cells.size()
	_effects[activation.tile.color].resolve(self, board, activation.cell)
	var new_cells: Array[Vector2i] = get_hit_cells().slice(hit_before)
	super_activated.emit(activation.tile, activation.cell)
	super_effect_resolved.emit(activation.tile, activation.cell, new_cells)


# What an effect may do, see SuperEffect.resolve().

## Marks the cell for removal; a SUPER apple in it joins the queue.
func hit(board: BoardModel, cell: Vector2i) -> void:
	if not board.is_inside(cell.x, cell.y):
		return
	_hit_cells[cell] = true
	activate(board.get_tile(cell.x, cell.y), cell)


## Marks a worm for removal without touching its apples.
func doom_worm(worm_id: int) -> void:
	_doomed_worms[worm_id] = true


## Asks for random apples to become SUPER when the chain is over.
func request_conversions(count: int) -> void:
	_pending_conversions += count


## True if the cell is already going to be removed in this cycle.
func is_doomed(cell: Vector2i) -> bool:
	return _group_cells.has(cell) or _hit_cells.has(cell)


## True if the worm is already going to disappear in this cycle.
func is_worm_doomed(board: BoardModel, worm_id: int) -> bool:
	if _doomed_worms.has(worm_id):
		return true
	for cell: Vector2i in _group_cells.keys() + _hit_cells.keys():
		var tile: Tile = board.get_tile(cell.x, cell.y)
		if tile != null and tile.worm_id == worm_id:
			return true
	return false


# The end of a cycle, used by BoardResolver.

func take_doomed_worms() -> Array[int]:
	var ids: Array[int] = []
	ids.assign(_doomed_worms.keys())
	_doomed_worms.clear()
	return ids


## Turns the requested number of random apples left on the board into SUPER apples of
## their colors. They keep their IDs and, as the queue is over, do not work in this cycle.
func convert_apples(board: BoardModel) -> Array[Vector2i]:
	var candidates: Array[Vector2i] = []
	for row: int in board.get_height():
		for col: int in board.get_width():
			var tile: Tile = board.get_tile(col, row)
			if tile != null and tile.is_plain() and tile.color in enabled_colors and has_effect(tile.color):
				candidates.append(Vector2i(col, row))
	var converted: Array[Vector2i] = []
	while _pending_conversions > 0 and not candidates.is_empty():
		_pending_conversions -= 1
		var cell: Vector2i = take_random(candidates)
		converted.append(cell)
		var tile: Tile = board.get_tile(cell.x, cell.y)
		tile.kind = Tile.TileKind.SUPER
		super_created.emit(tile, cell)
	_pending_conversions = 0
	return converted


## Removes and returns a random element.
func take_random(cells: Array[Vector2i]) -> Vector2i:
	return cells.pop_at(rng.randi_range(0, cells.size() - 1))


## Puts a new SUPER apple on the board.
func create(board: BoardModel, creation: Creation) -> Tile:
	var tile: Tile = Tile.new(creation.color, Tile.TileKind.SUPER)
	board.set_tile(creation.cell.x, creation.cell.y, tile)
	super_created.emit(tile, creation.cell)
	return tile


## Must be called for every tile taken off the board; ignores those that are not SUPER.
func notify_destroyed(tile: Tile, cell: Vector2i) -> void:
	if tile != null and tile.kind == Tile.TileKind.SUPER:
		super_destroyed.emit(tile, cell)
