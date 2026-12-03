class_name Game
extends Control
## Connects the board logic with its view and input and runs the phases of a move. What
## may follow what is written in GameStateMachine.
##
## Every phase begins with _enter(). If it returns false, the game has started over (or
## the phase is not allowed) and the caller must stop.

signal state_changed(state: State)
## A new board of the level in play: a start, a Restart, another level.
signal attempt_started

const State = GameStateMachine.State

## Empty: the first level of levels/catalog.json.
@export_file("*.json") var level_path: String = ""
## Seconds before removal and gravity, on top of the animations of BoardView.
@export var resolve_pause: float = 0.1
## Prints every resolve step.
@export var cascade_diagnostics: bool = true
@export var score_config: ScoreConfig
## 0: a new random seed for every session. Any other value plays the session again: the
## same boards, new apples and SUPER choices for the same moves.
@export var fixed_seed: int = 0
## The DEV panel and its information, in debug builds only.
@export var dev_tools_enabled: bool = true
## Where the profile is saved. "auto": the player's save, or nothing at all in a test run
## (see SaveManager.default_path()). "": nothing is saved.
@export var save_path: String = "auto"
## The first screen: "menu", "game" (straight into the Continue level), or "auto": the
## menu in the game, the level in a test run, so that tests begin where they always did.
@export var start_screen: String = "auto"
## The tutorial steps of the levels: "on", "off", or "auto": on in the game, off in a test
## run, so that the tests of the rules see the board without the tutorial's light.
@export var tutorial_enabled: String = "auto"
## Local playtest statistics (PlaytestStats): "on", "off", or "auto": on in debug builds of
## the game, never in a production build, off in a test run unless asked.
@export var playtest_stats_mode: String = "auto"
## Where the statistics go; "auto" is PlaytestStats.default_path().
@export var playtest_stats_path: String = "auto"

# Not an offset: a worm line may be moved by -1, so -1 cannot mean "no preview".
const NO_PREVIEW: int = MoveRules.UNLIMITED

## Loaded from level_path unless set before _ready().
var level: LevelConfig
var board: BoardModel
var state_machine: GameStateMachine = GameStateMachine.new()
var state: State:
	get:
		return state_machine.current
## Groups made by the last valid move.
var current_matches: Array[MatchGroup] = []
var score_system: ScoreSystem

## The seed of the session: it decides the seeds of all attempts that follow.
var session_seed: int = 0
## The seed of the attempt in play: its board, new apples and SUPER choices. Shown in DEV
## mode; a level with this random.seed starts exactly this attempt again.
var attempt_seed: int = 0
var dev_panel: DevPanel
var level_manager: LevelManager
var save_manager: SaveManager
var tutorial: TutorialController
var playtest_stats: PlaytestStats
var level_select: LevelSelect
var main_menu: MainMenu
## Called to leave the application; tests put something harmless here.
var quit_function: Callable = func() -> void: get_tree().quit()

## The screens of the one scene. MENU and SELECT have no level in play (LEVEL_SELECT);
## RESULTS is the end of a level (LEVEL_COMPLETE, NO_MOVES, CASCADE_LIMIT).
enum Screen { MENU, SELECT, GAME, RESULTS, NONE }

const BACK_AGAIN_MSEC: int = 2000

var _outside: Screen = Screen.SELECT
var _back_pressed_at: int = -BACK_AGAIN_MSEC

var _generator: BoardGenerator = BoardGenerator.new()
var _dev_rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _resolver: BoardResolver = BoardResolver.new(_generator)
var _pause_tween: Tween
# The phase to go on with. A loop runs it, so that phases without animations and pauses
# do not pile up on the stack.
var _next_phase: Callable
var _phase_loop_runs: bool = false
# Normalized offset the preview was last calculated for.
var _preview_offset: int = NO_PREVIEW
# The released move. Shifting by the opposite offset restores the board exactly.
var _move_axis: MoveSystem.Axis
var _move_line: int
var _move_offset: int
var _move_lines: Array[int] = []
# What the rules allow the gesture in progress; decided once, when the drag begins.
## Limits of the search for moves before NO MOVES; 0 means no limit.
var move_search_max_shifts: int = MoveFinder.DEFAULT_MAX_SHIFTS
var move_search_max_msec: int = MoveFinder.DEFAULT_MAX_MSEC
var _drag_options: MoveRules.Options

