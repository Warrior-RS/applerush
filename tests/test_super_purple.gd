extends "res://tests/super_test_base.gd"
## Run: godot --headless --path . --script res://tests/test_super_purple.gd


func setup() -> void:
	color = Tile.AppleColor.PURPLE


const ROWS: Array = ["P* P P C E", "R G L U B", "G L U B D", "L U B D R"]


func test_ability() -> void:
	var target: BoardModel = make_board(ROWS)
	var with: BoardResolver = _magic(1)
	var ids: Dictionary = {}
	for row: int in 4:
		for col: int in 5:
			ids[target.get_tile(col, row).id] = target.get_tile(col, row).color
	play(target, with)
	var converted: Array = supers(target)
	var same: bool = true
	for cell: Vector2i in converted:
		same = same and ids.get(at(target, cell).id) == at(target, cell).color
	check(converted.size() == 5 and with.converted_supers.size() == 5 and same,
			"5 apples become SUPER of their colors and keep their IDs")
	check(count("created") == 5 and count("activated") == 1 and not with.has_pending_supers(),
			"they are not used in this cycle")
	check(points(with) == 30, "conversion gives no points")

	var first: Array = _converted(5)
	check(_converted(5) == first and _converted(5) == first, "the same seed gives the same apples")
	var different: Dictionary = {}
	for seed_value: int in 30:
		different[str(_converted(seed_value))] = true
	check(different.size() > 10, "other seeds give other apples")

	target = make_board(["P* P P #", "U~ R* G C", "L C E B"])
	target.add_worm(target.get_tile(2, 2), target.get_tile(3, 2))
	with = _magic(1)
	play(target, with)
	var cells: Array = with.converted_supers.duplicate()
	cells.sort()
	check(cells == [Vector2i(0, 2), Vector2i(1, 2), Vector2i(2, 1), Vector2i(3, 1)],
			"not stones, frozen, SUPER or apples with a worm; fewer than 5 if there are no more")

	target = make_board(ROWS)
	with = _magic(1)
	with.super_system.enabled_colors = [Tile.AppleColor.LIME]
	play(target, with)
	cells = with.converted_supers.duplicate()
	cells.sort()
	check(cells == [Vector2i(0, 3), Vector2i(1, 2), Vector2i(2, 1)], "only colors enabled in the level")

	target = make_board(["P* P P* C E", "R G L U B", "G L U B D", "L U B D R"])
	with = _magic(2)
	play(target, with)
	check(with.converted_supers.size() == 10 and supers(target).size() == 10, "two PURPLE turn 10 different apples")

	# The whole chain first: what LIME removes cannot be chosen.
	var ok: bool = true
	for seed_value: int in 40:
		target = make_board(["P* P P C", "R G L* U", "G E B D"])
		with = _magic(seed_value)
		var chain: ListedEffect = ListedEffect.new()
		chain.targets = {Vector2i(2, 1): [Vector2i(0, 1), Vector2i(1, 1), Vector2i(0, 2)]}
		with.super_system.register_effect(Tile.AppleColor.LIME, chain)
		var magic: ListedEffect = MagicAndHit.new()
		magic.targets = {Vector2i(0, 0): [Vector2i(2, 1)]}
		with.super_system.register_effect(Tile.AppleColor.PURPLE, magic)
		play(target, with)
		cells = with.converted_supers.duplicate()
		cells.sort()
		ok = ok and cells == [Vector2i(1, 2), Vector2i(2, 2), Vector2i(3, 0), Vector2i(3, 1), Vector2i(3, 2)]
		ok = ok and with.activated_supers == [Vector2i(0, 0), Vector2i(2, 1)]
	check(ok, "apples removed later in the chain are never chosen (40 seeds)")

	target = make_board(["P P P* P", "R G L U", "G L U B"])
	with = _magic(3)
	play(target, with)
	check(with.created_supers == [Vector2i(2, 0)] and with.converted_supers.size() == 5
			and not Vector2i(2, 0) in with.converted_supers, "a new PURPLE and 5 conversions")


class MagicAndHit extends ListedEffect:
	func resolve(system: SuperSystem, target: BoardModel, super_cell: Vector2i) -> void:
		system.request_conversions(5)
		super(system, target, super_cell)


func _magic(seed_value: int) -> BoardResolver:
	var with: BoardResolver = make_resolver()
	with.super_system.enabled_colors = all_colors()
	with.super_system.set_seed(seed_value)
	return with


func _converted(seed_value: int) -> Array:
	var with: BoardResolver = _magic(seed_value)
	play(make_board(ROWS), with)
	return with.converted_supers
