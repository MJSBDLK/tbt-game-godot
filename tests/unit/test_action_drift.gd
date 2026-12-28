## Keeps the screens and the agent CLI from drifting away from Actions:
##   - code on the screen's side changes the game through Actions only.
##     NOT_MOVED_YET is what still doesn't, and it may only get shorter;
##   - the battle menus offer exactly what Actions lists.
## What it can't catch: a number or a description the screen shows and the CLI
## never says.
extends "res://tests/helpers/small_battle.gd"


const SCREEN_CODE: Array[String] = ["res://scripts/ui", "res://scripts/agent",
	"res://scripts/managers/input_manager.gd", "res://scripts/managers/action_menu_manager.gd",
	"res://scripts/managers/attack_targeting.gd", "res://scripts/managers/board_cursor.gd"]

## The game's own data. Anything public on these counts as changing it unless
## its name says it reads (READS_LIKE) or it's named in READS.
const GAME_DATA: Array[String] = ["res://scripts/units/unit.gd", "res://scripts/units/character_data.gd",
	"res://scripts/combat/move.gd"]

## Autoloads that hold no game state. A new one is watched until it's added.
const NOT_THE_GAME: Array[String] = ["Actions", "ActionMenuManager", "DebugConfig", "GameStateManager",
	"GridManager", "InjuryDatabase", "InputManager", "InputSource", "SceneRouter", "Settings",
	"TerrainDataManager", "TypeChartManager", "UIManager"]

const READS_LIKE: String = "^(get|is|has|can|find|list)_"
const READS: Array[String] = ["all_player_units_acted", "effective_primary_type", "effective_secondary_type",
	"joining_level", "kind_name", "local_time", "screenshot_path_for", "secondary_chance",
	"targets_allies", "unacted_player_units", "unspent_stat_ups", "why_move_blocked"]

## A walk being planned, an aim being shown, a selected unit's look: nothing in
## the game has happened yet.
const ONLY_PLANS: Array[String] = ["add_waypoint", "cancel_movement", "clear_waypoints", "displace_side",
	"execute_planned_movement", "set_selected", "truncate_waypoints_to"]

## Setting the CLI's own session up, and a glyph that has an `area` as a Move does.
const NOT_CHANGES: Dictionary = {
	"agent/agent_link.gd": ["save_root", "use_seed"],
	"ui/components/move_chip_button.gd": ["area"],
}

## Still changes the game by itself. Moving one to Actions takes it off here.
const NOT_MOVED_YET: Dictionary = {
	"agent/agent_roster.gd": ["commit_bexp_pour", "set_allocated_points", "set_deployment"],
	"ui/components/bexp_spend_panel.gd": ["commit_bexp_pour"],
	"ui/components/unit_sheet.gd": ["set_allocated_points"],
	"ui/components/unit_workbench.gd": ["equipped_moves", "equipped_passives"],
	"ui/intermission_hub.gd": ["deploy_to_current_mission", "set_deployment"],
	"ui/manage_units_screen.gd": ["set_deployment"],
	"ui/panels/battle_result_panel.gd": ["conclude_mission"],
	"ui/panels/options_menu_panel.gd": ["check_end_player_turn", "set_tutor_powered_off"],
	"ui/start_screen.gd": ["start_campaign"],
}

## Buttons that only move around the menus, or leave the game.
const MENU_NAVIGATION: Array[String] = ["Unit Info", "Assign Move", "Cancel", "Back",
	"Close", "Options", "Main Menu", "Quit"]


# =============================================================================
# SCREENS CHANGE THE GAME THROUGH ACTIONS
# =============================================================================

func test_screens_change_the_game_only_through_actions() -> void:
	var finder := _change_finder()
	var found: Dictionary = {}
	for path: String in _scripts_in(SCREEN_CODE):
		var changes := _changes_in(FileAccess.get_file_as_string(path), finder)
		var file := path.trim_prefix("res://scripts/")
		for known: String in NOT_CHANGES.get(file, []):
			changes.erase(known)
		if not changes.is_empty():
			found[file] = changes
	for file: String in found:
		for change: String in found[file]:
			assert_has(NOT_MOVED_YET.get(file, []), change,
					"scripts/%s changes the game by itself (%s). Make it an action in Actions" % [file, change])
	for file: String in NOT_MOVED_YET:
		for change: String in NOT_MOVED_YET[file]:
			assert_has(found.get(file, []), change,
					"scripts/%s no longer does %s: take it off NOT_MOVED_YET" % [file, change])


func test_the_finder_sees_every_way_around() -> void:
	var finder := _change_finder()
	for line: String in ["_selected_unit.set_acted()", "unit.current_hp -= 3", "data.equipped_moves[1] = move",
			"data.equipped_passives.append(null)", "TurnManager.start_enemy_phase()",
			"turn_manager.force_end_player_turn()", "SquadManager.bonus_xp_pool += 5",
			"SaveManager.write_manual_save()"]:
		assert_eq(_changes_in(line, finder).size(), 1, line)
	for line: String in ["if unit.current_hp == 3:", "var hp := unit.current_hp", "TurnManager.get_player_units()",
			"# unit.set_acted()", "label.text = \"unit.set_acted()\"", "Actions.perform(Actions.wait_of(unit))"]:
		assert_eq(_changes_in(line, finder).size(), 0, line)


