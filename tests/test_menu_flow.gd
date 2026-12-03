extends SceneTree
## Run: godot --headless --path . --script res://tests/test_menu_flow.gd
##
## Main Menu -> Continue / Level Select -> Game -> Results -> Next / Restart / Select, and
## Back on every screen, in one scene that never grows.

const S: Dictionary = GameStateMachine.State
const P: Dictionary = ProgressionModel.State
const SCREEN: Dictionary = Game.Screen
const BACK: int = Node.NOTIFICATION_WM_GO_BACK_REQUEST

var _failures: int = 0
var _quits: Array = [0]


func _initialize() -> void:
	_run()


func _run() -> void:
	_test_continue_rule()
	await _test_fresh_profile()
	await _test_cards()
	await _test_results()
	await _test_last_level()
	await _test_back_menu()
	await _test_back_other_screens()
	await _test_navigation_does_not_grow()
	await _test_settings_and_save()
	await _test_production()
	print("RESULT: ", "PASS" if _failures == 0 else "FAIL (%d)" % _failures)
	quit(0 if _failures == 0 else 1)


func _test_continue_rule() -> void:
	var save: SaveManager = SaveManager.new("")
	var cases: Array = [save.continue_level()]
	save.progression.complete(1, 100)
	save.current_level = 1
	cases.append(save.continue_level())
	save.progression.complete(2, 100)
	save.current_level = 3
	cases.append(save.continue_level())
	save.current_level = 2
	cases.append(save.continue_level())
	save.current_level = 7
	cases.append(save.continue_level())
	# Two open levels not completed (a DEV completion of 5 opened 6): the one played last wins.
	save.progression.complete(5, 100, true)
	save.current_level = 6
	cases.append(save.continue_level())
	save.current_level = 5
	cases.append(save.continue_level())
	for id: int in range(3, 11):
		save.progression.complete(id, 100)
	cases.append(save.continue_level())
	_check(cases == [1, 2, 3, 3, 3, 6, 3, 10], "Continue: the last level if open and not completed, else the first open not completed, else the last %s" % [cases])


func _test_fresh_profile() -> void:
	var game: Game = await _create_game()
	var menu: bool = game.current_screen() == SCREEN.MENU and game.main_menu.visible and game.state == S.LEVEL_SELECT
	menu = menu and game.board_view._tile_views.is_empty() and game.main_menu.get_continue_text() == "Continue: Level 1: First moves"
	game.main_menu.press("Continue: Level 1: First moves")
	_check(menu and game.current_screen() == SCREEN.GAME and game.level.id == 1 and game.state == S.READY
			and not game.main_menu.visible, "a fresh profile opens on the menu; Continue starts Level 1")
	game.free()
	var auto: Game = await _create_game("auto")
	_check(auto.current_screen() == SCREEN.GAME and auto.level.id == 1, "in a test run the first screen is the level unless asked")
	auto.free()


func _test_cards() -> void:
	var game: Game = await _create_game()
	game.main_menu.press("Level Select")
	var select: LevelSelect = game.level_select
	var before: Array = [select._buttons[1].text, select.is_enabled(1), select._buttons[2].text, select.is_enabled(2)]
	select.choose(3)
	var stayed: bool = game.current_screen() == SCREEN.SELECT
	select.choose(1)
	_complete(game)
	var best: int = game.level_manager.progression.best_score(1)
	game.hud.press_action("Levels")
	var after: Array = [select._buttons[1].text, select.is_enabled(2), select.is_enabled(3)]
	_check(before == ["1", true, "2\nlocked", false] and stayed, "cards: 1 open, 2 locked and dimmed; a locked card does nothing")
	_check(after == ["1  ✓\n%d" % best, true, false] and best > 0,
			"after a win the list shows level 1 completed with its best score and level 2 open, without a restart")
	game.free()


func _test_results() -> void:
	var game: Game = await _create_game()
	game.main_menu.press("Continue: Level 1: First moves")
	_complete(game)
	var actions: Array[String] = game.hud.get_action_texts()
	var detail: String = game.hud._detail_label.text
	var score: int = game.score_system.score
	game.hud.press_action("Restart")
	var restarted: bool = game.current_screen() == SCREEN.GAME and game.level.id == 1 and game.score_system.score == 0
	_complete(game)
	game.hud.press_action("Next level")
	_check(actions == (["Next level", "Restart", "Levels"] as Array[String]) and game.current_screen() == SCREEN.GAME
			and detail == "score %d   best %d" % [score, score] and restarted and game.level.id == 2,
			"results: score, best score, Next level, Restart and Levels all work")
	game.free()


