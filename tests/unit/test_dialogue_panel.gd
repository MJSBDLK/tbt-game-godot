## DialoguePanel: dialogue on screen. On the stage, a press finishes the line
## being typed and the next moves on, a choice waits for one of its options,
## and the speakers stand on their sides, the one speaking lit. An aside takes
## no press at all.
extends GutTest


const CHOICE: Dictionary = { "plain": "Talk normal.", "corpo": "Keep it on corpo mode." }
const STATIC_LINE: String = "Thank you for your pre###### I'm the ship's robot."

var _motion_before: bool = true
var _line_ids_before: bool = true
var _robot: CharacterData = null
var _maam: CharacterData = null
var _max: CharacterData = null


func before_all() -> void:
	_robot = CharacterDataLoader.load_character("res://data/characters/robot.json")
	_maam = CharacterDataLoader.load_character("res://data/characters/maam.json")
	_max = CharacterDataLoader.load_character("res://data/characters/spaceman.json")


func before_each() -> void:
	_motion_before = Settings.ui_motion_enabled
	Settings.ui_motion_enabled = true
	_line_ids_before = DebugConfig.debug_dialogue_line_ids
	DebugConfig.debug_dialogue_line_ids = true


func after_each() -> void:
	Settings.ui_motion_enabled = _motion_before
	DebugConfig.debug_dialogue_line_ids = _line_ids_before


func _panel(holds: bool) -> DialoguePanel:
	var panel := DialoguePanel.new()
	add_child_autofree(panel)
	panel.open(holds)
	return panel


## A stage on a HUD canvas of a real size, laid out. GUT's own window is
## 64 px square, which no stage fits.
func _laid_out_stage() -> DialoguePanel:
	var canvas: Control = add_child_autofree(Control.new())
	canvas.size = Vector2(853, 360)
	var panel := DialoguePanel.new()
	canvas.add_child(panel)
	panel.open(true)
	await wait_process_frames(2)
	return panel


func _action(action: StringName) -> InputEventAction:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	return event


# =============================================================================
# A line
# =============================================================================

func test_a_press_finishes_the_line_and_the_next_moves_on() -> void:
	var panel := _panel(true)
	watch_signals(panel)
	panel.say(_robot, "A line long enough to type.")
	assert_true(panel.is_typing(), "the line types out")
	panel.press()
	assert_false(panel.is_typing(), "a press shows the rest of it")
	assert_eq(panel.line_on_screen(), "A line long enough to type.", "and stays on that line")
	assert_signal_not_emitted(panel, "moved_on")
	panel.press()
	assert_signal_emitted_with_parameters(panel, "moved_on", [""])


func test_without_motion_each_press_moves_on() -> void:
	Settings.ui_motion_enabled = false
	var panel := _panel(true)
	watch_signals(panel)
	panel.say(_robot, "One.")
	assert_false(panel.is_typing())
	panel.press()
	assert_signal_emit_count(panel, "moved_on", 1)


func test_the_stage_takes_the_whole_screen_and_the_accept_key() -> void:
	var panel := _panel(true)
	watch_signals(panel)
	panel.say(_robot, "One.")
	assert_eq(panel.mouse_filter, Control.MOUSE_FILTER_STOP, "a click anywhere is a press")
	assert_eq(panel.size, panel.get_parent_area_size(), "anywhere: the root fills its host")
	panel._input(_action(&"ui_accept"))
	panel._input(_action(&"ui_accept"))
	assert_signal_emit_count(panel, "moved_on", 1, "one press finished the line, the next moved on")


func test_closing_lets_the_host_go_once() -> void:
	var panel := _panel(true)
	watch_signals(panel)
	panel.say(_robot, "One.")
	panel.close()
	panel.close()
	assert_signal_emit_count(panel, "moved_on", 1)
	assert_true(panel.is_closed())
	panel.press()
	assert_signal_emit_count(panel, "moved_on", 1, "a closed box takes no press")


# =============================================================================
# An aside
# =============================================================================

