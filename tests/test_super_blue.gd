extends "res://tests/super_test_base.gd"
## Run: godot --headless --path . --script res://tests/test_super_blue.gd


func setup() -> void:
	color = Tile.AppleColor.BLUE


func test_ability() -> void:
	expect("removes every BLUE, frozen and SUPER too", ["U* U U C", "E C G U", "U~ G E U*"],
			[". . . C", "E C G .", ". G E ."], 30 + 3 * 15 + 50)
	check(count("activated") == 2 and count("destroyed") == 2, "a BLUE SUPER hit by BLUE works once")
	expect("old BLUE in a group of 4: a new one stays", ["U U U* U", "E C G E", "U~ G E U*"],
			[". . U* .", "E C G E", ". G E ."], 40 + 50 + 2 * 15 + 50)
	check(count("activated") == 2 and count("created") == 1, "and a chain goes through the other BLUE")
	expect("two old BLUE and a third far away", ["U* U U* U", "E C G E", "R G E U*"],
			["U* . . .", "E C G E", "R G E ."], 40 + 50 + 15)
	check(count("activated") == 3, "three BLUE, each once")
	expect("LIME reaches BLUE", ["L* L L C", "U* E G U", "E G C U~"],
			[". . . C", ". E G .", ". G C ."], 30 + 4 * 15 + 50)
	expect("BLUE reaches BLUE only", ["U* U U C", "E R* G L", "R G E U*"],
			[". . . C", "E R* G L", "R G E ."], 30 + 15)
	expect("stones stay", ["U* U U #", "E C G R"], [". . . #", "E C G R"], 30)

	expect("3 frozen match", ["U~ U~ U~ C", "E C G R"], [". . . C", "E C G R"], 30 + 150)
	expect("frozen and normal match", ["U~ U C", "E U~ G"], [". . C", "E . G"], 30 + 100)
	var target: BoardModel = make_board(["U~ U~ U~ U~", "E C G R"])
	var with: BoardResolver = make_resolver()
	play(target, with)
	var made: Tile = target.get_tile(0, 0)
	check(made.kind == Tile.TileKind.SUPER and not made.frozen and points(with) == 40 + 50 + 200,
			"4 frozen make a BLUE SUPER without ice")

	target = make_board(["U* U U C", "E C G R"])
	var stone: Tile = Tile.new(Tile.AppleColor.BLUE, Tile.TileKind.STONE)
	target.set_tile(3, 1, stone)
	play(target, make_resolver())
	check(target.get_tile(3, 1) == stone, "a stone is not BLUE whatever its color field says")

	target = make_board(["U* U U C", "E C G U", "L G E R"])
	# 0.2.7: BLUE cannot have a worm.
	check(target.add_worm(target.get_tile(3, 1), target.get_tile(3, 2)) == null, "a BLUE apple gets no worm")
	with = make_resolver()
	play(target, with)
	check(target.get_worms().is_empty() and target.get_tile(3, 2) != null and points(with) == 30 + 15,
			"and goes as an ordinary one")
