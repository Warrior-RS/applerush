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
## A smaller line under the message: the score and best score, and so on.
var _detail_label: Label
var _notice: Label
var _notice_run: int = 0


func _ready() -> void:
	# The message gets a row of buttons under its text.
	var padding: Control = _message_label.get_parent()
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 32)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	padding.add_child(column)
	_message_label.reparent(column)
	_message_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_detail_label = Label.new()
	_detail_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_detail_label.add_theme_font_size_override("font_size", 48)
	_detail_label.visible = false
	column.add_child(_detail_label)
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


## Big text over the board. The detail line under it is cleared.
func show_message(text: String) -> void:
	_message_label.text = text
	show_detail("")
	_message.show()


## The smaller line under the message; "" hides it.
func show_detail(text: String) -> void:
	_detail_label.text = text
	_detail_label.visible = not text.is_empty()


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


## A short note at the top of the screen that goes away by itself: a repaired save, say.
func show_notice(text: String, seconds: float = 8.0) -> void:
	if _notice == null:
		_notice = Label.new()
		_notice.name = "Notice"
		_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_notice.add_theme_font_size_override("font_size", 30)
		_notice.add_theme_color_override("font_color", Color(1.0, 0.85, 0.5))
		_notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_notice.set_anchors_preset(Control.PRESET_TOP_WIDE)
		_notice.offset_top = 96
		# Right away, not deferred: a label waiting for a deferred call that never comes (the
		# game freed first) is never freed either.
		get_parent().add_child(_notice)
	_notice.text = text
	_notice.visible = true
	_notice_run += 1
	var run: int = _notice_run
	get_tree().create_timer(seconds).timeout.connect(func() -> void:
		if run == _notice_run and is_instance_valid(_notice):
			_notice.visible = false)


func get_notice() -> String:
	return _notice.text if _notice != null and _notice.visible else ""


## The name of the level in the top bar; "" hides it.
func show_level(text: String) -> void:
	_level_label.text = text
