class_name BoardView
extends Control
## Shows a BoardModel inside its own rectangle. Never changes the model and
## knows no game rules.

## The line moved by animate_line_to_rest() has reached its cells.
signal line_settled

## Returned by screen_to_cell() outside the board.
const NO_CELL: Vector2i = Vector2i(-1, -1)
const NO_LINE: int = -1

const CELL_COLOR: Color = Color(0.20, 0.24, 0.31)
# Fraction of the cell size.
const CELL_GAP: float = 0.04

## Seconds a released line takes to reach its cells.
@export var snap_duration: float = 0.12
## Seconds an invalid move takes to go back.
@export var rollback_duration: float = 0.2

var _board: BoardModel
var _tile_views: Dictionary[Vector2i, TileView] = {}
var _highlighted: Array[Vector2i] = []
var _cell_size: float = 0.0
var _origin: Vector2 = Vector2.ZERO  # top-left corner of cell (0, 0)

# Covers exactly the board and cuts off tiles that are partly over its edge.
var _tile_layer: Control = Control.new()

var _moved_axis: MoveSystem.Axis
var _moved_line: int = NO_LINE
var _moved_offset: float = 0.0
var _snap_tween: Tween
# Second half of the tile that is crossing the edge of the board.
var _edge_tile: TileView


func _init() -> void:
	_tile_layer.clip_contents = true
	_tile_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_tile_layer)


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_update_layout()


## Shows the board from scratch, dropping the previous one, its highlight and line offset.
func build(board: BoardModel) -> void:
	clear_line_offset()
	for tile_view: TileView in _tile_views.values():
		tile_view.free()
	_tile_views.clear()
	_highlighted.clear()
	_board = board
	_update_layout()
	update_all_tiles()


## Shows the current content of the whole model.
func update_all_tiles() -> void:
	for row: int in _board.get_height():
		for col: int in _board.get_width():
			update_tile(Vector2i(col, row))


## Shows the current content of one cell of the model.
func update_tile(cell: Vector2i) -> void:
	if _board == null or not _board.is_inside(cell.x, cell.y):
		return
	var tile: Tile = _board.get_tile(cell.x, cell.y)
	var tile_view: TileView = get_tile_view(cell)
	if tile == null:
		if tile_view != null:
			_tile_views.erase(cell)
			tile_view.free()
		return
	if tile_view == null:
		tile_view = TileView.new()
		tile_view.position = _layer_position(cell)
		_tile_views[cell] = tile_view
		_tile_layer.add_child(tile_view)
		_update_highlight()
	tile_view.setup(tile, _cell_size)


## Shows the current content of a whole row (HORIZONTAL) or column (VERTICAL).
func update_line(axis: MoveSystem.Axis, line: int) -> void:
	for index: int in _line_length(axis):
		update_tile(_line_cell(axis, line, index))


## Draws one line moved by a fractional number of cells, wrapping around the edges.
## Only one line is moved at a time.
func show_line_offset(axis: MoveSystem.Axis, line: int, offset: float) -> void:
	_stop_snap()
	if _board == null or line < 0 or line >= _line_count(axis):
		return
	_moved_axis = axis
	_moved_line = line
	_set_moved_offset(offset)


## Puts the line into its cells at once. Stops its animation without line_settled.
func clear_line_offset() -> void:
	_stop_snap()
	_moved_line = NO_LINE
	_place_tiles()


## Smoothly moves the line from the offset into its cells, then emits line_settled.
func animate_line_to_rest(axis: MoveSystem.Axis, line: int, from_offset: float,
		duration: float) -> void:
	show_line_offset(axis, line, from_offset)
	if is_zero_approx(from_offset) or duration <= 0.0:
		_finish_snap()
		return
	_snap_tween = create_tween()
	_snap_tween.tween_method(_set_moved_offset, from_offset, 0.0, duration) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_snap_tween.tween_callback(_finish_snap)


## Null for an empty cell and outside the board.
func get_tile_view(cell: Vector2i) -> TileView:
	return _tile_views.get(cell)


## Replaces the current highlight. While a line is moved, its cells mean the nearest
## whole position of that line, and the highlight travels with the tiles.
func show_highlight(cells: Array[Vector2i]) -> void:
	_highlighted = cells.duplicate()
	_place_tiles()


func clear_highlight() -> void:
	_highlighted.clear()
	_place_tiles()


func get_highlighted_cells() -> Array[Vector2i]:
	return _highlighted.duplicate()


func get_cell_size() -> float:
	return _cell_size


## Center of the cell in viewport coordinates, the ones input events use.
func cell_to_screen(cell: Vector2i) -> Vector2:
	return get_global_transform_with_canvas() * (_origin + _layer_position(cell))


