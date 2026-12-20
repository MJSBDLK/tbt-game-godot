## Tutor: the robot says the lesson that fits each moment. A holding lesson
## waits for the game to be at rest and stops it; a prompt goes up with its
## step and leaves with it. Each is heard once a campaign. She reads every
## line in the voice she is in, and a choice in a lesson changes it.
extends GutTest


const LESSONS: Array[Dictionary] = [
	{ "id": "goal", "when": "turn_started", "turn": 1, "holds": true, "lines": ["Win.", "Go."] },
	{ "id": "walk", "when": "unit_selected",
		"lines": [{ "plain": "Pick a tile.", "corpo": "Select an approved tile." }] },
	{ "id": "counters", "when": "countered", "holds": true, "lines": ["It hit back."] },
	{ "id": "acted", "when": "unit_acted", "lines": ["Grey is done."] },
	# The scene: she greets, Ma'am complains, Max chooses how she talks.
	{ "id": "voices", "when": "turn_started", "turn": 2, "holds": true, "lines": [
		"Welcome aboard.",
		{ "who": "maam", "says": "Corpo mode again?" },
		{ "who": "max", "choose_voice": { "plain": "Talk normal.", "corpo": "Keep it.", "off": "Power it off." } },
		{ "who": "max", "corpo": "It's funnier." },
		{ "plain": "Sorry.", "corpo": "Feedback logged.", "off": "Powering down." },
		{ "who": "maam", "says": "Good." },
	] },
	# Stage directions: Max rises with his back to the stage, the robot leaves
	# by the floor once she has spoken, and Max goes without a word.
	{ "id": "directed", "when": "turn_started", "turn": 3, "holds": true, "lines": [
		{ "who": "max", "says": "Here.", "enters": "bottom", "faces": "right" },
		{ "plain": "Noted.", "corpo": "Logged.", "exits": "bottom" },
		{ "who": "max", "exits": "left" },
		{ "who": "maam", "says": "Done." },
	] },
	# She points at a spot, then lets it go.
	{ "id": "pointing", "when": "turn_started", "turn": 4, "holds": true, "lines": [
		{ "points_at": "stat_plus", "says": "Here." },
		"Then on.",
	] },
	{ "id": "statups", "when": "statups_waiting", "holds": true, "lines": ["Spend it."] },
]

var _tutor: Tutor = null


## The speaker's key, back from the character on screen.
func _who(box: DialoguePanel) -> String:
	for who: String in ["robot", "maam", "max"]:
		if box.speaker_on_screen() == _tutor._speaker(who):
			return who
	return ""

var _motion_before: bool = true
var _voice_before: String = ""
var _line_ids_before: bool = true


func before_each() -> void:
	_tutor = UIManager.tutor
	_motion_before = Settings.ui_motion_enabled
	# Without motion a press is a line: no typing to finish first.
	Settings.ui_motion_enabled = false
	Settings.tutor_enabled = true
	_voice_before = Settings.tutor_voice
	Settings.tutor_voice = "plain"
	_line_ids_before = DebugConfig.debug_dialogue_line_ids
	DebugConfig.debug_dialogue_line_ids = true
	TutorLessons._script = {
		"voices": { "plain": "Normal", "corpo": "Corpo" },
		"speakers": {
			"robot": { "character": "res://data/characters/robot.json" },
			"maam": { "character": "res://data/characters/maam.json", "side": "right" },
			"max": { "character": "res://data/characters/spaceman.json", "side": "right" },
		},
		"lessons": LESSONS.duplicate(),
	}
	CampaignManager._mission_paths = ["res://scenes/battle/maps/test_map_01.tscn"] as Array[String]
	CampaignManager._current_mission_index = 0
	CampaignManager._lessons_heard.clear()
	CampaignManager._tutor_powered_off = false
	# A battle, on the player's turn, with nothing selected.
	_tutor._in_battle = true
	TurnManager.current_phase = Enums.TurnPhase.PLAYER_PHASE
	TurnManager._battle_ended = false
	TurnManager.turn_count = 1
	TurnManager._player_units.clear()
	TurnManager._enemy_units.clear()
	InputManager.enable_input()
	GameStateManager.clear_state_stack()
	GameStateManager.change_state(Enums.InputState.DEFAULT)
	await wait_process_frames(2)


