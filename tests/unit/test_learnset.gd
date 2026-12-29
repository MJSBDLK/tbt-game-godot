## Learnset: a character's class schedule dealt onto levels (the kit at 1,
## moves at 2, 4, 7..., passives at 3, 5, 8...), live only once every entry
## is built. Equipment fits the pools and the slots (one passive through tier
## 1), and enemies roll a random 4. The level-up panel's LEARNED lines and the
## sheet's locked passive slots read it too.
extends GutTest


const ERNESTO_PATH: String = "res://data/characters/ernesto.json"
## No class tree, so his placeholder pool is all he'll ever have.
const NO_TREE_PATH: String = "res://data/characters/wooly_beast.json"


func _ernesto() -> CharacterData:
	var character := CharacterDataLoader.load_character(ERNESTO_PATH)
	assert_false(character.schedule.is_empty(), "Ernesto's Technician kit is all built, so it's live")
	return character


func _names(moves: Array[Move]) -> Array[String]:
	var out: Array[String] = []
	for move: Move in moves:
		out.append(move.move_name)
	return out


func _strings(values: Array) -> Array[String]:
	var out: Array[String] = []
	for value: Variant in values:
		out.append(str(value))
	return out


# =============================================================================
# THE RHYTHM
# =============================================================================

func test_the_kit_is_level_one_and_each_list_follows_the_rhythm() -> void:
	var schedule := {"kit": {"moves": ["K1", "K2"], "passives": ["KP"]},
			"moves": ["M2", "M4", "M7"], "passives": ["P3", "P5"]}
	assert_eq(Learnset.learned(schedule, 1).moves, _strings(["K1", "K2"]))
	assert_eq(Learnset.learned(schedule, 4).moves, _strings(["K1", "K2", "M2", "M4"]))
	assert_eq(Learnset.learned(schedule, 5).passives, _strings(["KP", "P3", "P5"]))
	var between: Dictionary = Learnset.learned_between(schedule, 3, 7)
	assert_eq(between.moves, _strings(["M4", "M7"]))
	assert_eq(between.passives, _strings(["P5"]))


func test_entries_past_the_rhythm_are_extras_not_lessons() -> void:
	var schedule := {"kit": {"moves": [], "passives": []},
			"moves": ["A", "B", "C", "D", "E", "F", "G", "H", "Extra"], "passives": []}
	assert_false(Learnset.learned(schedule, 60).moves.has("Extra"))


func test_a_passive_slot_opens_at_ten_twenty_and_thirty() -> void:
	assert_eq(Learnset.passive_slots(1), 1)
	assert_eq(Learnset.passive_slots(9), 1)
	assert_eq(Learnset.passive_slots(10), 2)
	assert_eq(Learnset.passive_slots(20), 3)
	assert_eq(Learnset.passive_slots(30), 4)
	assert_eq(Learnset.passive_slots(60), 4, "nothing opens a fifth")


# =============================================================================
# GOING LIVE
# =============================================================================

func test_a_schedule_with_anything_unbuilt_isnt_live() -> void:
	var built := {"kit": {"moves": ["Shove"], "passives": ["Follow Through"]}, "moves": [], "passives": []}
	assert_true(Learnset.is_built(built))
	var unbuilt_move := built.duplicate(true)
	unbuilt_move.moves = ["No Such Move"]
	assert_false(Learnset.is_built(unbuilt_move))
	var unbuilt_passive := built.duplicate(true)
	unbuilt_passive.passives = ["No Such Passive"]
	assert_false(Learnset.is_built(unbuilt_passive))


func test_a_built_kit_replaces_the_placeholder_pool() -> void:
	var ernesto := _ernesto()
	assert_eq(ernesto.base_pool_moves, _strings(["Shove", "Zap", Learnset.FALLBACK_MOVE]))
	assert_eq(_names(ernesto.equipped_moves), _strings(["Shove", "Zap", Learnset.FALLBACK_MOVE]),
			"Bonk fills a slot no real move can")
	assert_eq(ernesto.equipped_passives, ["Follow Through"])


func test_a_character_with_no_tree_keeps_its_placeholder_pool() -> void:
	var beast := CharacterDataLoader.load_character(NO_TREE_PATH)
	assert_true(beast.schedule.is_empty())
	var json: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(NO_TREE_PATH))
	assert_eq(beast.base_pool_moves, _strings(json.get("basePoolMoves", [])))
	assert_lte(beast.equipped_passives.size(), 1, "the one-slot rule holds on placeholders too")


# =============================================================================
# LEVELS
# =============================================================================

func test_a_new_move_takes_bonks_slot() -> void:
	var ernesto := _ernesto()
	ernesto.simulate_levels_up_to(4)
	var equipped := _names(ernesto.equipped_moves)
	assert_true(equipped.has("Torch") and equipped.has("Klunk"), "levels 2 and 4 taught them")
	assert_false(equipped.has(Learnset.FALLBACK_MOVE))


func test_a_full_set_leaves_new_moves_for_the_player() -> void:
	var ernesto := _ernesto()
	ernesto.simulate_levels_up_to(7)
	assert_true(ernesto.base_pool_moves.has("Haul"))
	assert_false(_names(ernesto.equipped_moves).has("Haul"), "four real moves already: the player swaps")


