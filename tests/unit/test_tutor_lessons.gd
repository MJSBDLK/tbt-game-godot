## The tutor's script: which lesson fits a moment, what a line says in each
## voice, what makes a script unsound, and that the script the game ships is
## sound and fits its box.
extends GutTest


const LESSONS: Array[Dictionary] = [
	{ "id": "goal", "when": "turn_started", "mission": 1, "turn": 1, "holds": true, "lines": ["Win."] },
	{ "id": "zones", "when": "turn_started", "mission": 1, "turn": 2, "holds": true, "lines": ["Look."] },
	{ "id": "any_turn", "when": "turn_started", "holds": true, "lines": ["Again."] },
	{ "id": "walk", "when": "unit_selected", "lines": [{ "plain": "Walk.", "corpo": "Proceed." }] },
]

const VOICES: Dictionary = { "plain": "Normal", "corpo": "Corpo" }
const SPEAKERS: Dictionary = {
	"robot": { "character": "res://robot.json" },
	"maam": { "character": "res://maam.json", "side": "right" },
}


func _script_of(lessons: Array) -> Dictionary:
	var typed: Array[Dictionary] = []
	typed.assign(lessons)
	return { "voices": VOICES, "speakers": SPEAKERS, "lessons": typed }


func _picked(moment: String, mission: int, turn: int, heard: Array[String] = []) -> String:
	return str(TutorLessons.pick(LESSONS, moment, mission, turn, heard).get("id", ""))


func test_the_first_lesson_that_fits_the_moment_is_picked() -> void:
	assert_eq(_picked("turn_started", 1, 1), "goal")
	assert_eq(_picked("turn_started", 1, 2), "zones", "the turn decides")
	assert_eq(_picked("unit_selected", 1, 1), "walk")
	assert_eq(_picked("targeting", 1, 1), "", "no lesson for that moment")


func test_a_lesson_for_another_mission_or_turn_does_not_fit() -> void:
	assert_eq(_picked("turn_started", 2, 1), "any_turn", "mission 2 skips mission 1's lessons")
	assert_eq(_picked("turn_started", 1, 3), "any_turn")
	assert_eq(_picked("turn_started", 0, 1), "any_turn", "no campaign mission fits none that names one")


func test_a_lesson_heard_is_not_picked_again() -> void:
	assert_eq(_picked("turn_started", 1, 1, ["goal"]), "any_turn", "the next that fits")
	assert_eq(_picked("turn_started", 1, 1, ["goal", "any_turn"]), "")
	assert_eq(_picked("unit_selected", 1, 1, ["walk"]), "")


func test_a_lesson_is_a_prompt_unless_it_holds() -> void:
	assert_true(TutorLessons.holds(LESSONS[0]))
	assert_false(TutorLessons.holds(LESSONS[3]))


# =============================================================================
# A line
# =============================================================================

func test_a_bare_line_is_the_robots_and_the_same_in_every_voice() -> void:
	assert_eq(TutorLessons.speaker_of("Win."), TutorLessons.ROBOT)
	assert_eq(TutorLessons.text_of("Win.", "plain"), "Win.")
	assert_eq(TutorLessons.text_of("Win.", "corpo"), "Win.")


func test_a_line_by_voice_says_that_voices_text() -> void:
	var line: Dictionary = { "plain": "Walk.", "corpo": "Proceed." }
	assert_eq(TutorLessons.speaker_of(line), TutorLessons.ROBOT)
	assert_eq(TutorLessons.text_of(line, "plain"), "Walk.")
	assert_eq(TutorLessons.text_of(line, "corpo"), "Proceed.")
	assert_eq(TutorLessons.text_of(line, "pirate"), "", "nothing for a voice it doesn't have")


func test_someone_elses_line_can_be_for_every_voice_or_for_one() -> void:
	var always: Dictionary = { "who": "maam", "says": "Again?" }
	var corpo_only: Dictionary = { "who": "max", "corpo": "Funnier." }
	assert_eq(TutorLessons.speaker_of(always), "maam")
	assert_eq(TutorLessons.text_of(always, "plain"), "Again?")
	assert_eq(TutorLessons.text_of(corpo_only, "corpo"), "Funnier.")
	assert_eq(TutorLessons.text_of(corpo_only, "plain"), "")