func after_each() -> void:
	_tutor._fall_silent()
	_tutor._in_battle = false
	Settings.tutor_enabled = false
	Settings.tutor_voice = _voice_before
	Settings.ui_motion_enabled = _motion_before
	DebugConfig.debug_dialogue_line_ids = _line_ids_before
	# Empty: the next reader loads the shipped script again.
	TutorLessons._script = {}
	CampaignManager._mission_paths.clear()
	CampaignManager._current_mission_index = -1
	CampaignManager._lessons_heard.clear()
	CampaignManager._tutor_powered_off = false
	TurnManager.turn_count = 0
	TurnManager._player_units.clear()
	GameStateManager.clear_state_stack()
	GameStateManager.change_state(Enums.InputState.DEFAULT)
	await wait_process_frames(2)


func _unit_of(faction: Enums.UnitFaction) -> Unit:
	var unit: Unit = autofree(Unit.new())
	unit.faction = faction
	unit.current_hp = 10  # standing
	return unit


# =============================================================================
# A holding lesson
# =============================================================================

func test_a_holding_lesson_stops_the_game_until_it_is_pressed_through() -> void:
	TurnManager.player_phase_started.emit(1)
	await wait_process_frames(2)
	assert_true(_tutor.is_speaking(), "she speaks at the turn's start")
	assert_eq(GameStateManager.current_state, Enums.InputState.DIALOGUE)
	assert_false(InputManager.input_enabled, "the board waits")
	assert_eq(_tutor.panel().line_on_screen(), "Win.")
	assert_eq(CampaignManager.lessons_heard(), [] as Array[String], "not heard until it is through")

	_tutor.panel().press()
	assert_eq(_tutor.panel().line_on_screen(), "Go.")
	_tutor.panel().press()
	await wait_process_frames(2)
	assert_false(_tutor.is_speaking())
	assert_null(_tutor.panel(), "the box is gone")
	assert_eq(GameStateManager.current_state, Enums.InputState.DEFAULT, "back where the game was")
	assert_true(InputManager.input_enabled)
	assert_eq(CampaignManager.lessons_heard(), ["goal"] as Array[String])


func test_she_says_when_she_takes_the_floor_and_when_she_gives_it_back() -> void:
	watch_signals(_tutor)
	TurnManager.player_phase_started.emit(1)
	await wait_process_frames(2)
	assert_signal_emitted_with_parameters(_tutor, "speaking_changed", [true])
	_tutor.panel().press()
	assert_signal_emit_count(_tutor, "speaking_changed", 1, "one lesson, however many lines")
	_tutor.panel().press()
	await wait_process_frames(2)
	assert_signal_emitted_with_parameters(_tutor, "speaking_changed", [false])
	assert_signal_emit_count(_tutor, "speaking_changed", 2)


func test_a_prompt_does_not_take_the_floor() -> void:
	watch_signals(_tutor)
	GameStateManager.change_state(Enums.InputState.UNIT_SELECTED)
	assert_not_null(_tutor.panel())
	assert_signal_not_emitted(_tutor, "speaking_changed")


func test_a_lesson_cut_off_is_not_heard() -> void:
	TurnManager.player_phase_started.emit(1)
	await wait_process_frames(2)
	_tutor.panel().press()
	_tutor._fall_silent()
	await wait_process_frames(2)
	assert_null(_tutor.panel())
	assert_eq(GameStateManager.current_state, Enums.InputState.DEFAULT, "the board is let go")
	assert_eq(CampaignManager.lessons_heard(), [] as Array[String], "she says it another time")


func test_a_lesson_is_said_once_a_campaign() -> void:
	CampaignManager.mark_lesson_heard("goal")
	TurnManager.player_phase_started.emit(1)
	await wait_process_frames(2)
	assert_false(_tutor.is_speaking())


func test_a_holding_lesson_waits_while_the_game_is_busy() -> void:
	GameStateManager.change_state(Enums.InputState.UNIT_SELECTED)
	_tutor.raise("turn_started")
	assert_false(_tutor.is_speaking(), "a unit is selected: not now")
	GameStateManager.change_state(Enums.InputState.DEFAULT)
	await wait_process_frames(2)
	assert_true(_tutor.is_speaking(), "she says it once the board is at rest")
	_tutor.panel().close()
	await wait_process_frames(2)


func test_the_game_is_not_at_rest_while_board_input_is_off() -> void:
	assert_true(_tutor.is_at_rest())
	InputManager.disable_input()
	assert_false(_tutor.is_at_rest(), "input off means something is mid-flight")
	InputManager.enable_input()


