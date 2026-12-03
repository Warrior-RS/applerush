class_name MainMenu
extends PanelContainer
## The first screen: Continue, Level Select, Settings. Settings has the hint and sound
## options and Reset progress, which asks before it does anything. Over everything else,
## taking every press. It only shows and reports; Game decides.

signal continue_pressed
signal level_select_pressed
signal reset_confirmed
signal setting_changed(key: String, value: Variant)
## Every tutorial step shows again.
signal replay_tutorial_pressed

const BUTTON_SIZE: Vector2 = Vector2(560, 120)

var _main: VBoxContainer
var _settings: VBoxContainer
var _continue: Button
var _hints: CheckButton
var _sound: HSlider
var _music: HSlider
var _reset: Button
var _confirm: HBoxContainer


func _init() -> void:
	name = "MainMenu"
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var background: StyleBoxFlat = StyleBoxFlat.new()
	background.bg_color = Color(0.11, 0.16, 0.13, 1.0)
	add_theme_stylebox_override("panel", background)
	var center: CenterContainer = CenterContainer.new()
	add_child(center)
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 32)
	center.add_child(column)
	column.add_child(_label("AppleRush", 96))
	_main = VBoxContainer.new()
	_main.add_theme_constant_override("separation", 24)
	column.add_child(_main)
	_continue = _button("Continue", func() -> void: continue_pressed.emit())
	_main.add_child(_continue)
	_main.add_child(_button("Level Select", func() -> void: level_select_pressed.emit()))
	_main.add_child(_button("Settings", show_settings))
	_settings = VBoxContainer.new()
	_settings.add_theme_constant_override("separation", 20)
	_settings.visible = false
	column.add_child(_settings)
	_hints = CheckButton.new()
	_hints.text = "Show hints"
	_hints.focus_mode = Control.FOCUS_NONE
	_hints.add_theme_font_size_override("font_size", 40)
	_hints.toggled.connect(func(on: bool) -> void: setting_changed.emit("show_hints", on))
	_settings.add_child(_hints)
	_sound = _slider("Sound", "sound_volume")
	_music = _slider("Music", "music_volume")
	_settings.add_child(_button("Replay tutorial", func() -> void: replay_tutorial_pressed.emit()))
	_reset = _button("Reset progress", _ask_reset)
	_settings.add_child(_reset)
	_confirm = HBoxContainer.new()
	_confirm.add_theme_constant_override("separation", 24)
	_confirm.add_child(_label("Forget all progress?", 36))
	_confirm.add_child(_button("Reset", _confirm_reset, Vector2(220, 100)))
	_confirm.add_child(_button("Cancel", _cancel_reset, Vector2(220, 100)))
	_confirm.visible = false
	_settings.add_child(_confirm)
	_settings.add_child(_button("Back", show_main))


## Puts the screen in order: the main buttons, the Continue target, the saved settings.
func open(continue_text: String, settings: Dictionary) -> void:
	_continue.text = continue_text
	_hints.set_pressed_no_signal(settings.get("show_hints", true))
	_sound.set_value_no_signal(settings.get("sound_volume", 1.0))
	_music.set_value_no_signal(settings.get("music_volume", 1.0))
	show_main()


func show_main() -> void:
	_cancel_reset()
	_settings.visible = false
	_main.visible = true


func show_settings() -> void:
	_main.visible = false
	_settings.visible = true


func is_in_settings() -> bool:
	return _settings.visible


func is_asking_reset() -> bool:
	return _confirm.visible


## What Back does here: closes the question, then Settings. False if there was nothing to
## close, so that Back goes on to leave the game.
func back() -> bool:
	if _confirm.visible:
		_cancel_reset()
		return true
	if _settings.visible:
		show_main()
		return true
	return false


func get_continue_text() -> String:
	return _continue.text


## Presses a visible button by its text, as a player would.
func press(text: String) -> void:
	for button: Node in find_children("*", "Button", true, false):
		if button is Button and button.text == text and button.is_visible_in_tree():
			button.pressed.emit()
			return


func set_slider(key: String, value: float) -> void:
	(_sound if key == "sound_volume" else _music).value = value


func _ask_reset() -> void:
	_reset.visible = false
	_confirm.visible = true


func _confirm_reset() -> void:
	_cancel_reset()
	reset_confirmed.emit()


func _cancel_reset() -> void:
	_confirm.visible = false
	_reset.visible = true


func _slider(text: String, key: String) -> HSlider:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 24)
	var label: Label = _label(text, 40)
	label.custom_minimum_size.x = 180
	row.add_child(label)
	var slider: HSlider = HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 1.0
	slider.step = 0.05
	slider.custom_minimum_size = Vector2(360, 64)
	slider.focus_mode = Control.FOCUS_NONE
	slider.value_changed.connect(func(value: float) -> void: setting_changed.emit(key, value))
	row.add_child(slider)
	_settings.add_child(row)
	return slider


func _button(text: String, action: Callable, size: Vector2 = BUTTON_SIZE) -> Button:
	var button: Button = Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = size
	button.add_theme_font_size_override("font_size", 44 if size == BUTTON_SIZE else 36)
	button.pressed.connect(action)
	return button


func _label(text: String, size: int) -> Label:
	var label: Label = Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", size)
	return label