func test_a_choice_offers_voices_and_says_nothing_itself() -> void:
	var choice: Dictionary = { "who": "max", "choose_voice": { "plain": "Talk normal.", "corpo": "Keep it." } }
	assert_eq(TutorLessons.choice_of(choice), { "plain": "Talk normal.", "corpo": "Keep it." })
	assert_eq(TutorLessons.text_of(choice, "plain"), "")
	assert_eq(TutorLessons.choice_of("Win."), {})
	assert_eq(TutorLessons.choice_of({ "plain": "Walk." }), {})


func test_turned_off_only_a_lines_own_off_text_is_said() -> void:
	var parting: Dictionary = { "plain": "Sorry.", "off": "Powering down." }
	assert_eq(TutorLessons.text_of(parting, TutorLessons.OFF), "Powering down.")
	assert_eq(TutorLessons.text_of(parting, "plain"), "Sorry.")
	assert_eq(TutorLessons.text_of("Win.", TutorLessons.OFF), "", "not a line for every voice")
	assert_eq(TutorLessons.text_of({ "who": "maam", "says": "Again?" }, TutorLessons.OFF), "")
	assert_eq(TutorLessons.text_of({ "plain": "Walk." }, TutorLessons.OFF), "")


func test_only_the_lines_with_text_for_the_voice_are_spoken() -> void:
	var lesson: Dictionary = { "lines": [
		"Hello.",
		{ "who": "max", "choose_voice": { "plain": "a", "corpo": "b" } },
		{ "who": "max", "corpo": "Funnier." },
		{ "plain": "Sorry.", "corpo": " " },
	] }
	assert_eq(TutorLessons.spoken_lines(lesson, "plain").size(), 2, "the greeting and the apology")
	assert_eq(TutorLessons.spoken_lines(lesson, "corpo").size(), 2, "a blank text is no text")


func test_a_lines_id_is_its_lesson_its_place_from_one_and_its_voice() -> void:
	var lesson: Dictionary = { "id": "hub_welcome", "lines": [
		"Hello.",
		{ "who": "maam", "exits": "right" },
		{ "plain": "Sorry.", "corpo": "Logged." },
	] }
	assert_eq(TutorLessons.line_id(lesson, 0, "plain"), "hub_welcome.1.plain")
	assert_eq(TutorLessons.line_id(lesson, 2, "corpo"), "hub_welcome.3.corpo",
			"a line that says nothing still counts: the place is the file's")


# =============================================================================
# Stage directions
# =============================================================================

func test_a_line_can_say_how_its_speaker_comes_goes_and_looks() -> void:
	var line: Dictionary = {
			"who": "maam", "says": "Fine.", "enters": "bottom", "exits": "right", "faces": "left" }
	assert_eq(TutorLessons.direction_of(line, "enters"), "bottom")
	assert_eq(TutorLessons.direction_of(line, "exits"), "right")
	assert_eq(TutorLessons.direction_of(line, "faces"), "left")
	assert_eq(TutorLessons.text_of(line, "plain"), "Fine.", "a direction is not a word of the line")
	assert_eq(TutorLessons.direction_of("Welcome.", "enters"), "", "a bare line directs nothing")
	assert_eq(TutorLessons.direction_of({ "plain": "x" }, "exits"), "")


func test_a_line_with_directions_and_no_words_only_moves_its_speaker() -> void:
	assert_true(TutorLessons.is_direction_only({ "who": "maam", "exits": "right" }))
	assert_true(TutorLessons.is_direction_only({ "faces": "left" }), "the robot's own")
	assert_false(TutorLessons.is_direction_only({ "who": "maam", "says": "Bye.", "exits": "right" }))
	assert_false(TutorLessons.is_direction_only({ "who": "maam" }))
	assert_false(TutorLessons.is_direction_only("Bye."))
	var lesson: Dictionary = { "id": "a", "when": "turn_started", "holds": true,
			"lines": ["x", { "who": "maam", "exits": "right" }] }
	assert_eq(TutorLessons.spoken_lines(lesson, "plain").size(), 1, "it is no line to read")
	assert_eq(TutorLessons.problems(_script_of([lesson])), [] as Array[String])


# =============================================================================
# Pointing
# =============================================================================

