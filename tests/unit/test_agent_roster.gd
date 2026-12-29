## The agent CLI between missions (AgentRoster): that orders in words reach the
## right action, and what it tells back. What's allowed is test_between_missions.
extends "res://tests/helpers/small_squad.gd"


var _roster: AgentRoster = null
var _max: CharacterData = null


func before_each() -> void:
	super()
	_roster = AgentRoster.new()
	_field(_squad(), ["maam", "max"], 3)
	_max = _member("max")
	_max.base_pool_moves.assign(["Bonk", "Compressed Air"])
	_max.equipped_moves.assign([MoveData.get_move("Bonk")])
	_max.base_pool_passives.assign(["Glib", "Anti-Gravity"])
	_max.equipped_passives.assign(["Glib"])
	SquadManager.bonus_xp_pool = 150


func _act(order: String) -> String:
	return _roster.act(order.split(" ", false))


func test_every_open_action_can_be_ordered_by_its_name() -> void:
	_max.available_stat_ups = 9
	_max.set_allocated_points("strength", 1)
	for action: GameAction in Actions.for_member(_max):
		if not action.blocked.is_empty():
			continue
		var order := action.label + (" 1" if action.most > 0 else "")
		var plan := _roster.plan(_max, order.split(" "))
		assert_eq(_roster.problem, "", order)
		assert_eq(plan.label if plan != null else "", action.label)


func test_an_order_is_done_and_told_back() -> void:
	assert_string_contains(_act("elf deploy"), "elf_pirate is deployed. 3 of 3 places filled.")
	assert_string_contains(_act("max equip compressed air 2"), "Move 2: Compressed Air")
	assert_string_contains(_act("max EQUIP anti-gravity 1"), "Passive 1: Anti-Gravity")
	_max.available_stat_ups = 1
	assert_string_contains(_act("max statup str"), "StatUps: 0 to spend; spent on STR +1")
	assert_string_contains(_act("max take back str"), "StatUps: 1 to spend")
	assert_eq(_roster.problem, "")


func test_a_level_gained_is_told() -> void:
	assert_false(_act("max give bonus xp 40").contains("reached level"))
	assert_string_contains(_act("max give bonus xp 60"), "Max Stellar reached level 6.")


func test_a_refused_order_changes_nothing_and_says_what_would_work() -> void:
	for order: String in ["", "nobody deploy", "max", "max dance", "max deploy", "max statup str",
			"max take back str", "max equip compressed air", "max equip compressed air 5",
			"max equip bonk 2", "max equip anti-gravity 2", "max bench 1", "max give bonus xp",
			"max give bonus xp 0", "max give bonus xp 151", "max give bonus xp -3"]:
		assert_eq(_act(order), "", order)
		assert_ne(_roster.problem, "", order)
	assert_eq(SquadManager.bonus_xp_pool, 150)
	assert_eq(_max.equipped_moves.size(), 1)
	assert_true(CampaignManager.is_deployed("max"))
	_act("max dance")
	assert_string_contains(_roster.problem, "Bench, Equip Compressed Air <slot 1-4>")


func test_the_roster_lists_the_squad_and_what_a_member_can_do() -> void:
	var squad := _roster.text([])
	assert_string_contains(squad, "2 of 3 places filled. Bonus XP to give: 150.")
	assert_string_contains(squad, "elf_pirate  L3  benched")
	var sheet := _roster.text(["max"])
	assert_string_contains(sheet, "Equip Compressed Air <slot 1-4>: Compressed Air (")
	assert_string_contains(sheet, "Give bonus XP <amount 1-100>")
	assert_false(sheet.contains("StatUp STR"), "none to spend")
