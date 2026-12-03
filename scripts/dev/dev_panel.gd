class_name DevPanel
extends RefCounted
## The Mechanics Playground in the left panel of debug builds: a DEV button that opens the
## tools, and a line with the build, the level and the seed. Knows no game rules; it calls
## Game and MechanicsTools.

## [label, path] of the levels in the panel, from levels/catalog.json.
static var LEVELS: Array[Array] = LevelCatalog.dev_levels()
const FONT_SIZE: int = 19
const BUTTON_HEIGHT: int = 56

var toggle_button: Button
var tools: ScrollContainer
var info_label: Label
var status_label: Label
## True: the color buttons prepare a natural match; false: they spawn a SUPER.
var natural: bool = true

var _game: Game
var _mode_buttons: Array[Button] = []
var _stats_dialog: AcceptDialog
var _buttons: Dictionary[String, Button] = {}


func attach(game: Game) -> void:
	_game = game
	var panel: VBoxContainer = game.restart_button.get_parent()
	toggle_button = _button("DEV", toggle)
	toggle_button.custom_minimum_size.y = 72
	toggle_button.add_theme_font_size_override("font_size", 28)
	panel.add_child(toggle_button)
	# Under Restart, Regenerate and Levels, above the state.
	panel.move_child(toggle_button, game.hud.get_node("%StateLabel").get_index())
	tools = ScrollContainer.new()
	tools.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tools.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tools.visible = false
	panel.add_child(tools)
	panel.move_child(tools, toggle_button.get_index() + 1)
	tools.add_child(_build_tools())
	info_label = _label("")
	info_label.add_theme_font_size_override("font_size", 20)
	info_label.modulate = Color(1, 1, 1, 0.75)
	panel.add_child(info_label)
	refresh()


func toggle() -> void:
	tools.visible = not tools.visible
	_game.restart_button.visible = not tools.visible
	_game.regenerate_button.visible = not tools.visible
	var levels: Node = _game.restart_button.get_parent().get_node_or_null("LevelsButton")
	if levels != null:
		levels.visible = not tools.visible
	toggle_button.text = "Close DEV" if tools.visible else "DEV"


func refresh() -> void:
	if info_label == null:
		return
	var level_name: String = _game.level.name if _game.level != null else "-"
	info_label.text = "%s\nlevel: %s%s\nseed: %d (session %d)" % [BuildInfo.describe(), level_name,
			" (endless)" if _game.level != null and _game.level.endless else "", _game.attempt_seed,
			_game.session_seed]


func press(name: String) -> void:
	_buttons[name].pressed.emit()


## Everything fits the left panel of a phone without scrolling: the scroll container is
## only for very short screens.
func _build_tools() -> VBoxContainer:
	var box: VBoxContainer = VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 8)
	status_label = _label("Pick a level, then Match or Spawn and a color")
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(status_label)
	var levels: GridContainer = _grid(3)
	for entry: Array in LEVELS:
		levels.add_child(_button(entry[0], _load.bind(entry[1])))
	box.add_child(levels)
	var modes: GridContainer = _grid(2)
	for mode: Array in [["Match", true], ["Spawn", false]]:
		var mode_button: Button = _button(mode[0], _set_mode.bind(mode[1]))
		mode_button.toggle_mode = true
		_mode_buttons.append(mode_button)
		modes.add_child(mode_button)
	box.add_child(modes)
	var colors: GridContainer = _grid(3)
	for color: Tile.AppleColor in Tile.AppleColor.values():
		var color_name: String = Tile.AppleColor.find_key(color)
		var color_button: Button = _button(color_name, _color_pressed.bind(color))
		color_button.add_theme_color_override("font_color", TileView.BODY_COLORS[color].lightened(0.3))
		colors.add_child(color_button)
	box.add_child(colors)
	var tools_grid: GridContainer = _grid(3)
	tools_grid.add_child(_button("+Ice", _tool.bind(MechanicsTools.spawn_frozen)))
	tools_grid.add_child(_button("+Stone", _tool.bind(MechanicsTools.spawn_stone)))
	tools_grid.add_child(_button("+Worm", _tool.bind(MechanicsTools.spawn_worm)))
	tools_grid.add_child(_button("Clear", func() -> void: _show(_game.dev_clear_debuffs())))
	tools_grid.add_child(_button("Regen", _game.regenerate))
	tools_grid.add_child(_button("Restart", _game.restart))
	# The DEV bypass of the level locks; LevelManager ignores it outside debug builds.
	var bypass: Button = _button("All lvls", _toggle_bypass)
	bypass.toggle_mode = true
	tools_grid.add_child(bypass)
	tools_grid.add_child(_button("Stats", show_stats))
	box.add_child(tools_grid)
	_set_mode(true)
	return box