# =============================================================================
# A prompt
# =============================================================================

func test_a_prompt_goes_up_with_its_step_and_leaves_with_it() -> void:
	GameStateManager.change_state(Enums.InputState.UNIT_SELECTED)
	assert_not_null(_tutor.panel(), "up as the step begins")
	assert_eq(_tutor.panel().line_on_screen(), "Pick a tile.")
	assert_false(_tutor.is_speaking(), "the game doesn't wait for a prompt")
	assert_eq(GameStateManager.current_state, Enums.InputState.UNIT_SELECTED)

	GameStateManager.change_state(Enums.InputState.MOVEMENT_PLANNING)
	assert_null(_tutor.panel(), "gone when the step is")


func test_a_prompt_that_left_too_soon_to_read_comes_back() -> void:
	GameStateManager.change_state(Enums.InputState.UNIT_SELECTED)
	GameStateManager.change_state(Enums.InputState.MOVEMENT_PLANNING)
	assert_eq(CampaignManager.lessons_heard(), [] as Array[String], "it flashed by: not heard")

	GameStateManager.change_state(Enums.InputState.UNIT_SELECTED)
	assert_not_null(_tutor.panel(), "so it is back the next time")
	_tutor._prompt_shown_at_ms -= int(Tutor.PROMPT_READ_SECONDS * 1000.0)
	GameStateManager.change_state(Enums.InputState.MOVEMENT_PLANNING)
	assert_eq(CampaignManager.lessons_heard(), ["walk"] as Array[String], "up long enough to read")

	GameStateManager.change_state(Enums.InputState.UNIT_SELECTED)
	assert_null(_tutor.panel(), "and not again")


func test_a_level_up_popping_back_to_a_step_does_not_restart_its_prompt() -> void:
	_tutor._on_state_changed(Enums.InputState.LEVEL_UP_CELEBRATION, Enums.InputState.UNIT_SELECTED)
	assert_null(_tutor.panel())


# =============================================================================
# Her voices
# =============================================================================

func test_a_line_is_said_in_the_voice_she_is_in() -> void:
	Settings.tutor_voice = "corpo"
	GameStateManager.change_state(Enums.InputState.UNIT_SELECTED)
	assert_eq(_tutor.panel().line_on_screen(), "Select an approved tile.")
	assert_eq(_who(_tutor.panel()), "robot")


func test_a_voice_the_script_does_not_have_falls_back_to_its_first() -> void:
	Settings.tutor_voice = "pirate"
	assert_eq(_tutor.voice(), "plain")
	GameStateManager.change_state(Enums.InputState.UNIT_SELECTED)
	assert_eq(_tutor.panel().line_on_screen(), "Pick a tile.")


func _open_the_voices_scene() -> DialoguePanel:
	CampaignManager.mark_lesson_heard("goal")
	TurnManager.turn_count = 2
	TurnManager.player_phase_started.emit(2)
	await wait_process_frames(2)
	var box := _tutor.panel()
	assert_eq(box.line_on_screen(), "Welcome aboard.")
	box.press()
	assert_eq(_who(box), "maam", "someone else's line is theirs on the stage")
	assert_eq(box.line_on_screen(), "Corpo mode again?")
	assert_eq(box.standing_on(DialoguePanel.StageSide.RIGHT), _tutor._speaker("maam"), "on her side")
	assert_eq(box.standing_on(DialoguePanel.StageSide.LEFT), _tutor._speaker("robot"), "the robot stays on hers")
	box.press()
	assert_eq(_who(box), "max")
	assert_eq(box.options_on_screen(),
			{ "plain": "Talk normal.", "corpo": "Keep it.", "off": "Power it off." })
	return box


func test_choosing_a_voice_sets_it_and_the_rest_is_said_in_it() -> void:
	Settings.tutor_voice = "corpo"
	var box: DialoguePanel = await _open_the_voices_scene()
	box.choose("plain")
	assert_eq(Settings.tutor_voice, "plain")
	assert_eq(_who(box), "robot", "Max's corpo-only line is skipped")
	assert_eq(box.line_on_screen(), "Sorry.")
	box.press()
	assert_eq(box.line_on_screen(), "Good.")
	box.press()
	await wait_process_frames(2)
	assert_false(_tutor.is_speaking())
	assert_has(CampaignManager.lessons_heard(), "voices")


