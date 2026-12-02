class_name BoardView
extends Control
## Shows a BoardModel inside its own rectangle. Never changes the model and
## knows no game rules.

## The lines moved by animate_line_to_rest() have reached their cells.
signal line_settled

## Returned by screen_to_cell() outside the board.
const NO_CELL: Vector2i = Vector2i(-1, -1)
const NO_LINE: int = -1

const CELL_COLOR: Color = Color(0.20, 0.24, 0.31)
const WORM_COLORS: Array[Color] = [
	Color(1.0, 0.45, 0.65), Color(1.0, 1.0, 1.0), Color(0.55, 1.0, 0.75), Color(1.0, 0.8, 0.3),
]
const WORM_OUTLINE: Color = Color(0.1, 0.05, 0.1)
# Fractions of the cell size.
const CELL_GAP: float = 0.04
const WORM_WIDTH: float = 0.07
const WORM_WAVE: float = 0.07

## Seconds a released line takes to reach its cells.
@export var snap_duration: float = 0.12
## Seconds an invalid move takes to go back.
@export var rollback_duration: float = 0.2
## Seconds removed tiles take to fade.
@export var remove_duration: float = 0.18
## Seconds a tile needs to fall by one cell. All tiles start together.
@export var fall_duration_per_cell: float = 0.07
## Seconds the trace of a SUPER effect stays visible.
@export var flash_duration: float = 0.35

var _board: BoardModel
var _tile_views: Dictionary[Vector2i, TileView] = {}
var _highlighted: Array[Vector2i] = []
var _cell_size: float = 0.0
var _origin: Vector2 = Vector2.ZERO  # top-left corner of cell (0, 0)

# Covers exactly the board and cuts off tiles that are partly over its edge.
var _tile_layer: Control = Control.new()

var _moved_axis: MoveSystem.Axis
## The line of the gesture, NO_LINE if nothing is moved.
var _moved_line: int = NO_LINE
# All moved lines: that one and those joined to it by worms.
var _moved_lines: Array[int] = []
var _moved_offset: float = 0.0
var _snap_tween: Tween

# The running removal, fall or spawn. One at a time; its end is told to _on_played once.
var _play_tween: Tween
var _on_played: Callable
# Removed tiles that are still fading, with the cells they were in.
var _fading: Dictionary[TileView, Vector2i] = {}
# How many rows above its cell every falling tile starts, and how many it still has to go.
var _drops: Dictionary[TileView, int] = {}
var _drops_left: Dictionary[TileView, float] = {}

# Worms, drawn above the tiles between the pictures of their ends.
var _worm_layer: Control = Control.new()

# Traces of SUPER effects, drawn above the tiles.
var _flash_layer: Control = Control.new()
var _flashes: Dictionary[Vector2i, Color] = {}
var _flash_tween: Tween
# Second halves of the tiles that are crossing the edge of the board, one per moved line.
var _edge_tiles: Array[TileView] = []


func _init() -> void:
	_tile_layer.clip_contents = true
	_tile_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_tile_layer)
	_worm_layer.clip_contents = true
	_worm_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_worm_layer.draw.connect(_draw_worms)
	add_child(_worm_layer)
	_flash_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flash_layer.draw.connect(_draw_flashes)
	add_child(_flash_layer)


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_update_layout()
	elif what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		finish_animations()


## Shows the board from scratch, dropping the previous one, its highlight and line offset.
func build(board: BoardModel) -> void:
	cancel_animations()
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
	_worm_layer.queue_redraw()


## Shows the current content of a whole row (HORIZONTAL) or column (VERTICAL).
func update_line(axis: MoveSystem.Axis, line: int) -> void:
	for index: int in _line_length(axis):
		update_tile(_line_cell(axis, line, index))


func update_lines(axis: MoveSystem.Axis, lines: Array[int]) -> void:
	for line: int in lines:
		update_line(axis, line)


