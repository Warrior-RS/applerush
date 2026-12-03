class_name MechanicsTools
extends RefCounted
## DEV tools of the Mechanics Playground: they change a board between moves, so that a
## mechanic can be tried on a phone at once. They never make the game itself; every change
## keeps the board without ready-made groups and with a possible move, or is refused.
##
## setup_match() is the natural way: it places apples so that one real move of the player
## makes a group, through MatchFinder and the resolver like any move. The spawn tools put a
## SUPER apple or a debuff straight on the board, for a quick look at an effect.

## The result of a tool. ok false means nothing was changed; message says why.
class Outcome extends RefCounted:
	var ok: bool = false
	var message: String = ""
	## Cells to point out to the player.
	var cells: Array[Vector2i] = []
	## setup_match(): the move to make, and where to start the gesture.
	var axis: MoveSystem.Axis = MoveSystem.Axis.HORIZONTAL
	var line: int = -1
	var offset: int = 0
	var start_cell: Vector2i = Vector2i(-1, -1)
	## setup_match(): true if the move uses a SUPER that is already there.
	var activates: bool = false

	static func refused(text: String) -> Outcome:
		var outcome: Outcome = Outcome.new()
		outcome.message = text
		return outcome


const DIRECTIONS: Array[Vector2i] = [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]


## Prepares one move that makes a group of the color. Without a SUPER of the color on the
## board, the group has four apples and makes a new SUPER where the gesture starts. With
## one, the group is that SUPER and two apples, and the move activates it.
static func setup_match(board: BoardModel, color: Tile.AppleColor, colors: Array[Tile.AppleColor],
		rng: RandomNumberGenerator) -> Outcome:
	var supers: Array[Vector2i] = []
	for row: int in board.get_height():
		for col: int in board.get_width():
			var tile: Tile = board.get_tile(col, row)
			if tile != null and tile.kind == Tile.TileKind.SUPER and tile.color == color:
				supers.append(Vector2i(col, row))
	var activates: bool = not supers.is_empty()
	var origins: Array[Vector2i] = supers if activates else _all_cells(board)
	_shuffle(origins, rng)
	var length: int = 3 if activates else 4
	for origin: Vector2i in origins:
		for along: Vector2i in DIRECTIONS:
			for side: int in [1, -1]:
				var across: Vector2i = Vector2i(along.y, along.x) * side
				for gap: int in length:
					for super_index: int in (range(length) if activates else [-1]):
						if super_index == gap:
							continue
						var start: Vector2i = origin - along * super_index if activates else origin
						var outcome: Outcome = _try_pattern(board, color, colors, start, along, across,
								length, gap, super_index)
						if outcome.ok:
							return outcome
	return Outcome.refused("no room for a %s match" % _name(color))


## Puts a SUPER of the color on a plain apple where it makes no group.
static func spawn_super(board: BoardModel, color: Tile.AppleColor, rng: RandomNumberGenerator) -> Outcome:
	for cell: Vector2i in _plain_cells(board, rng):
		var old: Tile = board.get_tile(cell.x, cell.y)
		board.set_tile(cell.x, cell.y, Tile.new(color, Tile.TileKind.SUPER))
		if _is_playable(board):
			return _done("%s SUPER at %s" % [_name(color), _cell_text(cell)], [cell])
		board.set_tile(cell.x, cell.y, old)
	return Outcome.refused("no cell for a %s SUPER" % _name(color))


## Freezes a BLUE apple, or puts a frozen BLUE one on a plain apple.
static func spawn_frozen(board: BoardModel, rng: RandomNumberGenerator) -> Outcome:
	var cells: Array[Vector2i] = _plain_cells(board, rng)
	cells.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return int(board.get_tile(a.x, a.y).can_freeze()) > int(board.get_tile(b.x, b.y).can_freeze()))
	for cell: Vector2i in cells:
		var old: Tile = board.get_tile(cell.x, cell.y)
		var frozen: Tile = old if old.can_freeze() else Tile.new(Tile.AppleColor.BLUE)
		frozen.frozen = true
		board.set_tile(cell.x, cell.y, frozen)
		if _is_playable(board):
			return _done("ice at %s" % _cell_text(cell), [cell])
		frozen.frozen = false
		board.set_tile(cell.x, cell.y, old)
	return Outcome.refused("no BLUE apple can be frozen without ending the game")


static func spawn_stone(board: BoardModel, rng: RandomNumberGenerator) -> Outcome:
	for cell: Vector2i in _plain_cells(board, rng):
		var old: Tile = board.get_tile(cell.x, cell.y)
		board.set_tile(cell.x, cell.y, Tile.new(old.color, Tile.TileKind.STONE))
		if _is_playable(board):
			return _done("stone at %s" % _cell_text(cell), [cell])
		board.set_tile(cell.x, cell.y, old)
	return Outcome.refused("no cell for a stone")


