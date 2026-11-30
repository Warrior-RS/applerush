class_name Game
extends Control
## Connects the board logic with its view and input and runs the phases of a move:
##
## READY -> DRAGGING -> SNAPPING -> RESOLVING -> READY  (valid move)
##                                           -> LEVEL_COMPLETE  (target score reached)
##                                           -> NO_MOVES  (no move is left)
##                               -> ROLLBACK  -> READY  (invalid move)
##                               -> READY               (line is back where it was)
##
## Restart leads from any of them to READY.

signal state_changed(state: State)

enum State { READY, DRAGGING, SNAPPING, ROLLBACK, RESOLVING, LEVEL_COMPLETE, NO_MOVES }

@export_file("*.json") var level_path: String = "res://levels/level_001.json"
## Seconds between the phases of a resolve step.
@export var resolve_pause: float = 0.2
## Prints every resolve step.
@export var cascade_diagnostics: bool = true
@export var score_config: ScoreConfig

const NO_PREVIEW: int = -1

## Loaded from level_path unless set before _ready().
var level: LevelConfig
var board: BoardModel
var state: State = State.READY
## Groups made by the last valid move.
var current_matches: Array[MatchGroup] = []
var score_system: ScoreSystem

var _generator: BoardGenerator = BoardGenerator.new()
var _resolver: BoardResolver = BoardResolver.new(_generator)
var _pause_tween: Tween
# Normalized offset the preview was last calculated for.
var _preview_offset: int = NO_PREVIEW
# The released move. Shifting by the opposite offset restores the board exactly.
var _move_axis: MoveSystem.Axis
var _move_line: int
var _move_offset: int

@onready var board_view: BoardView = %BoardView
@onready var restart_button: Button = %RestartButton
@onready var regenerate_button: Button = %RegenerateButton
@onready var input_controller: InputController = %InputController
@onready var hud: Hud = %Hud


func _ready() -> void:
	if level == null:
		level = LevelConfig.load_from_file(level_path)
	if level == null:
		hud.show_state("LEVEL CONFIG ERROR")
		input_controller.enabled = false
		return
	score_system = ScoreSystem.new(
			score_config if score_config != null else ScoreConfig.new(), level.target_score)
	_resolver.supers_enabled = level.supers_enabled
	restart_button.pressed.connect(restart)
	regenerate_button.pressed.connect(regenerate)
	input_controller.board_view = board_view
	input_controller.line_dragged.connect(_on_line_dragged)
	input_controller.line_released.connect(_on_line_released)
	input_controller.drag_cancelled.connect(_on_drag_cancelled)
	board_view.line_settled.connect(_on_line_settled)
	restart()


## Drops everything in progress and starts the level again with a new valid board.
## Changes nothing if such a board could not be generated.
func restart() -> void:
	var new_board: BoardModel = _generator.generate(level.width, level.height, level.colors)
	if new_board == null:
		return
	if board != null:
		board.clear()
	show_board(new_board)


## Debug button. A new board always means a new start.
func regenerate() -> void:
	restart()


## Starts over with the given board and no score, dropping any move in progress.
func show_board(new_board: BoardModel) -> void:
	input_controller.cancel()
	if _pause_tween != null:
		_pause_tween.kill()
		_pause_tween = null
	_clear_preview()
	board = new_board
	current_matches = []
	_resolver.reset()
	board_view.build(board)
	score_system.reset()
	hud.show_score(score_system.score, score_system.target_score)
	hud.hide_message()
	_set_state(State.READY)
	hud.show_state(_state_name())


func _set_state(new_state: State) -> void:
	if new_state == state:
		return
	# The gesture itself must go on while DRAGGING; a new one needs READY.
	var was_open: bool = _accepts_input(state)
	state = new_state
	if _accepts_input(state) != was_open:
		input_controller.enabled = not was_open
	hud.show_state(_state_name())
	state_changed.emit(state)


func _state_name() -> String:
	return State.find_key(state).replace("_", " ")


func _accepts_input(any_state: State) -> bool:
	return any_state == State.READY or any_state == State.DRAGGING


