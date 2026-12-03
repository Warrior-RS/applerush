class_name RandomSeed
extends RefCounted
## Seeds the random number generators of the game. Without the environment variable
## APPLERUSH_SEED every generator gets a random seed. With it, every generator gets a seed
## made from its value and the order in which the generators were created, so that a whole
## run (a test suite, a simulation) repeats exactly:
##     APPLERUSH_SEED=1 godot --headless --path . --script res://tests/test_simulation.gd

const VARIABLE: String = "APPLERUSH_SEED"

static var _created: int = 0


static func seed_rng(rng: RandomNumberGenerator) -> void:
	var base: String = OS.get_environment(VARIABLE)
	if base.is_empty():
		rng.randomize()
		return
	_created += 1
	rng.seed = hash("%s/%d" % [base, _created])


## A seed for a new session: from APPLERUSH_SEED when it is set, random otherwise.
static func pick() -> int:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	seed_rng(rng)
	return rng.randi_range(1, 999999)
