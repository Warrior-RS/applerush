class_name Tile
extends RefCounted
## Logical content of one board cell. Knows nothing about visuals.

enum AppleColor { RED, CYAN, LIME, GREEN, BROWN, BEIGE }
enum TileKind { NORMAL, SUPER }

const COLOR_SYMBOLS: Dictionary[AppleColor, String] = {
	AppleColor.RED: "R",
	AppleColor.CYAN: "C",
	AppleColor.LIME: "L",
	AppleColor.GREEN: "G",
	AppleColor.BROWN: "B",
	AppleColor.BEIGE: "E",
}

var kind: TileKind
var color: AppleColor


func _init(tile_color: AppleColor, tile_kind: TileKind = TileKind.NORMAL) -> void:
	color = tile_color
	kind = tile_kind


## "L" for a normal apple, "L*" for a super one.
func to_debug_string() -> String:
	var symbol: String = COLOR_SYMBOLS[color]
	return symbol + "*" if kind == TileKind.SUPER else symbol