## Draws one line moved by a fractional number of cells, wrapping around the edges.
func show_line_offset(axis: MoveSystem.Axis, line: int, offset: float) -> void:
	var lines: Array[int] = [line]
	show_lines_offset(axis, line, lines, offset)


## The same for several lines at once, all by the same offset; line is the one of the
## gesture. Whoever calls keeps the offset within what the worms allow.
func show_lines_offset(axis: MoveSystem.Axis, line: int, lines: Array[int], offset: float) -> void:
	_stop_snap()
	if _board == null or line < 0 or line >= _line_count(axis):
		return
	_moved_axis = axis
	_moved_line = line
	_moved_lines = []
	for moved: int in lines:
		if moved >= 0 and moved < _line_count(axis):
			_moved_lines.append(moved)
	_set_moved_offset(offset)


## Puts the line into its cells at once. Stops its animation without line_settled.
func clear_line_offset() -> void:
	_stop_snap()
	_moved_line = NO_LINE
	_moved_lines = []
	_place_tiles()


## Durations of removal, fall and spawn at once; 0 plays them without animation.
func set_resolve_durations(seconds: float) -> void:
	remove_duration = seconds
	fall_duration_per_cell = seconds


## Smoothly moves the line from the offset into its cells, then emits line_settled.
func animate_line_to_rest(axis: MoveSystem.Axis, line: int, from_offset: float,
		duration: float) -> void:
	var lines: Array[int] = [line]
	animate_lines_to_rest(axis, line, lines, from_offset, duration)


func animate_lines_to_rest(axis: MoveSystem.Axis, line: int, lines: Array[int], from_offset: float,
		duration: float) -> void:
	show_lines_offset(axis, line, lines, from_offset)
	if is_zero_approx(from_offset) or duration <= 0.0:
		_finish_snap()
		return
	_snap_tween = create_tween()
	_snap_tween.tween_method(_set_moved_offset, from_offset, 0.0, duration) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_snap_tween.tween_callback(_finish_snap)


## Shows the model after a removal: the old tiles of the cells fade away, new ones are
## already there. Like the other animations, calls on_played once when it ends, at once
## if its duration is zero, and never if it is cancelled.
func animate_removal(cells: Array[Vector2i], on_played: Callable) -> void:
	cancel_playing()
	for cell: Vector2i in cells:
		var tile_view: TileView = get_tile_view(cell)
		if tile_view != null:
			_tile_views.erase(cell)
			_fading[tile_view] = cell
	update_all_tiles()
	_play(0.0 if _fading.is_empty() else remove_duration, _show_fading, on_played)


## Shows the model after gravity: every tile travels from its old cell to the new one.
func animate_falls(falls: Dictionary[Vector2i, Vector2i], on_played: Callable) -> void:
	cancel_playing()
	var moved: Dictionary[Vector2i, TileView] = {}
	for from: Vector2i in falls:
		var tile_view: TileView = get_tile_view(from)
		if tile_view != null:
			_tile_views.erase(from)
			moved[falls[from]] = tile_view
			_drops[tile_view] = falls[from].y - from.y
	_tile_views.merge(moved)
	update_all_tiles()
	_play_drops(on_played)


## Shows the model after new apples came to the top of the columns: they enter from above
## the board.
func animate_spawn(cells: Array[Vector2i], on_played: Callable) -> void:
	cancel_playing()
	update_all_tiles()
	var in_column: Dictionary[int, int] = {}
	for cell: Vector2i in cells:
		in_column[cell.x] = in_column.get(cell.x, 0) + 1
	for cell: Vector2i in cells:
		var tile_view: TileView = get_tile_view(cell)
		if tile_view != null:
			_drops[tile_view] = in_column[cell.x]
	_play_drops(on_played)


func is_playing() -> bool:
	return _play_tween != null


## Ends what is running at once, as if its time had passed.
func finish_animations() -> void:
	clear_flashes()
	if _snap_tween != null:
		_stop_snap()
		_finish_snap()
	elif _play_tween != null:
		_end_playing()


