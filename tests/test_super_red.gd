extends "res://tests/super_test_base.gd"
## Run: godot --headless --path . --script res://tests/test_super_red.gd


func setup() -> void:
	color = Tile.AppleColor.RED


func test_ability() -> void:
	expect("clears 3x3", ["C E G C L", "E R R* R G", "C G E C L", "G C L E C"],
			["C . . . L", "E . . . G", "C . . . L", "G C L E C"], 30 + 6 * 15)
	expect("in a corner", ["R* R R", "C G E", "L C G"], [". . .", ". . E", "L C G"], 60)
	expect("stones and ice go", ["R* R R", "# U~ E", "L C G"], [". . .", ". . E", "L C G"],
			30 + 15 + 50 + 50)
	expect("a SUPER in the square works", ["R* R R E", "C B* L G", "E G C L"],
			[". . . E", ". . . .", "E G C L"], 30 + 4 * 15)
	expect("RED reaches RED", ["R* R R E C", "C G E R* G", "E L G C L", "G C L E C"],
			[". . . E C", ". . E R* G", "E L G C L", "G C L E C"])
	expect("a chain of RED", ["R* R R E C", "C L G E U", "L R* C G E", "E C U* L G"],
			[". . . E C", ". . G E U", "L R* C G E", "E C U* L G"])
	expect("a chain of RED through a neighbor", ["C R R R* G", "E L G C R*", "L E C G U", "C G L E C"],
			["C . . . .", "E L . . .", "L E C . .", "C G L E C"])

	var target: BoardModel = make_board(["R* R R", "C G E", "L C G"])
	target.add_worm(target.get_tile(1, 1), target.get_tile(1, 2))
	var with: BoardResolver = make_resolver()
	play(target, with)
	check(target.get_worms().is_empty() and points(with) == 60 + 50, "a worm in the square goes")