## Cell under a point in viewport coordinates, or NO_CELL.
func screen_to_cell(screen_position: Vector2) -> Vector2i:
	if _board == null or _cell_size <= 0.0:
		return NO_CELL
	var local: Vector2 = get_global_transform_with_canvas().affine_inverse() * screen_position
	var cell: Vector2i = Vector2i(((local - _origin) / _cell_size).floor())
	return cell if _board.is_inside(cell.x, cell.y) else NO_CELL


func _draw() -> void:
	if _board == null:
		return
	for row: int in _board.get_height():
		for col: int in _board.get_width():
			draw_rect(_cell_rect(Vector2i(col, row)), CELL_COLOR)


## Largest square cells that fit; the board is centered.
func _update_layout() -> void:
	if _board == null:
		return
	var grid: Vector2 = Vector2(_board.get_width(), _board.get_height())
	_cell_size = maxf(floorf(minf(size.x / grid.x, size.y / grid.y)), 0.0)
	_origin = ((size - grid * _cell_size) * 0.5).floor()
	_tile_layer.position = _origin
	_tile_layer.size = grid * _cell_size
	for tile_view: TileView in _tile_views.values():
		tile_view.set_cell_size(_cell_size)
	_place_tiles()
	queue_redraw()


func _set_moved_offset(offset: float) -> void:
	_moved_offset = offset
	_place_tiles()


func _finish_snap() -> void:
	clear_line_offset()
	line_settled.emit()


func _stop_snap() -> void:
	if _snap_tween != null:
		_snap_tween.kill()
		_snap_tween = null


func _update_highlight() -> void:
	var highlighted_tiles: Dictionary[TileView, bool] = {}
	for cell: Vector2i in _highlighted:
		var tile_view: TileView = get_tile_view(_source_cell(cell))
		if tile_view != null:
			highlighted_tiles[tile_view] = true
	for tile_view: TileView in _tile_views.values():
		tile_view.set_highlighted(highlighted_tiles.has(tile_view))


## Model cell of the tile that is now nearest to the given cell on the screen.
func _source_cell(cell: Vector2i) -> Vector2i:
	var horizontal: bool = _moved_axis == MoveSystem.Axis.HORIZONTAL
	if _moved_line == NO_LINE or (cell.y if horizontal else cell.x) != _moved_line:
		return cell
	var index: int = cell.x if horizontal else cell.y
	return _line_cell(_moved_axis, _moved_line,
			posmod(index - roundi(_moved_offset), _line_length(_moved_axis)))


func _place_tiles() -> void:
	_update_highlight()
	for cell: Vector2i in _tile_views:
		_tile_views[cell].position = _layer_position(cell)
	if _edge_tile != null:
		_edge_tile.hide()
	if _moved_line == NO_LINE:
		return
	var length: int = _line_length(_moved_axis)
	var direction: Vector2 = Vector2(_line_cell(_moved_axis, 0, 1))
	for index: int in length:
		var tile_view: TileView = get_tile_view(_line_cell(_moved_axis, _moved_line, index))
		if tile_view == null:
			continue
		var start: Vector2 = _layer_position(_line_cell(_moved_axis, _moved_line, 0))
		var shifted: float = fposmod(index + _moved_offset, length)
		tile_view.position = start + direction * shifted * _cell_size
		if shifted > length - 1:
			_show_edge_tile(tile_view, start + direction * (shifted - length) * _cell_size)


func _show_edge_tile(source: TileView, tile_position: Vector2) -> void:
	if _edge_tile == null:
		_edge_tile = TileView.new()
		_tile_layer.add_child(_edge_tile)
	_edge_tile.copy_from(source)
	_edge_tile.position = tile_position
	_edge_tile.show()


func _line_count(axis: MoveSystem.Axis) -> int:
	return _board.get_height() if axis == MoveSystem.Axis.HORIZONTAL else _board.get_width()


func _line_length(axis: MoveSystem.Axis) -> int:
	return _board.get_width() if axis == MoveSystem.Axis.HORIZONTAL else _board.get_height()


func _line_cell(axis: MoveSystem.Axis, line: int, index: int) -> Vector2i:
	return Vector2i(index, line) if axis == MoveSystem.Axis.HORIZONTAL else Vector2i(line, index)


## Center of the cell inside the tile layer.
func _layer_position(cell: Vector2i) -> Vector2:
	return (Vector2(cell) + Vector2(0.5, 0.5)) * _cell_size


func _cell_rect(cell: Vector2i) -> Rect2:
	var full: Rect2 = Rect2(_origin + Vector2(cell) * _cell_size, Vector2.ONE * _cell_size)
	return full.grow(-CELL_GAP * _cell_size * 0.5)
