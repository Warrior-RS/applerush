class_name Tile
extends RefCounted
## Logical content of one board cell. Knows nothing about visuals.

enum AppleColor { RED, CYAN, LIME, GREEN, BROWN, BEIGE, BLUE, PURPLE, GOLD }
## STONE has no color of its own: its color field means nothing.
enum TileKind { NORMAL, SUPER, STONE }

const NO_WORM: int = -1

const COLOR_SYMBOLS: Dictionary[AppleColor, String] = {
	AppleColor.RED: "R",
	AppleColor.CYAN: "C",
	AppleColor.LIME: "L",
	AppleColor.GREEN: "G",
	AppleColor.BROWN: "B",
	AppleColor.BEIGE: "E",
	AppleColor.BLUE: "U",
	AppleColor.PURPLE: "P",
	AppleColor.GOLD: "D",
}

static var _last_id: int = 0

## Runtime ID: unique among all apples of this run and the same for the whole life of
## the apple, wherever it moves. Not meant to be saved.
var id: int
var kind: TileKind
var color: AppleColor
## Only a NORMAL BLUE apple may be frozen; anything else stays without ice.
var frozen: bool = false:
	get:
		return frozen and can_freeze()
	set(value):
		frozen = value and can_freeze()
## Kept by BoardModel.
var worm_id: int = NO_WORM


func _init(tile_color: AppleColor, tile_kind: TileKind = TileKind.NORMAL) -> void:
	_last_id += 1
	id = _last_id
	color = tile_color
	kind = tile_kind


func can_freeze() -> bool:
	return kind == TileKind.NORMAL and color == AppleColor.BLUE


## An apple that may become an end of a worm: ordinary, not BLUE, without another worm.
func can_carry_worm() -> bool:
	return is_plain() and color != AppleColor.BLUE


## An apple that can be turned into something else: NORMAL, without ice and worm.
func is_plain() -> bool:
	return kind == TileKind.NORMAL and not frozen and worm_id == NO_WORM


## "L" for a normal apple, "L*" for a super one, "U~" for a frozen one, "#" for a stone.
func to_debug_string() -> String:
	var symbol: String = COLOR_SYMBOLS[color]
	match kind:
		TileKind.STONE:
			return "#"
		TileKind.SUPER:
			return symbol + "*"
	return symbol + "~" if frozen else symbol
