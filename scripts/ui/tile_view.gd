class_name TileView
extends Node2D
## Placeholder picture of one tile, drawn around its own position.
## Every color also has its own mark, so it can be told apart without the color.

const BODY_COLORS: Dictionary[Tile.AppleColor, Color] = {
	Tile.AppleColor.RED: Color(0.90, 0.13, 0.17),
	Tile.AppleColor.CYAN: Color(0.20, 0.78, 1.00),
	Tile.AppleColor.LIME: Color(0.70, 0.96, 0.10),
	Tile.AppleColor.GREEN: Color(0.02, 0.42, 0.20),
	Tile.AppleColor.BROWN: Color(0.47, 0.25, 0.10),
	Tile.AppleColor.BEIGE: Color(0.98, 0.88, 0.70),
	Tile.AppleColor.BLUE: Color(0.10, 0.25, 0.85),
	Tile.AppleColor.PURPLE: Color(0.60, 0.15, 0.75),
	Tile.AppleColor.GOLD: Color(1.00, 0.72, 0.00),
}
const DARK_MARK: Color = Color(0.0, 0.0, 0.0, 0.55)
const LIGHT_MARK: Color = Color(1.0, 1.0, 1.0, 0.85)
const OUTLINE_COLOR: Color = Color(1.0, 1.0, 1.0, 0.9)
const STEM_COLOR: Color = Color(0.36, 0.22, 0.12)
const LEAF_COLOR: Color = Color(0.45, 0.75, 0.30)
const SUPER_COLOR: Color = Color(1.0, 0.95, 0.45)
const STONE_COLOR: Color = Color(0.45, 0.46, 0.48)
const ICE_COLOR: Color = Color(0.75, 0.93, 1.0, 0.55)
const WORM_COLOR: Color = Color(1.0, 0.45, 0.65)
const HIGHLIGHT_FILL: Color = Color(1.0, 1.0, 1.0, 0.35)
const HIGHLIGHT_BORDER: Color = Color(1.0, 1.0, 1.0)

# All sizes are fractions of the cell size.
const BODY_RADIUS: float = 0.33
const BODY_OFFSET: float = 0.04
const MARK_RADIUS: float = 0.15
const OUTLINE_WIDTH: float = 0.02
const SUPER_RADIUS: float = 0.40
const SUPER_WIDTH: float = 0.05
const SUPER_RAYS: int = 12
const HIGHLIGHT_SIZE: float = 0.96
const HIGHLIGHT_WIDTH: float = 0.05

var color: Tile.AppleColor
var kind: Tile.TileKind
var cell_size: float
var highlighted: bool = false
var frozen: bool = false
var has_worm: bool = false
## ID of the tile shown.
var tile_id: int = 0


func setup(tile: Tile, new_cell_size: float) -> void:
	color = tile.color
	kind = tile.kind
	frozen = tile.frozen
	has_worm = tile.worm_id != Tile.NO_WORM
	tile_id = tile.id
	set_cell_size(new_cell_size)


func copy_from(other: TileView) -> void:
	color = other.color
	kind = other.kind
	highlighted = other.highlighted
	frozen = other.frozen
	has_worm = other.has_worm
	set_cell_size(other.cell_size)


func set_cell_size(value: float) -> void:
	cell_size = value
	queue_redraw()


func set_highlighted(value: bool) -> void:
	if highlighted != value:
		highlighted = value
		queue_redraw()


func _draw() -> void:
	if highlighted:
		_draw_highlight()
	var center: Vector2 = Vector2(0.0, BODY_OFFSET * cell_size)
	if kind == Tile.TileKind.STONE:
		_draw_stone(center)
		return
	if kind == Tile.TileKind.SUPER:
		_draw_super_glow(center)
	_draw_apple(center)
	if kind == Tile.TileKind.SUPER:
		_draw_ability(center)
	else:
		_draw_mark(center)
	if frozen:
		var side: Vector2 = Vector2.ONE * 0.84 * cell_size
		draw_rect(Rect2(-side * 0.5, side), ICE_COLOR)
	if has_worm:
		draw_circle(Vector2(-0.30, -0.28) * cell_size, 0.10 * cell_size, WORM_COLOR, true, -1.0, true)


func _draw_stone(center: Vector2) -> void:
	draw_colored_polygon(_polygon(center, BODY_RADIUS * 1.15 * cell_size, 7), STONE_COLOR)


## Placeholder picture of what the SUPER apple does.
func _draw_ability(center: Vector2) -> void:
	var size: float = MARK_RADIUS * cell_size
	var line: float = 0.05 * cell_size
	var ink: Color = DARK_MARK if BODY_COLORS[color].get_luminance() > 0.5 else LIGHT_MARK
	match color:
		Tile.AppleColor.LIME:
			_draw_double_arrow(center, Vector2.DOWN * size * 1.5, ink, line)
		Tile.AppleColor.BROWN:
			_draw_double_arrow(center, Vector2.RIGHT * size * 1.5, ink, line)
		Tile.AppleColor.RED:
			for row: int in range(-1, 2):
				for col: int in range(-1, 2):
					draw_circle(center + Vector2(col, row) * size, size * 0.32, ink, true, -1.0, true)
		Tile.AppleColor.CYAN:
			for i: int in 6:
				draw_line(center, center + Vector2.UP.rotated(TAU * i / 6) * size * 1.3,
						BODY_COLORS[i], line * 1.4, true)
		Tile.AppleColor.GREEN:
			draw_arc(center, size, 0.0, PI, 16, ink, line, true)
			_draw_cross(center, size, ink, line)
		Tile.AppleColor.BEIGE:
			draw_colored_polygon(_polygon(center, size, 7), ink)
			_draw_cross(center, size * 1.4, ink, line)
		Tile.AppleColor.BLUE:
			for x: float in [-0.8, 0.0, 0.8]:
				draw_circle(center + Vector2(x, 0.0) * size, size * 0.4, ink, true, -1.0, true)
		Tile.AppleColor.PURPLE:
			_draw_plus(center, size * 1.3, ink, line)
			_draw_plus(center + Vector2(size, -size), size * 0.5, ink, line)
		Tile.AppleColor.GOLD:
			draw_polyline(PackedVector2Array([center + Vector2(0.3, -1.3) * size,
					center + Vector2(-0.5, 0.1) * size, center + Vector2(0.5, -0.1) * size,
					center + Vector2(-0.3, 1.3) * size]), ink, line, true)


