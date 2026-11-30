class_name BoardResolver
extends RefCounted
## Changes the board after a valid move: removal, SUPER apples, gravity, new apples,
## and again while there are groups.
##
## Each phase is a separate call, so that the view can show them one by one:
##     var more: bool = resolver.begin(board, colors)
##     while more:
##         resolver.remove_matches()
##         resolver.refill()
##         more = resolver.advance()
## resolve_all() does the same at once.

## Passed as drag_cell when no tile was dragged.
const NO_CELL: Vector2i = Vector2i(-1, -1)

const DEFAULT_MAX_CASCADE_STEPS: int = 100
const SUPER_MIN_GROUP_SIZE: int = 4

## Protection against an endless loop: the last cascade_step that may be played.
var max_cascade_steps: int = DEFAULT_MAX_CASCADE_STEPS
## Colors whose groups of 4+ make a SUPER. Only LIME is supported.
var supers_enabled: Array[Tile.AppleColor] = [Tile.AppleColor.LIME]
## Prints every step.
var diagnostics: bool = false

## 0 for the groups of the player's move, 1 for the first automatic ones, and so on.
var cascade_step: int = 0
## Groups of the current step; empty when the board is stable.
var matches: Array[MatchGroup] = []
## Cells where the current step put new SUPER apples.
var created_supers: Array[Vector2i] = []
## Cells of the old SUPER apples that worked in the current step.
var activated_supers: Array[Vector2i] = []
## Cells cleared in the current step only by SUPER effects, without those of the groups.
var effect_cells: Array[Vector2i] = []
## The loop was stopped by max_cascade_steps, so the board still has groups.
var limit_reached: bool = false

var _generator: BoardGenerator
var _board: BoardModel
var _available_colors: Array[Tile.AppleColor] = []
var _drag_cell: Vector2i = NO_CELL


## The generator supplies the new apples.
func _init(generator: BoardGenerator) -> void:
	_generator = generator


## Forgets the board and everything about the last move.
func reset() -> void:
	_board = null
	_drag_cell = NO_CELL
	cascade_step = 0
	matches = []
	created_supers = []
	activated_supers = []
	effect_cells = []
	limit_reached = false


## Starts with the groups now on the board. Returns false if there are none.
## drag_cell is where the tile grabbed by the player is after the move.
func begin(board: BoardModel, available_colors: Array[Tile.AppleColor],
		drag_cell: Vector2i = NO_CELL) -> bool:
	reset()
	_board = board
	_available_colors = available_colors
	_drag_cell = drag_cell
	matches = MatchFinder.find_matches(_board)
	return not matches.is_empty()


## Removes the groups of the current step and everything their SUPER apples clear,
## then puts new SUPER apples. A new one is never cleared or used by its own step.
func remove_matches() -> void:
	created_supers = _find_new_supers()
	activated_supers = _find_active_supers()
	var group_cells: Array[Vector2i] = get_cells_to_remove(matches)
	effect_cells = _find_effect_cells(group_cells)
	if diagnostics:
		print(_describe_step())
	remove_cells(_board, group_cells)
	remove_cells(_board, effect_cells)
	for cell: Vector2i in created_supers:
		_board.set_tile(cell.x, cell.y, Tile.new(Tile.AppleColor.LIME, Tile.TileKind.SUPER))


## Gravity and new apples of the current step.
func refill() -> void:
	apply_gravity(_board)
	fill_empty_cells(_board, _available_colors)


## Looks for the next step. Returns false if the board is stable or the limit is reached.
func advance() -> bool:
	matches = MatchFinder.find_matches(_board)
	if matches.is_empty():
		if diagnostics:
			print("BoardResolver: stable, cascades: %d" % cascade_step)
		return false
	if cascade_step >= max_cascade_steps:
		limit_reached = true
		push_error("BoardResolver: stopped after %d cascades, groups left: %d\n%s"
				% [cascade_step, matches.size(), _board.to_debug_string()])
		return false
	cascade_step += 1
	return true


