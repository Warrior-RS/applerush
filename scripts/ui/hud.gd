class_name Hud
extends Node
## Shows what it is told in the labels of the main scene. Knows no game rules.

@onready var _score_label: Label = %ScoreLabel
@onready var _state_label: Label = %StateLabel
@onready var _message: Control = %Message
@onready var _message_label: Label = %MessageLabel


## A target of 0 or less: a level that does not end by score.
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
