extends SceneTree
## Run: godot --headless --path . --script res://tests/test_state_machine.gd
##
## Expected messages: "GameStateMachine: ... is not allowed" for every forbidden pair of
## states, one "LevelConfig: no file", one "BoardResolver: stopped after".

const CascadeBoard: GDScript = preload("res://tests/cascade_test_board.gd")
const S: Dictionary = GameStateMachine.State
const COLORS: Dictionary[String, Tile.AppleColor] = {
	"R": Tile.AppleColor.RED,
	"C": Tile.AppleColor.CYAN,
	"L": Tile.AppleColor.LIME,
	"G": Tile.AppleColor.GREEN,
	"B": Tile.AppleColor.BROWN,
	"E": Tile.AppleColor.BEIGE,
}
const STEP: Array = ["MATCH_REMOVAL", "GRAVITY", "SPAWN", "CASCADE_CHECK"]
## Column 2 up by one makes L* L L; L* hits B*, which clears its row.
const CHAIN: Array = ["L* L B B", "B* G L E", "E B C G", "G C E C"]

var _failures: int = 0


func _initialize() -> void:
	_run()


func _run() -> void:
	_test_table()
	_test_go_and_restart()
	_test_history()
	await _test_sequences()
	await _test_input_gate()
	await _test_restart_inside_signal()
	await _test_restart_between_frames()
	await _test_restart_inside_other_signals()
	await _test_ends_of_level()
	await _test_unstable_board()
	await _test_no_level()
	await _test_random_session()
	await _test_random_interruptions()
	print("RESULT: ", "PASS" if _failures == 0 else "FAIL (%d)" % _failures)
	quit(0 if _failures == 0 else 1)


# ------------------------------------------------------------ the machine itself

func _test_table() -> void:
	var complete: bool = GameStateMachine.TRANSITIONS.size() == S.size()
	for state: int in S.values():
		complete = complete and GameStateMachine.TRANSITIONS.has(state)
	_check(complete, "every state has its transitions")
	var reached: Dictionary = {S.LOADING: true}
	var queue: Array = [S.LOADING]
	while not queue.is_empty():
		for to: int in GameStateMachine.TRANSITIONS[queue.pop_front()]:
			if not reached.has(to):
				reached[to] = true
				queue.append(to)
	# 0.3.2: restart() leads to LEVEL_SELECT as well as to READY, from any loaded state.
	if reached.has(S.READY):
		reached[S.LEVEL_SELECT] = true
	_check(reached.size() == S.size(), "every state can be reached")
	var to_gravity: Array = []
	var to_ends: Array = []
	for state: int in S.values():
		if S.GRAVITY in GameStateMachine.TRANSITIONS[state]:
			to_gravity.append(state)
		if (S.LEVEL_COMPLETE in GameStateMachine.TRANSITIONS[state]
				or S.NO_MOVES in GameStateMachine.TRANSITIONS[state]):
			to_ends.append(state)
	_check(to_gravity == [S.MATCH_REMOVAL], "gravity follows only a finished removal")
	_check(to_ends == [S.CASCADE_CHECK], "the level ends only after the cascade check")
	var dead: bool = true
	for state: int in S.values():
		# 0.2.11: CASCADE_LIMIT is an end too; only Restart leaves it.
		# 0.3.2: LEVEL_SELECT too; restart() leaves it.
		if state not in [S.LEVEL_COMPLETE, S.NO_MOVES, S.LEVEL_CONFIG_ERROR, S.CASCADE_LIMIT, S.LEVEL_SELECT]:
			dead = dead and not GameStateMachine.TRANSITIONS[state].is_empty()
	_check(dead, "no state is a trap except the ends")


