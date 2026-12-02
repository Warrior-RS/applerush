class_name MoveFinder
extends RefCounted
## Finds the moves the player could make: every shift MoveRules allows, of every system of
## joined lines, tried on a copy of the board. A move counts if MatchFinder finds a group
## on the copy, the same check as the preview and the commit.
##
## Used for NO MOVES, the hint, starting boards and level checks. The search stops after
## max_shifts tried shifts or max_msec milliseconds; then the result is not complete and
## must not be taken for "no moves".

const DEFAULT_MAX_SHIFTS: int = 20000
const DEFAULT_MAX_MSEC: int = 250


class Result extends RefCounted:
	var moves: Array[MoveSystem.Move] = []
	## False if a limit stopped the search before every shift was tried.
	var complete: bool = true
	var shifts_tried: int = 0

	## True only if every shift was tried and none makes a group.
	func is_dead() -> bool:
		return complete and moves.is_empty()


## The moves, rows first, lines in increasing order, then offsets in increasing order. Lines
## joined by worms are one move, under the smallest of them. No more than limit moves if it
## is positive. A limit of 0 for max_shifts or max_msec means no such limit.
static func search(board: BoardModel, limit: int = 0, max_shifts: int = DEFAULT_MAX_SHIFTS,
		max_msec: int = DEFAULT_MAX_MSEC) -> Result:
	var result: Result = Result.new()
	var started: int = Time.get_ticks_msec()
	for axis: MoveSystem.Axis in [MoveSystem.Axis.HORIZONTAL, MoveSystem.Axis.VERTICAL]:
		var done: Dictionary[int, bool] = {}
		for line: int in MoveRules.line_count(board, axis):
			if done.has(line):
				continue
			var options: MoveRules.Options = MoveRules.evaluate(board, axis, line)
			for moved: int in options.lines:
				done[moved] = true
			for offset: int in offsets_to_try(board, options):
				if (max_shifts > 0 and result.shifts_tried >= max_shifts) or (max_msec > 0
						and Time.get_ticks_msec() - started >= max_msec):
					result.complete = false
					return result
				result.shifts_tried += 1
				if makes_group(board, options, offset):
					result.moves.append(MoveSystem.Move.new(axis, line, offset))
					if result.moves.size() == limit:
						return result
	return result


## True if no shift at all makes a group: the condition of NO MOVES. A search stopped by a
## limit is not dead.
static func is_dead(board: BoardModel, max_shifts: int = DEFAULT_MAX_SHIFTS,
		max_msec: int = DEFAULT_MAX_MSEC) -> bool:
	return search(board, 1, max_shifts, max_msec).is_dead()


## One move to show the player: the first one found, so always the same for a board. Null
## if there is none.
static func find_hint(board: BoardModel) -> MoveSystem.Move:
	var moves: Array[MoveSystem.Move] = search(board, 1).moves
	return null if moves.is_empty() else moves[0]


## Every different allowed result once: 1..length-1 for lines that go around (k one way is
## length-k the other way), every allowed offset but 0 for lines held by worms, nothing for
## lines that may not move.
static func offsets_to_try(board: BoardModel, options: MoveRules.Options) -> Array[int]:
	var offsets: Array[int] = []
	if not options.can_move():
		return offsets
	if options.is_cyclic():
		offsets.assign(range(1, MoveRules.line_length(board, options.axis)))
	else:
		offsets.assign(range(options.back, options.forward + 1))
		offsets.erase(0)
	return offsets


static func makes_group(board: BoardModel, options: MoveRules.Options, offset: int) -> bool:
	return not MoveSystem.find_matches_after_shift(board, options.axis, options.line, offset).is_empty()
