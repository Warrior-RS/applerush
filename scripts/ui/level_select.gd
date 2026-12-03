class_name LevelSelect
extends PanelContainer
## The list of levels over everything else: a button per level of the catalog, completed
## ones marked. It takes every press, so nothing reaches the board under it.

signal level_chosen(level_id: int)

const COLUMNS: int = 5
const BUTTON_SIZE: Vector2 = Vector2(220, 150)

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


## entries: {"level_id", "path"} in order; completed: level_id -> true.
func show_levels(entries: Array[Dictionary], completed: Dictionary) -> void:
	for child: Node in _grid.get_children():
		_grid.remove_child(child)
		child.queue_free()
	_buttons.clear()
	for entry: Dictionary in entries:
		var id: int = entry.level_id
		var button: Button = Button.new()
		button.text = "%d%s" % [id, "  ✓" if completed.has(id) else ""]
		button.focus_mode = Control.FOCUS_NONE
		button.custom_minimum_size = BUTTON_SIZE
		button.add_theme_font_size_override("font_size", 56)
		button.pressed.connect(func() -> void: level_chosen.emit(id))
		_grid.add_child(button)
		_buttons[id] = button


func get_level_ids() -> Array[int]:
	var ids: Array[int] = []
	ids.assign(_buttons.keys())
	return ids


func choose(level_id: int) -> void:
	_buttons[level_id].pressed.emit()
