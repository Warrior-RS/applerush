class_name GameStateMachine
extends RefCounted
## The only place that knows what the game is doing now. Everything else that depends on
## it (input, HUD) asks or listens and keeps no copy.

## Sent after the state has changed. Restart into the same state sends nothing.
signal changed(state: State)

enum State {
	## Before the level is loaded, and for good if it could not be.
	LOADING,
	LEVEL_CONFIG_ERROR,
	## The board is stable and waits for the player.
	READY,
	DRAGGING,
	## The released line moves to the nearest cell.
	SNAPPING,
	VALIDATING,
	## An invalid move goes back.
	ROLLBACK,
	## Groups are found; after a possible SUPER chain they are removed.
	MATCH_REMOVAL,
	## SUPER apples hit by others wait for their turn. Nothing has been removed yet.
	SUPER_RESOLUTION,
	GRAVITY,
	SPAWN,
	## The board is full: either there is a next step or it is stable.
	CASCADE_CHECK,
	LEVEL_COMPLETE,
	NO_MOVES,
	## The protection against endless cascades stopped them: the board still has groups.
	## Nothing is decided and no move is taken; only Restart leads out.
	CASCADE_LIMIT,
	## The list of levels; no board in play. Entered and left only by restart().
	LEVEL_SELECT,
}

## Every allowed change, except restart(), which leads to READY from anywhere the level
## is loaded.
const TRANSITIONS: Dictionary = {
	State.LOADING: [State.READY, State.LEVEL_CONFIG_ERROR],
	State.LEVEL_CONFIG_ERROR: [],
	# A quick gesture may have no DRAGGING in between.
	State.READY: [State.DRAGGING, State.SNAPPING],
	State.DRAGGING: [State.READY, State.SNAPPING],
	State.SNAPPING: [State.VALIDATING],
	# READY: the line is back where it was, so there is no move.
	State.VALIDATING: [State.READY, State.ROLLBACK, State.MATCH_REMOVAL],
	State.ROLLBACK: [State.READY],
	State.MATCH_REMOVAL: [State.SUPER_RESOLUTION, State.GRAVITY],
	State.SUPER_RESOLUTION: [State.MATCH_REMOVAL],
	State.GRAVITY: [State.SPAWN],
	State.SPAWN: [State.CASCADE_CHECK],
	State.CASCADE_CHECK: [
		State.MATCH_REMOVAL, State.READY, State.LEVEL_COMPLETE, State.NO_MOVES,
		State.CASCADE_LIMIT,
	],
	State.LEVEL_COMPLETE: [],
	State.NO_MOVES: [],
	State.CASCADE_LIMIT: [],
	State.LEVEL_SELECT: [],
}
const INPUT_STATES: Array[State] = [State.READY, State.DRAGGING]
const RESOLVING_STATES: Array[State] = [
	State.MATCH_REMOVAL, State.SUPER_RESOLUTION, State.GRAVITY, State.SPAWN, State.CASCADE_CHECK,
]
const HISTORY_LIMIT: int = 200

var current: State:
	get:
		return _current
## Grows with every restart. Whoever was in the middle of something compares it to learn
## that the game has started over.
var run_id: int:
	get:
		return _run_id
## Debug and test builds only. Entries are [from, to, "go" | "restart" | "rejected", msec].
var history: Array = []
var history_enabled: bool = OS.is_debug_build()

var _current: State = State.LOADING
var _run_id: int = 0


func can_go(to: State) -> bool:
	return to in TRANSITIONS[_current]


## Returns false, changing nothing, if the transition is not allowed.
func go(to: State) -> bool:
	if not can_go(to):
		_remember(to, "rejected")
		push_error("GameStateMachine: %s -> %s is not allowed\n%s"
				% [name_of(_current), name_of(to), get_history_text(10)])
		return false
	_remember(to, "go")
	_current = to
	changed.emit(to)
	return true


## Back to READY, or to LEVEL_SELECT. Whatever was running is told by run_id, then
## clean_up puts everything in order, and only after that the new state is announced.
## Returns false if there is no level.
func restart(clean_up: Callable, to: State = State.READY) -> bool:
	if _current == State.LEVEL_CONFIG_ERROR:
		return false
	assert(to == State.READY or to == State.LEVEL_SELECT, "restart() leads only to READY or LEVEL_SELECT")
	var was: State = _current
	_run_id += 1
	_remember(to, "restart")
	_current = to
	clean_up.call()
	if was != to:
		changed.emit(to)
	return true


func accepts_input() -> bool:
	return _current in INPUT_STATES


func is_resolving() -> bool:
	return _current in RESOLVING_STATES


static func name_of(state: State) -> String:
	return State.find_key(state)


## The last entries, one per line.
func get_history_text(last: int = HISTORY_LIMIT) -> String:
	var lines: PackedStringArray = []
	for entry: Array in history.slice(maxi(history.size() - last, 0)):
		lines.append("%d ms: %s -> %s (%s)"
				% [entry[3], name_of(entry[0]), name_of(entry[1]), entry[2]])
	return "\n".join(lines)


func _remember(to: State, what: String) -> void:
	if not history_enabled:
		return
	history.append([_current, to, what, Time.get_ticks_msec()])
	if history.size() > HISTORY_LIMIT:
		history.pop_front()