func _test_go_and_restart() -> void:
	var wrong: int = 0
	var pairs: int = 0
	for from: int in S.values():
		for to: int in S.values():
			pairs += 1
			var machine: GameStateMachine = GameStateMachine.new()
			machine._current = from
			var sent: Array = []
			machine.changed.connect(func(state: int) -> void: sent.append(state))
			var allowed: bool = to in GameStateMachine.TRANSITIONS[from]
			if machine.can_go(to) != allowed or machine.go(to) != allowed:
				wrong += 1
			if machine.current != (to if allowed else from) or sent != ([to] if allowed else []):
				wrong += 1
	_check(wrong == 0, "%d pairs of states: allowed ones happen, others change nothing" % pairs)

	wrong = 0
	for from: int in S.values():
		var machine: GameStateMachine = GameStateMachine.new()
		machine._current = from
		var log: Array = []
		machine.changed.connect(func(state: int) -> void: log.append(state))
		var run: int = machine.run_id
		var done: bool = machine.restart(func() -> void: log.append("clean"))
		if from == S.LEVEL_CONFIG_ERROR:
			if done or not log.is_empty() or machine.current != from or machine.run_id != run:
				wrong += 1
		else:
			var expected: Array = ["clean"] if from == S.READY else ["clean", S.READY]
			if not done or log != expected or machine.current != S.READY or machine.run_id == run:
				wrong += 1
	_check(wrong == 0, "restart from every state: clean up first, READY after")

	var accepting: Array = []
	var resolving: Array = []
	for state: int in S.values():
		var machine: GameStateMachine = GameStateMachine.new()
		machine._current = state
		if machine.accepts_input():
			accepting.append(state)
		if machine.is_resolving():
			resolving.append(state)
	_check(accepting == [S.READY, S.DRAGGING], "input states")
	_check(resolving == [S.MATCH_REMOVAL, S.SUPER_RESOLUTION, S.GRAVITY, S.SPAWN, S.CASCADE_CHECK],
			"resolving states")


func _test_history() -> void:
	var machine: GameStateMachine = GameStateMachine.new()
	_check(machine.history_enabled == OS.is_debug_build(), "history belongs to debug builds")
	machine.history_enabled = true
	machine.go(S.READY)
	machine.go(S.DRAGGING)
	machine.restart(func() -> void: pass)
	var entries: Array = machine.history.map(func(entry: Array) -> Array: return entry.slice(0, 3))
	_check(entries == [[S.LOADING, S.READY, "go"], [S.READY, S.DRAGGING, "go"],
			[S.DRAGGING, S.READY, "restart"]], "history keeps transitions and restarts")
	_check("READY -> DRAGGING (go)" in machine.get_history_text()
			and machine.get_history_text(1).count("\n") == 0, "history as text")
	for i: int in 300:
		machine.go(S.DRAGGING)
		machine.go(S.READY)
	_check(machine.history.size() == GameStateMachine.HISTORY_LIMIT, "history is limited")
	machine = GameStateMachine.new()
	machine.history_enabled = false
	machine.go(S.READY)
	machine.restart(func() -> void: pass)
	_check(machine.history.is_empty() and machine.get_history_text().is_empty(), "no history when it is off")


# ------------------------------------------------------------ the game