@onready var board_view: BoardView = %BoardView
@onready var restart_button: Button = %RestartButton
@onready var regenerate_button: Button = %RegenerateButton
@onready var input_controller: InputController = %InputController
@onready var hud: Hud = %Hud


func _ready() -> void:
	if SafeArea.is_used():
		get_viewport().size_changed.connect(_fit_safe_area)
		_fit_safe_area()
	state_machine.changed.connect(_on_state_changed)
	input_controller.gate = state_machine.accepts_input
	input_controller.can_drag = can_move_line
	session_seed = fixed_seed if fixed_seed != 0 else RandomSeed.pick()
	_generator.set_seed(session_seed)
	_resolver.super_system.set_seed(session_seed + 1)
	_dev_rng.seed = session_seed + 2
	save_manager = SaveManager.new(SaveManager.default_path() if save_path == "auto" else save_path)
	save_manager.load_profile()
	level_manager = LevelManager.new(self)
	level_manager.progression = save_manager.progression
	level_manager.level_started.connect(save_manager.set_current_level)
	var stats_wanted: bool = playtest_stats_mode == "on" or (playtest_stats_mode == "auto" and not SaveManager.is_test_run())
	if stats_wanted and BuildMode.is_dev():
		playtest_stats = PlaytestStats.new(self,
				PlaytestStats.default_path() if playtest_stats_path == "auto" else playtest_stats_path)
	if tutorial_enabled == "on" or (tutorial_enabled == "auto" and not SaveManager.is_test_run()):
		tutorial = TutorialController.new(self)
		hud.tutorial_dismissed.connect(tutorial.dismiss)
	_build_level_ui()
	if not save_manager.recovery.is_empty():
		hud.show_notice(save_manager.recovery)
	if dev_tools_enabled and BuildMode.is_dev():
		dev_panel = DevPanel.new()
		dev_panel.attach(self)
	if level == null:
		level = LevelConfig.load_from_file(level_path if not level_path.is_empty() else _start_level_path())
	if level == null:
		_enter(State.LEVEL_CONFIG_ERROR)
		return
	score_system = ScoreSystem.new(
			score_config if score_config != null else ScoreConfig.new(), level.target_score)
	_resolver.super_system.enabled_colors = level.supers_enabled
	restart_button.pressed.connect(restart)
	regenerate_button.pressed.connect(regenerate)
	input_controller.board_view = board_view
	input_controller.line_dragged.connect(_on_line_dragged)
	input_controller.line_released.connect(_on_line_released)
	input_controller.drag_cancelled.connect(_on_drag_cancelled)
	input_controller.line_rejected.connect(_on_line_rejected)
	board_view.line_settled.connect(_on_line_settled)
	restart()
	if state == State.READY:
		save_manager.set_current_level(level.id)
	var first: String = start_screen
	if first == "auto":
		first = "game" if SaveManager.is_test_run() else "menu"
	if first == "menu":
		show_main_menu()


## Drops everything in progress and starts the level again with a new valid board.
## Changes nothing if such a board could not be generated or there is no level.
func restart() -> void:
	if state == State.LEVEL_CONFIG_ERROR:
		return
	var new_board: BoardModel = _create_board(level)
	if new_board == null:
		# A level whose board cannot be made is a config error, not a game that never starts.
		if state == State.LOADING:
			_enter(State.LEVEL_CONFIG_ERROR)
		return
	if board != null:
		board.clear()
	show_board(new_board)
	attempt_started.emit()