func _load(path: String) -> void:
	var level: LevelConfig = LevelConfig.load_from_file(path)
	if level == null:
		status_label.text = "cannot load %s" % path
		return
	if not _game.load_level(level):
		status_label.text = "no board can be made for %s" % level.name
		return
	status_label.text = "level: %s" % level.name
	refresh()


func _set_mode(is_natural: bool) -> void:
	natural = is_natural
	_mode_buttons[0].button_pressed = is_natural
	_mode_buttons[1].button_pressed = not is_natural


func _color_pressed(color: Tile.AppleColor) -> void:
	if natural:
		_show(_game.dev_setup_match(color))
	else:
		_show(_game.dev_spawn_super(color))


func _tool(tool: Callable) -> void:
	_show(_game.run_dev_tool(tool))


func _show(outcome: MechanicsTools.Outcome) -> void:
	status_label.text = outcome.message if outcome.ok else "not done: %s" % outcome.message


func _button(text: String, action: Callable) -> Button:
	var button: Button = Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(0, BUTTON_HEIGHT)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.clip_text = true
	button.add_theme_font_size_override("font_size", FONT_SIZE)
	button.pressed.connect(action)
	_buttons[text] = button
	return button


func _label(text: String) -> Label:
	var label: Label = Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", FONT_SIZE)
	label.custom_minimum_size.x = 100
	return label


func _grid(columns: int) -> GridContainer:
	var grid: GridContainer = GridContainer.new()
	grid.columns = columns
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	return grid


func _toggle_bypass() -> void:
	var manager: LevelManager = _game.level_manager
	manager.dev_bypass = not manager.dev_bypass
	_buttons["All lvls"].button_pressed = manager.dev_bypass
	status_label.text = "all levels open (DEV)" if manager.dev_bypass else "level locks as in the game"


## The playtest summary of levels 1-10, with Copy, Export and Clear.
func show_stats() -> void:
	var stats: PlaytestStats = _game.playtest_stats
	if stats == null:
		status_label.text = "playtest statistics are off"
		return
	if _stats_dialog == null:
		_stats_dialog = AcceptDialog.new()
		_stats_dialog.title = "Playtest"
		_stats_dialog.add_button("Copy", false, "copy")
		_stats_dialog.add_button("Export", false, "export")
		_stats_dialog.add_button("Clear", false, "clear")
		_stats_dialog.custom_action.connect(_stats_action)
		var label: Label = Label.new()
		label.name = "Summary"
		label.add_theme_font_size_override("font_size", 22)
		_stats_dialog.add_child(label)
		_game.add_child(_stats_dialog)
	(_stats_dialog.get_node("Summary") as Label).text = stats.summary_text(_level_ids())
	_stats_dialog.popup_centered(Vector2i(1700, 760))


func _stats_action(action: StringName) -> void:
	var stats: PlaytestStats = _game.playtest_stats
	match action:
		"copy":
			DisplayServer.clipboard_set(stats.summary_text(_level_ids()))
			status_label.text = "summary copied"
		"export":
			var written: String = stats.export_summary(_level_ids())
			status_label.text = "written to %s" % ProjectSettings.globalize_path(written) if not written.is_empty() else "no file to write"
		"clear":
			stats.clear()
			(_stats_dialog.get_node("Summary") as Label).text = stats.summary_text(_level_ids())
			status_label.text = "statistics cleared"


func _level_ids() -> Array[int]:
	var ids: Array[int] = []
	for entry: Dictionary in LevelCatalog.entries():
		ids.append(entry.level_id)
	return ids