func _test_sequences() -> void:
	var game: Game = await _create_game()
	for touch: bool in [false, true]:
		var name: String = "touch" if touch else "mouse"
		_scripted(game, ["G", "B", "R"])
		var states: Array = _listen(game)
		game.show_board(_board(["E R B", "G C R", "R R C", "C B G"]))
		_gesture(game, touch, Vector2i(2, 1), Vector2(0, 1))
		await _wait_rest(game)
		_check(states == ["DRAGGING", "SNAPPING", "VALIDATING"] + STEP + ["READY"], "%s: valid move" % name)

		game.show_board(_board(["E R B", "G C R", "R R C", "C B G"]))
		states = _listen(game)
		var before: String = game.board.to_debug_string()
		_gesture(game, touch, Vector2i(0, 0), Vector2(1, 0))
		await _wait_rest(game)
		_check(states == ["DRAGGING", "SNAPPING", "VALIDATING", "ROLLBACK", "READY"]
				and game.board.to_debug_string() == before, "%s: invalid move" % name)

		states = _listen(game)
		_gesture(game, touch, Vector2i(0, 0), Vector2(0.3, 0))
		await _wait_rest(game)
		_check(states == ["DRAGGING", "SNAPPING", "VALIDATING", "READY"], "%s: not a move" % name)

		states = _listen(game)
		_press(game, touch, Vector2i(0, 0))
		_move(game, touch, Vector2i(0, 0), Vector2(0.5, 0))
		game.input_controller.cancel()
		_check(states == ["DRAGGING", "READY"], "%s: cancelled drag" % name)

		states = _listen(game)
		_press(game, touch, Vector2i(0, 0))
		_release(game, touch, Vector2i(0, 0), Vector2(1, 0))
		await _wait_rest(game)
		_check(states == ["SNAPPING", "VALIDATING", "ROLLBACK", "READY"], "%s: gesture without moving" % name)

		states = _listen(game)
		_press(game, touch, Vector2i(0, 0))
		_release(game, touch, Vector2i(0, 0), Vector2.ZERO)
		_check(states.is_empty(), "%s: tap" % name)

		_scripted(game, CascadeBoard.SPAWN)
		game.show_board(CascadeBoard.create())
		states = _listen(game)
		_gesture(game, touch, Vector2i(2, 1), Vector2(0, 1))
		await _wait_rest(game)
		_check(states == ["DRAGGING", "SNAPPING", "VALIDATING"] + STEP + STEP + STEP + ["READY"],
				"%s: two cascades repeat the step" % name)

		_scripted(game, ["R", "C", "E", "G", "L"])
		game.show_board(_board(CHAIN))
		states = _listen(game)
		_gesture(game, touch, Vector2i(2, 1), Vector2(0, -1))
		_check(game.state == S.SUPER_RESOLUTION, "%s: chain" % name)
		await _wait_rest(game)
		_check(states.slice(0, 8) == ["DRAGGING", "SNAPPING", "VALIDATING", "MATCH_REMOVAL",
				"SUPER_RESOLUTION", "MATCH_REMOVAL", "GRAVITY", "SPAWN"], "%s: states of a chain" % name)
	game.free()


## The controller has no state of its own, and no state but READY and DRAGGING lets a
## gesture through.
func _test_input_gate() -> void:
	var game: Game = await _create_game()
	var agrees: bool = true
	var kept: GameStateMachine.State = game.state
	for state: int in S.values():
		game.state_machine._current = state
		agrees = agrees and game.input_controller.enabled == (state in [S.READY, S.DRAGGING])
	game.state_machine._current = kept
	_check(agrees, "input is open exactly in READY and DRAGGING")

	_scripted(game, CascadeBoard.SPAWN)
	game.show_board(CascadeBoard.create())
	var opened: Array = []
	var drags: Array = []
	game.input_controller.line_dragged.connect(
			func(_a: int, _l: int, _o: float) -> void: drags.append(game.state))
	game.state_changed.connect(func(state: int) -> void:
		if state not in [S.READY, S.DRAGGING]:
			if game.input_controller.enabled:
				opened.append(state)
			for touch: bool in [false, true]:
				_press(game, touch, Vector2i(0, 0))
				_move(game, touch, Vector2i(0, 0), Vector2(0.5, 0))
				_release(game, touch, Vector2i(0, 0), Vector2(0.5, 0)))
	game.input_controller.line_released.emit(MoveSystem.Axis.VERTICAL, 2, 1.0)
	while game.is_resolving():
		for touch: bool in [false, true]:
			_gesture(game, touch, Vector2i(0, 0), Vector2(1, 0))
		await process_frame
	_check(opened.is_empty() and drags.is_empty()
			and game.board.to_debug_string() == "\n".join(PackedStringArray(CascadeBoard.FINAL_ROWS)),
			"gestures in every state of two cascades and between frames do nothing")

	var ignored: bool = true
	var run: int = game.state_machine.history.size()
	for state: int in S.values():
		if state in [S.READY, S.DRAGGING]:
			continue
		game.state_machine._current = state
		var before: String = game.board.to_debug_string()
		game.input_controller.line_dragged.emit(MoveSystem.Axis.HORIZONTAL, 0, 1.0)
		game.input_controller.line_released.emit(MoveSystem.Axis.HORIZONTAL, 0, 1.0)
		ignored = ignored and game.state == state and game.board.to_debug_string() == before
	game.state_machine._current = S.READY
	_check(ignored and game.state_machine.history.size() == run, "late signals of a gesture are ignored")
	game.free()


