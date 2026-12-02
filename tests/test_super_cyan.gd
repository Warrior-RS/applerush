extends "res://tests/super_test_base.gd"
## Run: godot --headless --path . --script res://tests/test_super_cyan.gd


func setup() -> void:
	color = Tile.AppleColor.CYAN


func test_ability() -> void:
	expect("stands for any color", ["R C* R", "E G L"], [". . .", "E G L"], 30)
	check(count("activated") == 1 and count("destroyed") == 1, "it is used and removed")
	expect("also in a corner", ["R C*", "E R"], [". .", "E ."], 30)
	expect("two of them with one real apple", ["C* E C*", "R G L"], [". . .", "R G L"], 30)
	expect("three CYAN SUPER are a CYAN group", ["C* C* C* #", "# # # #"], [". . . #", "# # # #"], 30)
	expect("and a group with every color they touch", ["C* C* C* #", "R # G #"], [". . . #", ". # . #"],
			50 + 2 * 50)
	expect("activation does nothing else", ["C* C C E", "R G L U", "G L R E"],
			[". . . E", "R G L U", "G L R E"], 30)
	expect("a normal CYAN is no wildcard", ["R C R", "E G L"], ["R C R", "E G L"])
	expect("a stone is not a color", ["# C* #", "R G L"], ["# C* #", "R G L"])
	expect("frozen BLUE matches with it", ["U~ C* U", "R G L"], [". . .", "R G L"], 30 + 50)

	var target: BoardModel = make_board(["R R C* G G", "E L U P D"])
	var with: BoardResolver = make_resolver()
	var text: String = play(target, with)
	check(with.matches.size() == 2 and text == ". . . . .\nE L U P D" and points(with) == 50
			and count("activated") == 1, "in two groups at once: used, removed and counted once")
	check(with.shared_cells == 1, "the shared cell is known")

	target = make_board(["R R R C* G G G", "E L U P D E L"])
	with = make_resolver()
	with.super_system.enabled_colors = all_colors()
	play(target, with)
	check(with.created_supers == [Vector2i(0, 0), Vector2i(4, 0)]
			and at(target, Vector2i(0, 0)).color == Tile.AppleColor.RED
			and at(target, Vector2i(4, 0)).color == Tile.AppleColor.GREEN
			and points(with) == 70 + 50 + 50, "two groups of 4 make two SUPER in different cells")

	for case: Array in [
		["not at the wildcard, top-left", ["C* R R R", "E L U P"], NONE, Vector2i(1, 0)],
		["not at the dragged wildcard", ["C* R R R", "E L U P"], Vector2i(0, 0), Vector2i(1, 0)],
		["at the dragged real apple", ["C* R R R", "E L U P"], Vector2i(2, 0), Vector2i(2, 0)],
		["the only old SUPER of the color decides", ["C* R R* R", "E L U P"], Vector2i(1, 0), Vector2i(2, 0)],
		["two old SUPER of the color do not", ["C* R* R* R", "E L U P"], Vector2i(3, 0), Vector2i(3, 0)],
	]:
		target = make_board(case[1])
		with = make_resolver()
		with.super_system.enabled_colors = [Tile.AppleColor.RED]
		with.super_system.unregister_effect(Tile.AppleColor.CYAN)
		with.super_system.register_effect(Tile.AppleColor.RED, SuperEffect.new())
		play(target, with, case[2])
		check(with.created_supers == [case[3]], "RED SUPER: %s" % case[0])

	target = make_board(["R E R", "G C* L", "U P D"])
	check(MatchFinder.find_matches(target).is_empty() and MoveSystem.has_possible_move(target),
			"a possible move may need it")
	check(MoveSystem.find_matches_after_shift(target, MoveSystem.Axis.VERTICAL, 1, -1).size() == 1,
			"the preview knows it")

	# A new one is used by the next cascade if it touches two apples of a color.
	target = make_board(["C C C C", "R R E G", "L U P D"])
	with = make_resolver(["B", "L", "U"])
	with.begin(target, all_colors())
	with.remove_matches()
	check(count("activated") == 0 and with.created_supers == [Vector2i(0, 0)], "made and not used at once")
	with.refill()
	check(with.advance() and with.matches[0].color == Tile.AppleColor.RED, "a cascade with it")
	with.remove_matches()
	check(with.activated_supers == [Vector2i(0, 0)], "then it is used")
	_test_against_brute_force()


## Every color on its own: an apple is in a group if 3+ apples of its color and wildcards
## are connected to it.
func _test_against_brute_force() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 6
	var wrong: int = 0
	var shared: int = 0
	for i: int in 300:
		var target: BoardModel = BoardModel.new(7, 6)
		for row: int in 6:
			for col: int in 7:
				var roll: float = rng.randf()
				var made: Tile = Tile.new(all_colors()[rng.randi_range(0, 4)])
				if roll < 0.12:
					made = Tile.new(Tile.AppleColor.CYAN, Tile.TileKind.SUPER)
				elif roll < 0.18:
					made.kind = Tile.TileKind.STONE
				target.set_tile(col, row, made)
		var found: Array = []
		for group: MatchGroup in MatchFinder.find_matches(target):
			var names: Array = []
			for cell: Vector2i in group.cells:
				names.append(cell)
			names.sort()
			found.append([group.color, names])
		var expected: Array = []
		for any: Tile.AppleColor in all_colors():
			var left: Array = []
			for row: int in 6:
				for col: int in 7:
					var here: Tile = target.get_tile(col, row)
					if here.kind != Tile.TileKind.STONE and (here.color == any
							or (here.color == Tile.AppleColor.CYAN and here.kind == Tile.TileKind.SUPER)):
						left.append(Vector2i(col, row))
			while not left.is_empty():
				var area: Array = [left.pop_back()]
				var grown: bool = true
				while grown:
					grown = false
					for cell: Vector2i in left.duplicate():
						for inside: Vector2i in area:
							if absi(cell.x - inside.x) + absi(cell.y - inside.y) == 1:
								area.append(cell)
								left.erase(cell)
								grown = true
								break
				var real: bool = false
				for cell: Vector2i in area:
					real = real or at(target, cell).color == any
				if area.size() >= 3 and real:
					area.sort()
					expected.append([any, area])
		found.sort_custom(func(a: Array, b: Array) -> bool: return str(a) < str(b))
		expected.sort_custom(func(a: Array, b: Array) -> bool: return str(a) < str(b))
		if str(found) != str(expected):
			wrong += 1
		var seen: Dictionary = {}
		for group: Array in found:
			for cell: Vector2i in group[1]:
				if seen.has(cell):
					shared += 1
				seen[cell] = true
	check(wrong == 0 and shared > 0, "300 random boards with wildcards (%d shared cells)" % shared)
