extends RefCounted
## Deterministic board that always gives a cascade.
##
## Start      Move       After step 0   After step 1   After step 2
## B E C      B E G      r c e          g l E          l c l
## L B R      L B C      B E G          e C G          G L E
## R R B      R R R      L B C          R E C          E C G
## L L G      L L B      L L B          B B B          R E C
##
## The move is column 2 down by one. Lower case letters are new apples.
## Step 0 removes R R R, step 1 the three L, step 2 B B B; then the board is stable
## and has a possible move.
##
## Step 1 comes from gravity alone, so it happens with any new apples. The whole
## sequence needs the new apples listed in SPAWN.

const ROWS: Array[String] = ["B E C", "L B R", "R R B", "L L G"]
const MOVE_AXIS: MoveSystem.Axis = MoveSystem.Axis.VERTICAL
const MOVE_LINE: int = 2
const MOVE_OFFSET: int = 1

## Row by row, left to right, in every step.
const SPAWN: Array[String] = ["R", "C", "E", "G", "L", "E", "L", "C", "L"]
const LAST_CASCADE_STEP: int = 2
const FINAL_ROWS: Array[String] = ["L C L", "G L E", "E C G", "R E C"]

const COLORS: Dictionary[String, Tile.AppleColor] = {
	"R": Tile.AppleColor.RED,
	"C": Tile.AppleColor.CYAN,
	"L": Tile.AppleColor.LIME,
	"G": Tile.AppleColor.GREEN,
	"B": Tile.AppleColor.BROWN,
	"E": Tile.AppleColor.BEIGE,
}


## Gives the listed apples in order, then starts again.
class ScriptedGenerator extends BoardGenerator:
	var symbols: Array[String] = []
	var used: int = 0

	func _init(spawn_symbols: Array[String]) -> void:
		super()
		symbols = spawn_symbols

	func create_random_tile(_available_colors: Array[Tile.AppleColor]) -> Tile:
		var symbol: String = symbols[used % symbols.size()]
		used += 1
		return Tile.new(COLORS[symbol])


static func create() -> BoardModel:
	return from_rows(ROWS)


static func from_rows(rows: Array[String]) -> BoardModel:
	var width: int = rows[0].split(" ").size()
	var board: BoardModel = BoardModel.new(width, rows.size())
	for row: int in rows.size():
		var symbols: PackedStringArray = rows[row].split(" ")
		for col: int in width:
			board.set_tile(col, row, Tile.new(COLORS[symbols[col]]))
	return board