## Restart from a listener, at the very moment a state begins.
func _test_restart_inside_signal() -> void:
	for state: int in S.values():
		if state in [S.LOADING, S.LEVEL_CONFIG_ERROR]:
			continue
		var game: Game = await _create_game()
		var seen: Array = [false]
		var dirty: Array = [false]
		game.state_changed.connect(func(new_state: int) -> void:
			if new_state == S.READY and seen[0] and not _is_fresh(game):
				dirty[0] = true
			if new_state == state and not seen[0]:
				seen[0] = true
				game.restart())
		_bring_to(game, state)
		var started: int = Time.get_ticks_msec()
		while not seen[0] and Time.get_ticks_msec() - started < 3000:
			await process_frame
		var fresh: bool = _is_fresh(game) and _running_tweens() == 0
		var board: BoardModel = game.board
		var text: String = board.to_debug_string()
		_release(game, false, Vector2i(0, 0), Vector2(2, 0))
		await create_timer(0.5).timeout
		_check(seen[0] and fresh and not dirty[0] and game.board == board
				and board.to_debug_string() == text and _is_fresh(game) and _rejected(game) == 0,
				"restart inside the signal of %s" % S.find_key(state))
		# The limit of 1, set to reach CASCADE_LIMIT, is not part of what is checked here.
		game._resolver.max_cascade_steps = BoardResolver.DEFAULT_MAX_CASCADE_STEPS
		_check(await _can_play(game), "and the game can be played after it")
		game.free()


## Restart by the button, some frames after the state began.
func _test_restart_between_frames() -> void:
	for state: int in [S.READY, S.DRAGGING, S.SNAPPING, S.ROLLBACK, S.MATCH_REMOVAL,
			S.SUPER_RESOLUTION, S.CASCADE_CHECK, S.LEVEL_COMPLETE, S.NO_MOVES, S.CASCADE_LIMIT]:
		var ok: bool = true
		for frames: int in 3:
			var game: Game = await _create_game()
			_bring_to(game, state)
			var started: int = Time.get_ticks_msec()
			while game.state != state and Time.get_ticks_msec() - started < 3000:
				await process_frame
			for i: int in frames:
				await process_frame
			ok = ok and game.state == state
			if state == S.DRAGGING:
				game.restart_button.pressed.emit()
			else:
				_click(game.restart_button.get_global_rect().get_center())
			ok = ok and _is_fresh(game) and _running_tweens() == 0
			var board: BoardModel = game.board
			var text: String = board.to_debug_string()
			await create_timer(0.3).timeout
			ok = ok and game.board == board and board.to_debug_string() == text
			ok = ok and _is_fresh(game) and _rejected(game) == 0
			_release(game, false, Vector2i(0, 0), Vector2.ZERO)
			game._resolver.max_cascade_steps = BoardResolver.DEFAULT_MAX_CASCADE_STEPS
			ok = ok and await _can_play(game)
			game.free()
		_check(ok, "restart in %s after 0, 1 and 2 frames" % S.find_key(state))


func _test_restart_inside_other_signals() -> void:
	for signal_name: String in ["super_activated", "super_effect_resolved", "super_destroyed",
			"super_created", "line_dragged", "line_released", "drag_cancelled", "line_settled"]:
		var game: Game = await _create_game()
		game.show_board(_board(["L* L C L", "B* G L B", "C E B R"]))
		var fired: Array = [0]
		var restart: Callable = func() -> void:
			fired[0] += 1
			if fired[0] == 1:
				game.restart()
		var system: SuperSystem = game._resolver.super_system
		match signal_name:
			"super_activated", "super_destroyed", "super_created":
				system.get(signal_name).connect(func(_t: Tile, _c: Vector2i) -> void: restart.call())
			"super_effect_resolved":
				system.super_effect_resolved.connect(
						func(_t: Tile, _c: Vector2i, _h: Array[Vector2i]) -> void: restart.call())
			"line_dragged", "line_released":
				game.input_controller.get(signal_name).connect(
						func(_a: int, _l: int, _o: float) -> void: restart.call())
			"drag_cancelled":
				game.input_controller.drag_cancelled.connect(restart)
			"line_settled":
				game.board_view.line_settled.connect(restart)
		_press(game, false, Vector2i(2, 1))
		_move(game, false, Vector2i(2, 1), Vector2(0, -0.9))
		if signal_name == "drag_cancelled":
			game.input_controller.cancel()
		_release(game, false, Vector2i(2, 1), Vector2(0, -1))
		var started: int = Time.get_ticks_msec()
		while fired[0] == 0 and Time.get_ticks_msec() - started < 3000:
			await process_frame
		var fresh: bool = _is_fresh(game) and _running_tweens() == 0
		var text: String = game.board.to_debug_string()
		await create_timer(0.5).timeout
		_check(fired[0] > 0 and fresh and game.board.to_debug_string() == text and _is_fresh(game)
				and _rejected(game) == 0, "restart inside %s" % signal_name)
		game.free()


