class_name ScoreSystem
extends RefCounted
## Counts the score of one level.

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


## Adds one resolve step and returns its points. super_cleared is the number of apples
## removed by SUPER effects that are not in any of the groups.
func add_step(groups: Array[MatchGroup], super_cleared: int, cascade_step: int) -> int:
	var step_score: int = super_cleared * _config.apple_removed_by_super
	for group: MatchGroup in groups:
		step_score += group.size() * _config.apple + _group_bonus(group.size())
	# A fraction of a point is rounded to the nearest whole, a half goes up.
	var points: int = roundi(step_score * (1.0 + _config.cascade_factor * cascade_step))
	score += points
	return points


func _group_bonus(group_size: int) -> int:
	if group_size >= 5:
		return _config.group_of_5_or_more_bonus
	if group_size == 4:
		return _config.group_of_4_bonus
	return 0
