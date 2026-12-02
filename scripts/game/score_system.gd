class_name ScoreSystem
extends RefCounted
## Counts the score of one level. The points of a resolve step come from its ScoreStep,
## in one order: the sum of the step, then the cascade multiplier, then rounding up.

var score: int = 0
var target_score: int

var _config: ScoreConfig


func _init(config: ScoreConfig, level_target_score: int) -> void:
	_config = config
	target_score = level_target_score


func reset() -> void:
	score = 0


func is_target_reached() -> bool:
	return score >= target_score


## Adds the step and returns its points.
func add(step: ScoreStep) -> int:
	var points: int = points_for(step)
	score += points
	return points


## The points of the step, without adding them.
func points_for(step: ScoreStep) -> int:
	var sum: int = step.count_apples(ScoreStep.Source.GROUP) * _config.apple
	for group: MatchGroup in step.groups:
		sum += _group_bonus(group.size())
	sum += step.count_apples(ScoreStep.Source.EFFECT) * _config.apple_removed_by_super
	sum += step.count_debuffs() * _config.debuff_removed
	return apply_cascade(sum, step.cascade_step)


## The same from counts instead of a record: super_cleared apples removed only by effects;
## shared_cells is how many times an apple is repeated in the groups, so that it is
## counted once. Adds the points and returns them.
func add_step(groups: Array[MatchGroup], super_cleared: int, cascade_step: int,
		debuffs_removed: int = 0, shared_cells: int = 0) -> int:
	var sum: int = super_cleared * _config.apple_removed_by_super
	sum += debuffs_removed * _config.debuff_removed
	sum -= shared_cells * _config.apple
	for group: MatchGroup in groups:
		sum += group.size() * _config.apple + _group_bonus(group.size())
	var points: int = apply_cascade(sum, cascade_step)
	score += points
	return points


## sum * (1 + cascade_factor * cascade_step); a fraction of a point goes up. The product is
## snapped to a millionth first, so that 10 * 1.3 = 13.000000000000002 stays 13.
func apply_cascade(sum: int, cascade_step: int) -> int:
	var exact: float = sum * (1.0 + _config.cascade_factor * cascade_step)
	return ceili(snappedf(exact, 0.000001))


func _group_bonus(group_size: int) -> int:
	if group_size >= 5:
		return _config.group_of_5_or_more_bonus
	if group_size == 4:
		return _config.group_of_4_bonus
	return 0
