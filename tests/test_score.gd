extends SceneTree
## Run: godot --headless --path . --script res://tests/test_score.gd

const CascadeBoard: GDScript = preload("res://tests/cascade_test_board.gd")
const COLORS: Dictionary[String, Tile.AppleColor] = {
	"R": Tile.AppleColor.RED,
	"C": Tile.AppleColor.CYAN,
	"L": Tile.AppleColor.LIME,
	"G": Tile.AppleColor.GREEN,
	"B": Tile.AppleColor.BROWN,
	"E": Tile.AppleColor.BEIGE,
}

var _failures: int = 0
var _all_colors: Array[Tile.AppleColor] = []


func _initialize() -> void:
	_all_colors.assign(Tile.AppleColor.values().slice(0, 6))
	_run()


func _run() -> void:
	_test_config()
	_test_groups()
	_test_cascade()
	_test_super()
	_test_config_is_used()
	_test_total()
	await _test_hud()
	await _test_game_score()
	await _test_level_complete()
	await _test_below_target()
	print("RESULT: ", "PASS" if _failures == 0 else "FAIL (%d)" % _failures)
	quit(0 if _failures == 0 else 1)


func _test_config() -> void:
	var config: ScoreConfig = load("res://levels/score_config.tres")
	_check(config.apple == 10 and config.group_of_4_bonus == 50
			and config.group_of_5_or_more_bonus == 150 and config.apple_removed_by_super == 15
			and config.cascade_factor == 0.5, "values in score_config.tres")


func _test_groups() -> void:
	_expect("group of 3", ["R R R", "C G C"], 0, 30)
	_expect("L of 3", ["R C", "R R"], 0, 30)
	_expect("two groups of 3", ["R R R", "C C C"], 0, 60)
	_expect("group of 4", ["R R R R", "C G C G"], 0, 90)
	_expect("square", ["R R C", "R R G"], 0, 90)
	_expect("group of 5", ["R R R R R", "C G C G C"], 0, 200)
	_expect("group of 6", ["R R R", "R R R"], 0, 210)
	_expect("group of 4 LIME that makes a SUPER", ["L L L L", "C G C G"], 0, 90)
	_expect("groups of 3, 4 and 5", ["R R R C B", "G G G G B", "E E E E E"], 0, 30 + 90 + 200)


func _test_cascade() -> void:
	_expect("group of 3, cascade 1", ["R R R", "C G C"], 1, 45)
	_expect("group of 3, cascade 2", ["R R R", "C G C"], 2, 60)
	_expect("group of 3, cascade 3", ["R R R", "C G C"], 3, 75)
	_expect("the bonus is multiplied too", ["R R R R", "C G C G"], 1, 135)
	_expect("group of 5, cascade 2", ["R R R R R", "C G C G C"], 2, 400)


func _test_super() -> void:
	# 3 of the group, 3 more in the column.
	_expect("SUPER clears a column of 4", ["B L* L L", "C G R E", "R C B G", "E B R C"], 0,
			30 + 3 * 15)
	_expect("group along the column counts as the group", ["B C R", "E L* G", "R L L", "G B C"], 0,
			30 + 2 * 15)
	_expect("two SUPER", ["L* L L* B", "C G R E"], 0, 30 + 2 * 15)
	_expect("second SUPER in the column", ["L* L L", "C G R", "L* B C", "G R B"], 0, 30 + 3 * 15)
	_expect("cell of a group and of the effect counts once, as the group",
			["L* L L C", "G B C G", "R R R B", "E C B E"], 0, 30 + 30 + 2 * 15)
	_expect("SUPER and a new SUPER", ["L L* L L", "C G R E", "R C B G"], 0, 90 + 2 * 15)
	_expect("SUPER in cascade 2", ["B L* L L", "C G R E", "R C B G", "E B R C"], 2,
			(30 + 3 * 15) * 2)
	_expect("half a point is rounded up", ["B L* L L", "C G R E"], 1, 68)


func _test_config_is_used() -> void:
	var config: ScoreConfig = ScoreConfig.new()
	config.apple = 1
	config.group_of_4_bonus = 2
	config.group_of_5_or_more_bonus = 3
	config.apple_removed_by_super = 4
	config.cascade_factor = 1.0
	var system: ScoreSystem = ScoreSystem.new(config, 7)
	_check(system.target_score == 7 and not system.is_target_reached(), "target of the level")
	var groups: Array[MatchGroup] = [_group(3), _group(4), _group(5)]
	_check(system.add_step(groups, 2, 1) == (3 + 4 + 2 + 5 + 3 + 8) * 2, "values from the config")