func _test_last_level() -> void:
	var game: Game = await _create_game()
	for id: int in range(1, 10):
		game.level_manager.progression.complete(id, 100)
	game.main_menu.press("Level Select")
	game.level_select.choose(10)
	_complete(game)
	_check(game.level.id == 10 and game.hud.get_action_texts() == (["Restart", "Levels"] as Array[String])
			and game.hud._detail_label.text.ends_with("the last level") and not game.level_manager.load_next_level(),
			"Level 10: no Next level, only Restart and Levels")
	game.free()


func _test_back_menu() -> void:
	var game: Game = await _create_game()
	game.propagate_notification(BACK)
	await process_frame
	var first: bool = _quits[0] == 0 and game.current_screen() == SCREEN.MENU and game.hud.get_notice() == "Press Back again to leave"
	game.propagate_notification(BACK)
	await process_frame
	var second: bool = _quits[0] == 1
	game.propagate_notification(BACK)
	await process_frame
	game._back_pressed_at -= 5000
	game.propagate_notification(BACK)
	await process_frame
	var late: bool = _quits[0] == 1
	game.main_menu.press("Settings")
	game.main_menu.press("Reset progress")
	game.handle_back()
	var question_closed: bool = not game.main_menu.is_asking_reset() and game.main_menu.is_in_settings()
	game.handle_back()
	var settings_closed: bool = not game.main_menu.is_in_settings() and game.current_screen() == SCREEN.MENU
	_check(first and second and late, "Back in the menu: the first one only says how to leave, a second within 2 s leaves")
	_check(question_closed and settings_closed and _quits[0] == 1, "Back closes the Reset question, then Settings, and does not leave")
	game.free()
	_quits[0] = 0


func _test_back_other_screens() -> void:
	var game: Game = await _create_game()
	game.main_menu.press("Level Select")
	game.propagate_notification(BACK)
	await process_frame
	var from_select: bool = game.current_screen() == SCREEN.MENU
	game.main_menu.press("Continue: Level 1: First moves")
	_press(game, Vector2i(0, 0))
	_move(game, Vector2i(0, 0), Vector2(1.3, 0))
	var dragging: bool = game.state == S.DRAGGING
	game.propagate_notification(BACK)
	await process_frame
	var from_drag: bool = game.current_screen() == SCREEN.SELECT and not game.input_controller.is_dragging()
	game.level_select.choose(1)
	_complete(game)
	var results: bool = game.current_screen() == SCREEN.RESULTS
	var key: InputEventKey = InputEventKey.new()
	key.keycode = KEY_ESCAPE
	key.pressed = true
	root.push_input(key, true)
	var from_results: bool = game.current_screen() == SCREEN.SELECT
	game.level_select.choose(1)
	game.dev_panel.toggle()
	game.handle_back()
	var dev_closed: bool = not game.dev_panel.tools.visible and game.current_screen() == SCREEN.GAME
	_check(from_select and dragging and from_drag and results and from_results and dev_closed and _quits[0] == 0,
			"Back: Select to Menu, a level (even mid-drag) and its results to Select, DEV panel closes first; Escape too")
	game.free()


## Many rounds through every screen: one menu, one list, no new nodes or connections.
func _test_navigation_does_not_grow() -> void:
	var game: Game = await _create_game()
	var counts: Array = []
	var connections: Array = []
	for round: int in 25:
		game.main_menu.press("Level Select")
		game.level_select.choose(1)
		_complete(game)
		game.hud.press_action("Restart")
		game.handle_back()
		game.handle_back()
		game.main_menu.press("Continue: Level 2" if game.level_manager.progression.can_play(2) else "Continue: Level 1: First moves")
		game.handle_back()
		game.handle_back()
		await process_frame
		counts.append(get_node_count())
		connections.append(_connections(game))
	var menus: int = game.find_children("*", "MainMenu", true, false).size()
	var lists: int = game.find_children("*", "LevelSelect", true, false).size()
	_check(menus == 1 and lists == 1 and counts.slice(1).all(func(c: int) -> bool: return c == counts[1])
			and connections.slice(1).all(func(c: Dictionary) -> bool: return c == connections[1])
			and game.level_select._grid.get_child_count() == 10 and game.current_screen() == SCREEN.MENU,
			"25 rounds through every screen: one menu, one list, the same nodes %s and connections" % [counts.slice(0, 4)])
	game.free()


