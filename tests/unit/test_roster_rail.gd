## RosterRail + ManageUnitsScreen. Design: [.claude/intermission.md] §3–§4.
##
## The rail's rules are pure statics so they pin without a viewport. Who may be
## deployed, and in what order they're written down (§4d), is CampaignManager's
## and Actions' (test_campaign_manager, test_between_missions).
extends "res://tests/helpers/small_squad.gd"


# =============================================================================
# SORT — the key is the readout (§4a)
# =============================================================================

func test_default_squad_order_is_the_identity() -> void:
	# Squad order is the one key that carries narrative — the order these
	# people joined. Ascending, it must reproduce the roster exactly.
	assert_eq(RosterRail.sort_order(_squad(), "ord", true), [0, 1, 2, 3])


func test_ties_break_on_squad_order_in_both_directions() -> void:
	# Godot's sort_custom is NOT stable; without the explicit tiebreak the two
	# Lv 5 units could swap places on every re-sort. Ernesto joined before
	# Max, so Ernesto leads the tie whichever way the sort runs.
	var descending: Array[int] = RosterRail.sort_order(_squad(), "lv", false)
	assert_eq(descending, [0, 1, 2, 3], "11, then the 5s in join order, then 3")
	var ascending: Array[int] = RosterRail.sort_order(_squad(), "lv", true)
	assert_eq(ascending, [3, 1, 2, 0], "3, then the 5s STILL in join order, then 11")


func test_name_sort_ignores_case() -> void:
	var roster: Array[CharacterData] = [
		_unit("a", "ernesto", 1), _unit("b", "Adele", 1), _unit("c", "Maam", 1),
	]
	assert_eq(RosterRail.sort_order(roster, "nm", true), [1, 0, 2],
			"Adele before ernesto — lowercase must not sort after every capital")


func test_stat_sort_reads_the_effective_stat() -> void:
	var order: Array[int] = RosterRail.sort_order(_squad(), "skl", false)
	assert_eq(order, [1, 0, 3, 2], "SKL 11, 9, 8, 7")


func test_the_readout_is_the_sort_key() -> void:
	var squad: Array[CharacterData] = _squad()
	assert_eq(RosterRail.card_readout(squad[0], "skl", 0), "9",
			"sort by SKL and every card reads its SKL")
	assert_eq(RosterRail.card_readout(squad[0], "lv", 0), "11")


func test_name_sort_shows_no_readout() -> void:
	# The name is already the card — repeating it in the value slot is noise.
	assert_eq(RosterRail.card_readout(_squad()[0], "nm", 0), "")


func test_squad_order_counts_from_one() -> void:
	# The readout becomes 1, 2, 3… — players don't count from zero.
	assert_eq(RosterRail.card_readout(_squad()[0], "ord", 0), "1")
	assert_eq(RosterRail.card_readout(_squad()[3], "ord", 3), "4")


# =============================================================================
# SEARCH — substring, not fuzzy (§4b)
# =============================================================================

func test_search_matches_name_substring_case_insensitively() -> void:
	var unit: CharacterData = _unit("max", "Max Stellar", 5)
	assert_true(RosterRail.matches_search(unit, "stell"))
	assert_true(RosterRail.matches_search(unit, "MAX"))
	assert_false(RosterRail.matches_search(unit, "ernesto"))


func test_search_reaches_class_and_elemental_type() -> void:
	# §4b: name, class, AND type — "air" should surface the squad's one flier.
	var unit: CharacterData = _unit("elf", "Elf Pirate", 3)
	unit.primary_type = Enums.ElementalType.AIR
	assert_true(RosterRail.matches_search(unit, "air"))
	assert_true(RosterRail.matches_search(unit, "spaceman"),
			"the default class is searchable too")


func test_empty_and_whitespace_queries_match_everyone() -> void:
	assert_true(RosterRail.matches_search(_squad()[0], ""))
	assert_true(RosterRail.matches_search(_squad()[0], "   "))


# =============================================================================
# IT ACTUALLY BUILDS
# =============================================================================
# The statics can't notice a construction crash — a missing autoload, a font
# that resolves null, a component API that moved. Build the real things.

func _built_rail(roster: Array[CharacterData], deployed: Array[String],
		cap: int) -> RosterRail:
	var rail := RosterRail.new()
	_field(roster, deployed, cap)
	rail.set_roster(roster)
	add_child_autofree(rail)
	return rail


func _card_buttons(rail: RosterRail) -> Array[Button]:
	var cards: Array[Button] = []
	for child: Node in rail._card_list.get_children():
		if child is Button:
			cards.append(child as Button)
	return cards