func _test_total() -> void:
	var system: ScoreSystem = ScoreSystem.new(ScoreConfig.new(), 75)
	var groups: Array[MatchGroup] = [_group(3)]
	system.add_step(groups, 0, 0)
	_check(system.score == 30 and not system.is_target_reached(), "below the target")
	system.add_step(groups, 0, 1)
	_check(system.score == 75 and system.is_target_reached(), "exactly the target is enough")
	system.reset()
	_check(system.score == 0 and not system.is_target_reached(), "reset")


func _test_hud() -> void:
	var game: Game = await _create_game()
	_check(game.get_node("%Title").text + " " + game.get_node("%Subtitle").text
			== "AppleRush Prototype 0.2", "HUD title")
	_check(_score_text(game) == "Score: 0 / 1000", "HUD score at start")
	_check(_state_text(game) == "READY" and not _complete_is_shown(game), "HUD state at start")
	var shown: Array = []
	for state: Game.State in Game.State.values():
		# Not a real game: only what the HUD makes of every state.
		game.state_machine._current = state
		game.state_machine.changed.emit(state)
		shown.append(_state_text(game))
	_check(shown == ["LOADING", "LEVEL CONFIG ERROR", "READY", "DRAGGING", "SNAPPING", "VALIDATING",
			"ROLLBACK", "MATCH REMOVAL", "SUPER RESOLUTION", "GRAVITY", "SPAWN", "CASCADE CHECK",
			"LEVEL COMPLETE", "NO MOVES", "CASCADE LIMIT", "LEVEL SELECT"],
			"HUD shows every state")
	var screen: Rect2 = root.get_visible_rect()
	var fits: bool = true
	for node_name: String in ["%Title", "%Subtitle", "%ScoreLabel", "%StateLabel", "%RestartButton",
			"%RegenerateButton"]:
		fits = fits and screen.encloses(game.get_node(node_name).get_global_rect())
		fits = fits and not game.get_node(node_name).get_global_rect().intersects(
				game.board_view.get_global_rect())
	_check(fits, "HUD is on the screen and not over the board")
	game.free()


func _test_game_score() -> void:
	var game: Game = await _create_game()
	var texts: Array = []
	_start_cascade(game)
	while game.is_resolving():
		if _score_text(game) not in texts:
			texts.append(_score_text(game))
		await process_frame
	_check(texts == ["Score: 30 / 1000", "Score: 75 / 1000", "Score: 135 / 1000"],
			"HUD score grows with every step")
	_check(game.score_system.score == 135 and game.state == Game.State.READY, "score of a cascade")

	game.board_view.rollback_duration = 0.0
	game.input_controller.line_released.emit(MoveSystem.Axis.HORIZONTAL, 3, 1.0)
	var valid: bool = game.score_system.score != 135
	_check(not valid and game.state == Game.State.READY, "an invalid move gives nothing")
	game.regenerate()
	_check(game.score_system.score == 0 and _score_text(game) == "Score: 0 / 1000",
			"a new board starts from 0")
	game.free()


## Reached at cascade step 1; step 2 must still be played and counted.
func _test_level_complete() -> void:
	var game: Game = await _create_game()
	game.score_system.target_score = 40
	var states: Array = []
	game.state_changed.connect(func(state: Game.State) -> void: states.append(state))
	_start_cascade(game)
	var early: bool = false
	while game.is_resolving():
		early = early or _complete_is_shown(game)
		await process_frame
	_check(game.score_system.score == 135 and not early
			and game.board.to_debug_string() == "\n".join(PackedStringArray(CascadeBoard.FINAL_ROWS)),
			"the cascade is finished after the target is reached")
	_check(states == [Game.State.SNAPPING, Game.State.VALIDATING,
			Game.State.MATCH_REMOVAL, Game.State.GRAVITY, Game.State.SPAWN, Game.State.CASCADE_CHECK,
			Game.State.MATCH_REMOVAL, Game.State.GRAVITY, Game.State.SPAWN, Game.State.CASCADE_CHECK,
			Game.State.MATCH_REMOVAL, Game.State.GRAVITY, Game.State.SPAWN, Game.State.CASCADE_CHECK,
			Game.State.LEVEL_COMPLETE],
			"then LEVEL_COMPLETE without READY")
	await process_frame
	_check(_complete_is_shown(game) and _state_text(game) == "LEVEL COMPLETE"
			and _score_text(game) == "Score: 135 / 40", "LEVEL COMPLETE is shown")
	_check(root.get_visible_rect().encloses(
			game.get_node("%Message").get_child(0).get_global_rect()), "and fits the screen")

	var dragged: Array = []
	game.input_controller.line_dragged.connect(
			func(_axis: int, _line: int, _offset: float) -> void: dragged.append(true))
	var before: String = game.board.to_debug_string()
	for touch: bool in [false, true]:
		_drag(game, touch)
	await create_timer(0.5).timeout
	_check(dragged.is_empty() and game.board.to_debug_string() == before
			and game.state == Game.State.LEVEL_COMPLETE, "gameplay input is blocked")

	_click(game.regenerate_button.get_global_rect().get_center())
	_check(game.state == Game.State.READY and game.score_system.score == 0
			and not _complete_is_shown(game) and game.input_controller.enabled,
			"Regenerate starts again")
	game.free()


