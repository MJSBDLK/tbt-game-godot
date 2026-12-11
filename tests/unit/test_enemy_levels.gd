## Enemy levels (CampaignManager.enemy_level_for): a band two levels either
## side of the squad's median, whatever the squad's own spread.
extends GutTest

const CAMPAIGN_MANAGER: GDScript = preload("res://scripts/managers/campaign_manager.gd")
const DRAWS: int = 2000


## How often each level came out of DRAWS draws: level -> count.
func _drawn(squad_levels: Array[int], difficulty: Enums.EnemyDifficulty) -> Dictionary:
	var counts: Dictionary = {}
	for draw: int in DRAWS:
		var level: int = CAMPAIGN_MANAGER.enemy_level_for(squad_levels, difficulty)
		counts[level] = int(counts.get(level, 0)) + 1
	return counts


func _levels(counts: Dictionary) -> Array:
	var levels: Array = counts.keys()
	levels.sort()
	return levels


func test_the_middle_of_a_squad_is_its_median() -> void:
	var starters: Array[int] = [11, 5, 1]
	var four: Array[int] = [14, 7, 6, 1]
	var alone: Array[int] = [3]
	assert_eq(CAMPAIGN_MANAGER.median_level(starters), 5.0, "the middle member of three")
	assert_eq(CAMPAIGN_MANAGER.median_level(four), 6.5, "halfway between the middle two")
	assert_eq(CAMPAIGN_MANAGER.median_level(alone), 3.0)
	assert_eq(starters, [11, 5, 1] as Array[int], "the squad's own order is left alone")


func test_enemies_come_within_two_levels_of_the_middle() -> void:
	var starters: Array[int] = [11, 5, 1]
	assert_eq(_levels(_drawn(starters, Enums.EnemyDifficulty.DEFAULT)), [3, 4, 5, 6, 7])


## A middle of 6.5 has no whole level at 4.5 or 8.5: the band is 5 to 8.
func test_a_half_level_middle_keeps_to_the_whole_levels_inside() -> void:
	var squad: Array[int] = [14, 7, 6, 1]
	assert_eq(_levels(_drawn(squad, Enums.EnemyDifficulty.DEFAULT)), [5, 6, 7, 8])


## A veteran at 14 beside a rookie at 1: neither level reaches the enemies.
func test_a_veteran_and_a_rookie_do_not_stretch_the_band() -> void:
	var squad: Array[int] = [14, 7, 6, 1]
	var stretched: Array[int] = [40, 7, 6, 1]
	assert_eq(_levels(_drawn(stretched, Enums.EnemyDifficulty.DEFAULT)),
			_levels(_drawn(squad, Enums.EnemyDifficulty.DEFAULT)))


func test_most_enemies_sit_within_a_level_of_the_middle() -> void:
	var squad: Array[int] = [7, 7, 7]
	var counts: Dictionary = _drawn(squad, Enums.EnemyDifficulty.DEFAULT)
	var near: int = int(counts.get(6, 0)) + int(counts.get(7, 0)) + int(counts.get(8, 0))
	assert_gt(near, DRAWS * 3 / 4, "6, 7 and 8 take most of the draws around a middle of 7")
	assert_gt(int(counts.get(7, 0)), int(counts.get(5, 0)) + int(counts.get(9, 0)),
			"the middle outweighs both edges together")


func test_spawn_tags_slice_the_band_bottom_to_top() -> void:
	var squad: Array[int] = [10, 10, 10]
	var expected: Dictionary = {
		Enums.EnemyDifficulty.VERY_LOW: [8, 9],
		Enums.EnemyDifficulty.LOW: [9, 10],
		Enums.EnemyDifficulty.NORMAL: [10],
		Enums.EnemyDifficulty.HIGH: [10, 11],
		Enums.EnemyDifficulty.VERY_HIGH: [11, 12],
	}
	for difficulty: Enums.EnemyDifficulty in expected:
		assert_eq(_levels(_drawn(squad, difficulty)), expected[difficulty],
				"bucket %s" % Enums.EnemyDifficulty.keys()[difficulty])


func test_boss_tags_sit_above_the_band() -> void:
	var squad: Array[int] = [10, 10, 10]
	assert_eq(_levels(_drawn(squad, Enums.EnemyDifficulty.MINIBOSS)), [12, 13])
	assert_eq(_levels(_drawn(squad, Enums.EnemyDifficulty.BOSS)), [13, 14])


func test_no_enemy_is_below_level_one() -> void:
	var squad: Array[int] = [1, 1, 1]
	assert_eq(_levels(_drawn(squad, Enums.EnemyDifficulty.DEFAULT)), [1, 2, 3])
	assert_eq(_levels(_drawn(squad, Enums.EnemyDifficulty.VERY_LOW)), [1])


## The live draw reads the whole roster, benched members included.
func test_the_campaign_draws_around_the_rosters_median() -> void:
	var levels: Array[int] = []
	for character: CharacterData in SquadManager.get_active_roster():
		levels.append(character.level)
	assert_false(levels.is_empty(), "the suite boots with the default roster")
	var middle: float = CAMPAIGN_MANAGER.median_level(levels)
	for draw: int in 200:
		var level: int = CampaignManager.pick_enemy_level()
		assert_between(float(level), maxf(1.0, middle - CAMPAIGN_MANAGER.ENEMY_LEVEL_REACH),
				middle + CAMPAIGN_MANAGER.ENEMY_LEVEL_REACH)