func test_keeping_the_voice_gets_the_lines_only_it_has() -> void:
	var box: DialoguePanel = await _open_the_voices_scene()
	box.choose("corpo")
	assert_eq(Settings.tutor_voice, "corpo")
	assert_eq(_who(box), "max")
	assert_eq(box.line_on_screen(), "It's funnier.")
	box.press()
	assert_eq(_who(box), "robot")
	assert_eq(box.line_on_screen(), "Feedback logged.")
	box.press()
	box.press()
	await wait_process_frames(2)
	assert_false(_tutor.is_speaking())


func test_each_line_is_tagged_with_its_place_in_the_file_and_the_voice() -> void:
	var box: DialoguePanel = await _open_the_voices_scene()
	assert_eq(box._line_tag.text, "voices.3.plain", "a choice is tagged too")
	box.choose("plain")
	assert_eq(box.line_on_screen(), "Sorry.")
	assert_eq(box._line_tag.text, "voices.5.plain", "Max's corpo-only line 4 is skipped, not uncounted")
	box.press()
	assert_eq(box._line_tag.text, "voices.6.plain")


func test_a_prompt_is_tagged_too() -> void:
	Settings.tutor_voice = "corpo"
	GameStateManager.change_state(Enums.InputState.UNIT_SELECTED)
	assert_eq(_tutor.panel()._line_tag.text, "walk.1.corpo")


func test_powering_her_off_ends_the_lesson_and_the_tutor() -> void:
	var box: DialoguePanel = await _open_the_voices_scene()
	_tutor._waiting.append(LESSONS[2])
	box.choose("off")
	assert_true(CampaignManager.is_tutor_powered_off(), "off for this campaign")
	assert_true(Settings.tutor_enabled, "the player's own setting is not touched")
	assert_eq(Settings.tutor_voice, "plain", "her voice is left as it was")
	assert_eq(_who(box), "robot")
	assert_eq(box.line_on_screen(), "Powering down.", "only the lesson's off line is left")
	box.press()
	await wait_process_frames(2)
	assert_null(_tutor.panel(), "Ma'am's line for every voice is skipped too")
	assert_false(_tutor.is_speaking(), "and nothing that was waiting is said")
	assert_eq(GameStateManager.current_state, Enums.InputState.DEFAULT, "the board is let go")
	assert_has(CampaignManager.lessons_heard(), "voices")
	GameStateManager.change_state(Enums.InputState.UNIT_SELECTED)
	assert_null(_tutor.panel(), "no prompts after")


func test_a_lines_stage_directions_reach_the_stage() -> void:
	CampaignManager.mark_lesson_heard("goal")
	TurnManager.turn_count = 3
	TurnManager.player_phase_started.emit(3)
	await wait_process_frames(2)
	var box := _tutor.panel()
	var max_figure: DialoguePanel.Figure = box.figure_of(_tutor._speaker("max"))
	assert_eq(box.line_on_screen(), "Here.")
	assert_eq(max_figure.edge, DialoguePanel.StageEdge.BOTTOM, "he rose from behind the box")
	assert_eq(max_figure.facing, DialoguePanel.Facing.RIGHT)
	box.press()
	assert_eq(box.line_on_screen(), "Noted.")
	var robot_figure: DialoguePanel.Figure = box.figure_of(_tutor._speaker("robot"))
	assert_not_null(robot_figure, "she stands while she speaks")
	box.press()
	assert_null(box.figure_of(_tutor._speaker("robot")), "she left once her line was done")
	assert_eq(robot_figure.edge, DialoguePanel.StageEdge.BOTTOM)
	assert_null(box.figure_of(_tutor._speaker("max")), "a line of nothing but directions takes no press")
	assert_eq(max_figure.edge, DialoguePanel.StageEdge.LEFT)
	assert_eq(box.line_on_screen(), "Done.")
	assert_eq(_who(box), "maam")
	box.press()
	await wait_process_frames(2)
	assert_false(_tutor.is_speaking())
	assert_has(CampaignManager.lessons_heard(), "directed")


func test_every_direction_the_script_allows_has_a_place_on_the_stage() -> void:
	for edge: String in TutorLessons.EDGES:
		assert_true(Tutor._EDGES.has(edge), "enters and exits: '%s'" % edge)
	for facing: String in TutorLessons.FACINGS:
		assert_true(Tutor._FACINGS.has(facing), "faces: '%s'" % facing)