## Drops what is running; nobody is told.
func cancel_animations() -> void:
	clear_line_offset()
	clear_flashes()
	cancel_playing()


## The same for a removal, fall or spawn only.
func cancel_playing() -> void:
	if _play_tween != null:
		_play_tween.kill()
		_play_tween = null
	_on_played = Callable()
	for tile_view: TileView in _fading.keys():
		tile_view.free()
	_fading.clear()
	if not _drops.is_empty():
		_drops.clear()
		_drops_left.clear()
		_place_tiles()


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


## Placeholder for effect animations: tints the cells for a moment. Nothing waits for it.
func flash_cells(cells: Array[Vector2i], color: Color) -> void:
	for cell: Vector2i in cells:
		_flashes[cell] = color
	_flash_layer.modulate.a = 1.0
	_flash_layer.queue_redraw()
	if _flash_tween != null:
		_flash_tween.kill()
	_flash_tween = create_tween()
	_flash_tween.tween_property(_flash_layer, "modulate:a", 0.0, flash_duration)
	_flash_tween.tween_callback(clear_flashes)


func clear_flashes() -> void:
	if _flash_tween != null:
		_flash_tween.kill()
		_flash_tween = null
	_flashes.clear()
	_flash_layer.queue_redraw()


func get_flashed_cells() -> Array[Vector2i]:
	return _flashes.keys()


func _draw_flashes() -> void:
	for cell: Vector2i in _flashes:
		_flash_layer.draw_rect(_cell_rect(cell), Color(_flashes[cell], 0.75))


## Where the ends of the worm are shown now, source first, from the top-left corner of the
## board. Empty if there is no such worm or one of its ends has no picture. The pictures are
## looked up by tile ID every time, none is remembered.
func get_worm_ends(worm_id: int) -> PackedVector2Array:
	var worm: WormConnection = _board.get_worm(worm_id) if _board != null else null
	if worm == null:
		return []
	var source: TileView = null
	var target: TileView = null
	for tile_view: TileView in _tile_views.values():
		if tile_view.tile_id == worm.source.id:
			source = tile_view
		elif tile_view.tile_id == worm.target.id:
			target = tile_view
	if source == null or target == null:
		return []
	return [source.position, target.position]


func _draw_worms() -> void:
	if _board == null:
		return
	for worm: WormConnection in _board.get_worms():
		var ends: PackedVector2Array = get_worm_ends(worm.id)
		if ends.size() == 2:
			_draw_worm(ends[0], ends[1], WORM_COLORS[worm.id % WORM_COLORS.size()])


## Placeholder: a wavy line with a head at the source and a tail at the target.
func _draw_worm(source: Vector2, target: Vector2, color: Color) -> void:
	var way: Vector2 = target - source
	var side: Vector2 = way.orthogonal().normalized() * WORM_WAVE * _cell_size
	var waves: float = maxf(roundf(way.length() / _cell_size), 1.0)
	var points: PackedVector2Array = []
	var count: int = int(waves) * 12
	for i: int in count + 1:
		var part: float = float(i) / count
		points.append(source + way * part + side * sin(part * waves * TAU))
	var width: float = WORM_WIDTH * _cell_size
	_worm_layer.draw_polyline(points, WORM_OUTLINE, width * 1.8, true)
	_worm_layer.draw_polyline(points, color, width, true)
	_worm_layer.draw_circle(target, width * 1.2, WORM_OUTLINE, true, -1.0, true)
	_worm_layer.draw_circle(target, width * 0.8, color, true, -1.0, true)
	_worm_layer.draw_circle(source, width * 2.1, WORM_OUTLINE, true, -1.0, true)
	_worm_layer.draw_circle(source, width * 1.7, color, true, -1.0, true)
	for eye: float in [-0.7, 0.7]:
		_worm_layer.draw_circle(source + Vector2(eye, -0.3) * width, width * 0.35, WORM_OUTLINE, true, -1.0, true)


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


func _play_drops(on_played: Callable) -> void:
	var longest: int = 0
	for rows: int in _drops.values():
		longest = maxi(longest, rows)
	_play(longest * fall_duration_per_cell, _show_drops, on_played)


