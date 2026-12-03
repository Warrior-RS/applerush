class_name TutorialController
extends RefCounted
## The tutorial steps of the level in play (LevelConfig.tutorial_steps()). It only talks and
## points: a short text in the left panel and the apples of a suggested move lit on the
## board. It never blocks a move and never changes a rule; a step ends when the player does
## what it asks, whichever move that is. Done steps are kept in the save and do not come
## back, unless the player asks for Replay tutorial; the setting "show_hints" turns all of
## it off.
##
## The suggested move is found by MoveFinder on the real board, so it is always possible.

## A step began or ended; for tests and for whoever wants to know.
signal step_shown(step_id: String)
signal step_done(step_id: String)

var _game: Game
var _step: Dictionary = {}
## The player closed the text of this step for this attempt; the step still waits.
var _dismissed: bool = false
## The apples lit for the step, in their cells now.
var pointer_cells: Array[Vector2i] = []
## The suggested move, for the text and for tests.
var pointer_move: MoveSystem.Move


func _init(game: Game) -> void:
	_game = game
	_game.attempt_started.connect(_on_attempt_started)
	_game.state_changed.connect(_on_state_changed)
	_game.input_controller.line_rejected.connect(_on_line_rejected)


## The step waiting now, or {}.
func current_step() -> Dictionary:
	return _step


func is_showing() -> bool:
	return not _step.is_empty() and not _dismissed and _game.current_screen() == Game.Screen.GAME


## "Got it": the text goes away for this attempt; the step still ends by the action.
func dismiss() -> void:
	_dismissed = true
	_refresh()


func _on_attempt_started() -> void:
	_dismissed = false
	var system: SuperSystem = _game._resolver.super_system
	if not system.super_created.is_connected(_on_super_created):
		system.super_created.connect(_on_super_created)
		system.super_activated.connect(_on_super_activated)
	_choose_step()
	_refresh()


func _on_state_changed(state: int) -> void:
	match state:
		GameStateMachine.State.MATCH_REMOVAL:
			_seen("valid_move")
			for group: MatchGroup in _game._resolver.matches:
				if not _is_straight(group.cells):
					_seen("shape_group")
		GameStateMachine.State.ROLLBACK:
			_seen("rollback")
		GameStateMachine.State.VALIDATING:
			if _game._move_lines.size() > 1:
				_seen("joined_move")
	_refresh()


## A press on a line that may not move: ice, or worm ends at both edges.
func _on_line_rejected(axis: MoveSystem.Axis, line: int) -> void:
	if _game.board == null or _game.state != GameStateMachine.State.READY:
		return
	var options: MoveRules.Options = MoveRules.evaluate(_game.board, axis, line)
	_seen("line_rejected")
	if options.lines.size() > 1 and options.verdict == MoveRules.Verdict.FROZEN:
		_seen("joined_rejected")


func _on_super_created(tile: Tile, _cell: Vector2i) -> void:
	_seen("super_created", tile.color)


func _on_super_activated(tile: Tile, cell: Vector2i) -> void:
	_seen("super_activated", tile.color)
	# Not in a group of this step: another SUPER set it off.
	for group: MatchGroup in _game._resolver.matches:
		if cell in group.cells:
			return
	_seen("chain", tile.color)


## The action happened: the step it ends is saved as done and the next one comes.
func _seen(action: String, color: int = -1) -> void:
	if _step.is_empty() or _step.done != action:
		return
	if _step.has("color") and Tile.AppleColor[_step.color] != color:
		return
	var id: String = _step.id
	_game.save_manager.mark_tutorial_done(id)
	step_done.emit(id)
	_dismissed = false
	_choose_step()


func _choose_step() -> void:
	_step = {}
	if _game.level == null or not _game.save_manager.settings.get("show_hints", true):
		return
	for step: Dictionary in _game.level.tutorial_steps():
		if _game.save_manager.is_tutorial_done(step.id):
			continue
		if step.has("after") and not _game.save_manager.is_tutorial_done(step.after):
			return
		_step = step
		return


## Shows the step only on a resting board of a level; points again whenever the board rests,
## since a drag replaces the light with its preview.
func _refresh() -> void:
	if _game.hud == null:
		return
	if not is_showing():
		_game.hud.hide_tutorial()
		pointer_cells = []
		return
	var resting: bool = _game.state == GameStateMachine.State.READY
	if resting:
		_point()
	var text: String = _step.text
	if pointer_move != null and resting:
		text += "\n\n" + _describe(pointer_move)
	if _game.hud.show_tutorial(text):
		step_shown.emit(_step.id)
	if resting and not pointer_cells.is_empty():
		_game.board_view.show_highlight(pointer_cells)


