class_name InputController
extends Node
## Turns a pointer gesture (mouse or one finger) into a drag of a row or column.
## Knows no game rules and changes nothing itself.
##
## Offsets are in cells, fractional, from the point where the drag began:
## positive is right or down.

signal line_dragged(axis: MoveSystem.Axis, line: int, offset: float)
signal line_released(axis: MoveSystem.Axis, line: int, offset: float)
signal drag_cancelled

const MOUSE_POINTER: int = -1
const NO_POINTER: int = -2

## How far the pointer moves before the axis is chosen, in base-resolution pixels.
@export var axis_lock_distance: float = 10.0

## Tells which cell is under the pointer.
var board_view: BoardView

## While false, new drags do not start and the current one is cancelled.
var enabled: bool = true:
	set(value):
		enabled = value
		if not enabled:
			cancel()

var _pointer: int = NO_POINTER
var _start_position: Vector2
var _start_cell: Vector2i
var _axis_locked: bool = false
var _axis: MoveSystem.Axis


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		cancel()


## A drag starts only where no button or other control took the press.
func _unhandled_input(event: InputEvent) -> void:
	if _is_emulated(event):
		return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			_press(MOUSE_POINTER, event.position)
	elif event is InputEventScreenTouch:
		if event.pressed:
			_press(event.index, event.position)


## A started drag continues anywhere on the screen, also over controls.
func _input(event: InputEvent) -> void:
	if _pointer == NO_POINTER or _is_emulated(event):
		return
	if event is InputEventMouseMotion:
		_move(MOUSE_POINTER, event.position)
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
			_release(MOUSE_POINTER, event.position)
	elif event is InputEventScreenDrag:
		_move(event.index, event.position)
	elif event is InputEventScreenTouch and not event.pressed:
		if event.canceled and event.index == _pointer:
			cancel()
		else:
			_release(event.index, event.position)


func is_dragging() -> bool:
	return _pointer != NO_POINTER


## Cell where the current or the last drag began.
func get_start_cell() -> Vector2i:
	return _start_cell


## Drops the current gesture, if any.
func cancel() -> void:
	if _pointer == NO_POINTER:
		return
	_pointer = NO_POINTER
	if _axis_locked:
		_axis_locked = false
		drag_cancelled.emit()


func _press(pointer: int, position: Vector2) -> void:
	if not enabled or _pointer != NO_POINTER:
		return
	var cell: Vector2i = board_view.screen_to_cell(position)
	if cell == BoardView.NO_CELL:
		return
	_pointer = pointer
	_start_position = position
	_start_cell = cell
	_axis_locked = false


func _move(pointer: int, position: Vector2) -> void:
	if pointer != _pointer:
		return
	_try_lock_axis(position)
	if _axis_locked:
		line_dragged.emit(_axis, _line(), _offset(position))


func _release(pointer: int, position: Vector2) -> void:
	if pointer != _pointer:
		return
	_try_lock_axis(position)
	_pointer = NO_POINTER
	if _axis_locked:
		_axis_locked = false
		line_released.emit(_axis, _line(), _offset(position))


## On an exact diagonal waits until one direction wins.
func _try_lock_axis(position: Vector2) -> void:
	var delta: Vector2 = position - _start_position
	if _axis_locked or delta.length() < axis_lock_distance:
		return
	if absf(delta.x) == absf(delta.y):
		return
	_axis_locked = true
	if absf(delta.x) > absf(delta.y):
		_axis = MoveSystem.Axis.HORIZONTAL
	else:
		_axis = MoveSystem.Axis.VERTICAL


func _line() -> int:
	return _start_cell.y if _axis == MoveSystem.Axis.HORIZONTAL else _start_cell.x


func _offset(position: Vector2) -> float:
	var delta: Vector2 = position - _start_position
	var distance: float = delta.x if _axis == MoveSystem.Axis.HORIZONTAL else delta.y
	return distance / board_view.get_cell_size()


## Godot repeats touches as mouse events; the originals are enough.
func _is_emulated(event: InputEvent) -> bool:
	return event.device == InputEvent.DEVICE_ID_EMULATION