func test_a_slot_that_opens_is_filled_from_what_he_knows() -> void:
	var ernesto := _ernesto()
	ernesto.simulate_levels_up_to(9)
	assert_eq(ernesto.equipped_passives.size(), 1)
	ernesto.simulate_levels_up_to(10)
	assert_eq(ernesto.equipped_passives.size(), 2)
	ernesto.simulate_levels_up_to(20)
	assert_eq(ernesto.equipped_passives.size(), 3)


# =============================================================================
# SAVES
# =============================================================================

func test_a_restored_save_learns_to_its_level_and_drops_what_it_doesnt_know() -> void:
	var ernesto := _ernesto()
	ernesto.simulate_levels_up_to(5)
	var save: Dictionary = ernesto.to_save_dict()
	save.equipped_moves.append({"name": "Megaton Punch", "current_uses": 1})
	save.equipped_passives = ["Reliable", "Follow Through", "Bellows"]
	var restored := _ernesto()
	restored.apply_save_dict(save)
	assert_eq(restored.level, 5)
	assert_true(restored.base_pool_moves.has("Klunk"), "level 4's move is known again")
	assert_false(_names(restored.equipped_moves).has("Megaton Punch"), "an old placeholder pick goes")
	assert_eq(restored.equipped_passives, ["Follow Through"], "Reliable isn't learned until 19; one slot")


# =============================================================================
# ENEMIES
# =============================================================================

func test_enemies_roll_four_of_what_they_know() -> void:
	var ernesto := _ernesto()
	ernesto.simulate_levels_up_to(11)
	Learnset.roll_enemy_loadout(ernesto)
	assert_eq(ernesto.equipped_moves.size(), Learnset.MOVE_SLOTS)
	for move_name: String in _names(ernesto.equipped_moves):
		assert_true(ernesto.base_pool_moves.has(move_name), move_name)
	assert_false(_names(ernesto.equipped_moves).has(Learnset.FALLBACK_MOVE), "he knows more than four")
	assert_eq(ernesto.equipped_passives.size(), 2, "a passive for each slot level 11 has open")


func test_the_same_seed_rolls_the_same_loadout() -> void:
	var ernesto := _ernesto()
	ernesto.simulate_levels_up_to(20)
	var state: Dictionary = GameRng.capture_state()
	Learnset.roll_enemy_loadout(ernesto)
	var first := _names(ernesto.equipped_moves)
	GameRng.restore_state(state)
	Learnset.roll_enemy_loadout(ernesto)
	assert_eq(_names(ernesto.equipped_moves), first)


func test_a_draw_always_keeps_something_that_hits() -> void:
	var medic := CharacterData.new()
	medic.level = 20
	medic.schedule = {"kit": {"moves": ["Steady", "Brace"], "passives": []},
			"moves": ["Cover", "Haul", "Lift", "Shove"], "passives": []}
	Learnset.learn_to_level(medic)
	for attempt: int in 24:
		Learnset.roll_enemy_loadout(medic)
		var hits := false
		for move: Move in medic.equipped_moves:
			hits = hits or move.damage_type != Enums.DamageType.SUPPORT
		assert_true(hits, "draw %d: %s" % [attempt, _names(medic.equipped_moves)])


# =============================================================================
# WHAT'S SPARE, AND EQUIPPING IT
# =============================================================================

func _packer() -> CharacterData:
	var character := CharacterData.new()
	character.base_pool_moves.assign(["Laser", "Bonk", "Fortify", "Not A Move"])
	character.base_pool_passives.assign(["Glib", "Extendo", "Anti-Gravity"])
	character.equipped_moves.append(MoveData.get_move("Bonk"))
	character.equipped_passives.append("Glib")
	return character


func test_what_is_spare_is_the_pool_less_what_is_equipped_by_name() -> void:
	assert_eq(Learnset.unequipped_moves(_packer()), _strings(["Fortify", "Laser"]))
	assert_eq(Learnset.unequipped_passives(_packer()), _strings(["Anti-Gravity", "Extendo"]))


func test_equipping_frees_what_was_in_the_slot() -> void:
	var character := _packer()
	Learnset.equip_move(character, 0, "Laser")
	assert_eq(_names(character.equipped_moves), _strings(["Laser"]))
	assert_has(Learnset.unequipped_moves(character), "Bonk")
	Learnset.equip_passive(character, 0, "Extendo")
	assert_eq(character.equipped_passives, ["Extendo"])
	assert_has(Learnset.unequipped_passives(character), "Glib")


func test_equipping_past_the_end_leaves_the_slots_between_empty() -> void:
	var character := _packer()
	Learnset.equip_move(character, 2, "Laser")
	assert_eq(character.equipped_moves[2].move_name, "Laser")
	assert_true(UnitSheet.is_empty_move(character.equipped_moves[1]))


# =============================================================================
# WHERE THE PLAYER SEES IT
# =============================================================================

func test_the_level_up_panel_lists_what_was_learned() -> void:
	var ernesto := _ernesto()
	var before: Dictionary = LevelUpStatPanel.stat_snapshot(ernesto)
	ernesto.simulate_levels_up_to(3)
	assert_eq(LevelUpStatPanel.learned_names(before, ernesto), _strings(["Torch", "Close Ranks"]))


func test_a_locked_passive_slot_says_when_it_opens() -> void:
	assert_eq(UnitSheet.locked_passive_text(1), "Opens at 10")
	assert_eq(UnitSheet.locked_passive_text(3), "Opens at 30")
	assert_eq(UnitSheet.PASSIVE_SLOT_COUNT, 1 + Learnset.PASSIVE_SLOT_LEVELS.size(),
			"the sheet has a row for every slot the levels open")
