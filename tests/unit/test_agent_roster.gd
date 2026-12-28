## The agent CLI between missions (AgentRoster): what it lets through and what
## it refuses. The rules it leans on have their own tests.
extends GutTest


var _roster: AgentRoster = null
var _character: CharacterData = null
var _pool_before: int = 0


func before_each() -> void:
	_pool_before = SquadManager.bonus_xp_pool
	_roster = AgentRoster.new()
	_character = CharacterDataLoader.load_character("res://data/characters/spaceman.json")
	_character.level = 1
	_character.base_pool_moves = ["Bonk", "Klunk"] as Array[String]
	_character.equipped_moves = [MoveData.get_move("Bonk")] as Array[Move]
	_character.base_pool_passives = ["Ghost", "Stride"] as Array[String]
	_character.equipped_passives = ["Ghost"]


func after_each() -> void:
	SquadManager.bonus_xp_pool = _pool_before


func _refused(order: Callable, words: String) -> bool:
	_roster.problem = ""
	order.call(_character, words.split(" "))
	return not _roster.problem.is_empty()


func test_equip_fills_the_slot_it_names() -> void:
	assert_false(_refused(_roster._equip, "2 klunk"), _roster.problem)
	assert_eq(_character.equipped_moves[1].move_name, "Klunk")
	assert_false(_refused(_roster._equip, "1 Stride"), _roster.problem)
	assert_eq(_character.equipped_passives, ["Stride"])


func test_equip_refuses_what_the_screen_would_not_offer() -> void:
	# No such slot, no slot, not learned, on already, a passive slot not open yet.
	for words: String in ["5 Klunk", "0 Klunk", "Klunk", "2 Slash", "2 Bonk", "2 Stride"]:
		assert_true(_refused(_roster._equip, words), words)
	assert_eq(_character.equipped_moves.size(), 1)
	assert_eq(_character.equipped_passives, ["Ghost"])


func test_a_stat_up_is_spent_once_and_can_come_back() -> void:
	_character.available_stat_ups = 1
	assert_false(_refused(_roster._spend_stat_up, "str"), _roster.problem)
	assert_eq(_character.get_allocated_points("strength"), 1)
	assert_true(_refused(_roster._spend_stat_up, "def"), "none left")
	assert_false(_refused(_roster._spend_stat_up, "-strength"), _roster.problem)
	assert_eq(_character.unspent_stat_ups(), 1)
	assert_true(_refused(_roster._spend_stat_up, "-str"), "none to take back")
	assert_true(_refused(_roster._spend_stat_up, "luck"), "no such stat")


func test_a_stat_takes_no_more_than_its_cap() -> void:
	_character.available_stat_ups = StatAllocation.PER_STAT_CAP + 1
	_character.set_allocated_points("strength", StatAllocation.PER_STAT_CAP)
	assert_true(_refused(_roster._spend_stat_up, "str"))
	assert_eq(_character.get_allocated_points("strength"), StatAllocation.PER_STAT_CAP)


func test_bonus_xp_has_to_be_there_to_give() -> void:
	SquadManager.bonus_xp_pool = 10
	for amount: String in ["11", "0", "-3", "lots"]:
		assert_true(_refused(_roster._pour_bonus_xp, amount), amount)
	assert_eq(SquadManager.bonus_xp_pool, 10)
