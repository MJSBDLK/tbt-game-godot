## The demo cast's moves that are data on existing machinery (steal, displace,
## selfEffect, area, defensePierce, multi-hit, crit secondary). Each parses into
## the rider its spec in data/design/moves-and-passives.md names; the riders
## themselves are tested where they were built (Shake Down, Shove, Arm Twist...).
extends GutTest


func _move(move_name: String) -> Move:
	var move: Move = MoveData.get_move(move_name)
	assert_not_null(move, "%s is in the bank" % move_name)
	return move


func test_slash_steps_the_user_back() -> void:
	var slash := _move("Slash")
	assert_eq(slash.displace_subject, "self")
	assert_eq(slash.displace_vector, "away_from_target")
	assert_eq(slash.displace_distance, 1)


func test_eight_use_moves() -> void:
	for move_name: String in ["Hamstring", "Pull Back", "Subversion"]:
		assert_eq(_move(move_name).max_uses, 8, move_name)


func test_ally_moves_target_a_friend_and_move_it() -> void:
	var pull_back := _move("Pull Back")
	assert_eq(pull_back.target_type, Enums.TargetType.ALLY_NOT_SELF)
	assert_eq(pull_back.displace_vector, "toward_attacker")
	assert_eq(pull_back.displace_distance, 2)
	var tailwind := _move("Tailwind")
	assert_eq(tailwind.target_type, Enums.TargetType.ALLY_NOT_SELF)
	assert_eq(tailwind.displace_vector, "away_from_attacker")
	assert_eq(tailwind.displace_distance, 2)


func test_pushes_are_a_constitution_contest() -> void:
	for move_name: String in ["Brandish", "Fend"]:
		var move := _move(move_name)
		assert_eq(move.displace_distance, 1, move_name)
		assert_eq(move.displace_contest_stat, "constitution", move_name)


func test_steals_take_the_buff() -> void:
	for move_name: String in ["Snatch", "Extort"]:
		assert_eq(Array(_move(move_name).steal_slots), ["BUFF"], move_name)


func test_dropkick_leaves_the_user_vulnerable() -> void:
	assert_false(_move("Dropkick").self_rider.is_empty(), "Dropkick has a self rider")


func test_subversion_spreads_to_the_foes_beside_the_target() -> void:
	var subversion := _move("Subversion")
	assert_eq(subversion.aoe_affects, "enemies")
	assert_gt(subversion.area.size(), 1, "an area picture, not one tile")
	assert_eq(subversion.status_effect_stacks, 2)


func test_single_numbers() -> void:
	assert_eq(_move("Double Tap").hits, 2)
	assert_eq(_move("Epée").defense_pierce_pct, 0.5)
	assert_almost_eq(_move("Stab").crit_chance, 0.2, 0.001)
	assert_eq(_move("Shield Bash").status_effect_stacks, 1)


func test_every_demo_move_is_in_the_bank() -> void:
	for move_name: String in ["Slash", "Hamstring", "Pull Back", "Double Tap", "Gouge", "Cut",
			"Sand", "Snatch", "Swoop", "Tailwind", "Shank", "Shiv", "Poker", "Stab", "Brandish",
			"Dropkick", "Extort", "Subversion", "Epée", "Disarm", "Shield Bash", "Sling", "Fend", "Chop"]:
		assert_true(MoveData.has_move(move_name), move_name)