func _test_ends_of_level() -> void:
	var game: Game = await _create_game()
	game.resolve_pause = 0.0
	for target: int in [1, 30, 40, 75, 76, 135]:
		game.score_system.target_score = target
		_scripted(game, CascadeBoard.SPAWN)
		game.show_board(CascadeBoard.create())
		var states: Array = _listen(game)
		var stable: Array = []
		var listener: Callable = func(state: int) -> void:
			if state == S.LEVEL_COMPLETE:
				stable.append(_is_stable(game))
		game.state_changed.connect(listener)
		game.input_controller.line_released.emit(MoveSystem.Axis.VERTICAL, 2, 1.0)
		game.state_changed.disconnect(listener)
		_check(states == ["SNAPPING", "VALIDATING"] + STEP + STEP + STEP + ["LEVEL_COMPLETE"]
				and stable == [true], "target %d: LEVEL_COMPLETE once, after the cascade" % target)
	game.score_system.target_score = 1000000

	_scripted(game, ["L", "E", "G"])
	game.show_board(_board(["R R C", "L G R", "B E B"]))
	var states: Array = _listen(game)
	game.input_controller.line_released.emit(MoveSystem.Axis.HORIZONTAL, 1, 1.0)
	_check(states == ["SNAPPING", "VALIDATING"] + STEP + ["NO_MOVES"] and _is_stable(game),
			"NO_MOVES only after the check")
	_check(game.hud._message.visible and game.hud._message_label.text == "NO MOVES", "the message follows the state")
	game.restart()
	_check(not game.hud._message.visible, "and goes with it")

	# In between there is no move either, but the cascade goes on.
	_scripted(game, ["R", "R", "R", "L", "E", "G"])
	game.show_board(_board(["R R C", "L G R", "B E B"]))
	states = _listen(game)
	game.input_controller.line_released.emit(MoveSystem.Axis.HORIZONTAL, 1, 1.0)
	_check(states.count("NO_MOVES") <= 1 and states.find("NO_MOVES") in [-1, states.size() - 1]
			and states.count("CASCADE_CHECK") >= 2, "not asked while a cascade goes on")
	game.free()


## The protection against endless cascades leaves groups on the board.
func _test_unstable_board() -> void:
	var game: Game = await _create_game()
	game.resolve_pause = 0.0
	game.score_system.target_score = 1
	_scripted(game, ["R"])
	game._resolver.max_cascade_steps = 2
	game.show_board(_board(["E R B", "G C R", "R R C", "C B G"]))
	game.input_controller.line_released.emit(MoveSystem.Axis.VERTICAL, 2, 1.0)
	# 0.2.11: not READY any more, an explicit state that only Restart leaves.
	_check(game._resolver.limit_reached and game.state == S.CASCADE_LIMIT and not game.state_machine.accepts_input(),
			"an unstable board decides neither LEVEL_COMPLETE nor NO_MOVES, nor READY")
	game.free()


func _test_no_level() -> void:
	var game: Game = load("res://scenes/main.tscn").instantiate()
	game.level_path = "res://levels/none.json"
	_check(game.state == S.LOADING and not game.state_machine.accepts_input(), "LOADING before the level")
	root.add_child(game)
	await process_frame
	game.restart()
	game.regenerate()
	_check(game.state == S.LEVEL_CONFIG_ERROR and not game.input_controller.enabled
			and game.board == null, "LEVEL_CONFIG_ERROR is final")
	game.free()