func test_the_rail_builds_a_card_per_unit() -> void:
	var rail := _built_rail(_squad(), ["maam", "ernesto"], 4)
	assert_eq(_card_buttons(rail).size(), 4,
			"every roster member gets a card — deployed above, benched below")


func test_the_rail_defaults_to_selecting_the_first_card() -> void:
	var rail := _built_rail(_squad(), ["maam", "ernesto"], 4)
	assert_eq(rail.get_selected_id(), "maam")


func _pip(rail: RosterRail, id: String) -> Button:
	var place: int = rail._roster.find(_member(id))
	var row := _card_buttons(rail).filter(func(card: Button) -> bool:
		return card.find_children("*", "Label", true, false).any(func(label: Node) -> bool:
			return (label as Label).text == rail._roster[place].character_name))
	for child: Node in (row[0] as Node).find_children("*", "Button", true, false):
		if not (child as Button).tooltip_text.is_empty():
			return child
	return null


func test_a_pip_seats_its_unit_and_benches_it_again() -> void:
	var rail := _built_rail(_squad(), ["maam", "ernesto"], 4)
	watch_signals(rail)
	rail._on_pip_pressed(_member("elf"))
	assert_true(CampaignManager.is_deployed("elf"))
	rail._on_pip_pressed(_member("elf"))
	assert_false(CampaignManager.is_deployed("elf"))
	assert_signal_emit_count(rail, "deployment_changed", 2)


func test_a_full_squad_darkens_the_bench_pips_and_says_why() -> void:
	var rail := _built_rail(_squad(), ["maam", "ernesto"], 2)
	assert_true(_pip(rail, "elf").disabled)
	assert_eq(_pip(rail, "elf").tooltip_text, "the squad is full")
	assert_false(_pip(rail, "maam").disabled, "benching is always open")


func test_the_last_deployed_pip_is_drawn_filled_not_hollow() -> void:
	# The visible half of the bug: at 1/N the deployed unit's pip must still
	# read as deployed (filled, enabled), not wear the disabled hollow look.
	var rail := _built_rail(_squad(), ["maam"], 4)
	var pip: Button = null
	for card: Button in _card_buttons(rail):
		for child: Node in card.find_children("*", "Button", true, false):
			if child != card and (child as Button).tooltip_text == "bench this unit":
				pip = child
	assert_not_null(pip, "the deployed unit's pip is the one that benches")
	assert_false(pip.disabled)
	var style := pip.get_theme_stylebox("normal") as StyleBoxFlat
	assert_eq(style.bg_color, GameColors.INTERACTIVE_BORDER_IDLE, "filled = deployed")


func test_the_screen_builds_without_a_campaign() -> void:
	# F6 straight onto the scene: no campaign, cap 0. Everyone rides along
	# locally and NOTHING is written to CampaignManager — an editor preview
	# must not invent a deployment for a mission that doesn't exist.
	var before: Array[String] = CampaignManager.get_deployment()
	var screen := ManageUnitsScreen.new()
	add_child_autofree(screen)
	assert_not_null(screen._rail, "the rail is up")
	assert_eq(_card_buttons(screen._rail).size(),
			SquadManager.get_active_roster().size())
	assert_eq(CampaignManager.get_deployment(), before,
			"no campaign, no deployment write")


func test_the_bexp_deep_link_opens_level_ascending() -> void:
	# §3g: with pricing flattened, the level-ascending sort is the ONLY thing
	# pointing at who the catch-up XP exists for — it's load-bearing.
	ManageUnitsScreen.open_sorted_by_level = true
	var screen := ManageUnitsScreen.new()
	add_child_autofree(screen)
	assert_eq(screen._rail._sort_key, "lv")
	assert_true(screen._rail._sort_ascending)
	assert_false(ManageUnitsScreen.open_sorted_by_level,
			"the flag is consumed — a plain open later must not inherit it")


func test_squad_readout_shows_the_cap_only_when_there_is_one() -> void:
	assert_eq(ManageUnitsScreen.squad_readout(4, 6), "4/6")
	assert_eq(ManageUnitsScreen.squad_readout(4, 0), "4",
			"cap 0 = unknown mission — a bare count, same as the old prep screen")