## Calls show with the seconds passed, from 0 to duration.
func _play(duration: float, show: Callable, on_played: Callable) -> void:
	_on_played = on_played
	if duration <= 0.0:
		_end_playing()
		return
	show.call(0.0)
	_play_tween = create_tween()
	_play_tween.tween_method(show, 0.0, duration, duration)
	_play_tween.tween_callback(_end_playing)


func _end_playing() -> void:
	var on_played: Callable = _on_played
	cancel_playing()
	if on_played.is_valid():
		on_played.call()


func _show_fading(seconds: float) -> void:
	var left: float = clampf(1.0 - seconds / remove_duration, 0.0, 1.0)
	for tile_view: TileView in _fading:
		tile_view.scale = Vector2.ONE * (0.4 + 0.6 * left)
		tile_view.modulate.a = left


## Tiles speed up, and those with less way to go arrive earlier.
func _show_drops(seconds: float) -> void:
	for tile_view: TileView in _drops:
		var rows: int = _drops[tile_view]
		var part: float = clampf(seconds / (rows * fall_duration_per_cell), 0.0, 1.0)
		_drops_left[tile_view] = rows * (1.0 - part * part)
	_place_tiles()


## Largest square cells that fit; the board is centered.
func _update_layout() -> void:
	if _board == null:
		return
	var grid: Vector2 = Vector2(_board.get_width(), _board.get_height())
	_cell_size = maxf(floorf(minf(size.x / grid.x, size.y / grid.y)), 0.0)
	_origin = ((size - grid * _cell_size) * 0.5).floor()
	_tile_layer.position = _origin
	_tile_layer.size = grid * _cell_size
	_worm_layer.position = _tile_layer.position
	_worm_layer.size = _tile_layer.size
	for tile_view: TileView in _tile_views.values():
		tile_view.set_cell_size(_cell_size)
	for tile_view: TileView in _fading:
		tile_view.set_cell_size(_cell_size)
		tile_view.position = _layer_position(_fading[tile_view])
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
	var line: int = cell.y if horizontal else cell.x
	if _moved_line == NO_LINE or line not in _moved_lines:
		return cell
	var index: int = cell.x if horizontal else cell.y
	return _line_cell(_moved_axis, line,
			posmod(index - roundi(_moved_offset), _line_length(_moved_axis)))


func _place_tiles() -> void:
	_worm_layer.queue_redraw()
	_update_highlight()
	for cell: Vector2i in _tile_views:
		var tile_view: TileView = _tile_views[cell]
		var above: float = _drops_left.get(tile_view, 0.0)
		tile_view.position = _layer_position(cell) - Vector2(0.0, above * _cell_size)
	for edge_tile: TileView in _edge_tiles:
		edge_tile.hide()
	if _moved_line == NO_LINE:
		return
	var length: int = _line_length(_moved_axis)
	var direction: Vector2 = Vector2(_line_cell(_moved_axis, 0, 1))
	var edges: int = 0
	for line: int in _moved_lines:
		var start: Vector2 = _layer_position(_line_cell(_moved_axis, line, 0))
		for index: int in length:
			var tile_view: TileView = get_tile_view(_line_cell(_moved_axis, line, index))
			if tile_view == null:
				continue
			var shifted: float = fposmod(index + _moved_offset, length)
			tile_view.position = start + direction * shifted * _cell_size
			if shifted > length - 1:
				_show_edge_tile(edges, tile_view, start + direction * (shifted - length) * _cell_size)
				edges += 1


func _show_edge_tile(number: int, source: TileView, tile_position: Vector2) -> void:
	if number == _edge_tiles.size():
		var edge_tile: TileView = TileView.new()
		_tile_layer.add_child(edge_tile)
		_edge_tiles.append(edge_tile)
	_edge_tiles[number].copy_from(source)
	_edge_tiles[number].position = tile_position
	_edge_tiles[number].show()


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
