class_name BoardResolver
extends RefCounted
## Changes the board after a valid move: removal, SUPER apples, gravity, new apples,
## and again while there are groups.
##
## Each phase is a separate call, so that the view can show them one by one:
##     var more: bool = resolver.begin(board, colors)
##     while more:
##         resolver.start_removal()
##         while resolver.has_pending_supers():
##             resolver.resolve_supers()
##         resolver.finish_removal()
##         resolver.refill()
##         more = resolver.advance()
## remove_matches() is everything from start_removal() to finish_removal() at once,
## resolve_all() is the whole loop.

## Passed as drag_cell when no tile was dragged.
const NO_CELL: Vector2i = SuperSystem.NO_CELL

const DEFAULT_MAX_CASCADE_STEPS: int = 100

## Protection against an endless loop: the last cascade_step that may be played.
var max_cascade_steps: int = DEFAULT_MAX_CASCADE_STEPS
var super_system: SuperSystem = SuperSystem.new()
## Prints every step.
var diagnostics: bool = false

## 0 for the groups of the player's move, 1 for the first automatic ones, and so on.
var cascade_step: int = 0
## Groups of the current step; empty when the board is stable.
var matches: Array[MatchGroup] = []
## Cells where the current step put new SUPER apples.
var created_supers: Array[Vector2i] = []
## Cells of the old SUPER apples that worked in the current step, in that order:
## first those of the groups, then those reached by the chain.
var activated_supers: Array[Vector2i] = []
## Cells cleared in the current step only by SUPER effects, without those of the groups.
var effect_cells: Array[Vector2i] = []
## Cells emptied by the current step; some of them already have a new SUPER.
var removed_cells: Array[Vector2i] = []
## Where the gravity of the current step moved tiles: from -> to.
var falls: Dictionary[Vector2i, Vector2i] = {}
## Cells filled with new apples by the current step.
var spawned_cells: Array[Vector2i] = []
## Cells where the current step turned apples into SUPER.
var converted_supers: Array[Vector2i] = []
## Every tile and worm the current step destroyed, each once: the score of the step.
var score_step: ScoreStep = ScoreStep.new()
## How many apples only effects removed, from score_step; the others in effect_cells are
## stones or were counted in a group.
var effect_apples: int = 0
## Stones, pieces of ice and worms removed by the current step, from score_step.
var debuffs_removed: int = 0
## How many times a cell is repeated in the groups of the current step (wildcards).
var shared_cells: int = 0
## The loop was stopped by max_cascade_steps, so the board still has groups.
var limit_reached: bool = false

var _generator: BoardGenerator
var _board: BoardModel
var _available_colors: Array[Tile.AppleColor] = []
var _drag_cell: Vector2i = NO_CELL
var _creations: Array[SuperSystem.Creation] = []


## The generator supplies the new apples.
func _init(generator: BoardGenerator) -> void:
	_generator = generator


## Forgets the board and everything about the last move.
func reset() -> void:
	super_system.begin_step()
	_board = null
	_drag_cell = NO_CELL
	_creations = []
	cascade_step = 0
	matches = []
	created_supers = []
	activated_supers = []
	effect_cells = []
	_reset_step_counters()
	score_step = ScoreStep.new()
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
	start_removal()
	while has_pending_supers():
		resolve_supers()
	finish_removal()


## Decides about new SUPER apples and resolves the old ones of the groups. The board
## does not change until finish_removal().
func start_removal() -> void:
	super_system.begin_step()
	effect_cells = []
	created_supers = []
	_reset_step_counters()
	score_step = ScoreStep.new(cascade_step, matches)
	var drag_cell: Vector2i = _drag_cell if cascade_step == 0 else NO_CELL
	_creations = super_system.plan_creations(_board, matches, drag_cell)
	super_system.activate_groups(_board, matches)
	resolve_supers()


## True while the chain has SUPER apples that were hit but have not worked yet.
func has_pending_supers() -> bool:
	return super_system.has_pending()


## One link of the chain: all SUPER apples hit by the previous one.
func resolve_supers() -> void:
	super_system.resolve_wave(_board)
	activated_supers = super_system.get_activated_cells()