## A starting board of the level: its fixed test board, or a generated one with the
## level's debuffs. Every attempt has its own seed, drawn from the one before, so a session
## repeats from its seed; a level with random.seed uses that one every time. Null if no
## board can be made.
func _create_board(from: LevelConfig) -> BoardModel:
	_generator.frozen_blue_chance = from.frozen_blue_chance
	_generator.stone_spawn_rate = from.stone_spawn_rate
	# What comes after the start (new apples, SUPER choices) always follows the session; a
	# level seed fixes only the starting board, so that a lesson has its move but a level
	# cannot be won by remembering one big cascade.
	var continuation: int = _generator.next_seed()
	attempt_seed = from.random_seed if from.random_seed != 0 else continuation
	_generator.set_seed(attempt_seed)
	var start: BoardModel
	if not from.test_board.is_empty():
		start = BoardSerializer.from_data(from.test_board)
	else:
		start = _generator.generate(from.width, from.height, from.colors, from.start_frozen,
				from.start_stones, from.start_worms)
	if from.random_seed != 0:
		_generator.set_seed(continuation)
	_resolver.super_system.set_seed(continuation + 1)
	return start


## Debug button. A new board always means a new start.
func regenerate() -> void:
	restart()


## Starts over with the given board and no score, dropping any move in progress.
func show_board(new_board: BoardModel) -> void:
	state_machine.restart(_set_up.bind(new_board))


func _set_up(new_board: BoardModel) -> void:
	input_controller.cancel()
	if _pause_tween != null:
		_pause_tween.kill()
		_pause_tween = null
	_next_phase = Callable()
	_clear_preview()
	board = new_board
	current_matches = []
	_resolver.reset()
	board_view.build(board)
	score_system.reset()
	_show_score()
	_show_state()


func is_resolving() -> bool:
	return state_machine.is_resolving()


func _on_state_changed(new_state: State) -> void:
	if new_state == State.LEVEL_COMPLETE and level_manager != null:
		level_manager.complete_current_level()
	_show_state()
	state_changed.emit(new_state)


func _show_score() -> void:
	hud.show_score(score_system.score, 0 if level.endless else score_system.target_score)