## The patterns that change the game; each names what in group 1.
func _change_finder() -> Array[RegEx]:
	var names: PackedStringArray = []
	var calls: PackedStringArray = []
	for path: String in GAME_DATA:
		var script := load(path) as Script
		for method: Dictionary in script.get_script_method_list():
			calls.append(method.name)
		for property: Dictionary in script.get_script_property_list():
			if property.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
				names.append(property.name)
	var holders: PackedStringArray = []
	for setting: Dictionary in ProjectSettings.get_property_list():
		var autoload := str(setting.name).trim_prefix("autoload/")
		if autoload != setting.name and not NOT_THE_GAME.has(autoload):
			holders.append(autoload)
			holders.append(autoload.to_snake_case())
	assert_gt(names.size(), 50, "the game's data was read")
	assert_has(holders, "TurnManager")
	var any_name := "|".join(names)
	var any_holder := "|".join(holders)
	var changes_an_array := "(?:append|append_array|assign|clear|erase|fill|insert|pop_\\w+|push_\\w+|remove_at|resize|shuffle|sort|sort_custom)"
	var set_to := "(?:\\[[^\\]]*\\])?\\s*[-+*/|&]?=(?!=)"
	var finder: Array[RegEx] = []
	for pattern: String in [
			"\\b(?:%s)\\.(\\w+)\\(" % any_holder,
			"\\b(?:%s)\\.(\\w+)%s" % [any_holder, set_to],
			"\\.(%s)\\(" % "|".join(calls),
			"\\.(%s)%s" % [any_name, set_to],
			"\\.(%s)\\.%s\\(" % [any_name, changes_an_array]]:
		finder.append(RegEx.create_from_string(pattern))
	return finder


## What `source` changes in the game by itself, each once, in order of name.
func _changes_in(source: String, finder: Array[RegEx]) -> Array[String]:
	var code := RegEx.create_from_string("\"(?:\\\\.|[^\"\\\\\\n])*\"").sub(source, "\"\"", true)
	code = RegEx.create_from_string("#[^\\n]*").sub(code, "", true)
	var reads := RegEx.create_from_string(READS_LIKE)
	var changes: Array[String] = []
	for pattern: RegEx in finder:
		for found: RegExMatch in pattern.search_all(code):
			var change := found.get_string(1)
			if not reads.search(change) and not READS.has(change) and not ONLY_PLANS.has(change) \
					and not changes.has(change):
				changes.append(change)
	changes.sort()
	return changes


func _scripts_in(places: Array[String]) -> Array[String]:
	var scripts: Array[String] = []
	for place: String in places:
		if place.ends_with(".gd"):
			scripts.append(place)
			continue
		for file: String in DirAccess.get_files_at(place):
			if file.ends_with(".gd"):
				scripts.append(place.path_join(file))
		var inner: Array[String] = []
		for folder: String in DirAccess.get_directories_at(place):
			inner.append(place.path_join(folder))
		scripts.append_array(_scripts_in(inner))
	return scripts


# =============================================================================
# THE BATTLE MENUS OFFER WHAT'S ON THE LIST
# =============================================================================

## What a menu offers to do, in the list's words.
func _offers(items: Node, chip_prefix: String = "") -> Array[String]:
	var offers: Array[String] = []
	for item: Node in items.get_children():
		if item is MoveChipButton:
			offers.append((chip_prefix + (item as MoveChipButton).get_move().move_name).to_lower())
		elif item is InteractiveButton and not MENU_NAVIGATION.has((item as InteractiveButton).text):
			offers.append((item as InteractiveButton).text.to_lower())
	offers.sort()
	return offers


func _listed(actions: Array[GameAction], wanted: Callable) -> Array[String]:
	var labels: Array[String] = []
	for action: GameAction in actions:
		if wanted.call(action):
			labels.append(action.label.to_lower())
	labels.sort()
	return labels


func _check_action_menu(situation: String) -> void:
	var menu := ActionMenuPanel.new()
	add_child_autofree(menu)
	menu.show_menu(_hero)
	var actions := Actions.for_unit(_hero)
	assert_eq(_offers(menu._content_container), _listed(actions, func(action: GameAction) -> bool:
		return not action.is_free() and action.blocked != GameAction.REACHES_NOBODY), situation)
	menu.show_assign_submenu()
	assert_eq(_offers(menu._content_container, "Arm "), _listed(actions, func(action: GameAction) -> bool:
		return action.is_free()), situation + ", assigning")


func test_the_action_menu_offers_what_the_unit_can_do() -> void:
	_give(_hero, ["Bonk", "Sidearm", "First Aid"])
	_check_action_menu("nobody near")
	_hero.move_to_tile(_tile(3, 1))
	_check_action_menu("beside the foe")
	_hero.character_data.equipped_moves[0].current_uses = 0
	_check_action_menu("a move spent")
	_hero.injury_locked_move_indices = [1] as Array[int]
	_check_action_menu("a move locked")


func test_the_system_menu_offers_what_belongs_to_no_unit() -> void:
	var menu := SystemMenuPanel.new()
	add_child_autofree(menu)
	menu.show_menu()
	assert_eq(_offers(menu._content_container),
			_listed(Actions.general(), func(_action: GameAction) -> bool: return true))