func test_a_line_can_point_at_a_spot_on_screen() -> void:
	var line: Dictionary = { "plain": "Here.", "corpo": "Here.", "points_at": "stat_plus" }
	assert_eq(TutorLessons.points_at(line), "stat_plus")
	assert_eq(TutorLessons.text_of(line, "plain"), "Here.", "the spot is not a word of the line")
	assert_eq(TutorLessons.points_at({ "plain": "x" }), "", "a line points at nothing unless told")
	assert_eq(TutorLessons.points_at("Here."), "")
	var lesson: Dictionary = { "id": "a", "when": "turn_started", "holds": true, "lines": [line] }
	assert_eq(TutorLessons.problems(_script_of([lesson])), [] as Array[String])


# =============================================================================
# Is a script sound
# =============================================================================

func test_a_sound_script_has_no_problems() -> void:
	assert_eq(TutorLessons.problems(_script_of(LESSONS)), [] as Array[String])


func test_each_fault_in_a_lesson_is_named() -> void:
	var faults: Dictionary = {
		"no lessons were read": [],
		"a lesson has no id": [{ "when": "turn_started", "lines": ["x"] }],
		"two lessons are called 'a'": [
			{ "id": "a", "when": "turn_started", "lines": ["x"] },
			{ "id": "a", "when": "turn_started", "lines": ["y"] },
		],
		"'a' answers no known moment ('sunrise')": [{ "id": "a", "when": "sunrise", "lines": ["x"] }],
		"'a' holds at a moment that can't wait ('targeting')": [
			{ "id": "a", "when": "targeting", "holds": true, "lines": ["x"] }],
		"'a' says nothing in 'plain'": [{ "id": "a", "when": "turn_started", "lines": [] }],
		"'a' says nothing in 'corpo'": [
			{ "id": "a", "when": "turn_started", "holds": true, "lines": [{ "plain": "x" }] }],
		"'a' is a prompt with more than one line in 'plain'": [
			{ "id": "a", "when": "unit_selected", "lines": ["x", { "plain": "y" }] }],
		"'a' is a prompt, and only the robot's own line can be one": [
			{ "id": "a", "when": "unit_selected", "lines": [{ "who": "maam", "says": "x" }] }],
		"'a' has a line by 'cook', who isn't a speaker": [
			{ "id": "a", "when": "turn_started", "holds": true, "lines": [{ "who": "cook", "says": "x" }] }],
		"'a' offers 'pirate', which isn't a voice": [
			{ "id": "a", "when": "turn_started", "holds": true,
				"lines": ["x", { "who": "maam", "choose_voice": { "pirate": "Arr." } }] }],
		"'a' has a line with 'copro', which is no voice and no field": [
			{ "id": "a", "when": "turn_started", "holds": true, "lines": [{ "plain": "x", "copro": "y" }] }],
		"'a' has a line that enters 'top', which it can't": [
			{ "id": "a", "when": "turn_started", "holds": true,
				"lines": [{ "who": "maam", "says": "x", "enters": "top" }] }],
		"'a' has a line that faces 'bottom', which it can't": [
			{ "id": "a", "when": "turn_started", "holds": true,
				"lines": [{ "who": "maam", "says": "x", "faces": "bottom" }] }],
		"'a' is a prompt, and a prompt has no stage to direct": [
			{ "id": "a", "when": "unit_selected", "lines": [{ "plain": "x", "corpo": "y", "exits": "left" }] }],
		"'a' points at 'the_moon', which is no spot on screen": [
			{ "id": "a", "when": "turn_started", "holds": true, "lines": [{ "says": "x", "points_at": "the_moon" }] }],
		"'a' is a prompt, and a prompt has no stage to point from": [
			{ "id": "a", "when": "unit_selected", "lines": [{ "plain": "x", "corpo": "y", "points_at": "stat_plus" }] }],
	}
	for fault: String in faults:
		assert_has(TutorLessons.problems(_script_of(faults[fault])), fault)


func test_a_choice_may_offer_to_turn_her_off() -> void:
	var lessons: Array = [{ "id": "a", "when": "turn_started", "holds": true, "lines": [
		"x",
		{ "who": "maam", "choose_voice": { "plain": "Normal.", "off": "Off." } },
		{ "plain": "y", "corpo": "z", "off": "Bye." },
	] }]
	assert_eq(TutorLessons.problems(_script_of(lessons)), [] as Array[String])