func test_the_bootstrap_order_is_the_story_order() -> void:
	# Squad order is the order these people joined. It's the rail's default
	# readout (1, 2, 3…) and what spawn position derives from, so it is CANON,
	# not an accident of which JSON got listed first.
	var paths: Array[String] = SquadManager.DEFAULT_ROSTER_PATHS
	assert_string_contains(paths[0], "maam")
	assert_string_contains(paths[1], "ernesto")
	assert_string_contains(paths[2], "spaceman")
	assert_eq(paths.size(), 3, "the demo's starting squad; Pica is a recruit")


# =============================================================================
# bEXP MODE (slice 4) — the sheet's column converts to the spend view
# =============================================================================

func test_bexp_mode_swaps_the_sheets_column_and_escape_backs_out_one_layer() -> void:
	var screen := ManageUnitsScreen.new()
	add_child_autofree(screen)
	assert_false(screen._bexp_panel.visible, "the sheet owns the column at rest")
	screen._set_bexp_mode(true)
	assert_true(screen._bexp_panel.visible)
	assert_false(screen._sheet.visible, "one column slot, exactly one occupant")
	screen._set_bexp_mode(false)
	assert_true(screen._sheet.visible)
	assert_false(screen._bexp_panel.visible)


func test_the_deep_link_lands_in_the_spend_view() -> void:
	# §3g extended by slice 4: "Allocate Bonus EXP" should not open a screen
	# that is still one click away from allocating bonus EXP.
	ManageUnitsScreen.open_sorted_by_level = true
	var screen := ManageUnitsScreen.new()
	add_child_autofree(screen)
	assert_true(screen._bexp_panel.visible)
	assert_false(screen._sheet.visible)


# =============================================================================
# THE TUTOR — her StatUp lesson points at this screen
# =============================================================================

## Gives the roster unit at `index` a StatUp to spend; returns what it had.
func _give_a_statup(index: int) -> int:
	var unit: CharacterData = SquadManager.get_active_roster()[index]
	var before: int = unit.available_stat_ups
	unit.available_stat_ups = unit.allocated_total() + 1
	return before


func test_every_spot_the_tutor_can_point_at_is_marked_here() -> void:
	var before: int = _give_a_statup(0)
	var screen := ManageUnitsScreen.new()
	add_child_autofree(screen)
	for target: String in TutorLessons.TARGETS:
		var marked: Array = get_tree().get_nodes_in_group(Tutor.target_group(target)).filter(
				func(node: Node) -> bool: return screen.is_ancestor_of(node))
		assert_false(marked.is_empty(), "'%s' is marked on the screen" % target)
	SquadManager.get_active_roster()[0].available_stat_ups = before


func test_statups_wait_only_while_the_sheet_shows_them() -> void:
	var screen := ManageUnitsScreen.new()
	add_child_autofree(screen)
	assert_false(screen.has_statups_waiting(), "nobody has one")
	var before: int = _give_a_statup(1)
	assert_true(screen.has_statups_waiting())
	screen._set_bexp_mode(true)
	assert_false(screen.has_statups_waiting(), "the bEXP view has the sheet's column")
	SquadManager.get_active_roster()[1].available_stat_ups = before


func test_when_she_talks_the_sheet_shows_a_unit_with_a_statup() -> void:
	var screen := ManageUnitsScreen.new()
	add_child_autofree(screen)
	var first: String = screen._rail.get_selected_id()
	var roster: Array[CharacterData] = SquadManager.get_active_roster()
	var index: int = 2 if roster[2].character_id != first else 1
	var before: int = _give_a_statup(index)
	UIManager.tutor.speaking_changed.emit(true)
	assert_eq(screen._rail.get_selected_id(), roster[index].character_id)
	assert_eq(screen._sheet._character, roster[index], "the sheet followed")
	UIManager.tutor.speaking_changed.emit(false)
	assert_eq(screen._rail.get_selected_id(), roster[index].character_id, "and stays when she's done")
	roster[index].available_stat_ups = before


func test_a_unit_on_the_sheet_with_a_statup_keeps_the_sheet() -> void:
	var screen := ManageUnitsScreen.new()
	add_child_autofree(screen)
	var shown: String = screen._rail.get_selected_id()
	var roster: Array[CharacterData] = SquadManager.get_active_roster()
	var shown_index: int = roster.find(SquadManager.get_character_by_id(shown))
	var before_shown: int = _give_a_statup(shown_index)
	var other: int = 0 if shown_index != 0 else 1
	var before_other: int = _give_a_statup(other)
	UIManager.tutor.speaking_changed.emit(true)
	assert_eq(screen._rail.get_selected_id(), shown)
	UIManager.tutor.speaking_changed.emit(false)
	roster[shown_index].available_stat_ups = before_shown
	roster[other].available_stat_ups = before_other