func _show_state() -> void:
	var state_name: String = GameStateMachine.name_of(state).replace("_", " ")
	hud.show_state(state_name)
	if dev_panel != null:
		dev_panel.refresh()
	if state == State.LEVEL_COMPLETE or state == State.NO_MOVES:
		hud.show_message(state_name)
	elif state == State.LEVEL_CONFIG_ERROR:
		hud.show_message("LEVEL CONFIG ERROR\nthe log says what is wrong")
	elif state == State.CASCADE_LIMIT:
		hud.show_message("CASCADE LIMIT
the board is not stable, press Restart")
	else:
		hud.hide_message()
	_show_level_actions()


## Begins a phase. False means that the caller must do nothing more: the phase is not
## allowed, or a listener of state_changed has started the game over.
func _enter(new_state: State) -> bool:
	var run: int = state_machine.run_id
	return state_machine.go(new_state) and state_machine.run_id == run


func can_move_line(axis: MoveSystem.Axis, line: int) -> bool:
	return board != null and MoveRules.evaluate(board, axis, line).can_move()


## Shows what keeps the lines in place: ice, or the ends of worms at both edges.
func _on_line_rejected(axis: MoveSystem.Axis, line: int) -> void:
	if state == State.READY:
		board_view.flash_cells(MoveRules.evaluate(board, axis, line).get_blockers(), TileView.ICE_COLOR)


## The rules of the gesture, the same for all its signals. Null if it may not move.
func _options_for(axis: MoveSystem.Axis, line: int) -> MoveRules.Options:
	if _drag_options == null or _drag_options.axis != axis or _drag_options.line != line:
		_drag_options = MoveRules.evaluate(board, axis, line)
	return _drag_options if _drag_options.can_move() else null


func _on_line_dragged(axis: MoveSystem.Axis, line: int, offset: float) -> void:
	if not state_machine.accepts_input() or board == null:
		return
	var options: MoveRules.Options = _options_for(axis, line)
	if options == null:
		return
	if state == State.READY and not _enter(State.DRAGGING):
		return
	var clamped: float = options.clamp(offset)
	board_view.show_lines_offset(axis, line, options.lines, clamped)
	_update_preview(axis, line, roundi(clamped))


func _on_drag_cancelled() -> void:
	_clear_preview()
	board_view.clear_line_offset()
	if state == State.DRAGGING:
		_enter(State.READY)


## Highlights the groups the line would make if it were released now.
func _update_preview(axis: MoveSystem.Axis, line: int, steps: int) -> void:
	var normalized: int = MoveSystem.normalize_offset(board, axis, steps, line)
	if normalized == _preview_offset:
		return
	_preview_offset = normalized
	var cells: Array[Vector2i] = []
	for group: MatchGroup in MoveSystem.find_matches_after_shift(board, axis, line, steps):
		cells.append_array(group.cells)
	board_view.show_highlight(cells)


func _clear_preview() -> void:
	_preview_offset = NO_PREVIEW
	_drag_options = null
	board_view.clear_highlight()


## Snaps the line to the nearest cell. The move is judged after the snap.
func _on_line_released(axis: MoveSystem.Axis, line: int, offset: float) -> void:
	if not state_machine.accepts_input() or board == null:
		return
	var options: MoveRules.Options = _options_for(axis, line)
	if options == null or not _enter(State.SNAPPING):
		return
	_clear_preview()
	var clamped: float = options.clamp(offset)
	_move_axis = axis
	_move_line = line
	_move_lines = options.lines
	_move_offset = roundi(clamped)
	_shift_and_animate(_move_offset, clamped - _move_offset, board_view.snap_duration)


func _on_line_settled() -> void:
	match state:
		State.SNAPPING:
			_validate_move()
		State.ROLLBACK:
			_enter(State.READY)


func _validate_move() -> void:
	if not _enter(State.VALIDATING):
		return
	if MoveSystem.normalize_offset(board, _move_axis, _move_offset, _move_line) == 0:
		_enter(State.READY)
		return
	var matches: Array[MatchGroup] = MatchFinder.find_matches(board)
	if matches.is_empty():
		_roll_back()
	else:
		_resolve(matches)


## Restores the model at once and plays the line going back the way it came.
func _roll_back() -> void:
	if not _enter(State.ROLLBACK):
		return
	_clear_preview()
	var length: int = (board.get_width() if _move_axis == MoveSystem.Axis.HORIZONTAL
			else board.get_height())
	# Full circles are skipped; the sign is kept.
	_shift_and_animate(-_move_offset, _move_offset % length, board_view.rollback_duration)


## Plays resolve steps until the board is stable, even if the target is reached earlier.
func _resolve(matches: Array[MatchGroup]) -> void:
	current_matches = matches
	_resolver.diagnostics = cascade_diagnostics
	if not _resolver.super_system.super_effect_resolved.is_connected(_on_super_effect):
		_resolver.super_system.super_effect_resolved.connect(_on_super_effect)
	var drag_cell: Vector2i = MoveSystem.shifted_cell(board, _move_axis,
			input_controller.get_start_cell(), _move_offset)
	_resolver.begin(board, level.colors, drag_cell)
	_start_removal()


func _start_removal() -> void:
	if not _enter(State.MATCH_REMOVAL) or not _run_resolver(_resolver.start_removal):
		return
	_continue_supers()


func _on_super_effect(tile: Tile, cell: Vector2i, hit_cells: Array[Vector2i]) -> void:
	if not is_resolving():
		return
	var cells: Array[Vector2i] = [cell]
	cells.append_array(hit_cells)
	board_view.flash_cells(cells, TileView.BODY_COLORS[tile.color])


## Plays a chain link by link. Nothing is removed and nothing falls until it ends.
func _continue_supers() -> void:
	if _resolver.has_pending_supers():
		if state != State.SUPER_RESOLUTION and not _enter(State.SUPER_RESOLUTION):
			return
		board_view.show_highlight(_resolver.super_system.get_hit_cells())
		_after_pause(_resolve_next_supers)
	else:
		_finish_removal()


func _resolve_next_supers() -> void:
	if _run_resolver(_resolver.resolve_supers):
		_continue_supers()


func _finish_removal() -> void:
	if state == State.SUPER_RESOLUTION and not _enter(State.MATCH_REMOVAL):
		return
	board_view.clear_highlight()
	if not _run_resolver(_resolver.finish_removal):
		return
	if not _resolver.converted_supers.is_empty():
		board_view.flash_cells(_resolver.converted_supers,
				TileView.BODY_COLORS[Tile.AppleColor.PURPLE])
	score_system.add(_resolver.score_step)
	_show_score()
	board_view.animate_removal(_resolver.removed_cells, _after_pause.bind(_fall))


func _fall() -> void:
	assert(not _resolver.has_pending_supers(), "Gravity before the end of a SUPER chain")
	if not _enter(State.GRAVITY):
		return
	_resolver.fall()
	board_view.animate_falls(_resolver.falls, _continue_with.bind(_spawn))


func _spawn() -> void:
	if not _enter(State.SPAWN):
		return
	_resolver.spawn()
	board_view.animate_spawn(_resolver.spawned_cells, _continue_with.bind(_check_cascade))


func _check_cascade() -> void:
	if not _enter(State.CASCADE_CHECK):
		return
	if _resolver.advance():
		_after_pause(_start_removal)
	elif _resolver.limit_reached:
		# The board is not stable: no move, and neither end of the level. Restart recovers.
		_enter(State.CASCADE_LIMIT)
	elif score_system.is_target_reached() and not level.endless:
		_enter(State.LEVEL_COMPLETE)
	elif _is_dead(board):
		_enter(State.NO_MOVES)
	else:
		_enter(State.READY)


## Runs a part of the resolver that sends signals. False if a listener has started over.
func _run_resolver(part: Callable) -> bool:
	var run: int = state_machine.run_id
	part.call()
	if state_machine.run_id == run:
		return true
	_resolver.reset()
	return false


func _after_pause(next_phase: Callable) -> void:
	if resolve_pause <= 0.0:
		_continue_with(next_phase)
		return
	_pause_tween = create_tween()
	_pause_tween.tween_interval(resolve_pause)
	_pause_tween.tween_callback(_end_pause.bind(next_phase))


func _end_pause(next_phase: Callable) -> void:
	_pause_tween = null
	_continue_with(next_phase)


func _continue_with(next_phase: Callable) -> void:
	_next_phase = next_phase
	if _phase_loop_runs:
		return
	_phase_loop_runs = true
	while _next_phase.is_valid():
		var phase: Callable = _next_phase
		_next_phase = Callable()
		phase.call()
	_phase_loop_runs = false


## The model changes at once, all moved lines together; the view then moves them from the
## offset to their cells.
func _shift_and_animate(steps: int, from_offset: float, duration: float) -> void:
	MoveSystem.shift_line(board, _move_axis, _move_line, steps)
	board_view.update_lines(_move_axis, _move_lines)
	board_view.animate_lines_to_rest(_move_axis, _move_line, _move_lines, from_offset, duration)


## NO MOVES only for a search that tried every shift. A search stopped by its limits says
## nothing, so the game goes on.
func _is_dead(checked: BoardModel) -> bool:
	var result: MoveFinder.Result = MoveFinder.search(checked, 1, move_search_max_shifts, move_search_max_msec)
	if not result.complete and result.moves.is_empty():
		push_warning("Game: the search for moves stopped after %d shifts" % result.shifts_tried)
	return result.is_dead()


## Phones: margins that keep buttons and the board out of cutouts and system bars.
func _fit_safe_area() -> void:
	SafeArea.apply($Margin, SafeArea.margins(DisplayServer.screen_get_size(),
			DisplayServer.get_display_safe_area(), get_viewport_rect().size))


# ------------------------------------------------------------ levels

## Drops the level in play and shows the list of levels: no board, no move, no animation,
## nothing queued. False if there is no level at all.
func show_level_select() -> bool:
	return _go_outside(Screen.SELECT)


## The same, with the main menu.
func show_main_menu() -> bool:
	return _go_outside(Screen.MENU)


func _go_outside(screen_wanted: Screen) -> bool:
	_outside = screen_wanted
	var was_outside: bool = state == State.LEVEL_SELECT
	if not state_machine.restart(_clear_level, State.LEVEL_SELECT):
		return false
	if was_outside:
		# The state stays LEVEL_SELECT, so nothing announces the other screen.
		_show_state()
	return true


## The screen on view.
func current_screen() -> Screen:
	match state:
		State.LEVEL_SELECT:
			return _outside
		State.LEVEL_COMPLETE, State.NO_MOVES, State.CASCADE_LIMIT:
			return Screen.RESULTS
		State.LOADING, State.LEVEL_CONFIG_ERROR:
			return Screen.NONE
	return Screen.GAME


## Continue: the level of SaveManager.continue_level().
func continue_game() -> bool:
	return level_manager.load_level(save_manager.continue_level())


## Android Back, and Escape on a desktop. One step back, never a second scene:
##   an open DEV panel or a question closes first;
##   Level Select goes to the menu; a level or its results go to Level Select;
##   in the menu (or with no level) the first Back only says how to leave, a second one
##   within two seconds leaves.
func handle_back() -> void:
	if dev_panel != null and dev_panel.tools.visible:
		dev_panel.toggle()
		return
	match current_screen():
		Screen.SELECT:
			show_main_menu()
		Screen.GAME, Screen.RESULTS:
			level_manager.return_to_level_select()
		_:
			if current_screen() == Screen.MENU and main_menu.back():
				return
			var now: int = Time.get_ticks_msec()
			if now - _back_pressed_at < BACK_AGAIN_MSEC:
				_back_pressed_at = -BACK_AGAIN_MSEC
				quit_function.call()
			else:
				_back_pressed_at = now
				hud.show_notice("Press Back again to leave", BACK_AGAIN_MSEC / 1000.0)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		# After the notification has gone through the whole tree: Back adds and removes
		# nodes, and a node added while the tree is being notified is never freed.
		handle_back.call_deferred()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		handle_back()
		get_viewport().set_input_as_handled()


func _clear_level() -> void:
	input_controller.cancel()
	if _pause_tween != null:
		_pause_tween.kill()
		_pause_tween = null
	_next_phase = Callable()
	_clear_preview()
	current_matches = []
	_resolver.reset()
	if board != null:
		board.clear()
	board_view.build(board)
	score_system.reset()
	state_machine.history.clear()
	_show_score()
	_show_state()


## The level a session starts with: the one in play when the game was closed, if it is
## still open, otherwise the first open level not completed yet.
func _start_level_path() -> String:
	var path: String = LevelCatalog.path_of(save_manager.continue_level())
	return path if not path.is_empty() else LevelCatalog.first_level()


## Forgets the progress, after the player confirmed it. Settings, levels and every project
## file stay as they are; only the save file is written.
func reset_progress() -> void:
	save_manager.reset_progress()
	level_manager.progression = save_manager.progression
	if level != null and state != State.LEVEL_SELECT:
		save_manager.set_current_level(level.id)
	_show_level_actions()
	if main_menu.visible:
		main_menu.open(_continue_text(), save_manager.settings)
		main_menu.show_settings()


func _continue_text() -> String:
	var id: int = save_manager.continue_level()
	var path: String = LevelCatalog.path_of(id)
	var target: LevelConfig = LevelConfig.load_from_file(path) if not path.is_empty() else null
	return "Continue: %s" % (target.name if target != null else "Level %d" % id)


func _build_level_ui() -> void:
	level_select = LevelSelect.new()
	level_select.level_chosen.connect(func(level_id: int) -> void: level_manager.load_level(level_id))
	level_select.back_pressed.connect(show_main_menu)
	add_child(level_select)
	move_child(level_select, hud.get_index())
	main_menu = MainMenu.new()
	main_menu.continue_pressed.connect(continue_game)
	main_menu.level_select_pressed.connect(show_level_select)
	main_menu.reset_confirmed.connect(reset_progress)
	main_menu.replay_tutorial_pressed.connect(func() -> void:
		save_manager.reset_tutorial()
		hud.show_notice("The tutorial will show again", 3.0))
	main_menu.setting_changed.connect(func(key: String, value: Variant) -> void: save_manager.set_setting(key, value))
	add_child(main_menu)
	move_child(main_menu, hud.get_index())
	# No signals of Regenerate come along with the copy.
	var levels_button: Button = regenerate_button.duplicate(0)
	levels_button.name = "LevelsButton"
	levels_button.text = "Levels"
	levels_button.unique_name_in_owner = false
	levels_button.pressed.connect(func() -> void: level_manager.return_to_level_select())
	regenerate_button.add_sibling(levels_button)


## The buttons under LEVEL COMPLETE and NO MOVES, and the list of levels.
func _show_level_actions() -> void:
	if level_manager == null:
		return
	var actions: Array = []
	match state:
		State.LEVEL_COMPLETE:
			var id: int = level_manager.current_level_id()
			# Under the message, which stays "LEVEL COMPLETE": the score, the best, the end.
			var lines: PackedStringArray = []
			if level_manager.progression.has_level(id):
				lines.append("score %d   best %d" % [score_system.score, level_manager.progression.best_score(id)])
			if level_manager.has_next_level():
				actions.append(["Next level", func() -> void: level_manager.load_next_level()])
			elif level_manager.next_level_id() == LevelCatalog.NO_LEVEL:
				lines.append("mini-campaign complete: the last level")
			hud.show_detail("\n".join(lines))
			actions.append(["Restart", func() -> void: level_manager.restart_current_level()])
			actions.append(["Levels", func() -> void: level_manager.return_to_level_select()])
		State.NO_MOVES:
			actions.append(["Retry", func() -> void: level_manager.restart_current_level()])
			actions.append(["Levels", func() -> void: level_manager.return_to_level_select()])
	hud.show_actions(actions)
	var screen_now: Screen = current_screen()
	var opening_menu: bool = screen_now == Screen.MENU and not main_menu.visible
	level_select.visible = screen_now == Screen.SELECT
	main_menu.visible = screen_now == Screen.MENU
	if level_select.visible:
		level_select.show_levels(LevelCatalog.entries(level_manager.catalog_path), level_manager)
	if opening_menu:
		main_menu.open(_continue_text(), save_manager.settings)
	hud.show_level(level.name if level != null and state != State.LEVEL_SELECT else "")


# ------------------------------------------------------------ DEV: Mechanics Playground

## Starts another level in this session: the level, its SUPER apples, its score.
func load_level(new_level: LevelConfig) -> bool:
	if new_level == null or state == State.LEVEL_CONFIG_ERROR:
		return false
	var new_board: BoardModel = _create_board(new_level)
	if new_board == null:
		# Back to the settings of the level in play.
		_generator.frozen_blue_chance = level.frozen_blue_chance
		_generator.stone_spawn_rate = level.stone_spawn_rate
		return false
	level = new_level
	_resolver.super_system.enabled_colors = level.supers_enabled
	score_system.target_score = level.target_score
	# A new level starts with a history of its own.
	state_machine.history.clear()
	if board != null:
		board.clear()
	show_board(new_board)
	attempt_started.emit()
	return true


## Runs a MechanicsTools tool on a copy of the board, between moves only. The copy takes
## the place of the board if the tool succeeds; the score stays.
func run_dev_tool(tool: Callable) -> MechanicsTools.Outcome:
	if state != State.READY or board == null:
		return MechanicsTools.Outcome.refused("only between moves")
	var trial: BoardModel = BoardSerializer.from_data(BoardSerializer.to_data(board))
	var outcome: MechanicsTools.Outcome = tool.call(trial, _dev_rng)
	if not outcome.ok:
		return outcome
	if not MatchFinder.find_matches(trial).is_empty() or not MoveSystem.has_possible_move(trial):
		return MechanicsTools.Outcome.refused("the board would not be playable")
	board.clear()
	board = trial
	_clear_preview()
	board_view.build(board)
	# Stays until the next gesture, which replaces it with its own preview.
	board_view.show_highlight(outcome.cells)
	return outcome


func dev_setup_match(color: Tile.AppleColor) -> MechanicsTools.Outcome:
	return run_dev_tool(func(trial: BoardModel, rng: RandomNumberGenerator) -> MechanicsTools.Outcome:
		return MechanicsTools.setup_match(trial, color, level.colors, rng))


func dev_spawn_super(color: Tile.AppleColor) -> MechanicsTools.Outcome:
	return run_dev_tool(func(trial: BoardModel, rng: RandomNumberGenerator) -> MechanicsTools.Outcome:
		return MechanicsTools.spawn_super(trial, color, rng))


func dev_clear_debuffs() -> MechanicsTools.Outcome:
	return run_dev_tool(func(trial: BoardModel, rng: RandomNumberGenerator) -> MechanicsTools.Outcome:
		return MechanicsTools.clear_debuffs(trial, level.colors, rng))