func test_a_press_cannot_skip_the_choice() -> void:
	var box: DialoguePanel = await _open_the_voices_scene()
	box.press()
	assert_true(box.is_offering())
	assert_eq(Settings.tutor_voice, "plain", "unchanged until an option is picked")
	box.close()
	await wait_process_frames(2)


# =============================================================================
# Moments from inside a fight
# =============================================================================

func test_a_counter_is_explained_at_the_next_rest() -> void:
	CampaignManager.mark_lesson_heard("goal")
	GameStateManager.change_state(Enums.InputState.ATTACK_TARGETING)
	_tutor._on_combat_hit(_unit_of(Enums.UnitFaction.ENEMY), _unit_of(Enums.UnitFaction.PLAYER), 3)
	assert_false(_tutor.is_speaking(), "not over the fight")
	GameStateManager.change_state(Enums.InputState.DEFAULT)
	await wait_process_frames(2)
	assert_true(_tutor.is_speaking())
	assert_eq(_tutor.panel().line_on_screen(), "It hit back.")
	_tutor.panel().close()
	await wait_process_frames(2)


func test_a_unit_that_has_acted_is_explained_once_the_board_is_at_rest() -> void:
	CampaignManager.mark_lesson_heard("goal")
	var acted := _unit_of(Enums.UnitFaction.PLAYER)
	acted.can_act = false
	TurnManager._player_units.assign([acted, _unit_of(Enums.UnitFaction.PLAYER)])
	GameStateManager.change_state(Enums.InputState.DEFAULT)
	await wait_process_frames(2)
	assert_not_null(_tutor.panel())
	assert_eq(_tutor.panel().line_on_screen(), "Grey is done.")
	assert_false(_tutor.is_speaking(), "a prompt: the game goes on")


func test_the_players_own_hit_is_not_a_counter() -> void:
	_tutor._on_combat_hit(_unit_of(Enums.UnitFaction.PLAYER), _unit_of(Enums.UnitFaction.ENEMY), 3)
	assert_eq(_tutor._noted, [] as Array[String])


func test_a_turn_that_ends_first_drops_what_was_noted() -> void:
	CampaignManager.mark_lesson_heard("goal")
	_tutor._on_combat_hit(_unit_of(Enums.UnitFaction.ENEMY), _unit_of(Enums.UnitFaction.PLAYER), 3)
	TurnManager.enemy_phase_started.emit()
	TurnManager.player_phase_started.emit(2)
	await wait_process_frames(2)
	assert_false(_tutor.is_speaking(), "the counter is a turn old: it waits for the next one")
	assert_eq(CampaignManager.lessons_heard(), ["goal"] as Array[String])


# =============================================================================
# Silence
# =============================================================================

func test_she_says_nothing_when_turned_off() -> void:
	Settings.tutor_enabled = false
	GameStateManager.change_state(Enums.InputState.UNIT_SELECTED)
	TurnManager.player_phase_started.emit(1)
	await wait_process_frames(2)
	assert_null(_tutor.panel())


func test_she_says_nothing_in_a_campaign_she_was_powered_off_in() -> void:
	CampaignManager.set_tutor_powered_off(true)
	assert_false(_tutor.is_on())
	GameStateManager.change_state(Enums.InputState.UNIT_SELECTED)
	TurnManager.player_phase_started.emit(1)
	await wait_process_frames(2)
	assert_null(_tutor.panel())
	# What a new campaign does to it, and what picking a voice in Options does.
	CampaignManager.set_tutor_powered_off(false)
	GameStateManager.change_state(Enums.InputState.DEFAULT)
	TurnManager.player_phase_started.emit(1)
	await wait_process_frames(2)
	assert_not_null(_tutor.panel(), "she is back")


func test_being_powered_off_is_the_campaigns_and_no_other() -> void:
	CampaignManager.set_tutor_powered_off(true)
	assert_true(CampaignManager.is_tutor_powered_off())
	CampaignManager._current_mission_index = -1
	assert_false(CampaignManager.is_tutor_powered_off(), "no campaign, nothing powered off")


func test_she_says_nothing_outside_a_campaign() -> void:
	CampaignManager._current_mission_index = -1
	GameStateManager.change_state(Enums.InputState.UNIT_SELECTED)
	assert_null(_tutor.panel())


