## Actions between missions: what can be done with each member of the squad and
## with the campaign, why something isn't open, and what doing it does. Orders in
## words are test_agent_roster.
extends "res://tests/helpers/small_squad.gd"


var _max: CharacterData = null


func before_each() -> void:
	super()
	_field(_squad(), ["maam", "max"], 3)
	_max = _member("max")
	_max.base_pool_moves.assign(["Bonk", "Laser", "Fortify"])
	_max.equipped_moves.assign([MoveData.get_move("Bonk")])
	_max.base_pool_passives.assign(["Glib", "Extendo"])
	_max.equipped_passives.assign(["Glib"])


func _open_labels(member: CharacterData) -> Array[String]:
	var labels: Array[String] = []
	for action: GameAction in Actions.for_member(member):
		if action.blocked.is_empty():
			labels.append(action.label)
	return labels


# =============================================================================
# A MEMBER
# =============================================================================

func test_only_what_would_change_something_is_open() -> void:
	SquadManager.bonus_xp_pool = 0
	assert_eq(_open_labels(_max), ["Bench", "Equip Fortify", "Equip Laser", "Equip Extendo"] as Array[String])
	assert_eq(_open_labels(_member("elf")), ["Deploy"] as Array[String])
	_max.available_stat_ups = 1
	SquadManager.bonus_xp_pool = 5
	var labels := _open_labels(_max)
	assert_has(labels, "StatUp STR")
	assert_has(labels, "Give bonus XP")
	assert_does_not_have(labels, "Take back STR")


func test_a_full_squad_takes_nobody_until_someone_is_benched() -> void:
	Actions.perform(Actions.seating_of(_member("elf")))
	assert_eq(CampaignManager.get_deployment(), ["maam", "max", "elf"] as Array[String])
	assert_eq(Actions.seating_of(_member("ernesto")).blocked, "the squad is full")
	Actions.perform(Actions.seating_of(_max))
	assert_false(CampaignManager.is_deployed("max"))
	assert_eq(Actions.seating_of(_member("ernesto")).blocked, "")


func test_everyone_can_be_benched() -> void:
	for id: String in ["maam", "max"]:
		Actions.perform(Actions.seating_of(_member(id)))
	assert_eq(CampaignManager.get_deployed_roster().size(), 0)


func test_a_map_without_a_count_has_no_limit() -> void:
	_field(_squad(), ["maam", "ernesto", "max"], 0)
	assert_eq(Actions.seating_of(_member("elf")).blocked, "")


func test_statups_stop_at_the_pool_and_at_the_cap() -> void:
	_max.available_stat_ups = 1
	Actions.perform(Actions.stat_up(_max, "strength"))
	assert_eq(_max.get_allocated_points("strength"), 1)
	assert_eq(Actions.stat_up(_max, "agility").blocked, "no StatUp to spend")
	_max.available_stat_ups = StatAllocation.PER_STAT_CAP + 1
	_max.set_allocated_points("strength", StatAllocation.PER_STAT_CAP)
	assert_string_contains(Actions.stat_up(_max, "strength").blocked, "per-stat cap")
	assert_eq(Actions.stat_up(_max, "agility").blocked, "")


func test_a_statup_can_be_taken_back_until_none_are_left() -> void:
	_max.available_stat_ups = 1
	Actions.perform(Actions.stat_up(_max, "strength"))
	Actions.perform(Actions.take_back_stat_up(_max, "strength"))
	assert_eq(_max.unspent_stat_ups(), 1)
	assert_eq(Actions.take_back_stat_up(_max, "strength").blocked, "nothing allocated here")


func test_equipping_swaps_with_what_was_in_the_slot() -> void:
	Actions.perform(Actions.equip(_max, "Laser", 1))
	assert_eq(_max.equipped_moves[0].move_name, "Laser")
	assert_has(_open_labels(_max), "Equip Bonk")
	Actions.perform(Actions.equip(_max, "Extendo", 1))
	assert_eq(_max.equipped_passives, ["Extendo"])