## Joins two apples that are not BLUE, in different rows and columns, away from the edges
## when possible, so that the joined lines can move both ways.
static func spawn_worm(board: BoardModel, rng: RandomNumberGenerator) -> Outcome:
	var cells: Array[Vector2i] = []
	for cell: Vector2i in _plain_cells(board, rng):
		if board.get_tile(cell.x, cell.y).can_carry_worm():
			cells.append(cell)
	cells.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return _edge_distance(board, a) > _edge_distance(board, b))
	for a: Vector2i in cells:
		for b: Vector2i in cells:
			if a.x == b.x or a.y == b.y or absi(a.x - b.x) < 2 or absi(a.y - b.y) < 2:
				continue
			var worm: WormConnection = board.add_worm(board.get_tile(a.x, a.y), board.get_tile(b.x, b.y))
			if worm == null:
				continue
			if _is_playable(board):
				return _done("worm %s - %s" % [_cell_text(a), _cell_text(b)], [a, b])
			board.remove_worm(worm.id)
	return Outcome.refused("no two apples can be joined")


## Takes away all ice, worms and stones; a stone becomes an apple that makes no group.
static func clear_debuffs(board: BoardModel, colors: Array[Tile.AppleColor], rng: RandomNumberGenerator) -> Outcome:
	var cells: Array[Vector2i] = []
	for worm: WormConnection in board.get_worms():
		cells.append(board.find_cell(worm.source))
		cells.append(board.find_cell(worm.target))
		board.remove_worm(worm.id)
	for cell: Vector2i in _all_cells(board):
		var tile: Tile = board.get_tile(cell.x, cell.y)
		if tile == null:
			continue
		if tile.frozen:
			tile.frozen = false
			cells.append(cell)
		elif tile.kind == Tile.TileKind.STONE:
			var shuffled: Array[Tile.AppleColor] = colors.duplicate()
			_shuffle(shuffled, rng)
			for color: Tile.AppleColor in shuffled:
				board.set_tile(cell.x, cell.y, Tile.new(color))
				if MatchFinder.find_matches(board).is_empty():
					break
			cells.append(cell)
	if not MatchFinder.find_matches(board).is_empty():
		return Outcome.refused("clearing would leave a group on the board")
	return _done("debuffs cleared: %d" % cells.size(), cells)


# ------------------------------------------------------------ the match pattern

## length cells in a line from start, one of them (gap) missing: its apple waits one cell
## across, in the line through the gap, and moving that line by one puts it in place. For
## an activation the SUPER is at super_index and the others are new apples of its color.
static func _try_pattern(source: BoardModel, color: Tile.AppleColor, colors: Array[Tile.AppleColor],
		start: Vector2i, along: Vector2i, across: Vector2i, length: int, gap: int, super_index: int) -> Outcome:
	var placed: Array[Vector2i] = []
	var super_cell: Vector2i = Vector2i(-1, -1)
	for u: int in length:
		var cell: Vector2i = start + along * u
		if not source.is_inside(cell.x, cell.y):
			return Outcome.refused("")
		if u == super_index:
			super_cell = cell
		elif u != gap:
			placed.append(cell)
	var target: Vector2i = start + along * gap
	var mover: Vector2i = target - across
	if not source.is_inside(mover.x, mover.y):
		return Outcome.refused("")
	placed.append(mover)
	for cell: Vector2i in placed:
		var tile: Tile = source.get_tile(cell.x, cell.y)
		if tile == null or not tile.is_plain():
			return Outcome.refused("")
	var axis: MoveSystem.Axis = MoveSystem.Axis.VERTICAL if across.x == 0 else MoveSystem.Axis.HORIZONTAL
	var line: int = target.x if axis == MoveSystem.Axis.VERTICAL else target.y
	var offset: int = across.y if axis == MoveSystem.Axis.VERTICAL else across.x
	if super_cell != Vector2i(-1, -1) and (super_cell.x if axis == MoveSystem.Axis.VERTICAL else super_cell.y) == line:
		return Outcome.refused("")
	if not MoveRules.evaluate(source, axis, line).allows(offset):
		return Outcome.refused("")
	var board: BoardModel = BoardSerializer.from_data(BoardSerializer.to_data(source))
	for cell: Vector2i in placed:
		board.set_tile(cell.x, cell.y, Tile.new(color))
	var keep: Array[Vector2i] = placed.duplicate()
	if super_cell != Vector2i(-1, -1):
		keep.append(super_cell)
	if not _recolor_groups(board, keep, color, colors):
		return Outcome.refused("")
	var ids: Dictionary[int, bool] = {}
	for cell: Vector2i in keep:
		ids[board.get_tile(cell.x, cell.y).id] = true
	var moved: BoardModel = board.copy()
	MoveSystem.shift_line(moved, axis, line, offset)
	var made: bool = false
	for group: MatchGroup in MatchFinder.find_matches(moved):
		var found: int = 0
		var other_supers: int = 0
		for cell: Vector2i in group.cells:
			var tile: Tile = moved.get_tile(cell.x, cell.y)
			if ids.has(tile.id):
				found += 1
			elif tile.kind == Tile.TileKind.SUPER:
				other_supers += 1
		if found == keep.size() and group.color == color and other_supers == 0:
			made = true
	if not made:
		return Outcome.refused("")
	_copy_into(board, source)
	var activates: bool = super_cell != Vector2i(-1, -1)
	var outcome: Outcome = _done("", ([super_cell] as Array[Vector2i]) + placed if activates else placed)
	outcome.axis = axis
	outcome.line = line
	outcome.offset = offset
	outcome.start_cell = mover
	outcome.activates = activates
	var what: String = "activate the %s SUPER" % _name(color) if activates else "make a %s SUPER" % _name(color)
	outcome.message = "%s: drag %s %d %s by 1" % [what,
			"column" if axis == MoveSystem.Axis.VERTICAL else "row", line + 1,
			("down" if offset > 0 else "up") if axis == MoveSystem.Axis.VERTICAL else ("right" if offset > 0 else "left")]
	return outcome