func test_a_battle_ending_silences_her() -> void:
	GameStateManager.change_state(Enums.InputState.UNIT_SELECTED)
	assert_not_null(_tutor.panel())
	TurnManager.battle_ended.emit(true)
	assert_null(_tutor.panel())
	assert_false(_tutor.is_at_rest(), "the battle's scene is not the hub")


# =============================================================================
# Pointing, and Manage Units
# =============================================================================

func test_a_line_lights_its_spot_while_it_is_up() -> void:
	var plus: Control = add_child_autofree(Control.new())
	plus.position = Vector2(20, 10)
	plus.size = Vector2(9, 9)
	Tutor.mark(plus, "stat_plus")
	TurnManager.turn_count = 4
	TurnManager.player_phase_started.emit(4)
	await wait_process_frames(2)
	var box: DialoguePanel = _tutor.panel()
	assert_eq(box.line_on_screen(), "Here.")
	assert_true(box.spot_on_screen().encloses(plus.get_global_rect()), "what she points at is lit")
	box.press()
	assert_eq(box.line_on_screen(), "Then on.")
	assert_false(box.spot_on_screen().has_area(), "a line that points at nothing lets it go")


## Manage Units on screen as the current scene, with `waiting` (if any) holding
## a StatUp to spend. Returns what to put back.
func _open_manage_units(waiting: CharacterData) -> Dictionary:
	var put_back: Dictionary = { "scene": SceneRouter._current_scene }
	if waiting != null:
		put_back["unit"] = waiting
		put_back["stat_ups"] = waiting.available_stat_ups
		waiting.available_stat_ups = waiting.allocated_total() + 1
	_tutor._in_battle = false
	var screen := ManageUnitsScreen.new()
	add_child_autofree(screen)
	put_back["screen"] = screen
	SceneRouter._current_scene = screen
	_tutor._on_scene_changed(screen)
	await wait_process_frames(3)
	return put_back


func _put_back(put_back: Dictionary) -> void:
	SceneRouter._current_scene = put_back["scene"]
	if put_back.has("unit"):
		(put_back["unit"] as CharacterData).available_stat_ups = put_back["stat_ups"]


func test_in_manage_units_a_waiting_statup_is_explained_on_a_unit_that_has_it() -> void:
	var roster: Array[CharacterData] = SquadManager.get_active_roster()
	assert_gt(roster.size(), 1, "a roster to pick from")
	var waiting: CharacterData = roster[1]
	var put_back: Dictionary = await _open_manage_units(waiting)
	assert_true(_tutor.is_at_rest(), "Manage Units is a place to stop and talk")
	assert_true(_tutor.is_speaking())
	assert_eq(_tutor.panel().line_on_screen(), "Spend it.")
	var screen: ManageUnitsScreen = put_back["screen"]
	assert_eq(screen._rail.get_selected_id(), waiting.character_id,
			"the sheet shows a unit with a StatUp, so what she points at is there")
	_put_back(put_back)


func test_in_manage_units_she_waits_for_a_statup() -> void:
	var put_back: Dictionary = await _open_manage_units(null)
	assert_false(_tutor.is_speaking(), "nothing to spend, nothing to explain")
	_put_back(put_back)


# =============================================================================
# The campaign remembers
# =============================================================================

func test_lessons_heard_ride_the_save() -> void:
	CampaignManager.mark_lesson_heard("goal")
	CampaignManager.mark_lesson_heard("goal")
	var saved := CampaignManager.capture_save_state()
	assert_eq(saved["lessons_heard"], ["goal"])
	CampaignManager._lessons_heard.clear()
	CampaignManager.restore_save_state(saved)
	assert_eq(CampaignManager.lessons_heard(), ["goal"] as Array[String])
	CampaignManager.restore_save_state({})
	assert_eq(CampaignManager.lessons_heard(), [] as Array[String], "a save from before the tutor")


func test_being_powered_off_rides_the_save() -> void:
	CampaignManager.set_tutor_powered_off(true)
	var saved := CampaignManager.capture_save_state()
	CampaignManager.set_tutor_powered_off(false)
	CampaignManager.restore_save_state(saved)
	assert_true(CampaignManager.is_tutor_powered_off(), "a loaded game does not switch her back on")
	CampaignManager.restore_save_state({})
	assert_false(CampaignManager._tutor_powered_off, "a save from before the tutor")
