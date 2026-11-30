class_name ScoreConfig
extends Resource
## All score numbers. The game uses the values saved in res://levels/score_config.tres.
## The target score belongs to the level, see LevelConfig.

## Every apple removed as a part of a group.
@export var apple: int = 10
@export var group_of_4_bonus: int = 50
## Instead of the bonus for 4, not together with it.
@export var group_of_5_or_more_bonus: int = 150
## Every apple removed only by a SUPER effect.
@export var apple_removed_by_super: int = 15
## step_score * (1 + cascade_factor * cascade_step)
@export var cascade_factor: float = 0.5
