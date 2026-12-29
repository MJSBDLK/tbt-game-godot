## CampaignManager: what a defeat does, who goes on the next mission, and how a
## recruit joins.
##
## A loss replays the current mission instead of advancing to the next one
## (RESTART_MISSION_ON_LOSS) — the player's persistent roster (levels + injuries)
## carries over either way because SquadManager owns that state. We exercise the
## pure decision helper `_should_advance_after` rather than driving the full
## conclude_mission(), which would trigger SceneRouter scene routing.
extends "res://tests/helpers/small_squad.gd"

var _CampaignManager = preload("res://scripts/managers/campaign_manager.gd")


func test_a_recruit_never_joins_below_their_own_level() -> void:
	var recruit := CharacterData.new()
	recruit.level = 60
	assert_eq(CampaignManager.joining_level(recruit), 60)
	recruit.level = 1
	recruit.character_id = "maam"
	assert_eq(CampaignManager.joining_level(recruit), 11, "her own start level, not the squad's")


func test_victory_advances_with_restart_on() -> void:
	assert_true(_CampaignManager._should_advance_after(true, true),
			"A victory always advances to the next mission")


func test_defeat_replays_with_restart_on() -> void:
	assert_false(_CampaignManager._should_advance_after(false, true),
			"A defeat replays the current mission when restart-on-loss is enabled")


func test_defeat_advances_with_restart_off() -> void:
	assert_true(_CampaignManager._should_advance_after(false, false),
			"With the toggle off, a defeat advances like a victory (old behavior)")


func test_victory_advances_with_restart_off() -> void:
	assert_true(_CampaignManager._should_advance_after(true, false),
			"A victory advances regardless of the restart-on-loss toggle")


func test_restart_on_loss_is_enabled_by_default() -> void:
	# The shipped default for the balancing-playtest phase. If this flips, the
	# loss path reverts to the old "advance regardless of outcome" placeholder.
	assert_true(_CampaignManager.RESTART_MISSION_ON_LOSS,
			"Restart-on-loss is the current testing-phase default")


# =============================================================================
# WHO IS DEPLOYED — a set, written down in roster order (intermission.md §4d)
# =============================================================================

func test_deployment_is_written_in_roster_order() -> void:
	# BattleScene spawns in roster order and the save records what it will do,
	# whatever order they were seated in.
	_field(_squad(), [], 4)
	for id: String in ["elf", "maam", "max"]:
		CampaignManager.seat(id, true)
	assert_eq(CampaignManager.get_deployment(), ["maam", "max", "elf"] as Array[String])


func test_bench_and_redeploy_does_not_move_the_unit_to_the_back() -> void:
	# Moving to the back would silently move their spawn tile.
	_field(_squad(), ["maam", "ernesto", "max"], 4)
	CampaignManager.seat("ernesto", false)
	assert_eq(CampaignManager.get_deployment(), ["maam", "max"] as Array[String])
	CampaignManager.seat("ernesto", true)
	assert_eq(CampaignManager.get_deployment(), ["maam", "ernesto", "max"] as Array[String])


func test_an_unset_deployment_spawns_everyone_a_chosen_one_is_verbatim() -> void:
	_field(_squad(), [], 4)
	CampaignManager.clear_deployment()
	assert_eq(CampaignManager.get_deployed_roster().size(), 4, "a map launched by itself")
	CampaignManager.set_deployment(["max"])
	assert_eq(CampaignManager.get_deployed_roster(), [_member("max")] as Array[CharacterData])
	CampaignManager.set_deployment([])
	assert_eq(CampaignManager.get_deployed_roster().size(), 0, "chosen and empty is nobody, not everyone")


func test_the_way_to_the_hub_settles_who_goes() -> void:
	_field(_squad(), ["maam", "ghost", "max", "elf"], 2)
	CampaignManager._settle_deployment()
	assert_eq(CampaignManager.get_deployment(), ["maam", "max"] as Array[String])
	CampaignManager.clear_deployment()
	CampaignManager._settle_deployment()
	assert_eq(CampaignManager.get_deployment(), ["maam", "ernesto"] as Array[String])


func test_a_map_that_cant_be_read_benches_nobody_for_good() -> void:
	_field(_squad(), [], 0)
	CampaignManager.clear_deployment()
	CampaignManager._settle_deployment()
	assert_false(CampaignManager.has_deployment())


# =============================================================================
# RESOLVING A CARRIED SELECTION — prune, clamp, seed
# =============================================================================

func test_a_carried_selection_survives_intact() -> void:
	var selection: Array[String] = ["ernesto", "elf"]
	assert_eq(CampaignManager.resolved_deployment(_squad(), selection, 5),
			["ernesto", "elf"] as Array[String])