## What must be true whenever a state begins.
func _test_random_session() -> void:
	var game: Game = await _create_game()
	game.level = LevelConfig.load_from_file("res://levels/level_dev_supers.json")
	game._resolver.super_system.enabled_colors = game.level.supers_enabled
	game.resolve_pause = 0.0
	game.score_system.target_score = 3000
	# Chains of SUPER apples are rare; without a seed they sometimes do not happen at all.
	game._generator.set_seed(1)
	game._resolver.super_system.set_seed(1)
	game.restart()
	var wrong: Array = []
	var seen: Dictionary = {}
	game.state_changed.connect(func(state: int) -> void:
		seen[state] = true
		var name: String = S.find_key(state)
		if state in [S.READY, S.LEVEL_COMPLETE, S.NO_MOVES] and not _is_stable(game):
			wrong.append(name)
		if state in [S.GRAVITY, S.SPAWN, S.CASCADE_CHECK] and game._resolver.has_pending_supers():
			wrong.append(name)
		if state == S.SUPER_RESOLUTION and not game._resolver.has_pending_supers():
			wrong.append(name)
		if game.input_controller.enabled != (state in [S.READY, S.DRAGGING]):
			wrong.append(name)
		# READY after a restart has no score.
		if state in [S.READY, S.LEVEL_COMPLETE, S.NO_MOVES] and (
				(state == S.LEVEL_COMPLETE) != game.score_system.is_target_reached()):
			wrong.append(name))
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 5
	for i: int in 200:
		if game.state != S.READY:
			game.restart()
		var moves: Array = _moves(game.board)
		var picked: Array = moves[rng.randi_range(0, moves.size() - 1)]
		game.input_controller.line_released.emit(picked[0], picked[1], float(picked[2]))
	_check(wrong.is_empty() and seen.has(S.SUPER_RESOLUTION) and seen.has(S.LEVEL_COMPLETE)
			and _rejected(game) == 0, "200 moves with all SUPER: every state begins as it should %s" % [wrong])
	game.free()


## Gestures, restarts and waiting in random order.
func _test_random_interruptions() -> void:
	var game: Game = await _create_game()
	game.resolve_pause = 0.02
	game.board_view.snap_duration = 0.03
	game.board_view.rollback_duration = 0.03
	game.score_system.target_score = 2000
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 8
	var restarts: int = 0
	var dirty: int = 0
	for i: int in 400:
		match rng.randi_range(0, 6):
			0, 1:
				_press(game, rng.randf() < 0.5, Vector2i(rng.randi_range(0, 7), rng.randi_range(0, 5)))
			2, 3:
				_move(game, rng.randf() < 0.5, Vector2i(rng.randi_range(0, 7), rng.randi_range(0, 5)),
						Vector2(rng.randf_range(-3, 3), rng.randf_range(-3, 3)))
			4:
				_release(game, false, Vector2i(rng.randi_range(0, 7), rng.randi_range(0, 5)), Vector2.ZERO)
				_release(game, true, Vector2i(rng.randi_range(0, 7), rng.randi_range(0, 5)), Vector2.ZERO)
			5:
				for frame: int in rng.randi_range(1, 6):
					await process_frame
			6:
				game.restart()
				restarts += 1
				if not _is_fresh(game):
					dirty += 1
	for touch: bool in [false, true]:
		_release(game, touch, Vector2i(0, 0), Vector2.ZERO)
	game.input_controller.cancel()
	await _wait_rest(game)
	_check(dirty == 0 and restarts > 30 and _rejected(game) == 0
			and game.state in [S.READY, S.LEVEL_COMPLETE, S.NO_MOVES] and _is_stable(game),
			"400 random actions with %d restarts" % restarts)
	game.restart()
	_check(_is_fresh(game) and await _can_play(game), "the game is alive after them")
	game.free()


# ------------------------------------------------------------ helpers

func _create_game() -> Game:
	var game: Game = load("res://scenes/main.tscn").instantiate()
	game.cascade_diagnostics = false
	# 0.3.6: Level 1 has no SUPER any more (owner's decision); the SUPER rules are tested on
	# the level of Prototype 0.1, given here in its old format.
	game.level = LevelConfig.parse('{"id": 1, "mode": "prototype", "width": 8, "height": 6, "colors": ["RED", "CYAN", "LIME", "GREEN", "BROWN", "BEIGE"], "supers_enabled": ["LIME"], "target_score": 1000}', "level of 0.1")
	root.add_child(game)
	await process_frame
	await process_frame
	game.resolve_pause = 0.08
	game.board_view.snap_duration = 0.08
	game.board_view.rollback_duration = 0.08
	game.board_view.set_resolve_durations(0.0)
	game.score_system.target_score = 1000000
	return game


