extends "res://tests/super_test_base.gd"
## Run: godot --headless --path . --script res://tests/test_super_gold.gd


func setup() -> void:
	color = Tile.AppleColor.GOLD


const PLAIN: Array = ["D* D D C E", "R G L U B", "G L U B P", "L U B P R"]


func test_ability() -> void:
	check(SuperSystem.DEFAULT_EFFECTS.size() == 9 and Tile.AppleColor.size() == 9,
			"every color of the specification has an ability")

	var ok: bool = true
	var different: Dictionary = {}
	for seed_value: int in 60:
		var with: BoardResolver = _gold(seed_value)
		var target: BoardModel = make_board(PLAIN)
		play(target, with)
		different[str(with.effect_cells)] = true
		ok = ok and with.effect_cells.size() == 5 and points(with) == 30 + 75
		for cell: Vector2i in with.effect_cells:
			ok = ok and cell.y * 10 + cell.x > 2 and at(target, cell) == null
	check(ok and different.size() > 30, "without debuffs 5 different plain apples outside the group")
	check(_hits(PLAIN, 4) == _hits(PLAIN, 4) and _hits(PLAIN, 4) != _hits(PLAIN, 5),
			"the same seed gives the same bolts")

	_expect_bolts("4 stones and 1 apple", ["D* D D #", "R # L U", "# L U #"], 4, 1, 30 + 200 + 15)
	_expect_bolts("2 debuffs and 3 apples", ["D* D D #", "R G L U~", "G L C B"], 2, 3, 30 + 50 + 65 + 45)
	_expect_bolts("4 of 6 debuffs", ["D* D D #", "# # # #", "# L C B"], 4, 1, 30 + 200 + 15)
	_expect_bolts("ice", ["D* D D U~", "R U~ L C", "U~ L C U~"], 4, 1, 30 + 4 * 65 + 15)

	var target: BoardModel = make_board(["D* D D C", "R* G* L* U*", "B E"  + " P* E*"])
	var with: BoardResolver = _gold(1)
	for other: Tile.AppleColor in all_colors():
		if other != Tile.AppleColor.GOLD:
			with.super_system.register_effect(other, SuperEffect.new())
	play(target, with)
	var cells: Array = with.effect_cells.duplicate()
	cells.sort()
	check(cells == [Vector2i(0, 2), Vector2i(1, 2), Vector2i(3, 0)] and count("activated") == 1,
			"SUPER apples are not targets; fewer bolts if there are no more apples")

	var worms_ok: bool = true
	for seed_value: int in 40:
		target = make_board(["D* D D C E", "R G L U B", "G L U B P"])
		target.add_worm(target.get_tile(0, 1), target.get_tile(0, 2))
		with = _gold(seed_value)
		play(target, with)
		worms_ok = worms_ok and with.debuffs_removed == 1 and with.effect_cells.size() == 5
		worms_ok = worms_ok and target.get_worms().is_empty() and points(with) == 30 + 75 + 50
		worms_ok = worms_ok and with.effect_cells[0] in [Vector2i(0, 1), Vector2i(0, 2)]
	check(worms_ok, "one bolt is enough for a worm, the others go on (40 seeds)")

	# 0.2.7: a SUPER cannot have a worm, so a bolt never aims at one.
	var refused: bool = true
	for seed_value: int in 20:
		target = make_board(["D* D D C", "R U* L E", "G L C B"])
		refused = refused and target.add_worm(target.get_tile(1, 1), target.get_tile(1, 2)) == null
		with = _gold(seed_value)
		play(target, with)
		refused = refused and count("activated") == 1 and with.debuffs_removed == 0
	check(refused, "a SUPER gets no worm and is not a target")

	ok = true
	for seed_value: int in 40:
		target = make_board(["D* D D* C E", "R G L U B", "G L U B P", "L U B P R"])
		with = _gold(seed_value)
		play(target, with)
		ok = ok and with.effect_cells.size() == 10 and points(with) == 30 + 150
	check(ok, "two GOLD hit 10 different apples (40 seeds)")

	ok = true
	for seed_value: int in 40:
		target = make_board(["L* L L C E", "R* G U B P", "D* U B P G", "# B # G U"])
		with = _gold(seed_value)
		play(target, with)
		ok = ok and with.activated_supers.slice(0, 3) == [Vector2i(0, 0), Vector2i(0, 1), Vector2i(0, 2)]
		ok = ok and at(target, Vector2i(2, 3)) == null and at(target, Vector2i(0, 3)) == null
		var unique: Dictionary = {}
		for cell: Vector2i in with.effect_cells:
			unique[cell] = true
		ok = ok and unique.size() == with.effect_cells.size()
		ok = ok and with.debuffs_removed == 2
	check(ok, "GOLD in a chain aims only at what is left (40 seeds)")
	_test_all_together()