func test_permadead_ids_are_pruned() -> void:
	# A selection saved before a permadeath can name a ghost; the resolved
	# form must only contain people who can actually stand on a tile.
	var selection: Array[String] = ["maam", "ghost", "max"]
	assert_eq(CampaignManager.resolved_deployment(_squad(), selection, 5),
			["maam", "max"] as Array[String])


func test_a_selection_from_a_bigger_map_clamps_to_this_cap() -> void:
	# Mission 1 had 4 spawn tiles, mission 2 has 2 — the first 2 in roster
	# order keep their seats, matching what the spawn loop would do anyway.
	var selection: Array[String] = ["maam", "ernesto", "max", "elf"]
	assert_eq(CampaignManager.resolved_deployment(_squad(), selection, 2),
			["maam", "ernesto"] as Array[String])


func test_first_arrival_seeds_the_cap_in_roster_order() -> void:
	# Nothing has written deployment yet — the resolved form is the same set
	# the hub sub-line has been advertising: the first `cap` of the roster.
	var chosen: Array[String] = CampaignManager.resolved_deployment(_squad(), [], 3)
	assert_eq(chosen, ["maam", "ernesto", "max"] as Array[String])


func test_a_roster_smaller_than_the_cap_seeds_everyone() -> void:
	var two: Array[CharacterData] = [_unit("a", "A", 1), _unit("b", "B", 1)]
	assert_eq(CampaignManager.resolved_deployment(two, [], 5).size(), 2,
			"a 5-spawn map with 2 units deploys 2, not 5 with blanks")


func test_a_zero_cap_seeds_nobody() -> void:
	# count_player_spawns returns 0 for an unloadable mission path; seeding
	# the whole roster onto a map with no spawn tiles would be worse.
	assert_eq(CampaignManager.resolved_deployment(_squad(), [], 0).size(), 0)


func test_a_zero_cap_still_keeps_a_carried_selection() -> void:
	# No cap doesn't mean no choice — a preview open must not erase what the
	# player picked on a real map.
	var selection: Array[String] = ["max"]
	assert_eq(CampaignManager.resolved_deployment(_squad(), selection, 0),
			["max"] as Array[String])


func test_a_chosen_empty_selection_stays_empty() -> void:
	# Benching everyone is a real 0/N. Seeding it back to the
	# first `cap` on the next hub arrival would silently undo the choice.
	assert_eq(CampaignManager.resolved_deployment(_squad(), [], 3, true).size(), 0,
			"chosen + empty = nobody, not 'seed three'")
	assert_eq(CampaignManager.resolved_deployment(_squad(), [], 3, false).size(), 3,
			"unset + empty still seeds — nobody asked for zero there")


func test_a_recruit_on_a_full_squad_waits_on_the_bench() -> void:
	# CampaignManager seats every recruit into a chosen deployment; this trim
	# is what keeps a full lineup intact. Recruits register last in the roster.
	var selection: Array[String] = ["maam", "ernesto", "elf"]
	assert_eq(CampaignManager.resolved_deployment(_squad(), selection, 2, true),
			["maam", "ernesto"] as Array[String], "no room: the recruit stays benched")
	assert_eq(CampaignManager.resolved_deployment(_squad(), selection, 3, true),
			["maam", "ernesto", "elf"] as Array[String], "an open seat: the recruit deploys")


func test_a_chosen_selection_pruned_to_nothing_reseeds() -> void:
	# The player picked people; permadeath took them all. They never asked
	# for zero, so the fallback seeds rather than hands them an empty hub.
	var selection: Array[String] = ["ghost", "phantom"]
	assert_eq(CampaignManager.resolved_deployment(_squad(), selection, 2, true),
			["maam", "ernesto"] as Array[String])


# =============================================================================
# RECRUITS
# =============================================================================

func test_the_picker_waits_until_a_recruit_has_joined() -> void:
	var offered: Array[String] = [StartScreen.RECRUIT_POOL[0]]
	_field(_squad(), ["maam"], 4)
	CampaignManager._recruit_offer = offered
	var state_before := GameStateManager.current_state
	UIManager.show_recruit_picker_and_wait(offered)
	assert_true(UIManager._recruit_picker_panel.visible)
	await Actions.perform(Actions.recruit(offered[0]))
	assert_false(UIManager._recruit_picker_panel.visible)
	assert_eq(GameStateManager.current_state, state_before)
	assert_eq(SquadManager.get_active_roster().size(), 5)
	assert_eq(CampaignManager.get_deployed_roster().size(), 2, "there was a seat")
	assert_eq(CampaignManager.get_recruit_offer().size(), 0)
	# Cards left standing would keep their portraits waiting into later tests.
	UIManager._recruit_picker_panel._clear_cards()
	await get_tree().process_frame