func test_off_cannot_be_a_voice() -> void:
	var typed: Array[Dictionary] = []
	typed.assign(LESSONS)
	var found := TutorLessons.problems({
			"voices": { "plain": "Normal", "off": "Off" }, "speakers": SPEAKERS, "lessons": typed })
	assert_has(found, "a voice can't be called 'off'")


func test_a_speaker_needs_a_character_and_a_real_side() -> void:
	var typed: Array[Dictionary] = []
	typed.assign(LESSONS)
	var found := TutorLessons.problems({ "voices": VOICES, "lessons": typed, "speakers": {
		"robot": { "character": "res://robot.json", "side": "above" },
		"maam": "res://maam.json",
		"max": { "side": "left" },
	} })
	assert_has(found, "the speaker 'robot' stands on 'above', which is no side")
	assert_has(found, "the speaker 'maam' has no character")
	assert_has(found, "the speaker 'max' has no character")


func test_a_speaker_stands_on_the_left_unless_told() -> void:
	TutorLessons._script = _script_of(LESSONS)
	assert_eq(TutorLessons.speaker_side("robot"), "left")
	assert_eq(TutorLessons.speaker_side("maam"), "right")
	assert_eq(TutorLessons.speaker_path("maam"), "res://maam.json")
	# Empty: the next reader loads the shipped script again.
	TutorLessons._script = {}


func test_a_script_needs_voices_and_the_robot() -> void:
	var typed: Array[Dictionary] = []
	typed.assign(LESSONS)
	var found := TutorLessons.problems({ "voices": {}, "speakers": {}, "lessons": typed })
	assert_has(found, "no voices are declared")
	assert_has(found, "the speakers don't include 'robot'")


# =============================================================================
# The script the game ships
# =============================================================================

func test_the_shipped_script_is_sound() -> void:
	assert_eq(TutorLessons.problems(TutorLessons.read(TutorLessons.PATH)), [] as Array[String])


func test_every_shipped_speaker_is_a_character() -> void:
	var speakers: Dictionary = TutorLessons.read(TutorLessons.PATH)["speakers"]
	for who: String in speakers:
		assert_not_null(CharacterDataLoader.load_character(str(speakers[who]["character"])),
				"'%s' has no character behind it" % who)


func test_every_shipped_line_fits_the_box_and_the_font() -> void:
	var script := TutorLessons.read(TutorLessons.PATH)
	# A lesson that holds is set on the stage's wide box, a prompt in an aside.
	var stage_label := DialoguePanel.text_label(DialoguePanel.STAGE_TEXT_WIDTH)
	var aside_label := DialoguePanel.text_label(DialoguePanel.ASIDE_TEXT_WIDTH)
	add_child_autofree(stage_label)
	add_child_autofree(aside_label)
	for lesson: Dictionary in script["lessons"]:
		var label: GlowLabel = stage_label if TutorLessons.holds(lesson) else aside_label
		for line: Variant in lesson["lines"]:
			for voice: String in script["voices"].keys() + [TutorLessons.OFF]:
				var text := TutorLessons.text_of(line, voice)
				label.text = text
				assert_lte(label.get_line_count(), DialoguePanel.TEXT_ROWS,
						"%s (%s): \"%s\" wraps past the box" % [lesson["id"], voice, text])
				_assert_the_font_has(text, str(lesson["id"]))
			var options := TutorLessons.choice_of(line)
			for option: String in options:
				var said: String = str(options[option])
				# A button's text doesn't wrap: 4 px of margin each side.
				assert_lte(UIManager.font_8px.get_string_size(said, HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x,
						float(DialoguePanel.STAGE_TEXT_WIDTH - 8), "%s: the option \"%s\" is too long" % [lesson["id"], said])
				_assert_the_font_has(said, str(lesson["id"]))


func test_every_shipped_line_id_is_in_the_font() -> void:
	var script := TutorLessons.read(TutorLessons.PATH)
	for lesson: Dictionary in script["lessons"]:
		for voice: String in script["voices"].keys() + [TutorLessons.OFF]:
			var id := TutorLessons.line_id(lesson, 0, voice)
			_assert_the_font_has(id, id)


func _assert_the_font_has(text: String, lesson_id: String) -> void:
	for character: String in text:
		assert_true(UIManager.font_8px.has_char(character.unicode_at(0)),
				"%s: the font has no '%s'" % [lesson_id, character])
