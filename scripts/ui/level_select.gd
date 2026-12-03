class_name LevelSelect
extends PanelContainer
## The list of levels over everything else: a button per level of the catalog. Locked levels
## are dimmed and cannot be pressed, completed ones show their best score. It takes every
## press, so nothing reaches the board under it. It only shows what LevelManager says;
## LevelManager decides whether a level may start.

signal level_chosen(level_id: int)
## Back to the main menu.
signal back_pressed

const COLUMNS: int = 5
const BUTTON_SIZE: Vector2 = Vector2(220, 150)
const LOCKED_ALPHA: float = 0.35

var _grid: GridContainer
var _buttons: Dictionary[int, Button] = {}


func _init() -> void:
	name = "LevelSelect"
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var background: StyleBoxFlat = StyleBoxFlat.new()
	background.bg_color = Color(0.11, 0.16, 0.13, 1.0)
	add_theme_stylebox_override("panel", background)
	var center: CenterContainer = CenterContainer.new()
	add_child(center)
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 40)
	center.add_child(column)
	var title: Label = Label.new()
	title.text = "Levels"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 72)
	column.add_child(title)
	_grid = GridContainer.new()
	_grid.columns = COLUMNS
	_grid.add_theme_constant_override("h_separation", 24)
	_grid.add_theme_constant_override("v_separation", 24)
	column.add_child(_grid)
	column.add_child(_small_button("Back", func() -> void: back_pressed.emit()))


## entries: {"level_id", "path"} in order; the manager knows the states and whether a
## level may start (the DEV bypass included).
func show_levels(entries: Array[Dictionary], manager: LevelManager) -> void:
	for child: Node in _grid.get_children():
		_grid.remove_child(child)
		child.queue_free()
	_buttons.clear()
	var progression: ProgressionModel = manager.progression
	for entry: Dictionary in entries:
		var id: int = entry.level_id
		var state: ProgressionModel.State = progression.state_of(id)
		var button: Button = Button.new()
		match state:
			ProgressionModel.State.COMPLETED:
				button.text = "%d  ✓\n%d" % [id, progression.best_score(id)]
			ProgressionModel.State.UNLOCKED:
				button.text = "%d" % id
			ProgressionModel.State.LOCKED:
				button.text = "%d\nlocked" % id
		button.disabled = not manager.can_start(id)
		if state == ProgressionModel.State.LOCKED:
			button.modulate.a = LOCKED_ALPHA if button.disabled else 0.7
		button.focus_mode = Control.FOCUS_NONE
		button.custom_minimum_size = BUTTON_SIZE
		button.add_theme_font_size_override("font_size", 56 if state == ProgressionModel.State.UNLOCKED else 40)
		button.pressed.connect(func() -> void: level_chosen.emit(id))
		_grid.add_child(button)
		_buttons[id] = button


func get_level_ids() -> Array[int]:
	var ids: Array[int] = []
	ids.assign(_buttons.keys())
	return ids


## Presses a button of the list by its text, as a player would.
func press(text: String) -> void:
	for button: Node in find_children("*", "Button", true, false):
		if button is Button and button.text == text and button.is_visible_in_tree() and not button.disabled:
			button.pressed.emit()
			return


func _small_button(text: String, action: Callable) -> Button:
	var button: Button = Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(260, 96)
	button.add_theme_font_size_override("font_size", 36)
	button.pressed.connect(action)
	return button


## Presses the button of the level, as a player would: a disabled one does nothing.
func choose(level_id: int) -> void:
	if not _buttons[level_id].disabled:
		_buttons[level_id].pressed.emit()


func is_enabled(level_id: int) -> bool:
	return not _buttons[level_id].disabled