func test_equipping_needs_a_slot_that_is_open_and_something_spare() -> void:
	assert_string_contains(Actions.why_not(Actions.equip(_max, "Laser")), "slot 1 to 4")
	assert_string_contains(Actions.why_not(Actions.equip(_max, "Laser", 5)), "slot 1 to 4")
	assert_string_contains(Actions.why_not(Actions.equip(_max, "Extendo", 2)), "slot 1 to 1")
	_max.level = Learnset.PASSIVE_SLOT_LEVELS[0]
	assert_eq(Actions.why_not(Actions.equip(_max, "Extendo", 2)), "")
	for equipment: String in ["Bonk", "Glib", "Torch", "Not A Move"]:
		assert_ne(Actions.equip(_max, equipment, 1).blocked, "", equipment)


func test_bonus_xp_fills_one_level_at_most() -> void:
	SquadManager.bonus_xp_pool = 500
	_max.experience = 40
	assert_eq(Actions.give_bonus_xp(_max).most, 60)
	assert_ne(Actions.why_not(Actions.give_bonus_xp(_max, 61)), "")
	assert_ne(Actions.why_not(Actions.give_bonus_xp(_max, -5)), "")
	Actions.perform(Actions.give_bonus_xp(_max, 60))
	assert_eq(_max.level, 6)
	assert_eq(_max.experience, 0)
	assert_eq(SquadManager.bonus_xp_pool, 440)
	SquadManager.bonus_xp_pool = 7
	assert_eq(Actions.give_bonus_xp(_max).most, 7)
	SquadManager.bonus_xp_pool = 0
	assert_ne(Actions.give_bonus_xp(_max, 1).blocked, "")


func test_only_a_change_is_announced() -> void:
	watch_signals(Actions)
	Actions.perform(Actions.stat_up(_max, "strength"))
	assert_push_error("refused 'StatUp STR'")
	assert_signal_not_emitted(Actions, "squad_changed")
	assert_eq(_max.allocated_total(), 0)
	Actions.perform(Actions.seating_of(_max))
	assert_signal_emit_count(Actions, "squad_changed", 1)


## The sheet draws each stat's + and - from the list.
func test_the_sheet_offers_the_statups_that_are_open() -> void:
	_max.available_stat_ups = StatAllocation.PER_STAT_CAP + 1
	_max.set_allocated_points("strength", StatAllocation.PER_STAT_CAP)
	var sheet := UnitSheet.new()
	add_child_autofree(sheet)
	sheet.set_character(_max)
	var tips: Array[String] = []
	for button: Node in sheet.find_children("*", "Button", true, false):
		if not (button as Button).disabled:
			tips.append((button as Button).tooltip_text)
	var open := _open_labels(_max)
	for row: Array in UnitSheet.STAT_ROWS:
		for pair: Array in [["StatUp ", "spend a StatUp: "], ["Take back ", "refund a StatUp: "]]:
			assert_eq(tips.any(func(tip: String) -> bool: return tip.begins_with(pair[1] + row[1])),
					open.has(pair[0] + row[1]), pair[0] + row[1])


# =============================================================================
# THE CAMPAIGN
# =============================================================================

func test_begin_mission_needs_a_campaign_and_somebody() -> void:
	assert_eq(Actions.begin_mission().blocked, "")
	CampaignManager.set_deployment([])
	assert_eq(Actions.begin_mission().blocked, "deploy at least one unit")
	CampaignManager.restore_save_state({})
	assert_eq(Actions.begin_mission().blocked, "there's no campaign")


func test_a_recruit_comes_before_anything_else() -> void:
	assert_ne(Actions.recruit(StartScreen.RECRUIT_POOL[0]).blocked, "", "nobody is asking")
	CampaignManager._recruit_offer.assign(StartScreen.RECRUIT_POOL.slice(0, 2))
	assert_eq(Actions.general().size(), 1)
	assert_eq(Actions.choices_for(Actions.recruit()).size(), 2)
	assert_ne(Actions.why_not(Actions.recruit()), "", "which one?")
	assert_ne(Actions.why_not(Actions.recruit("res://somebody_else.json")), "")
	assert_eq(Actions.why_not(Actions.recruit(StartScreen.RECRUIT_POOL[1])), "")