## Other apples of the color next to the pattern would make a group before the move:
## they get other colors.
static func _recolor_groups(board: BoardModel, keep: Array[Vector2i], color: Tile.AppleColor,
		colors: Array[Tile.AppleColor]) -> bool:
	for attempt: int in 12:
		var groups: Array[MatchGroup] = MatchFinder.find_matches(board)
		if groups.is_empty():
			return true
		for group: MatchGroup in groups:
			for cell: Vector2i in group.cells:
				var tile: Tile = board.get_tile(cell.x, cell.y)
				if cell in keep or not tile.is_plain():
					continue
				for other: Tile.AppleColor in colors:
					if other == color or other == tile.color:
						continue
					board.set_tile(cell.x, cell.y, Tile.new(other))
					if not _makes_group_at(board, cell):
						break
	return MatchFinder.find_matches(board).is_empty()


static func _makes_group_at(board: BoardModel, cell: Vector2i) -> bool:
	for group: MatchGroup in MatchFinder.find_matches(board):
		if cell in group.cells:
			return true
	return false


## The tiles and worms of from, put into board.
static func _copy_into(from: BoardModel, board: BoardModel) -> void:
	board.clear()
	for row: int in from.get_height():
		for col: int in from.get_width():
			board.set_tile(col, row, from.get_tile(col, row))
	for worm: WormConnection in from.get_worms():
		var source: Tile = worm.source
		var target: Tile = worm.target
		from.remove_worm(worm.id)
		board.add_worm(source, target, worm.id)


# ------------------------------------------------------------ helpers

static func _is_playable(board: BoardModel) -> bool:
	return MatchFinder.find_matches(board).is_empty() and MoveSystem.has_possible_move(board)


static func _done(text: String, cells: Array[Vector2i]) -> Outcome:
	var outcome: Outcome = Outcome.new()
	outcome.ok = true
	outcome.message = text
	outcome.cells = cells
	return outcome


static func _all_cells(board: BoardModel) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for row: int in board.get_height():
		for col: int in board.get_width():
			cells.append(Vector2i(col, row))
	return cells


static func _plain_cells(board: BoardModel, rng: RandomNumberGenerator) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for cell: Vector2i in _all_cells(board):
		var tile: Tile = board.get_tile(cell.x, cell.y)
		if tile != null and tile.is_plain():
			cells.append(cell)
	_shuffle(cells, rng)
	return cells


static func _edge_distance(board: BoardModel, cell: Vector2i) -> int:
	return mini(mini(cell.x, board.get_width() - 1 - cell.x), mini(cell.y, board.get_height() - 1 - cell.y))


## Fisher-Yates with the given generator, so that a seed repeats the same choices.
static func _shuffle(list: Array, rng: RandomNumberGenerator) -> void:
	for i: int in range(list.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var swap: Variant = list[i]
		list[i] = list[j]
		list[j] = swap


static func _name(color: Tile.AppleColor) -> String:
	return Tile.AppleColor.find_key(color)


## Cells as the player counts them: column, row, from 1.
static func _cell_text(cell: Vector2i) -> String:
	return "(%d, %d)" % [cell.x + 1, cell.y + 1]