func _on_line_dragged(axis: MoveSystem.Axis, line: int, offset: float) -> void:
	_set_state(State.DRAGGING)
	board_view.show_line_offset(axis, line, offset)
	_update_preview(axis, line, roundi(offset))


func _on_drag_cancelled() -> void:
	_clear_preview()
	board_view.clear_line_offset()
	_set_state(State.READY)


## Highlights the groups the line would make if it were released now.
func _update_preview(axis: MoveSystem.Axis, line: int, steps: int) -> void:
	var normalized: int = MoveSystem.normalize_offset(board, axis, steps)
	if normalized == _preview_offset:
		return
	_preview_offset = normalized
	var cells: Array[Vector2i] = []
	for group: MatchGroup in MoveSystem.find_matches_after_shift(board, axis, line, steps):
		cells.append_array(group.cells)
	board_view.show_highlight(cells)


func _clear_preview() -> void:
	_preview_offset = NO_PREVIEW
	board_view.clear_highlight()


## Snaps the line to the nearest cell. The move is judged after the snap.
func _on_line_released(axis: MoveSystem.Axis, line: int, offset: float) -> void:
	_set_state(State.SNAPPING)
	_clear_preview()
	_move_axis = axis
	_move_line = line
	_move_offset = roundi(offset)
	_shift_and_animate(_move_offset, offset - _move_offset, board_view.snap_duration)


func _on_line_settled() -> void:
	match state:
		State.SNAPPING:
			_validate_move()
		State.ROLLBACK:
			_set_state(State.READY)


func _validate_move() -> void:
	if MoveSystem.normalize_offset(board, _move_axis, _move_offset) == 0:
		_set_state(State.READY)
		return
	var matches: Array[MatchGroup] = MatchFinder.find_matches(board)
	if matches.is_empty():
		_roll_back()
	else:
		_resolve(matches)


## Restores the model at once and plays the line going back the way it came.
func _roll_back() -> void:
	_set_state(State.ROLLBACK)
	_clear_preview()
	var length: int = (board.get_width() if _move_axis == MoveSystem.Axis.HORIZONTAL
			else board.get_height())
	# Full circles are skipped; the sign is kept.
	_shift_and_animate(-_move_offset, _move_offset % length, board_view.rollback_duration)


## Plays resolve steps until the board is stable, even if the target is reached earlier.
func _resolve(matches: Array[MatchGroup]) -> void:
	current_matches = matches
	_set_state(State.RESOLVING)
	_resolver.diagnostics = cascade_diagnostics
	var drag_cell: Vector2i = MoveSystem.shifted_cell(board, _move_axis,
			input_controller.get_start_cell(), _move_offset)
	_resolver.begin(board, level.colors, drag_cell)
	_remove_matches()


func _remove_matches() -> void:
	_resolver.remove_matches()
	score_system.add_step(_resolver.matches, _resolver.effect_cells.size(), _resolver.cascade_step)
	hud.show_score(score_system.score, score_system.target_score)
	board_view.update_all_tiles()
	_after_pause(_refill)


func _refill() -> void:
	_resolver.refill()
	board_view.update_all_tiles()
	if _resolver.advance():
		_after_pause(_remove_matches)
	elif score_system.is_target_reached():
		_set_state(State.LEVEL_COMPLETE)
		hud.show_message("LEVEL COMPLETE")
	elif not MoveSystem.has_possible_move(board):
		_set_state(State.NO_MOVES)
		hud.show_message("NO MOVES")
	else:
		_set_state(State.READY)


func _after_pause(next_phase: Callable) -> void:
	if resolve_pause <= 0.0:
		next_phase.call()
		return
	_pause_tween = create_tween()
	_pause_tween.tween_interval(resolve_pause)
	_pause_tween.tween_callback(next_phase)


## The model changes at once; the view then moves the line from the offset to its cells.
func _shift_and_animate(steps: int, from_offset: float, duration: float) -> void:
	MoveSystem.shift_line(board, _move_axis, _move_line, steps)
	board_view.update_line(_move_axis, _move_line)
	board_view.animate_line_to_rest(_move_axis, _move_line, from_offset, duration)
