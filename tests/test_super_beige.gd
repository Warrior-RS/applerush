extends "res://tests/super_test_base.gd"
## Run: godot --headless --path . --script res://tests/test_super_beige.gd


func setup() -> void:
	color = Tile.AppleColor.BEIGE


func test_ability() -> void:
	expect("removes every stone", ["E* E E #", "C # G R", "R G # C"],
			[". . . .", "C . G R", "R G . C"], 30 + 150)
	var target: BoardModel = make_board(["E* E E #", "C # G R"])
	var with: BoardResolver = make_resolver()
	play(target, with)
	check(with.effect_apples == 0 and with.debuffs_removed == 2 and with.effect_cells.size() == 2,
			"a stone is not an apple")
	expect("without stones only the group goes", ["E* E E C", "C G R L"], [". . . C", "C G R L"], 30)
	expect("ice stays", ["E* E E U~", "C # G R"], [". . . U~", "C . G R"], 80)
	expect("a stone hit by two SUPER is counted once", ["E* E E E*", "C G # R", "R # C G"],
			["E* . . .", "C G . R", "R . C G"], 40 + 50 + 100)
	expect("LIME reaches BEIGE", ["L* L L C", "E* # G R", "# C R G"],
			[". . . C", ". . G R", ". C R G"], 30 + 15 + 100)

	check(MatchFinder.find_matches(make_board(["# # #", "# # #"])).is_empty(), "stones do not match")
	check(MatchFinder.find_matches(make_board(["R R # R", "C G E C"])).is_empty(), "a stone breaks a group")
	target = make_board(["# C G", "E R L", "C G E"])
	MoveSystem.shift_line(target, MoveSystem.Axis.HORIZONTAL, 0, 1)
	target.set_tile(1, 1, null)
	target.set_tile(1, 2, null)
	with.apply_gravity(target)
	check(target.get_tile(1, 2).kind == Tile.TileKind.STONE, "a stone moves and falls")