func _test_below_target() -> void:
	var game: Game = await _create_game()
	game.resolve_pause = 0.0
	game.score_system.target_score = 136
	_start_cascade(game)
	_check(game.state == Game.State.READY and not _complete_is_shown(game), "135 of 136 is READY")
	game.score_system.target_score = 135
	_start_cascade(game)
	_check(game.state == Game.State.LEVEL_COMPLETE, "135 of 135 is LEVEL_COMPLETE")
	game.free()


func _create_game() -> Game:
	var game: Game = load("res://scenes/main.tscn").instantiate()
	# 0.3.8: Level 1 has its own target now (balance); the HUD is tested on the level of
	# Prototype 0.1 (1000 to win), given here in its old format.
	game.level = LevelConfig.parse('{"id": 1, "mode": "prototype", "width": 8, "height": 6, "colors": ["RED", "CYAN", "LIME", "GREEN", "BROWN", "BEIGE"], "supers_enabled": ["LIME"], "target_score": 1000}', "level of 0.1")
	root.add_child(game)
	await process_frame
	await process_frame
	game.board_view.snap_duration = 0.0
	game.board_view.set_resolve_durations(0.0)
	game.cascade_diagnostics = false
	return game


func _start_cascade(game: Game) -> void:
	game._resolver = BoardResolver.new(CascadeBoard.ScriptedGenerator.new(CascadeBoard.SPAWN))
	game.show_board(CascadeBoard.create())
	game.input_controller.line_released.emit(CascadeBoard.MOVE_AXIS, CascadeBoard.MOVE_LINE,
			float(CascadeBoard.MOVE_OFFSET))


func _drag(game: Game, touch: bool) -> void:
	var from: Vector2 = game.board_view.cell_to_screen(Vector2i(0, 0))
	for phase: int in 3:
		var event: InputEvent
		if phase == 1:
			event = InputEventScreenDrag.new() if touch else InputEventMouseMotion.new()
		elif touch:
			event = InputEventScreenTouch.new()
			event.pressed = phase == 0
		else:
			event = InputEventMouseButton.new()
			event.button_index = MOUSE_BUTTON_LEFT
			event.pressed = phase == 0
		event.position = from if phase == 0 else from + Vector2(400, 0)
		root.push_input(event, true)


func _click(position: Vector2) -> void:
	for pressed: bool in [true, false]:
		var event: InputEventMouseButton = InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = position
		root.push_input(event, true)


func _score_text(game: Game) -> String:
	return game.get_node("%ScoreLabel").text


func _state_text(game: Game) -> String:
	return game.get_node("%StateLabel").text


func _complete_is_shown(game: Game) -> bool:
	return (game.get_node("%Message").is_visible_in_tree()
			and game.get_node("%MessageLabel").text == "LEVEL COMPLETE")


## Points of one step, with the groups and effects found by BoardResolver.
func _expect(label: String, rows: Array, cascade_step: int, expected: int) -> void:
	var resolver: BoardResolver = BoardResolver.new(BoardGenerator.new())
	resolver.begin(_board(rows), _all_colors)
	resolver.remove_matches()
	var system: ScoreSystem = ScoreSystem.new(ScoreConfig.new(), 1000)
	var points: int = system.add_step(resolver.matches, resolver.effect_cells.size(), cascade_step)
	_check(points == expected and system.score == expected,
			"%s: %d (expected %d)" % [label, points, expected])


func _group(group_size: int) -> MatchGroup:
	var cells: Array[Vector2i] = []
	for i: int in group_size:
		cells.append(Vector2i(i, 0))
	return MatchGroup.new(Tile.AppleColor.RED, cells)


func _board(rows: Array) -> BoardModel:
	var width: int = rows[0].split(" ").size()
	var board: BoardModel = BoardModel.new(width, rows.size())
	for row: int in rows.size():
		var symbols: PackedStringArray = rows[row].split(" ")
		for col: int in width:
			var kind: Tile.TileKind = Tile.TileKind.NORMAL
			if symbols[col].ends_with("*"):
				kind = Tile.TileKind.SUPER
			board.set_tile(col, row, Tile.new(COLORS[symbols[col][0]], kind))
	return board


func _check(ok: bool, label: String) -> void:
	print("ok   " if ok else "FAIL ", label)
	if not ok:
		_failures += 1