## Plays the whole loop at once. Returns true if the board ended stable.
func resolve_all(board: BoardModel, available_colors: Array[Tile.AppleColor],
		drag_cell: Vector2i = NO_CELL) -> bool:
	var more: bool = begin(board, available_colors, drag_cell)
	while more:
		remove_matches()
		refill()
		more = advance()
	return not limit_reached


## One for every LIME group of 4+: in the dragged cell if the group has it (only for
## the move itself, not for cascades), otherwise in the top-left cell of the group.
func _find_new_supers() -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	if Tile.AppleColor.LIME not in supers_enabled:
		return cells
	for group: MatchGroup in matches:
		if group.color != Tile.AppleColor.LIME or group.size() < SUPER_MIN_GROUP_SIZE:
			continue
		if cascade_step == 0 and _drag_cell in group.cells:
			cells.append(_drag_cell)
		else:
			cells.append(group.top_left())
	return cells


func _find_active_supers() -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for group: MatchGroup in matches:
		if group.color != Tile.AppleColor.LIME:
			continue
		for cell: Vector2i in group.cells:
			if _board.get_tile(cell.x, cell.y).kind == Tile.TileKind.SUPER:
				cells.append(cell)
	return cells


## The columns of the active SUPER apples. Other SUPER apples hit here would clear
## this same column, so they need no own effect.
func _find_effect_cells(group_cells: Array[Vector2i]) -> Array[Vector2i]:
	var found: Dictionary[Vector2i, bool] = {}
	for super_cell: Vector2i in activated_supers:
		for row: int in _board.get_height():
			var cell: Vector2i = Vector2i(super_cell.x, row)
			if _board.get_tile(cell.x, cell.y) != null and cell not in group_cells:
				found[cell] = true
	var cells: Array[Vector2i] = []
	cells.assign(found.keys())
	return cells


func _describe_step() -> String:
	var groups: PackedStringArray = []
	for group: MatchGroup in matches:
		groups.append("%s x%d" % [Tile.AppleColor.find_key(group.color), group.size()])
	var text: String = "BoardResolver: cascade_step %d, groups: %s" % [
			cascade_step, ", ".join(groups)]
	if not activated_supers.is_empty():
		text += ", SUPER used: %s" % [activated_supers]
	if not created_supers.is_empty():
		text += ", SUPER created: %s" % [created_supers]
	return text


## Cells of all groups, each once.
func get_cells_to_remove(groups: Array[MatchGroup]) -> Array[Vector2i]:
	var unique: Dictionary[Vector2i, bool] = {}
	for group: MatchGroup in groups:
		for cell: Vector2i in group.cells:
			unique[cell] = true
	var cells: Array[Vector2i] = []
	cells.assign(unique.keys())
	return cells


func remove_cells(board: BoardModel, cells: Array[Vector2i]) -> void:
	for cell: Vector2i in cells:
		board.set_tile(cell.x, cell.y, null)


## In every column tiles fall as low as possible and keep their vertical order.
func apply_gravity(board: BoardModel) -> void:
	for col: int in board.get_width():
		var target_row: int = board.get_height() - 1
		for row: int in range(board.get_height() - 1, -1, -1):
			var tile: Tile = board.get_tile(col, row)
			if tile == null:
				continue
			if row != target_row:
				board.set_tile(col, target_row, tile)
				board.set_tile(col, row, null)
			target_row -= 1


## Puts a random NORMAL apple of the available colors into every empty cell.
## After gravity these are the top cells of the columns.
func fill_empty_cells(board: BoardModel, available_colors: Array[Tile.AppleColor]) -> void:
	for row: int in board.get_height():
		for col: int in board.get_width():
			if board.get_tile(col, row) == null:
				board.set_tile(col, row, _generator.create_random_tile(available_colors))
