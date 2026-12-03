extends "res://tests/super_test_base.gd"
## Run: godot --headless --path . --script res://tests/test_super_green.gd


func setup() -> void:
	color = Tile.AppleColor.GREEN


func test_ability() -> void:
	var target: BoardModel = make_board(["G* G G C", "E R C L", "R C L E"])
	target.add_worm(target.get_tile(0, 1), target.get_tile(0, 2))
	target.add_worm(target.get_tile(3, 1), target.get_tile(3, 2))
	var with: BoardResolver = make_resolver()
	var text: String = play(target, with)
	check(text == ". . . C\nE R C L\nR C L E" and target.get_worms().is_empty()
			and points(with) == 30 + 100, "removes every worm, the apples stay")
	var free: bool = true
	for row: int in range(1, 3):
		for col: int in 4:
			free = free and target.get_tile(col, row).worm_id == Tile.NO_WORM
	check(free, "the apples are free")
	expect("without worms only the group goes", ["G* G G C", "E R C L"], [". . . C", "E R C L"], 30)
	expect("stones and ice stay", ["G* G G #", "E R U~ L"], [". . . #", "E R U~ L"], 30)

	target = make_board(["G* G G G*", "E R C L", "R C L E"])
	target.add_worm(target.get_tile(0, 1), target.get_tile(0, 2))
	with = make_resolver()
	play(target, with)
	check(points(with) == 40 + 50 + 50 and count("activated") == 2, "two GREEN count a worm once")

	target = make_board(["L* L L C", "G* E R B", "R C E L"])
	target.add_worm(target.get_tile(0, 2), target.get_tile(1, 2))
	target.add_worm(target.get_tile(3, 1), target.get_tile(3, 2))
	with = make_resolver()
	play(target, with)
	check(points(with) == 30 + 30 + 100 and target.get_worms().is_empty()
			and target.get_tile(1, 2) != null, "LIME reaches GREEN; a worm losing its apple is counted once")

	target = make_board(["R R R C", "E C L G"])
	target.add_worm(target.get_tile(0, 0), target.get_tile(0, 1))
	with = make_resolver()
	play(target, with)
	check(target.get_worms().is_empty() and target.get_tile(0, 1).worm_id == Tile.NO_WORM
			and points(with) == 80, "a match removes the worm of its apple")
	target = make_board(["R R R C", "E C L G"])
	target.add_worm(target.get_tile(0, 0), target.get_tile(1, 0))
	with = make_resolver()
	play(target, with)
	check(points(with) == 80, "a worm of two removed apples is counted once")

	target = make_board(["R C", "E G"])
	var worm: WormConnection = target.add_worm(target.get_tile(0, 0), target.get_tile(0, 1))
	MoveSystem.shift_line(target, MoveSystem.Axis.HORIZONTAL, 0, 1)
	check(target.get_tile(1, 0).worm_id == worm.id and worm.source == target.get_tile(1, 0),
			"a worm belongs to apples, not to cells")
	target.clear()
	check(target.get_worms().is_empty() and not target.remove_worm(worm.id), "clear removes worms")
