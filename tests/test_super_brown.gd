extends "res://tests/super_test_base.gd"
## Run: godot --headless --path . --script res://tests/test_super_brown.gd


func setup() -> void:
	color = Tile.AppleColor.BROWN


func test_ability() -> void:
	expect("clears its row", ["C B E", "L B* R", "G B U"], ["C . E", ". . .", "G . U"], 60)
	expect("stones stay", ["C B E", "# B* R", "G B U"], ["C . E", "# . .", "G . U"], 45)
	expect("ice goes", ["C B E", "U~ B* R", "G B L"], ["C . E", ". . .", "G . L"], 30 + 30 + 50)
	expect("a group along the row is not counted twice", ["B B* B C R", "E G L U C"],
			[". . . . .", "E G L U C"], 60)
	expect("a SUPER in the row works", ["C B E R", "L* B* R G", "G B U C", "R E C G"],
			[". . E R", ". . . .", ". . U C", ". E C G"], 30 + 6 * 15)

	var target: BoardModel = make_board(["C B E", "L B* R", "G B U"])
	target.add_worm(target.get_tile(0, 1), target.get_tile(0, 2))
	var with: BoardResolver = make_resolver()
	play(target, with)
	check(target.get_worms().is_empty() and target.get_tile(0, 2).worm_id == Tile.NO_WORM
			and points(with) == 30 + 30 + 50, "a worm in the row goes, its other apple stays")

	target = make_board(["C E G U", "B* B L B*", "G L C E"])
	target.set_tile(2, 1, Tile.new(Tile.AppleColor.BROWN))
	with = make_resolver()
	play(target, with)
	check(count("activated") == 2 and points(with) == 40 + 50 and with.effect_cells.is_empty(),
			"two SUPER in one row: each works once, no apple is counted twice")