## Random boards with every SUPER and debuff: nothing is removed or counted twice.
func _test_all_together() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 3
	var wrong: int = 0
	var longest: int = 0
	var played: int = 0
	for i: int in 300:
		var target: BoardModel = BoardModel.new(9, 7)
		for row: int in 7:
			for col: int in 9:
				var made: Tile = Tile.new(all_colors()[rng.randi_range(0, 8)])
				var roll: float = rng.randf()
				if roll < 0.2:
					made.kind = Tile.TileKind.SUPER
				elif roll < 0.27:
					made.kind = Tile.TileKind.STONE
				elif made.color == Tile.AppleColor.BLUE and roll < 0.6:
					made.frozen = true
				target.set_tile(col, row, made)
		for pair: int in 3:
			var cell: Vector2i = Vector2i(rng.randi_range(0, 7), rng.randi_range(0, 6))
			var a: Tile = at(target, cell)
			var b: Tile = at(target, cell + Vector2i.RIGHT)
			if (a.kind != Tile.TileKind.STONE and b.kind != Tile.TileKind.STONE
					and a.worm_id == Tile.NO_WORM and b.worm_id == Tile.NO_WORM):
				target.add_worm(a, b)
		var with: BoardResolver = _gold(i)
		if not with.begin(target, all_colors()):
			continue
		played += 1
		var stones: int = _count_kind(target, Tile.TileKind.STONE)
		var ice: int = _count_frozen(target)
		var worms: int = target.get_worms().size()
		var before: int = 63
		with.remove_matches()
		longest = maxi(longest, with.activated_supers.size())
		var groups: int = with.get_cells_to_remove(with.matches).size()
		var gone: int = before - _count_tiles(target) + with.created_supers.size()
		if gone != groups + with.effect_cells.size():
			wrong += 1
		var debuffs: int = (stones - _count_kind(target, Tile.TileKind.STONE) + ice - _count_frozen(target)
				+ worms - target.get_worms().size())
		if debuffs != with.debuffs_removed:
			wrong += 1
		var activated: Dictionary = {}
		var destroyed: Dictionary = {}
		for event: Array in events:
			if event[0] == "activated":
				if activated.has(event[1]):
					wrong += 1
				activated[event[1]] = true
			elif event[0] == "destroyed":
				if destroyed.has(event[1]) or not activated.has(event[1]):
					wrong += 1
				destroyed[event[1]] = true
		if activated.size() != destroyed.size():
			wrong += 1
		var bonus: int = 0
		for group: MatchGroup in with.matches:
			bonus += 150 if group.size() >= 5 else (50 if group.size() == 4 else 0)
		if points(with) != groups * 10 + bonus + with.effect_apples * 15 + debuffs * 50:
			wrong += 1
		var again: BoardResolver = with
		again.apply_gravity(target)
		again.fill_empty_cells(target, all_colors())
		if _count_tiles(target) != 63:
			wrong += 1
	check(wrong == 0 and longest > 8, "%d random boards with everything (up to %d SUPER in a chain)"
			% [played, longest])


func _count_tiles(target: BoardModel) -> int:
	var result: int = 0
	for row: int in target.get_height():
		for col: int in target.get_width():
			if target.get_tile(col, row) != null:
				result += 1
	return result


func _count_kind(target: BoardModel, kind: Tile.TileKind) -> int:
	var result: int = 0
	for row: int in target.get_height():
		for col: int in target.get_width():
			var found: Tile = target.get_tile(col, row)
			if found != null and found.kind == kind:
				result += 1
	return result


func _count_frozen(target: BoardModel) -> int:
	return target.to_debug_string().count("~")


func _expect_bolts(label: String, rows: Array, debuffs: int, apples: int, expected_points: int) -> void:
	var ok: bool = true
	for seed_value: int in 40:
		var target: BoardModel = make_board(rows)
		var with: BoardResolver = _gold(seed_value)
		play(target, with)
		ok = ok and with.effect_cells.size() == debuffs + apples and with.debuffs_removed == debuffs
		ok = ok and points(with) == expected_points
	check(ok, "%s (40 seeds)" % label)


func _gold(seed_value: int) -> BoardResolver:
	var with: BoardResolver = make_resolver()
	with.super_system.set_seed(seed_value)
	return with


func _hits(rows: Array, seed_value: int) -> Array:
	var with: BoardResolver = _gold(seed_value)
	play(make_board(rows), with)
	return with.effect_cells
