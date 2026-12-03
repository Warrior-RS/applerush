class_name Hud
extends Node
## Shows what it is told in the labels of the main scene. Knows no game rules.

const ACTION_FONT_SIZE: int = 44
const ACTION_HEIGHT: int = 104

@onready var _score_label: Label = %ScoreLabel
@onready var _state_label: Label = %StateLabel
@onready var _message: Control = %Message
@onready var _message_label: Label = %MessageLabel

var _actions: HBoxContainer
var _level_label: Label


func _ready() -> void:
	# The message gets a row of buttons under its text.
	var padding: Control = _message_label.get_parent()
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 32)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	padding.add_child(column)
	_message_label.reparent(column)
	_message_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_actions = HBoxContainer.new()
	_actions.alignment = BoxContainer.ALIGNMENT_CENTER
	_actions.add_theme_constant_override("separation", 32)
	_actions.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(_actions)
	_level_label = Label.new()
	_level_label.name = "LevelLabel"
	_level_label.add_theme_font_size_override("font_size", 32)
	var subtitle: Label = %Subtitle
	subtitle.add_sibling(_level_label)


func show_score(score: int, target_score: int) -> void:
	if target_score <= 0:
		_score_label.text = "Score: %d  (no target)" % score
	else:
		_score_label.text = "Score: %d / %d" % [score, target_score]


## Debug: the phase the game is in.
func show_state(state_name: String) -> void:
	_state_label.text = state_name


## Big text over the board.
func show_message(text: String) -> void:
	_message_label.text = text
	_message.show()


func hide_message() -> void:
	_message.hide()


## Buttons under the message: [text, Callable] each. An empty list removes them.
func show_actions(actions: Array) -> void:
	for child: Node in _actions.get_children():
		child.queue_free()
		_actions.remove_child(child)
	for action: Array in actions:
		var button: Button = Button.new()
		button.text = action[0]
		button.focus_mode = Control.FOCUS_NONE
		button.custom_minimum_size = Vector2(320, ACTION_HEIGHT)
		button.add_theme_font_size_override("font_size", ACTION_FONT_SIZE)
		button.pressed.connect(action[1])
		_actions.add_child(button)


func get_action_texts() -> Array[String]:
	var texts: Array[String] = []
	for child: Node in _actions.get_children():
		texts.append((child as Button).text)
	return texts


func press_action(text: String) -> void:
	for child: Node in _actions.get_children():
		if (child as Button).text == text:
			(child as Button).pressed.emit()
			return


## The name of the level in the top bar; "" hides it.
func show_level(text: String) -> void:
	_level_label.text = text
