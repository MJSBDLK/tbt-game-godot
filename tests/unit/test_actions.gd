## Actions: what's on the list, why something isn't open, and what doing it does
## to the board. Orders in words are test_agent_commands; that nothing goes
## around the list is test_action_drift.
extends "res://tests/helpers/small_battle.gd"


const TEST_SAVE_ROOT: String = "user://test_saves_actions"

var _pristine_campaign: Dictionary = {}
var _real_save_root: String = ""


func before_each() -> void:
	super()
	_pristine_campaign = CampaignManager.capture_save_state()
	_real_save_root = SaveManager.save_root
	SaveManager.save_root = TEST_SAVE_ROOT
	CampaignManager.restore_save_state({"mission_paths": ["res://test_mission.json"], "current_mission_index": 0})


func after_each() -> void:
	super()
	_clear_saves()
	SaveManager.save_root = _real_save_root
	CampaignManager.restore_save_state(_pristine_campaign)


func _clear_saves() -> void:
	var ring := TEST_SAVE_ROOT.path_join(SaveManager.KIND_MANUAL)
	for file: String in DirAccess.get_files_at(ring) if DirAccess.dir_exists_absolute(ring) else PackedStringArray():
		DirAccess.remove_absolute(ring.path_join(file))
	DirAccess.remove_absolute(ring)
	DirAccess.remove_absolute(TEST_SAVE_ROOT)


func _labels(unit: Unit) -> Array[String]:
	var labels: Array[String] = []
	for action: GameAction in Actions.for_unit(unit):
		labels.append(action.label)
	return labels


# =============================================================================
# THE LIST
# =============================================================================

func test_a_unit_can_use_each_move_arm_each_and_wait() -> void:
	_give(_hero, ["Bonk", "Sidearm"])
	assert_eq(_labels(_hero), ["Bonk", "Sidearm", "Arm Bonk", "Arm Sidearm", "Wait"] as Array[String])
	_hero.set_acted()
	assert_eq(_labels(_hero), [] as Array[String], "once it has acted, nothing")


func test_a_blocked_move_says_why() -> void:
	_give(_hero, ["Bonk", "Sidearm"])
	assert_eq(_find_action(_hero, "Bonk").blocked, GameAction.REACHES_NOBODY)
	assert_eq(_find_action(_hero, "Bonk", _tile(3, 1)).blocked, "", "beside the foe it's open")
	assert_eq(_hero.current_tile, _tile(0, 1), "only asked, not walked")
	_hero.character_data.equipped_moves[0].current_uses = 0
	assert_eq(_find_action(_hero, "Bonk", _tile(3, 1)).blocked, GameAction.SPENT)
	assert_eq(_find_action(_hero, "Arm Bonk").blocked, GameAction.SPENT)
	_hero.injury_locked_move_indices = [0] as Array[int]
	assert_eq(_find_action(_hero, "Bonk").blocked, GameAction.LOCKED, "a lock shows even with nobody near")


func test_a_second_exhale_isnt_offered_while_a_crit_is_banked() -> void:
	_give(_hero, ["Exhale"])
	assert_eq(_find_action(_hero, "Exhale").blocked, "")
	_hero.pending_crit = true
	assert_eq(_find_action(_hero, "Exhale").blocked, GameAction.REACHES_NOBODY)


func test_a_striding_unit_can_only_stop() -> void:
	_give(_hero, ["Bonk"])
	_hero.striding = true
	assert_eq(_labels(_hero), ["Wait"] as Array[String])


# =============================================================================
# DOING IT
# =============================================================================

func test_a_refused_action_changes_nothing() -> void:
	_give(_hero, ["Bonk", "Gust"])
	var out_of_reach := Actions.use(_hero, _hero.character_data.equipped_moves[0], _foe)
	assert_false(await Actions.perform(out_of_reach))
	assert_push_error("refused 'Bonk'")
	assert_true(_hero.can_act)
	assert_eq(_foe.current_hp, _foe.character_data.max_hp)

	_hero.move_to_tile(_tile(3, 1))
	var gust: Move = _hero.character_data.equipped_moves[1]
	assert_eq(Actions.why_not(Actions.use(_hero, gust, _foe)), "it needs a side to push to")
	for side: int in [1, -1]:
		assert_eq(Actions.why_not(Actions.use(_hero, gust, _foe, side)), "")
	_give(_foe, ["Gust"])
	assert_eq(Actions.why_not(Actions.use(_foe, _foe.assigned_move, _hero)), "", "a foe's push picks its own side")


func test_a_walk_out_of_reach_is_refused() -> void:
	var wait := Actions.wait_of(_hero)
	wait.stand = _tile(7, 2)
	assert_eq(Actions.why_not(wait), "it can't end its walk there")


func test_the_board_takes_no_presses_while_a_turn_plays() -> void:
	var wait := Actions.wait_of(_hero)
	wait.stand = _tile(3, 1)
	Actions.perform(wait)
	assert_false(InputManager.input_enabled, "walking")
	await wait_until(func() -> bool: return not _hero.can_act, 3.0)
	assert_eq(_hero.current_tile, _tile(3, 1))
	assert_true(InputManager.input_enabled, "and back")
	assert_eq(GameStateManager.current_state, Enums.InputState.DEFAULT)


func test_a_foes_turn_leaves_the_players_input_alone() -> void:
	InputManager.disable_input()
	Actions.perform(Actions.wait_of(_foe))
	assert_false(_foe.can_act)
	assert_false(InputManager.input_enabled, "still the enemy's turn")