func _draw_double_arrow(center: Vector2, reach: Vector2, ink: Color, line: float) -> void:
	draw_line(center - reach, center + reach, ink, line, true)
	for tip: Vector2 in [reach, -reach]:
		for turn: float in [0.75, -0.75]:
			draw_line(center + tip, center + tip - tip.rotated(turn) * 0.45, ink, line, true)


func _draw_cross(center: Vector2, reach: float, ink: Color, line: float) -> void:
	draw_line(center - Vector2.ONE * reach, center + Vector2.ONE * reach, ink, line, true)


func _draw_plus(center: Vector2, reach: float, ink: Color, line: float) -> void:
	draw_line(center - Vector2.RIGHT * reach, center + Vector2.RIGHT * reach, ink, line, true)
	draw_line(center - Vector2.DOWN * reach, center + Vector2.DOWN * reach, ink, line, true)


func _draw_highlight() -> void:
	var side: Vector2 = Vector2.ONE * HIGHLIGHT_SIZE * cell_size
	var rect: Rect2 = Rect2(-side * 0.5, side)
	draw_rect(rect, HIGHLIGHT_FILL)
	# The border stays inside the cell.
	var width: float = HIGHLIGHT_WIDTH * cell_size
	draw_rect(rect.grow(-width * 0.5), HIGHLIGHT_BORDER, false, width)


func _draw_apple(center: Vector2) -> void:
	var radius: float = BODY_RADIUS * cell_size
	var top: Vector2 = center + Vector2(0.0, -radius)
	draw_circle(center, radius, BODY_COLORS[color], true, -1.0, true)
	draw_circle(center, radius, OUTLINE_COLOR, false, OUTLINE_WIDTH * cell_size, true)
	draw_line(top + Vector2(0.0, 0.05) * cell_size, top + Vector2(0.03, -0.08) * cell_size,
			STEM_COLOR, 0.04 * cell_size, true)
	draw_colored_polygon(PackedVector2Array([
		top,
		top + Vector2(0.08, -0.08) * cell_size,
		top + Vector2(0.19, -0.05) * cell_size,
		top + Vector2(0.10, 0.02) * cell_size,
	]), LEAF_COLOR)


func _draw_mark(center: Vector2) -> void:
	var radius: float = MARK_RADIUS * cell_size
	match color:
		Tile.AppleColor.RED:
			draw_circle(center, radius, LIGHT_MARK, true, -1.0, true)
		Tile.AppleColor.CYAN:
			draw_colored_polygon(_polygon(center, radius * 1.2, 3), DARK_MARK)
		Tile.AppleColor.LIME:
			draw_circle(center, radius, DARK_MARK, false, 0.06 * cell_size, true)
		Tile.AppleColor.GREEN:
			var side: float = radius * 1.7
			draw_rect(Rect2(center - Vector2.ONE * side * 0.5, Vector2.ONE * side), LIGHT_MARK)
		Tile.AppleColor.BROWN:
			draw_colored_polygon(_polygon(center, radius * 1.2, 4), LIGHT_MARK)
		Tile.AppleColor.BEIGE:
			var thickness: float = 0.07 * cell_size
			draw_rect(Rect2(center.x - radius, center.y - thickness * 0.5,
					radius * 2.0, thickness), DARK_MARK)
			draw_rect(Rect2(center.x - thickness * 0.5, center.y - radius,
					thickness, radius * 2.0), DARK_MARK)
		Tile.AppleColor.BLUE:
			draw_colored_polygon(_polygon(center, radius * 1.2, 6), LIGHT_MARK)
		Tile.AppleColor.PURPLE:
			_draw_plus(center, radius * 1.2, LIGHT_MARK, 0.06 * cell_size)
			_draw_cross(center, radius * 0.9, LIGHT_MARK, 0.06 * cell_size)
		Tile.AppleColor.GOLD:
			draw_colored_polygon(_polygon(center, radius * 1.2, 5), DARK_MARK)


## The same for every color: a bright ring with rays behind the apple.
func _draw_super_glow(center: Vector2) -> void:
	var radius: float = SUPER_RADIUS * cell_size
	draw_circle(center, radius, Color(BODY_COLORS[color], 0.6), true, -1.0, true)
	draw_circle(center, radius, SUPER_COLOR, false, SUPER_WIDTH * cell_size, true)
	for i: int in SUPER_RAYS:
		var direction: Vector2 = Vector2.UP.rotated(TAU * i / SUPER_RAYS)
		draw_line(center + direction * radius, center + direction * radius * 1.14,
				SUPER_COLOR, 0.03 * cell_size, true)


## Regular polygon with its first corner at the top.
func _polygon(center: Vector2, radius: float, corners: int) -> PackedVector2Array:
	var points: PackedVector2Array = []
	for i: int in corners:
		points.append(center + Vector2.UP.rotated(TAU * i / corners) * radius)
	return points