## Starts something that leads to the state.
func _bring_to(game: Game, state: int) -> void:
	match state:
		S.READY:
			_press(game, false, Vector2i(0, 0))
			_move(game, false, Vector2i(0, 0), Vector2(0.4, 0))
			game.input_controller.cancel()
		S.DRAGGING:
			_press(game, false, Vector2i(0, 0))
			_move(game, false, Vector2i(0, 0), Vector2(1.4, 0))
		S.SNAPPING, S.VALIDATING, S.ROLLBACK:
			game.show_board(_board(["E R B", "G C R", "R R C", "C B G"]))
			_gesture(game, false, Vector2i(0, 0), Vector2(1.3, 0))
		S.SUPER_RESOLUTION:
			_scripted(game, ["R", "C", "E", "G", "L"])
			game.show_board(_board(CHAIN))
			_gesture(game, false, Vector2i(2, 1), Vector2(0, -1.2))
		S.LEVEL_SELECT:
			game.level_manager.return_to_level_select()
		S.NO_MOVES:
			_scripted(game, ["L", "E", "G"])
			game.show_board(_board(["R R C", "L G R", "B E B"]))
			_gesture(game, false, Vector2i(0, 1), Vector2(1.2, 0))
		_:
			game.score_system.target_score = 40 if state == S.LEVEL_COMPLETE else 1000000
			_scripted(game, CascadeBoard.SPAWN)
			if state == S.CASCADE_LIMIT:
				game._resolver.max_cascade_steps = 1
			game.show_board(CascadeBoard.create())
			_gesture(game, false, Vector2i(2, 1), Vector2(0, 1.2))


## Plays a valid move to its end. The scripted new apples that some tests use to reach a
## state are not part of the game: with them a move after Restart could cascade almost
## without end (found with APPLERUSH_SEED=31), so the game's own generator comes back.
func _can_play(game: Game) -> bool:
	game.score_system.target_score = 1000000
	game._resolver = BoardResolver.new(game._generator)
	game._resolver.super_system.enabled_colors = game.level.supers_enabled
	var moves: Array = _moves(game.board)
	var axis: MoveSystem.Axis = moves[0][0]
	var start: Vector2i = (Vector2i(0, moves[0][1]) if axis == MoveSystem.Axis.HORIZONTAL
			else Vector2i(moves[0][1], 0))
	_gesture(game, false, start, Vector2(moves[0][2], 0) if axis == MoveSystem.Axis.HORIZONTAL
			else Vector2(0, moves[0][2]))
	await _wait_rest(game)
	return game.score_system.score > 0 and _is_stable(game) and game.state in [S.READY, S.NO_MOVES]


## Everything a restart promises.
func _is_fresh(game: Game) -> bool:
	return (game.state == S.READY and game.input_controller.enabled
			and not game.input_controller.is_dragging()
			and game.score_system.score == 0 and _is_stable(game)
			and MoveSystem.has_possible_move(game.board)
			and game._pause_tween == null and game.board_view._snap_tween == null
			and game.board_view._flash_tween == null
			and game.board_view.get_highlighted_cells().is_empty()
			and game.board_view.get_flashed_cells().is_empty()
			and game.board_view._moved_line == BoardView.NO_LINE
			and not game._resolver.has_pending_supers()
			and game._resolver.super_system.get_hit_cells().is_empty()
			and game._resolver.matches.is_empty() and game._resolver.cascade_step == 0
			and game.current_matches.is_empty()
			and not game.hud._message.visible and game.hud._state_label.text == "READY"
			and game.hud._score_label.text == "Score: 0 / %d" % game.score_system.target_score
			and _view_matches(game))


func _is_stable(game: Game) -> bool:
	return "." not in game.board.to_debug_string() and MatchFinder.find_matches(game.board).is_empty()