## The chain must be over. Returns early if a listener of a SUPER signal starts over: the
## board being changed is no longer the one in play.
func finish_removal() -> void:
	assert(not has_pending_supers(), "The SUPER chain is not finished")
	var board: BoardModel = _board
	var group_cells: Array[Vector2i] = get_cells_to_remove(matches)
	effect_cells = _without_groups(super_system.take_hit_cells(), group_cells)
	for group: MatchGroup in matches:
		shared_cells += group.size()
	shared_cells -= group_cells.size()
	for creation: SuperSystem.Creation in _creations:
		created_supers.append(creation.cell)
	if diagnostics:
		print(_describe_step())
	var creations: Array[SuperSystem.Creation] = _creations
	_creations = []
	removed_cells = group_cells + effect_cells
	remove_cells(board, group_cells, ScoreStep.Source.GROUP)
	if _board != board:
		return
	remove_cells(board, effect_cells, ScoreStep.Source.EFFECT)
	if _board != board:
		return
	for creation: SuperSystem.Creation in creations:
		super_system.create(board, creation)
		if _board != board:
			return
	for worm_id: int in super_system.take_doomed_worms():
		if board.remove_worm(worm_id):
			score_step.register_worm(worm_id)
	_count_step()
	converted_supers = super_system.convert_apples(board)


func _reset_step_counters() -> void:
	removed_cells = []
	falls = {}
	spawned_cells = []
	converted_supers = []
	effect_apples = 0
	debuffs_removed = 0
	shared_cells = 0


func _count_step() -> void:
	effect_apples = score_step.count_apples(ScoreStep.Source.EFFECT)
	debuffs_removed = score_step.count_debuffs()


## Gravity of the current step.
func fall() -> void:
	falls = find_falls(_board)
	apply_gravity(_board)


## New apples of the current step.
func spawn() -> void:
	spawned_cells = find_empty_cells(_board)
	fill_empty_cells(_board, _available_colors)


## Both at once.
func refill() -> void:
	fall()
	spawn()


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


## The apples hit by effects that no group has already removed.
func _without_groups(hit_cells: Array[Vector2i],
		group_cells: Array[Vector2i]) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for cell: Vector2i in hit_cells:
		if _board.get_tile(cell.x, cell.y) != null and cell not in group_cells:
			cells.append(cell)
	return cells


func _describe_step() -> String:
	var groups: PackedStringArray = []
	for group: MatchGroup in matches:
		groups.append("%s x%d" % [Tile.AppleColor.find_key(group.color), group.size()])
	var text: String = "BoardResolver: cascade_step %d, groups: %s" % [
			cascade_step, ", ".join(groups)]
	if not activated_supers.is_empty():
		text += ", SUPER used: %s" % [activated_supers]
	if debuffs_removed > 0:
		text += ", debuffs removed: %d" % debuffs_removed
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


## Every tile leaves the board here and is registered in score_step, with its worm.
func remove_cells(board: BoardModel, cells: Array[Vector2i],
		source: ScoreStep.Source = ScoreStep.Source.GROUP) -> void:
	for cell: Vector2i in cells:
		var tile: Tile = board.get_tile(cell.x, cell.y)
		if tile == null:
			continue
		score_step.register_worm(tile.worm_id)
		score_step.register_tile(tile, source)
		board.remove_tile(cell.x, cell.y)
		_count_step()
		super_system.notify_destroyed(tile, cell)


## What apply_gravity() will do, without doing it: from -> to for every tile that moves.
func find_falls(board: BoardModel) -> Dictionary[Vector2i, Vector2i]:
	var result: Dictionary[Vector2i, Vector2i] = {}
	for col: int in board.get_width():
		var target_row: int = board.get_height() - 1
		for row: int in range(board.get_height() - 1, -1, -1):
			if board.get_tile(col, row) == null:
				continue
			if row != target_row:
				result[Vector2i(col, row)] = Vector2i(col, target_row)
			target_row -= 1
	return result


func find_empty_cells(board: BoardModel) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for row: int in board.get_height():
		for col: int in board.get_width():
			if board.get_tile(col, row) == null:
				cells.append(Vector2i(col, row))
	return cells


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