func test_using_a_move_arms_it_unless_it_keeps_a_watch() -> void:
	_give(_hero, ["Bonk", "Vigil", "First Aid"])
	Actions.arm_by_use(_hero, _hero.character_data.equipped_moves[1])
	assert_eq(_hero.assigned_move.move_name, "Bonk", "Vigil watches with what was armed")
	Actions.arm_by_use(_hero, _hero.character_data.equipped_moves[2])
	assert_eq(_hero.assigned_move.move_name, "First Aid")
	_give(_foe, ["Bonk", "First Aid"])
	Actions.arm_by_use(_foe, _foe.character_data.equipped_moves[1])
	assert_eq(_foe.assigned_move.move_name, "Bonk", "a foe keeps what it can counter with")


func test_a_menu_pick_is_performed() -> void:
	_give(_hero, ["Bonk", "Sidearm"])
	InputManager.select_unit(_hero)
	ActionMenuManager.show_action_menu(_hero)
	var menu := UIManager.get_action_menu_panel() as ActionMenuPanel
	menu.action_selected.emit(_find_action(_hero, "Arm Sidearm"))
	assert_eq(_hero.assigned_move.move_name, "Sidearm")
	assert_true(_hero.can_act, "arming is free")
	assert_true(menu.visible, "and the menu stays")
	menu.action_selected.emit(_find_action(_hero, "Wait"))
	assert_false(_hero.can_act)
	assert_false(menu.visible)
	assert_null(InputManager.get_selected_unit())


## The whole turn as a player clicks it, on the real panel.
func test_a_clicked_turn_walks_aims_strikes_and_hands_the_board_back() -> void:
	_give(_hero, ["Sidearm", "Bonk"])
	watch_signals(_hero)
	InputManager.press_tile(_hero.current_tile)
	InputManager.press_tile(_tile(3, 1))
	if GameStateManager.current_state == Enums.InputState.MOVEMENT_PLANNING:
		InputManager.press_tile(_tile(3, 1))
	var menu := UIManager.get_action_menu_panel() as ActionMenuPanel
	await wait_until(func() -> bool: return menu.visible, 3.0)
	assert_eq(_hero.current_tile, _tile(3, 1))

	for item: Node in menu._content_container.get_children():
		if item is MoveChipButton and (item as MoveChipButton).get_move().move_name == "Bonk":
			(item as MoveChipButton).pressed.emit()
			break
	assert_eq(GameStateManager.current_state, Enums.InputState.ATTACK_TARGETING)
	assert_eq(_hero.assigned_move.move_name, "Bonk", "armed at the pick")
	InputManager.press_tile(_foe.current_tile)
	if GameStateManager.current_state == Enums.InputState.ATTACK_TARGETING:
		InputManager.press_tile(_foe.current_tile)
	assert_false(InputManager.input_enabled, "no presses while it plays")
	await wait_until(func() -> bool: return not _hero.can_act, 10.0)

	assert_signal_emit_count(_hero, "combat_started", 1)
	assert_eq(_hero.assigned_move.current_uses, _hero.assigned_move.max_uses - 1)
	assert_true(InputManager.input_enabled)
	assert_null(InputManager.get_selected_unit())
	assert_false(menu.visible)
	assert_eq(GameStateManager.current_state, Enums.InputState.DEFAULT)


func test_an_armed_move_with_no_uses_isnt_swung_by_a_click() -> void:
	var was_on := Settings.click_to_attack_enabled
	Settings.click_to_attack_enabled = true
	_give(_hero, ["Bonk"])
	_hero.move_to_tile(_tile(3, 1))
	_hero.assigned_move.current_uses = 0
	InputManager.select_unit(_hero)
	InputManager.press_tile(_foe.current_tile)
	assert_eq(GameStateManager.current_state, Enums.InputState.UNIT_SELECTED, "nothing was swung")
	assert_true(_hero.can_act)
	Settings.click_to_attack_enabled = was_on


# =============================================================================
# STRIDE, SAVE, LOAD
# =============================================================================

func test_ordering_someone_else_gives_the_stride_up() -> void:
	_open_a_stride()
	Actions.perform(Actions.wait_of(_bystander))
	assert_false(_hero.can_act)
	assert_false(_hero.striding)


func test_no_saving_or_loading_in_the_middle_of_a_stride() -> void:
	await Actions.perform(Actions.save())
	assert_eq(Actions.load_from().blocked, "")
	_hero.striding = true
	assert_string_contains(Actions.save().blocked, "Stride")
	assert_string_contains(Actions.load_from().blocked, "Stride")


func test_only_a_campaign_can_be_saved() -> void:
	assert_eq(Actions.save().blocked, "")
	CampaignManager.restore_save_state({})
	assert_string_contains(Actions.save().blocked, "campaign")


func test_a_full_ring_asks_which_save_to_overwrite() -> void:
	assert_eq(Actions.why_not(Actions.load_from()), "there is no save to load")
	for slot: int in SaveManager.SLOT_COUNT:
		assert_eq(Actions.choices_for(Actions.save()).size(), 0, "slot %d is free" % slot)
		assert_true(await Actions.perform(Actions.save()))
	var choices := Actions.choices_for(Actions.save())
	assert_eq(choices.size(), SaveManager.SLOT_COUNT)
	assert_string_contains(Actions.why_not(Actions.save()), "overwrite")
	assert_true(await Actions.perform(Actions.save(choices[2].path)))
	assert_eq(Actions.choices_for(Actions.load_from()).size(), SaveManager.SLOT_COUNT)
	assert_eq(Actions.why_not(Actions.load_from()), "it needs a save")