func _view_matches(game: Game) -> bool:
	for row: int in game.board.get_height():
		for col: int in game.board.get_width():
			var cell: Vector2i = Vector2i(col, row)
			var tile: Tile = game.board.get_tile(col, row)
			var view: TileView = game.board_view.get_tile_view(cell)
			if view == null or view.color != tile.color or view.kind != tile.kind:
				return false
			if view.get_global_transform_with_canvas().origin.distance_to(
					game.board_view.cell_to_screen(cell)) > 0.1:
				return false
	return true


func _running_tweens() -> int:
	var result: int = 0
	for tween: Tween in get_processed_tweens():
		if tween.is_valid() and tween.is_running():
			result += 1
	return result


func _rejected(game: Game) -> int:
	var result: int = 0
	for entry: Array in game.state_machine.history:
		if entry[2] == "rejected":
			result += 1
	return result


## Names of the states from now on.
func _listen(game: Game) -> Array:
	for connection: Dictionary in game.state_changed.get_connections():
		game.state_changed.disconnect(connection.callable)
	var states: Array = []
	game.state_changed.connect(func(state: int) -> void: states.append(S.find_key(state)))
	return states


func _scripted(game: Game, spawn: Array) -> void:
	var symbols: Array[String] = []
	symbols.assign(spawn)
	game._resolver = BoardResolver.new(CascadeBoard.ScriptedGenerator.new(symbols))


func _wait_rest(game: Game) -> void:
	var started: int = Time.get_ticks_msec()
	while (game.state not in [S.READY, S.LEVEL_COMPLETE, S.NO_MOVES]
			and Time.get_ticks_msec() - started < 10000):
		await process_frame


func _moves(board: BoardModel) -> Array:
	var moves: Array = []
	for axis: MoveSystem.Axis in MoveSystem.Axis.values():
		var horizontal: bool = axis == MoveSystem.Axis.HORIZONTAL
		for line: int in (board.get_height() if horizontal else board.get_width()):
			for offset: int in range(1, board.get_width() if horizontal else board.get_height()):
				if not MoveSystem.find_matches_after_shift(board, axis, line, offset).is_empty():
					moves.append([axis, line, offset])
	return moves


func _board(rows: Array) -> BoardModel:
	var width: int = rows[0].split(" ").size()
	var board: BoardModel = BoardModel.new(width, rows.size())
	for row: int in rows.size():
		var symbols: PackedStringArray = rows[row].split(" ")
		for col: int in width:
			var kind: Tile.TileKind = Tile.TileKind.SUPER if symbols[col].ends_with("*") else Tile.TileKind.NORMAL
			board.set_tile(col, row, Tile.new(COLORS[symbols[col][0]], kind))
	return board


func _gesture(game: Game, touch: bool, cell: Vector2i, cells: Vector2) -> void:
	_press(game, touch, cell)
	_move(game, touch, cell, cells)
	_release(game, touch, cell, cells)


func _press(game: Game, touch: bool, cell: Vector2i) -> void:
	_button(touch, game.board_view.cell_to_screen(cell), true)


func _release(game: Game, touch: bool, cell: Vector2i, cells: Vector2) -> void:
	_button(touch, game.board_view.cell_to_screen(cell) + cells * game.board_view.get_cell_size(), false)


func _click(position: Vector2) -> void:
	_button(false, position, true)
	_button(false, position, false)


func _button(touch: bool, position: Vector2, pressed: bool) -> void:
	if touch:
		var event: InputEventScreenTouch = InputEventScreenTouch.new()
		event.position = position
		event.pressed = pressed
		root.push_input(event, true)
	else:
		var event: InputEventMouseButton = InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = position
		event.pressed = pressed
		root.push_input(event, true)


func _move(game: Game, touch: bool, cell: Vector2i, cells: Vector2) -> void:
	var position: Vector2 = game.board_view.cell_to_screen(cell) + cells * game.board_view.get_cell_size()
	if touch:
		var event: InputEventScreenDrag = InputEventScreenDrag.new()
		event.position = position
		root.push_input(event, true)
	else:
		var event: InputEventMouseMotion = InputEventMouseMotion.new()
		event.button_mask = MOUSE_BUTTON_MASK_LEFT
		event.position = position
		root.push_input(event, true)


func _check(ok: bool, label: String) -> void:
	print("ok   " if ok else "FAIL ", label)
	if not ok:
		_failures += 1