func test_an_aside_takes_no_press_and_lets_clicks_through() -> void:
	var panel := _panel(false)
	watch_signals(panel)
	panel.say(_robot, "Pick a tile.")
	assert_eq(panel.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	panel.press()
	panel._input(_action(&"ui_accept"))
	assert_true(panel.is_typing(), "still typing: nothing skipped it")
	assert_signal_not_emitted(panel, "moved_on")


func test_an_aside_is_a_small_box_with_no_stage() -> void:
	var panel := _panel(false)
	panel.say(_robot, "Pick a tile.")
	assert_true(panel._standing.is_empty(), "nobody stands: the board stays in view")
	assert_null(panel._name, "her head-shot is enough: no name row")
	assert_eq(panel._text.custom_minimum_size.x, float(DialoguePanel.ASIDE_TEXT_WIDTH))
	assert_eq(panel.speaker_on_screen(), _robot)


# =============================================================================
# Static
# =============================================================================

func test_static_is_redrawn_and_the_rest_of_the_line_is_not() -> void:
	var drawn := DialoguePanel.crackled(STATIC_LINE)
	assert_eq(drawn.length(), STATIC_LINE.length())
	for index: int in STATIC_LINE.length():
		if STATIC_LINE[index] == DialoguePanel.STATIC_MARK:
			assert_true(DialoguePanel.STATIC_GLYPHS.contains(drawn[index]), "static at %d" % index)
		else:
			assert_eq(drawn[index], STATIC_LINE[index])


func test_every_static_glyph_is_as_wide_as_its_mark() -> void:
	var font: Font = UIManager.font_8px
	var mark_width: float = font.get_string_size(DialoguePanel.STATIC_MARK, HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x
	for glyph: String in DialoguePanel.STATIC_GLYPHS:
		assert_true(font.has_char(glyph.unicode_at(0)), "the font has no '%s'" % glyph)
		assert_eq(font.get_string_size(glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x, mark_width,
				"'%s' would rewrap the line" % glyph)


func test_a_line_with_static_crackles_while_it_is_up() -> void:
	var panel := _panel(true)
	panel.say(_robot, STATIC_LINE)
	assert_true(panel.is_processing())
	panel._text.visible_characters = 5
	panel._static_step = -1
	panel._process(0.0)
	assert_eq(panel._text.text.length(), STATIC_LINE.length(), "redrawn, the same length")
	assert_eq(panel._text.visible_characters, 5, "the typing keeps its place")
	assert_eq(panel.line_on_screen(), STATIC_LINE, "the host's line is what is reported")
	panel.say(_robot, "No static here.")
	assert_false(panel.is_processing(), "a plain line stands still")


func test_static_stands_still_without_motion() -> void:
	Settings.ui_motion_enabled = false
	var panel := _panel(true)
	panel.say(_robot, STATIC_LINE)
	assert_false(panel.is_processing())
	assert_eq(panel._text.text, STATIC_LINE)


# =============================================================================
# Who is speaking
# =============================================================================

func test_a_speaker_takes_their_side_of_the_stage_and_the_name_row() -> void:
	Settings.ui_motion_enabled = false
	var panel := _panel(true)
	panel.say(_robot, "Welcome aboard.", DialoguePanel.StageSide.LEFT)
	assert_eq(panel.speaker_on_screen(), _robot)
	assert_eq(panel._name.text, "ROBOT")
	assert_eq(panel.standing_on(DialoguePanel.StageSide.LEFT), _robot)
	assert_null(panel.standing_on(DialoguePanel.StageSide.RIGHT), "nobody has stood there yet")
	assert_eq(panel.figure_of(_robot).hd_texture,
			CharacterPortrait.hd_art_for(_robot, DialoguePanel.FIGURE_REGION), "her dialogue line art")


func test_the_one_speaking_is_lit_and_the_listener_stays_dimmed() -> void:
	var panel := _panel(true)
	panel.say(_robot, "Welcome aboard.", DialoguePanel.StageSide.LEFT)
	panel.say(_maam, "Again?", DialoguePanel.StageSide.RIGHT)
	assert_eq(panel._name.text, "MA'AM")
	assert_eq(panel.standing_on(DialoguePanel.StageSide.LEFT), _robot, "she stays on the stage")
	assert_eq(panel.figure_of(_maam).art_modulate, Color.WHITE)
	assert_eq(panel.figure_of(_robot).art_modulate, DialoguePanel.LISTENER_TINT)
	panel.say(_robot, "Logged.", DialoguePanel.StageSide.LEFT)
	assert_eq(panel.figure_of(_robot).art_modulate, Color.WHITE)
	assert_eq(panel.figure_of(_maam).art_modulate, DialoguePanel.LISTENER_TINT)


func test_someone_who_comes_on_without_a_line_listens() -> void:
	var panel := _panel(true)
	panel.say(_robot, "Welcome aboard.", DialoguePanel.StageSide.LEFT)
	panel.enter(_maam, DialoguePanel.StageSide.RIGHT)
	assert_eq(panel.figure_of(_maam).art_modulate, DialoguePanel.LISTENER_TINT)
	assert_eq(panel.figure_of(_robot).art_modulate, Color.WHITE, "the floor is still hers")


func test_a_new_speaker_sends_off_whoever_stood_on_their_side() -> void:
	var panel := _panel(true)
	panel.say(_maam, "Again?", DialoguePanel.StageSide.RIGHT)
	var leaving: DialoguePanel.Figure = panel.figure_of(_maam)
	panel.say(_max, "It's funnier.", DialoguePanel.StageSide.RIGHT)
	assert_eq(panel.standing_on(DialoguePanel.StageSide.RIGHT), _max)
	assert_null(panel.figure_of(_maam), "she no longer stands")
	assert_eq(leaving.edge, DialoguePanel.StageEdge.RIGHT, "off the way she came")
	assert_true(leaving.slide.is_running(), "sliding out, then gone")


func test_every_speaker_of_the_tutors_has_a_dialogue_crop() -> void:
	for speaker: CharacterData in [_robot, _maam, _max]:
		assert_true(speaker.lineart_atlases.has(DialoguePanel.FIGURE_REGION),
				"%s could not stand" % speaker.character_name)


func test_a_speaker_with_no_dialogue_crop_is_named_but_does_not_stand() -> void:
	var stranger := CharacterData.new()
	stranger.character_name = "Stranger"
	var panel := _panel(true)
	panel.say(stranger, "Hello.", DialoguePanel.StageSide.RIGHT)
	assert_eq(panel._name.text, "STRANGER")
	assert_null(panel.standing_on(DialoguePanel.StageSide.RIGHT))


# =============================================================================
# A figure's size
# =============================================================================

func test_a_figure_is_its_arts_own_size_times_the_characters_scale() -> void:
	var crop: Texture2D = CharacterPortrait.hd_art_for(_maam, DialoguePanel.FIGURE_REGION)
	assert_eq(DialoguePanel.figure_size(_maam),
			(crop.get_size() * _maam.lineart_scale * DialoguePanel.ART_SCALE).round())
	var larger: CharacterData = _maam.duplicate()
	larger.lineart_scale = _maam.lineart_scale * 2.0
	assert_almost_eq(DialoguePanel.figure_size(larger).y, DialoguePanel.figure_size(_maam).y * 2.0, 1.0,
			"the scale decides the size: the crop only decides what shows")
	var panel := _panel(true)
	panel.enter(larger, DialoguePanel.StageSide.RIGHT)
	assert_eq(panel.figure_of(larger).size, DialoguePanel.figure_size(larger))


func test_the_scale_and_the_facing_are_read_from_the_characters_file() -> void:
	var data: Dictionary = JSON.parse_string(
			FileAccess.get_file_as_string("res://data/characters/maam.json"))
	data["lineartScale"] = 1.5
	data["lineartFaces"] = "right"
	var path := "user://__dialogue_scale_test.json"
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(data))
	file.close()
	var read: CharacterData = CharacterDataLoader.load_character(path)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	assert_eq(read.lineart_scale, 1.5)
	assert_true(read.lineart_faces_right)
	assert_eq(_maam.lineart_scale, 1.0)
	assert_false(_maam.lineart_faces_right, "the drawing faces left")


# =============================================================================
# Where the figures stand, and how they come and go
# =============================================================================

func test_a_figure_stands_on_its_mark_with_its_bottom_on_the_box() -> void:
	Settings.ui_motion_enabled = false
	var panel: DialoguePanel = await _laid_out_stage()
	panel.enter(_robot, DialoguePanel.StageSide.LEFT)
	panel.enter(_maam, DialoguePanel.StageSide.RIGHT)
	var box: Rect2 = panel._box.get_global_rect()
	var left: Rect2 = panel.figure_of(_robot).get_global_rect()
	var right: Rect2 = panel.figure_of(_maam).get_global_rect()
	assert_almost_eq(left.end.y, box.position.y, 0.5, "standing on the box")
	assert_almost_eq(right.end.y, box.position.y, 0.5)
	assert_almost_eq(left.get_center().x, box.position.x + DialoguePanel.MARK_INSET, 1.0)
	assert_almost_eq(right.get_center().x, box.end.x - DialoguePanel.MARK_INSET, 1.0)


func test_a_figure_slides_on_from_the_edge_on_its_own_side() -> void:
	var panel: DialoguePanel = await _laid_out_stage()
	panel.enter(_robot, DialoguePanel.StageSide.LEFT)
	panel.enter(_maam, DialoguePanel.StageSide.RIGHT)
	var robot: DialoguePanel.Figure = panel.figure_of(_robot)
	var maam: DialoguePanel.Figure = panel.figure_of(_maam)
	assert_eq(robot.edge, DialoguePanel.StageEdge.LEFT)
	assert_eq(maam.edge, DialoguePanel.StageEdge.RIGHT)
	assert_eq(robot.off, 1.0, "out of sight as the slide starts")
	assert_true(robot.slide.is_running())
	assert_lte(robot.get_global_rect().end.x, 0.0, "past the screen's left edge")
	assert_gte(maam.get_global_rect().position.x, 853.0, "past its right")
	panel._set_off(0.0, robot)
	assert_almost_eq(robot.get_global_rect().get_center().x,
			panel._box.get_global_rect().position.x + DialoguePanel.MARK_INSET, 1.0, "the slide ends on the mark")


func test_a_figure_can_rise_from_the_bottom_behind_the_box() -> void:
	var panel: DialoguePanel = await _laid_out_stage()
	panel.enter(_max, DialoguePanel.StageSide.RIGHT, DialoguePanel.StageEdge.BOTTOM)
	var figure: DialoguePanel.Figure = panel.figure_of(_max)
	var box: Rect2 = panel._box.get_global_rect()
	assert_almost_eq(figure.get_global_rect().position.y, box.position.y, 0.5,
			"its whole height below the box's top edge")
	assert_almost_eq(figure.get_global_rect().get_center().x, box.end.x - DialoguePanel.MARK_INSET, 1.0,
			"already over its mark")
	assert_eq(figure.clip_to, panel._figure_area, "and cut off there: HD art draws over the box")
	assert_almost_eq(panel._figure_area.get_global_rect().end.y, box.position.y, 0.5)


func test_leaving_slides_off_and_frees_the_figure() -> void:
	var panel: DialoguePanel = await _laid_out_stage()
	panel.enter(_maam, DialoguePanel.StageSide.RIGHT)
	var figure: DialoguePanel.Figure = panel.figure_of(_maam)
	panel._set_off(0.0, figure)
	panel.leave(_maam, DialoguePanel.StageEdge.BOTTOM)
	assert_null(panel.standing_on(DialoguePanel.StageSide.RIGHT), "the side is free at once")
	assert_eq(figure.edge, DialoguePanel.StageEdge.BOTTOM)
	assert_true(figure.slide.is_running())
	assert_false(figure.is_queued_for_deletion(), "still sliding")
	figure.slide.custom_step(DialoguePanel.SLIDE_SECONDS + 0.1)
	assert_eq(figure.off, 1.0)
	assert_true(figure.is_queued_for_deletion(), "gone once it is out of sight")


func test_without_motion_figures_appear_and_go_at_once() -> void:
	Settings.ui_motion_enabled = false
	var panel: DialoguePanel = await _laid_out_stage()
	panel.enter(_maam, DialoguePanel.StageSide.RIGHT)
	var figure: DialoguePanel.Figure = panel.figure_of(_maam)
	assert_eq(figure.off, 0.0)
	assert_null(figure.slide)
	panel.leave(_maam)
	assert_true(figure.is_queued_for_deletion())


func test_entering_where_they_already_stand_changes_nothing() -> void:
	var panel := _panel(true)
	panel.enter(_maam, DialoguePanel.StageSide.RIGHT)
	var figure: DialoguePanel.Figure = panel.figure_of(_maam)
	panel.enter(_maam, DialoguePanel.StageSide.RIGHT, DialoguePanel.StageEdge.BOTTOM)
	assert_eq(panel.figure_of(_maam), figure)
	assert_eq(figure.edge, DialoguePanel.StageEdge.RIGHT)


# =============================================================================
# The way a figure faces
# =============================================================================

func test_everyone_faces_the_middle_of_the_stage_unless_told() -> void:
	var panel := _panel(true)
	panel.enter(_robot, DialoguePanel.StageSide.LEFT)
	panel.enter(_maam, DialoguePanel.StageSide.RIGHT)
	assert_true(panel.figure_of(_robot).flip_h, "drawn facing left, on the left: mirrored to look in")
	assert_false(panel.figure_of(_maam).flip_h, "drawn facing left, on the right: as drawn")


func test_a_drawing_that_faces_right_is_mirrored_the_other_way() -> void:
	var facing_right: CharacterData = _maam.duplicate()
	facing_right.lineart_faces_right = true
	var panel := _panel(true)
	panel.enter(facing_right, DialoguePanel.StageSide.RIGHT)
	assert_true(panel.figure_of(facing_right).flip_h)
	panel.enter(facing_right, DialoguePanel.StageSide.LEFT)
	assert_false(panel.figure_of(facing_right).flip_h)


func test_a_figure_told_to_face_a_way_keeps_facing_it() -> void:
	var panel := _panel(true)
	panel.enter(_maam, DialoguePanel.StageSide.RIGHT)
	panel.face(_maam, DialoguePanel.Facing.RIGHT)
	assert_true(panel.figure_of(_maam).flip_h, "her back to the stage")
	panel.say(_robot, "Hello.", DialoguePanel.StageSide.LEFT)
	panel.say(_maam, "Hm.", DialoguePanel.StageSide.RIGHT)
	assert_true(panel.figure_of(_maam).flip_h, "still turned away, lines later")
	panel.face(_maam, DialoguePanel.Facing.CENTER)
	assert_false(panel.figure_of(_maam).flip_h)


# =============================================================================
# A choice
# =============================================================================

func test_a_choice_waits_for_one_of_its_options() -> void:
	var panel := _panel(true)
	watch_signals(panel)
	panel.offer(_max, CHOICE, DialoguePanel.StageSide.RIGHT)
	assert_true(panel.is_offering())
	assert_eq(panel.options_on_screen(), CHOICE)
	assert_eq(panel.speaker_on_screen(), _max, "the one choosing stands and is named")
	assert_eq(panel.line_on_screen(), "", "the options stand where the words were")
	panel.press()
	panel._input(_action(&"ui_cancel"))
	assert_signal_not_emitted(panel, "moved_on", "no press and no backing out skips a choice")

	(panel._option_buttons["corpo"] as Button).pressed.emit()
	assert_signal_emitted_with_parameters(panel, "moved_on", ["corpo"])
	assert_false(panel.is_offering(), "the options are gone")
	panel.choose("plain")
	assert_signal_emit_count(panel, "moved_on", 1, "one answer")


func test_a_choice_holds_focus_and_gives_it_back() -> void:
	var underneath: Button = add_child_autofree(Button.new())
	underneath.grab_focus()
	var panel := _panel(true)
	panel.offer(_max, CHOICE)
	var first: Button = panel._option_buttons["plain"]
	var last: Button = panel._option_buttons["corpo"]
	assert_eq(get_viewport().gui_get_focus_owner(), first, "a key lands on the first option")
	assert_eq(first.get_node(first.focus_neighbor_top), last, "up from the first wraps to the last")
	assert_eq(last.get_node(last.focus_neighbor_bottom), first)
	assert_eq(first.get_node(first.focus_neighbor_left), first, "sideways goes nowhere")
	panel.choose("plain")
	assert_eq(get_viewport().gui_get_focus_owner(), underneath, "back where focus was")


func test_three_options_stand_in_the_room_the_words_had() -> void:
	var panel := _panel(true)
	var box: Control = panel._box
	panel.say(_robot, "One.")
	await wait_process_frames(2)
	var height_with_words: float = box.size.y
	panel.offer(_max, { "plain": "Talk normal.", "corpo": "Keep it.", "off": "Power it off." })
	await wait_process_frames(2)
	assert_eq(box.size.y, height_with_words, "the box doesn't jump for a choice")
	panel.choose("off")
	panel.say(_robot, "Two.")
	await wait_process_frames(2)
	assert_eq(box.size.y, height_with_words)


func test_a_line_after_a_choice_puts_the_words_back() -> void:
	var panel := _panel(true)
	panel.offer(_max, CHOICE)
	panel.choose("corpo")
	panel.say(_robot, "Logged.")
	assert_eq(panel.line_on_screen(), "Logged.")
	assert_false(panel._options.visible)
	assert_true(panel._words.visible)


# =============================================================================
# Line IDs
# =============================================================================

func test_a_line_id_shows_on_the_stages_name_row_through_a_choice() -> void:
	var panel := _panel(true)
	panel.tag_line("voices.3.plain")
	panel.offer(_max, CHOICE)
	assert_eq(panel._line_tag.text, "voices.3.plain")
	assert_eq(panel._line_tag.get_parent(), panel._name.get_parent(), "beside the speaker's name")
	assert_true(panel._line_tag.is_visible_in_tree(), "the options don't hide it")
	panel.choose("plain")
	panel.tag_line("voices.5.plain")
	panel.say(_robot, "Sorry.")
	assert_eq(panel._line_tag.text, "voices.5.plain")


func test_an_asides_line_id_is_a_row_under_its_words() -> void:
	var panel := _panel(false)
	panel.tag_line("walk.1.corpo")
	panel.say(_robot, "Select an approved tile.")
	assert_eq(panel._line_tag.text, "walk.1.corpo")
	var column: Node = panel._words.get_parent()
	assert_eq(panel._line_tag.get_parent(), column)
	assert_gt(panel._line_tag.get_index(), panel._words.get_index(), "under the words")


func test_with_the_flag_off_no_line_id_is_built() -> void:
	DebugConfig.debug_dialogue_line_ids = false
	for holds: bool in [true, false]:
		var panel := _panel(holds)
		panel.tag_line("walk.1.plain")
		panel.say(_robot, "Pick a tile.")
		assert_null(panel._line_tag, "holds: %s" % holds)


# =============================================================================
# Where the stage sits
# =============================================================================

func test_the_box_sits_over_the_bottom_clear_of_the_hint_bars_row() -> void:
	var panel: DialoguePanel = await _laid_out_stage()
	var box: Rect2 = panel._box.get_global_rect()
	var whole: Rect2 = panel.get_global_rect()
	assert_almost_eq(box.end.y, whole.end.y - DialoguePanel.STAGE_BOTTOM_MARGIN, 0.5)
	assert_almost_eq(box.get_center().x, whole.get_center().x, 1.0, "centered, whatever the canvas's width")
	assert_almost_eq(panel._figure_area.get_global_rect().size.x, whole.size.x, 0.5,
			"the figures' room is the screen's whole width: they slide in from its edges")


# =============================================================================
# Pointing
# =============================================================================

## A Control at `rect` beside the stage, in `group`.
func _spot(panel: DialoguePanel, rect: Rect2, group: StringName) -> Control:
	var control := Control.new()
	panel.get_parent().add_child(control)
	control.position = rect.position
	control.size = rect.size
	control.add_to_group(group)
	return control


func test_the_stage_dims_everything_until_it_points() -> void:
	var panel: DialoguePanel = await _laid_out_stage()
	assert_false(panel.spot_on_screen().has_area())


func test_pointing_lights_what_is_showing_in_the_group_ringed_a_little_out() -> void:
	var panel: DialoguePanel = await _laid_out_stage()
	_spot(panel, Rect2(100, 40, 9, 9), &"test_spot")
	_spot(panel, Rect2(100, 60, 9, 9), &"test_spot")
	_spot(panel, Rect2(300, 200, 9, 9), &"test_spot").visible = false
	panel.point_at(&"test_spot")
	var margin: int = DialoguePanel.SPOT_MARGIN
	assert_eq(panel.spot_on_screen(), Rect2(100 - margin, 40 - margin, 9 + margin * 2, 29 + margin * 2),
			"both showing, together; the hidden one is left out")


func test_the_spot_follows_what_it_lights() -> void:
	var panel: DialoguePanel = await _laid_out_stage()
	var spot := _spot(panel, Rect2(100, 40, 9, 9), &"test_spot")
	panel.point_at(&"test_spot")
	spot.position = Vector2(200, 80)
	await wait_process_frames(1)
	var margin: int = DialoguePanel.SPOT_MARGIN
	assert_eq(panel.spot_on_screen().position, Vector2(200 - margin, 80 - margin),
			"a screen that lays out or rebuilds moves it")


func test_pointing_at_nothing_puts_the_whole_dim_back() -> void:
	var panel: DialoguePanel = await _laid_out_stage()
	_spot(panel, Rect2(100, 40, 9, 9), &"test_spot")
	panel.point_at(&"test_spot")
	panel.point_at(&"")
	assert_false(panel.spot_on_screen().has_area())


func test_a_group_with_nothing_showing_lights_nothing() -> void:
	var hidden: Control = add_child_autofree(Control.new())
	hidden.size = Vector2(9, 9)
	hidden.visible = false
	assert_false(DialoguePanel.spot_of([hidden] as Array[Node], Rect2()).has_area())
	assert_false(DialoguePanel.spot_of([] as Array[Node], Rect2()).has_area())


func test_a_figure_over_the_spot_steps_off_the_stage_until_it_goes() -> void:
	Settings.ui_motion_enabled = false
	var panel: DialoguePanel = await _laid_out_stage()
	panel.enter(_robot, DialoguePanel.StageSide.LEFT)
	panel.enter(_maam, DialoguePanel.StageSide.RIGHT)
	var robot: DialoguePanel.Figure = panel.figure_of(_robot)
	var maam: DialoguePanel.Figure = panel.figure_of(_maam)
	_spot(panel, Rect2(robot.get_global_rect().get_center(), Vector2(4, 4)), &"test_spot")
	panel.point_at(&"test_spot")
	assert_true(robot.aside, "line art draws over the HUD: she makes way")
	assert_eq(robot.off, 1.0, "off the stage")
	assert_false(maam.aside, "nobody else moves")
	assert_eq(maam.off, 0.0)
	panel.point_at(&"")
	assert_false(robot.aside)
	assert_eq(robot.off, 0.0, "back on her mark")


func test_someone_entering_over_the_spot_waits_off_the_stage() -> void:
	Settings.ui_motion_enabled = false
	var panel: DialoguePanel = await _laid_out_stage()
	panel.enter(_robot, DialoguePanel.StageSide.LEFT)
	var mark: Rect2 = panel.figure_of(_robot).get_global_rect()
	panel.leave(_robot)
	_spot(panel, Rect2(mark.get_center(), Vector2(4, 4)), &"test_spot")
	panel.point_at(&"test_spot")
	Settings.ui_motion_enabled = true
	panel.enter(_robot, DialoguePanel.StageSide.LEFT)
	var robot: DialoguePanel.Figure = panel.figure_of(_robot)
	assert_true(robot.aside)
	assert_eq(robot.off, 1.0)
	assert_null(robot.slide, "no slide on only to slide off")


func test_while_the_stage_is_up_only_its_own_hd_art_shows() -> void:
	var portrait: HDPortraitSlot = add_child_autofree(HDPortraitSlot.new())
	assert_true(portrait._shows())
	var panel: DialoguePanel = await _laid_out_stage()
	assert_false(portrait._shows(), "HD art draws above the HUD: it would cover the box")
	panel.enter(_robot, DialoguePanel.StageSide.LEFT)
	assert_true(panel.figure_of(_robot)._shows(), "the stage's own figures do show")
	panel.get_parent().free()
	assert_false(HDPortraitSlot.stage_up)
	assert_true(portrait._shows(), "back once the stage is gone")