func _test_settings_and_save() -> void:
	var path: String = "user://tests/save_%d_menu.json" % OS.get_process_id()
	DirAccess.make_dir_recursive_absolute("user://tests")
	var game: Game = await _create_game("menu", path)
	game.main_menu.press("Settings")
	game.main_menu.set_slider("sound_volume", 0.35)
	game.main_menu._hints.button_pressed = false
	game.main_menu.press("Back")
	game.main_menu.press("Continue: Level 1: First moves")
	_complete(game)
	game.hud.press_action("Next level")
	game.free()
	game = await _create_game("menu", path)
	var saved: bool = is_equal_approx(game.save_manager.settings.sound_volume, 0.35) and game.save_manager.settings.show_hints == false
	saved = saved and game.main_menu.get_continue_text() == "Continue: Level 2: Shapes"
	game.main_menu.press("Settings")
	saved = saved and is_equal_approx(game.main_menu._sound.value, 0.35) and not game.main_menu._hints.button_pressed
	game.free()
	DirAccess.remove_absolute(path)
	_check(saved, "settings and progress are saved; the menu shows them and Continue goes to Level 2 after a restart")


func _test_production() -> void:
	BuildMode.force(false)
	var game: Game = await _create_game()
	var no_dev: bool = game.dev_panel == null and game.find_children("*", "Button", true, false).all(
			func(b: Node) -> bool: return not (b as Button).text.contains("DEV") and (b as Button).text != "All lvls")
	game.main_menu.press("Level Select")
	game.level_select.choose(4)
	var locked: bool = game.current_screen() == SCREEN.SELECT and not game.level_select.is_enabled(4)
	game.free()
	BuildMode.force(null)
	_check(no_dev and locked, "production: no DEV control anywhere; locked cards cannot be pressed")


# ------------------------------------------------------------ helpers

func _connections(game: Game) -> Dictionary:
	var result: Dictionary = {}
	for source: Object in [game, game.level_select, game.main_menu, game.level_manager, game.input_controller,
			game.board_view, game.state_machine]:
		for item: Dictionary in source.get_signal_list():
			result["%s.%s" % [source.get_class(), item.name]] = source.get_signal_connection_list(item.name).size()
	return result


func _complete(game: Game) -> void:
	game.score_system.target_score = 1
	for i: int in 5:
		if game.state != S.READY:
			return
		var moves: Array[MoveSystem.Move] = MoveSystem.find_possible_moves(game.board, 1)
		game.input_controller.line_released.emit(moves[0].axis, moves[0].line, float(moves[0].offset))


func _create_game(start: String = "menu", save: String = "") -> Game:
	var game: Game = load("res://scenes/main.tscn").instantiate()
	game.cascade_diagnostics = false
	game.fixed_seed = 55
	game.start_screen = start
	game.save_path = save
	var quits: Array = _quits
	game.quit_function = func() -> void: quits[0] += 1
	root.add_child(game)
	await process_frame
	await process_frame
	game.resolve_pause = 0.0
	game.board_view.snap_duration = 0.0
	game.board_view.rollback_duration = 0.0
	game.board_view.set_resolve_durations(0.0)
	return game


func _press(game: Game, cell: Vector2i) -> void:
	var event: InputEventMouseButton = InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = game.board_view.cell_to_screen(cell)
	event.pressed = true
	root.push_input(event, true)


func _move(game: Game, cell: Vector2i, cells: Vector2) -> void:
	var event: InputEventMouseMotion = InputEventMouseMotion.new()
	event.button_mask = MOUSE_BUTTON_MASK_LEFT
	event.position = game.board_view.cell_to_screen(cell) + cells * game.board_view.get_cell_size()
	root.push_input(event, true)


func _check(ok: bool, label: String) -> void:
	print("ok   " if ok else "FAIL ", label)
	if not ok:
		_failures += 1
