class_name SafeArea
extends RefCounted
## Keeps the layout out of camera cutouts and system bars on phones. On desktop the window
## is not the screen, so nothing is changed there.

## The base margins of the main scene, in canvas units.
const BASE: Dictionary[Side, int] = {SIDE_LEFT: 32, SIDE_TOP: 24, SIDE_RIGHT: 32, SIDE_BOTTOM: 24}


## The margins: the base one, plus what the safe area cuts from that side, converted from
## screen pixels to canvas units. screen is the full screen, safe the part free of cutouts
## and bars, canvas_size the size of the visible canvas.
static func margins(screen: Vector2i, safe: Rect2i, canvas_size: Vector2) -> Dictionary[Side, int]:
	var result: Dictionary[Side, int] = BASE.duplicate()
	if screen.x <= 0 or screen.y <= 0 or safe.size.x <= 0 or safe.size.y <= 0:
		return result
	var scale: Vector2 = canvas_size / Vector2(screen)
	var insets: Dictionary[Side, float] = {
		SIDE_LEFT: maxi(safe.position.x, 0) * scale.x,
		SIDE_TOP: maxi(safe.position.y, 0) * scale.y,
		SIDE_RIGHT: maxi(screen.x - safe.end.x, 0) * scale.x,
		SIDE_BOTTOM: maxi(screen.y - safe.end.y, 0) * scale.y,
	}
	for side: Side in insets:
		# Snapped first: 100 * 0.8 is 80.00000000000001 in doubles.
		result[side] += ceili(snappedf(insets[side], 0.001))
	return result


static func apply(container: MarginContainer, sides: Dictionary[Side, int]) -> void:
	container.add_theme_constant_override("margin_left", sides[SIDE_LEFT])
	container.add_theme_constant_override("margin_top", sides[SIDE_TOP])
	container.add_theme_constant_override("margin_right", sides[SIDE_RIGHT])
	container.add_theme_constant_override("margin_bottom", sides[SIDE_BOTTOM])


## True where the game fills the whole screen and the safe area means something.
static func is_used() -> bool:
	return OS.has_feature("android") or OS.has_feature("ios")