func _point() -> void:
	pointer_move = null
	pointer_cells = []
	var kind: String = _step.get("pointer", "none")
	if kind == "none" or _game.board == null:
		return
	if kind in ["stones", "ice", "worms", "joined_ice"]:
		pointer_cells = _debuff_cells(kind)
		return
	var color: int = Tile.AppleColor[_step.color] if _step.has("color") else -1
	for move: MoveSystem.Move in MoveSystem.find_possible_moves(_game.board):
		var groups: Array[MatchGroup] = MoveSystem.find_matches_after_shift(_game.board, move.axis, move.line, move.offset)
		var wanted: Array[Vector2i] = _wanted_cells(kind, groups, move, color)
		if not wanted.is_empty():
			pointer_move = move
			pointer_cells = _cells_before(move, wanted)
			return


## The cells of the group that makes the move worth pointing at, after the move; empty if
## the move is not one.
func _wanted_cells(kind: String, groups: Array[MatchGroup], move: MoveSystem.Move, color: int) -> Array[Vector2i]:
	var shifted: BoardModel = _game.board.copy()
	MoveSystem.shift_line(shifted, move.axis, move.line, move.offset)
	for group: MatchGroup in groups:
		var fits: bool = false
		match kind:
			"hint":
				fits = true
			"shape":
				fits = not _is_straight(group.cells)
			"super_create":
				fits = group.size() >= 4 and (color < 0 or group.color == color)
			"super_use":
				for cell: Vector2i in group.cells:
					var tile: Tile = shifted.get_tile(cell.x, cell.y)
					fits = fits or (tile.kind == Tile.TileKind.SUPER and (color < 0 or tile.color == color))
		if fits:
			return group.cells
	return []


## The cells of the debuff the step talks about.
func _debuff_cells(kind: String) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	var board: BoardModel = _game.board
	for row: int in board.get_height():
		for col: int in board.get_width():
			var tile: Tile = board.get_tile(col, row)
			if tile == null:
				continue
			match kind:
				"stones":
					if tile.kind == Tile.TileKind.STONE:
						cells.append(Vector2i(col, row))
				"ice":
					if tile.frozen:
						cells.append(Vector2i(col, row))
				"worms":
					if tile.worm_id != Tile.NO_WORM:
						cells.append(Vector2i(col, row))
				"joined_ice":
					if tile.worm_id != Tile.NO_WORM or (tile.frozen and _in_joined_system(Vector2i(col, row))):
						cells.append(Vector2i(col, row))
	return cells


## True if the cell's row or column is joined to another line by a worm.
func _in_joined_system(cell: Vector2i) -> bool:
	return MoveRules.evaluate(_game.board, MoveSystem.Axis.HORIZONTAL, cell.y).lines.size() > 1 			or MoveRules.evaluate(_game.board, MoveSystem.Axis.VERTICAL, cell.x).lines.size() > 1


## Where the apples of those cells are now, before the move.
func _cells_before(move: MoveSystem.Move, cells: Array[Vector2i]) -> Array[Vector2i]:
	var lines: Array[int] = MoveRules.evaluate(_game.board, move.axis, move.line).lines
	var result: Array[Vector2i] = []
	for cell: Vector2i in cells:
		var line: int = cell.y if move.axis == MoveSystem.Axis.HORIZONTAL else cell.x
		result.append(MoveSystem.shifted_cell(_game.board, move.axis, cell, -move.offset) if line in lines else cell)
	return result


func _describe(move: MoveSystem.Move) -> String:
	var length: int = MoveRules.line_length(_game.board, move.axis)
	var offset: int = move.offset
	if MoveRules.evaluate(_game.board, move.axis, move.line).is_cyclic() and offset > length / 2.0:
		offset -= length
	var row: bool = move.axis == MoveSystem.Axis.HORIZONTAL
	var way: String = ("right" if offset > 0 else "left") if row else ("down" if offset > 0 else "up")
	return "Try: drag %s %d %s by %d." % ["row" if row else "column", move.line + 1, way, absi(offset)]


func _is_straight(cells: Array[Vector2i]) -> bool:
	var row: bool = cells.all(func(c: Vector2i) -> bool: return c.y == cells[0].y)
	var column: bool = cells.all(func(c: Vector2i) -> bool: return c.x == cells[0].x)
	return row or column
