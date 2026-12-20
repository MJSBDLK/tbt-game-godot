## Dialogue on screen: who is speaking and what they say. A host (Tutor)
## feeds it one line at a time. It has two forms:
##
##   open(true)   THE STAGE, visual-novel style. The game waits. The scene
##                dims and the speakers stand left and right in their full-res
##                line art on a wide box, the one speaking lit and the other
##                dimmed. The whole screen is the press target (the host
##                holds InputState.DIALOGUE).
##                enter / leave / face are its stage directions: a figure
##                slides on or off from the left, the right or the bottom,
##                and is mirrored to look where the scene wants.
##   open(false)  AN ASIDE. A small box at the top with the speaker's
##                head-shot. It takes no input and clicks pass through: a
##                line beside something the player is in the middle of.
##
##   say(speaker, text, side)      types a line. On the stage, a press finishes
##                                 the typing and the next emits moved_on("").
##                                 A speaker not standing yet enters first.
##                                 A '#' in the text is static: it crackles
##                                 while the line is up.
##   offer(speaker, options, side) the speaker's options, id → what they say.
##                                 Picking one emits moved_on(id). There is no
##                                 backing out. The stage only.
##   close()                       ends it from outside. Emits moved_on("")
##                                 once, so a host awaiting the box is let go.
##   point_at(group)               the stage's dim spares one spot of the scene:
##                                 the Controls in `group` that are showing,
##                                 ringed in the NOTICE border ("look here, it's
##                                 not a button"). It follows them while lit. A
##                                 figure standing over it steps off the stage
##                                 until it goes. An empty group lights none.
##   tag_line(id)                  the line's ID, for playtest reports. Shown
##                                 small in the box's corner (the stage's name
##                                 row; a row under an aside's words) while
##                                 DebugConfig.debug_dialogue_line_ids is on.
##                                 It stays until tagged again.
##
## A figure is the character's "dialogue" crop of their line art
## (lineartAtlases); a character with none is named but doesn't stand. Its
## size is the art's own size times the character's lineart_scale (ART_SCALE),
## whatever the crop: the pages come in at any size, the scale evens them out.
## It faces the middle of the stage unless told, mirrored when the drawing
## faces the other way (lineart_faces_right).
## The stage sits over the bottom of the screen, clear of the hint bar's row.
## While it does, HD art that isn't on it is hidden (HDPortraitSlot.stage_up):
## it would draw over the box.
## The aside sits top-center: the info panels own the sides.
##
## On the stage the box takes every press in _input, ahead of whatever has
## focus underneath (a hub entry would otherwise take the same press).
class_name DialoguePanel
extends Control


signal moved_on(choice: String)

## Where a speaker stands on the stage.
enum StageSide { LEFT, RIGHT }
## Where a figure slides on from, or off to. NEAREST is the screen edge on
## its own side.
enum StageEdge { NEAREST, LEFT, RIGHT, BOTTOM }
## Which way a figure looks. CENTER, toward the middle of the stage, is how
## everyone stands unless told.
enum Facing { CENTER, LEFT, RIGHT }


## One speaker's line art on the stage.
class Figure extends HDPortraitSlot:
	var character: CharacterData = null
	var side: StageSide = StageSide.LEFT
	var facing: Facing = Facing.CENTER
	## The edge it slides on from or off to, and how far off it is: 1 is out
	## of sight, 0 is on its mark.
	var edge: StageEdge = StageEdge.LEFT
	var off: float = 0.0
	var slide: Tween = null
	## Off the stage while the spot it would cover is lit.
	var aside: bool = false


## The scene's dim, with a hole where the stage points (point_at).
class Spotlight extends Control:
	signal hole_moved
	## The group whose showing Controls are the spot. Empty: no hole.
	var group: StringName = &""
	## In this Control's own space. No area: no hole.
	var hole: Rect2 = Rect2()

	func _ready() -> void:
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_process(false)

	func aim(at: StringName) -> void:
		group = at
		set_process(not group.is_empty())
		_process(0.0)

	## A spot moves when its screen lays out or rebuilds: found anew each frame.
	func _process(_delta: float) -> void:
		var found := Rect2()
		if not group.is_empty():
			found = DialoguePanel.spot_of(get_tree().get_nodes_in_group(group),
					get_global_rect()).intersection(Rect2(Vector2.ZERO, size))
		if found == hole:
			return
		hole = found
		queue_redraw()
		hole_moved.emit()

	func _draw() -> void:
		if not hole.has_area():
			draw_rect(Rect2(Vector2.ZERO, size),
					GameColors.with_alpha(Color.BLACK, DialoguePanel.SCENE_DIM))
			return
		var dim := GameColors.with_alpha(Color.BLACK, DialoguePanel.SPOT_DIM)
		draw_rect(Rect2(0, 0, size.x, hole.position.y), dim)
		draw_rect(Rect2(0, hole.end.y, size.x, size.y - hole.end.y), dim)
		draw_rect(Rect2(0, hole.position.y, hole.position.x, hole.size.y), dim)
		draw_rect(Rect2(hole.end.x, hole.position.y, size.x - hole.end.x, hole.size.y), dim)
		draw_rect(Rect2(hole.position + Vector2(0.5, 0.5), hole.size - Vector2.ONE),
				GameColors.NOTICE_BORDER, false, 1.0)


## A line that wraps past this many rows is cut off: test_tutor_lessons holds
## every line in the tutor's script to it, at the width of its form.
const TEXT_ROWS: int = 3
const STAGE_TEXT_WIDTH: int = 440
const ASIDE_TEXT_WIDTH: int = 236
const ASIDE_PORTRAIT_SIZE: int = 36
const ASIDE_TOP_MARGIN: int = 8
## The hint bar's row stays clear under the stage.
const STAGE_BOTTOM_MARGIN: int = 28
## A figure's size: HUD pixels per pixel of line art, at a lineart_scale of 1.
const ART_SCALE: float = 0.129
## A side's mark, where a figure's middle stands: this far in from the box's end.
const MARK_INSET: int = 85
const SLIDE_SECONDS: float = 0.2
## The scene behind the stage, and whoever isn't speaking.
const SCENE_DIM: float = 0.4
## While a spot is lit the rest dims harder: on a dark screen the stage's
## own dim barely reads as "not this".
const SPOT_DIM: float = 0.7
## A lit spot's border stands this far out from what it rings.
const SPOT_MARGIN: int = 2
const LISTENER_TINT: Color = Color(0.42, 0.42, 0.48)
## The line art region a figure is drawn from.
const FIGURE_REGION: String = "dialogue"

const OPTION_HEIGHT: int = 14
const OPTION_SEPARATION: int = 2
## The stage's box keeps room for this many options where the words go, so a
## choice doesn't change its size.
const OPTION_ROWS: int = 3
## A '#' in a line is static: each is redrawn as one of these, at random, every
## step. All as wide as '#', so the line never rewraps (test_dialogue_panel).
const STATIC_MARK: String = "#"
const STATIC_GLYPHS: String = "#&@~"
const STATIC_STEP_MILLISECONDS: int = 66
## Typing speed. A press shows the rest of the line at once.
const CHARACTERS_PER_SECOND: float = 60.0
const CONTINUE_BLINK_SECONDS: float = 1.0
const CONTINUE_BLINK_LOW_ALPHA: float = 0.35

## Focus must not wander under the stage while a line is up.
const _HELD_BACK: Array[StringName] = [
	&"ui_up", &"ui_down", &"ui_left", &"ui_right", &"ui_focus_next", &"ui_focus_prev",
]

var _holds: bool = false
var _closed: bool = false
## The room above the box, the screen's whole width. Figures are placed in
## it by hand, and their art is cut off at its edges.
var _figure_area: Control = null
var _spotlight: Spotlight = null
var _box: PanelContainer = null
var _standing: Dictionary = {}  # StageSide → Figure
var _portrait: TextureRect = null  # the aside's head-shot
var _speaker: CharacterData = null
var _name: GlowLabel = null
## The line's ID. Null while DebugConfig.debug_dialogue_line_ids is off.
var _line_tag: GlowLabel = null
var _words: VBoxContainer = null
var _text: GlowLabel = null
var _line: String = ""
var _static_step: int = 0
var _options: VBoxContainer = null
var _continue: GlowLabel = null
var _option_buttons: Dictionary = {}  # option id → InteractiveButton
var _focus_before_offer: Control = null
var _typing: Tween = null
var _blink: Tween = null


func open(holds: bool) -> void:
	assert(is_inside_tree(), "DialoguePanel: add it to the tree before opening it")
	_holds = holds
	# Anchors AND offsets: on a parented Control the preset alone keeps a 0×0 rect.
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP if _holds else Control.MOUSE_FILTER_IGNORE
	theme = UIManager.battle_theme
	if _holds:
		_build_stage()
		HDPortraitSlot.set_stage_up(get_tree(), true)
	else:
		_build_aside()
	set_process(false)


func say(speaker: CharacterData, text: String, side: StageSide = StageSide.LEFT) -> void:
	assert(_text != null, "DialoguePanel: say before open")
	_show_speaker(speaker, side)
	_clear_options()
	_stop_tweens()
	_continue.modulate.a = 0.0
	_line = text
	_text.text = text
	# Only a line with static in it needs redrawing as it stands.
	set_process(Settings.ui_motion_enabled and text.contains(STATIC_MARK))
	if not Settings.ui_motion_enabled:
		_show_whole_line()
		return
	_text.visible_characters = 0
	_typing = create_tween()
	_typing.tween_property(_text, "visible_characters", text.length(),
			text.length() / CHARACTERS_PER_SECOND)
	_typing.tween_callback(_show_whole_line)


func offer(speaker: CharacterData, options: Dictionary, side: StageSide = StageSide.LEFT) -> void:
	assert(_holds, "DialoguePanel: only the stage can offer a choice")
	assert(not options.is_empty(), "DialoguePanel: a choice with no options")
	_show_speaker(speaker, side)
	_clear_options()
	_stop_tweens()
	_continue.modulate.a = 0.0
	_line = ""
	set_process(false)
	_words.visible = false
	_options.visible = true
	_focus_before_offer = get_viewport().gui_get_focus_owner()
	for option: String in options:
		var button := InteractiveButton.new()
		button.text = str(options[option])
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.custom_minimum_size = Vector2(STAGE_TEXT_WIDTH, OPTION_HEIGHT)
		button.pressed.connect(choose.bind(option))
		_options.add_child(button)
		_option_buttons[option] = button
	# Focus stays among the options: up and down wrap, nothing else leaves.
	var buttons: Array = _option_buttons.values()
	for index: int in buttons.size():
		var button: Control = buttons[index]
		var above: NodePath = (buttons[index - 1] as Control).get_path()
		var below: NodePath = (buttons[(index + 1) % buttons.size()] as Control).get_path()
		button.focus_neighbor_top = above
		button.focus_previous = above
		button.focus_neighbor_bottom = below
		button.focus_next = below
		button.focus_neighbor_left = button.get_path()
		button.focus_neighbor_right = button.get_path()
	# Always, even under the mouse: a key must land on an option, never on
	# whatever held focus underneath.
	(buttons[0] as Control).grab_focus()


## Brings a speaker onto their side of the stage, sliding in from `from`.
## Nothing happens if they stand there already; whoever else does, leaves.
func enter(speaker: CharacterData, side: StageSide = StageSide.LEFT,
		from: StageEdge = StageEdge.NEAREST) -> void:
	assert(_holds, "DialoguePanel: only the stage has figures")
	var there: Figure = _standing.get(side)
	if there != null and there.character == speaker:
		return
	var wait: float = 0.0
	if there != null:
		leave(there.character)
		wait = SLIDE_SECONDS
	# Crossing the stage: gone from the old side at once.
	var elsewhere := figure_of(speaker)
	if elsewhere != null:
		_standing.erase(elsewhere.side)
		elsewhere.queue_free()
	if not speaker.lineart_atlases.has(FIGURE_REGION):
		return
	var figure := Figure.new()
	figure.on_stage = true
	figure.character = speaker
	figure.side = side
	figure.edge = _edge_for(side, from)
	figure.hd_texture = CharacterPortrait.hd_art_for(speaker, FIGURE_REGION)
	figure.clip_to = _figure_area
	figure.size = figure_size(speaker)
	_figure_area.add_child(figure)
	_standing[side] = figure
	_light_the_speaker()
	_turn(figure)
	figure.aside = _covers_the_spot(figure)
	figure.off = 1.0 if Settings.ui_motion_enabled or figure.aside else 0.0
	_place(figure)
	if Settings.ui_motion_enabled and not figure.aside:
		_slide(figure, 0.0, wait)


## Sends a speaker off the stage, sliding out to `to`.
func leave(speaker: CharacterData, to: StageEdge = StageEdge.NEAREST) -> void:
	var figure := figure_of(speaker)
	if figure == null:
		return
	_standing.erase(figure.side)
	figure.edge = _edge_for(figure.side, to)
	if Settings.ui_motion_enabled:
		_slide(figure, 1.0, 0.0).tween_callback(figure.queue_free)
	else:
		figure.queue_free()


## Turns a speaker on the stage. It sticks until they are turned again.
func face(speaker: CharacterData, facing: Facing) -> void:
	var figure := figure_of(speaker)
	if figure == null:
		return
	figure.facing = facing
	_turn(figure)


## The speaker's figure on the stage, or null.
func figure_of(speaker: CharacterData) -> Figure:
	for side: StageSide in _standing:
		if (_standing[side] as Figure).character == speaker:
			return _standing[side]
	return null


## How big a speaker stands, in HUD pixels: their crop's own size, scaled.
static func figure_size(speaker: CharacterData) -> Vector2:
	var art: Texture2D = CharacterPortrait.hd_art_for(speaker, FIGURE_REGION)
	return (art.get_size() * speaker.lineart_scale * ART_SCALE).round()


func tag_line(id: String) -> void:
	assert(_text != null, "DialoguePanel: tag a line after open")
	if _line_tag != null:
		_line_tag.text = id


## Lights the showing Controls in `group` through the dim, or none (&"").
func point_at(group: StringName) -> void:
	assert(_holds, "DialoguePanel: only the stage can point")
	_spotlight.aim(group)


## The lit spot in the stage's space. No area while nothing is lit.
func spot_on_screen() -> Rect2:
	return _spotlight.hole if _spotlight != null else Rect2()


## The spot that rings `nodes`: the Controls among them showing, together, as
## seen from `origin` (a rect in the same global space), grown by SPOT_MARGIN.
## No area when none is showing.
static func spot_of(nodes: Array[Node], origin: Rect2) -> Rect2:
	var spot := Rect2()
	for node: Node in nodes:
		var control := node as Control
		if control == null or not control.is_visible_in_tree():
			continue
		var rect := control.get_global_rect()
		spot = rect if not spot.has_area() else spot.merge(rect)
	if not spot.has_area():
		return Rect2()
	spot.position -= origin.position
	return Rect2(spot.position.floor(), Vector2.ZERO).expand(spot.end.ceil()).grow(SPOT_MARGIN)


## Picks an option on offer: what its button does.
func choose(option: String) -> void:
	if _closed or not _option_buttons.has(option):
		return
	_clear_options()
	moved_on.emit(option)


## A press: finish the line being typed, or move on from a finished one.
func press() -> void:
	if not _holds or _closed or is_offering():
		return
	if is_typing():
		_show_whole_line()
	else:
		moved_on.emit("")


## Ends it here, wherever it has got to. Once only.
func close() -> void:
	if _closed:
		return
	_closed = true
	set_process(false)
	_stop_tweens()
	_clear_options()
	moved_on.emit("")


func is_closed() -> bool:
	return _closed


## True while the line on screen is still being typed out.
func is_typing() -> bool:
	return _typing != null and _typing.is_running()


func is_offering() -> bool:
	return not _option_buttons.is_empty()


## The line as the host gave it: static is still its '#' marks.
func line_on_screen() -> String:
	return _line


## The options on offer: id → what the speaker says, in order.
func options_on_screen() -> Dictionary:
	var shown: Dictionary = {}
	for option: String in _option_buttons:
		shown[option] = (_option_buttons[option] as Button).text
	return shown


## Whoever said the line on screen, or is choosing.
func speaker_on_screen() -> CharacterData:
	return _speaker


## Who stands on a side of the stage, or null.
func standing_on(side: StageSide) -> CharacterData:
	var figure: Figure = _standing.get(side)
	return figure.character if figure != null else null


## The label the words are set in: its width decides how a line wraps.
static func text_label(width: int) -> GlowLabel:
	var label := GlowLabel.styled("", UIManager.font_8px, 8,
			GameColors.TEXT_PRIMARY, GameColors.TEXT_PRIMARY_GLOW)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# Shape the whole line first, or words jump rows as they are typed.
	label.visible_characters_behavior = TextServer.VC_CHARS_AFTER_SHAPING
	# The width before any text: a wrapping label with none counts a row a letter.
	label.custom_minimum_size = Vector2(width, 0)
	return label


## `line` with each static mark redrawn.
static func crackled(line: String) -> String:
	var drawn: String = ""
	for character: String in line:
		drawn += STATIC_GLYPHS[randi() % STATIC_GLYPHS.length()] if character == STATIC_MARK else character
	return drawn


func _process(_delta: float) -> void:
	@warning_ignore("integer_division")
	var step: int = Time.get_ticks_msec() / STATIC_STEP_MILLISECONDS
	if step == _static_step:
		return
	_static_step = step
	# A new text recounts what is shown from a rounded ratio: put it back.
	var shown: int = _text.visible_characters
	_text.text = crackled(_line)
	_text.visible_characters = shown


func _exit_tree() -> void:
	if _holds:
		HDPortraitSlot.set_stage_up(get_tree(), false)


func _input(event: InputEvent) -> void:
	if not _holds or _closed:
		return
	if is_offering():
		# Accept and up/down belong to the options. There is no backing out.
		if event.is_action_pressed("ui_cancel"):
			get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("ui_accept") or event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		press()
		return
	for action: StringName in _HELD_BACK:
		if event.is_action(action):
			get_viewport().set_input_as_handled()
			return


func _gui_input(event: InputEvent) -> void:
	if _holds and event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		press()


# =============================================================================
# BUILDING IT
# =============================================================================

func _build_stage() -> void:
	_spotlight = Spotlight.new()
	add_child(_spotlight)
	_spotlight.hole_moved.connect(_clear_the_spot)

	var placement := MarginContainer.new()
	placement.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	placement.add_theme_constant_override("margin_bottom", STAGE_BOTTOM_MARGIN)
	placement.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(placement)

	# The figures stand on the box: the room above it, then the box.
	var stage := VBoxContainer.new()
	stage.add_theme_constant_override("separation", 0)
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	placement.add_child(stage)

	_figure_area = Control.new()
	_figure_area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_figure_area.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(_figure_area)

	var column := _box_column(stage)
	_box = column.get_parent()
	_box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	# The marks hang off the box, and neither has a size until the first layout.
	_figure_area.resized.connect(_place_everyone)
	_box.item_rect_changed.connect(_place_everyone)
	var name_row := HBoxContainer.new()
	name_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(name_row)
	_name = UnitSheet.dim_label("")
	_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_row.add_child(_name)
	_build_line_tag(name_row)
	_build_words(column, STAGE_TEXT_WIDTH)

	# The options stand where the words do, in the same room.
	_options = VBoxContainer.new()
	_options.add_theme_constant_override("separation", OPTION_SEPARATION)
	_options.alignment = BoxContainer.ALIGNMENT_CENTER
	_options.visible = false
	column.add_child(_options)
	var room: float = maxf(_words.get_combined_minimum_size().y,
			OPTION_ROWS * OPTION_HEIGHT + (OPTION_ROWS - 1) * OPTION_SEPARATION)
	_words.custom_minimum_size.y = room
	_options.custom_minimum_size = Vector2(STAGE_TEXT_WIDTH, room)


func _build_aside() -> void:
	var placement := MarginContainer.new()
	placement.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	placement.add_theme_constant_override("margin_top", ASIDE_TOP_MARGIN)
	placement.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(placement)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := _plate()
	box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	box.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	placement.add_child(box)
	box.add_child(row)

	_portrait = TextureRect.new()
	_portrait.custom_minimum_size = Vector2(ASIDE_PORTRAIT_SIZE, ASIDE_PORTRAIT_SIZE)
	_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_portrait.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(_portrait)

	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(column)
	_build_words(column, ASIDE_TEXT_WIDTH)
	_build_line_tag(column)


## The plate both forms sit their words on. The stage's is opaque: it can sit
## over a busy screen (Manage Units), and the words must not share it.
func _plate() -> PanelContainer:
	var box := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = GameColors.HUD_PANEL_BACKGROUND
	if _holds:
		style.bg_color = GameColors.with_alpha(style.bg_color, 1.0)
	style.border_color = GameColorPalette.get_color("Straw2", 3)
	style.set_border_width_all(1)
	style.content_margin_left = 8
	style.content_margin_right = 8
	style.content_margin_top = 5
	style.content_margin_bottom = 5
	box.add_theme_stylebox_override("panel", style)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return box


func _box_column(parent: Control) -> VBoxContainer:
	var box := _plate()
	parent.add_child(box)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 1)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(column)
	return column


func _build_words(column: VBoxContainer, text_width: int) -> void:
	_words = VBoxContainer.new()
	_words.add_theme_constant_override("separation", 1)
	_words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(_words)

	_text = text_label(text_width)
	_words.add_child(_text)
	_text.custom_minimum_size.y = _text.get_line_height() * TEXT_ROWS \
			+ _text.get_theme_constant("line_spacing") * (TEXT_ROWS - 1) + 2

	_continue = GlowLabel.styled("CONTINUE", UIManager.font_8px, 8,
			GameColors.TEXT_INFO, GameColors.TEXT_INFO_GLOW)
	_continue.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	# Keeps its row while unlit, so the box doesn't change size between lines.
	_continue.modulate.a = 0.0
	_continue.visible = _holds
	_words.add_child(_continue)


## Muted: a note for a report, not a word of the line. 8 px, not 5: a tester
## copies it out, and the 5 px lowercase blurs e into c and h into k.
func _build_line_tag(parent: Control) -> void:
	if not DebugConfig.debug_dialogue_line_ids:
		return
	_line_tag = UnitSheet.muted_label("")
	_line_tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_line_tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	parent.add_child(_line_tag)


# =============================================================================
# THE FIGURES
# =============================================================================

func _edge_for(side: StageSide, edge: StageEdge) -> StageEdge:
	if edge != StageEdge.NEAREST:
		return edge
	return StageEdge.LEFT if side == StageSide.LEFT else StageEdge.RIGHT


## Where a figure is: on its mark, bottom on the box, or `off` of the way to
## out of sight past its edge.
func _place(figure: Figure) -> void:
	var room: Vector2 = _figure_area.size
	var on_mark := _on_mark(figure)
	var out_of_sight := on_mark
	match figure.edge:
		StageEdge.LEFT:
			out_of_sight.x = -figure.size.x
		StageEdge.RIGHT:
			out_of_sight.x = room.x
		StageEdge.BOTTOM:
			out_of_sight.y = room.y
	figure.position = on_mark.lerp(out_of_sight, figure.off)


## Where a figure stands on its mark, in the figure area: bottom on the box.
func _on_mark(figure: Figure) -> Vector2:
	var mark: float = _box.position.x + MARK_INSET if figure.side == StageSide.LEFT \
			else _box.position.x + _box.size.x - MARK_INSET
	return Vector2(roundf(mark - figure.size.x / 2.0), _figure_area.size.y - figure.size.y)


func _place_everyone() -> void:
	for child: Node in _figure_area.get_children():
		if child is Figure and not child.is_queued_for_deletion():
			_place(child)
	# The marks moved, so who covers the spot may have changed.
	_clear_the_spot()


## Line art draws above the whole HUD: a figure that would cover the lit spot
## steps off the stage while it's lit, and back on once it isn't.
func _clear_the_spot() -> void:
	for side: StageSide in _standing:
		var figure: Figure = _standing[side]
		var aside: bool = _covers_the_spot(figure)
		if aside == figure.aside:
			continue
		figure.aside = aside
		if Settings.ui_motion_enabled:
			_slide(figure, 1.0 if aside else 0.0, 0.0)
		else:
			figure.off = 1.0 if aside else 0.0
			_place(figure)


## True when `figure`, on its mark, would stand over the lit spot.
func _covers_the_spot(figure: Figure) -> bool:
	if not _spotlight.hole.has_area():
		return false
	var mark_rect := Rect2(_on_mark(figure) + _figure_area.global_position
			- _spotlight.global_position, figure.size)
	return mark_rect.intersects(_spotlight.hole)


func _slide(figure: Figure, to_off: float, wait: float) -> Tween:
	if figure.slide != null:
		figure.slide.kill()
	figure.slide = create_tween()
	figure.slide.tween_method(_set_off.bind(figure), figure.off, to_off, SLIDE_SECONDS) \
			.set_delay(wait).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	return figure.slide


func _set_off(off: float, figure: Figure) -> void:
	figure.off = off
	_place(figure)


## Mirrors a figure so it looks the way it should.
func _turn(figure: Figure) -> void:
	var looks_right: bool = figure.side == StageSide.LEFT
	if figure.facing != Facing.CENTER:
		looks_right = figure.facing == Facing.RIGHT
	figure.flip_h = looks_right != figure.character.lineart_faces_right


# =============================================================================
# WHO IS SPEAKING
# =============================================================================

func _show_speaker(speaker: CharacterData, side: StageSide) -> void:
	assert(speaker != null, "DialoguePanel: a line needs a speaker")
	_speaker = speaker
	if not _holds:
		# One speaker, known by the head-shot: an aside has no name row.
		CharacterPortrait.bind_to_texture_rect(_portrait, speaker)
		return
	_name.text = speaker.character_name.to_upper()
	enter(speaker, side)
	_light_the_speaker()


## The one speaking is lit. Everyone else on the stage listens, dimmed.
func _light_the_speaker() -> void:
	for side: StageSide in _standing:
		var figure: Figure = _standing[side]
		figure.art_modulate = Color.WHITE if figure.character == _speaker else LISTENER_TINT


func _clear_options() -> void:
	if _option_buttons.is_empty():
		return
	for option: String in _option_buttons:
		(_option_buttons[option] as Control).queue_free()
	_option_buttons.clear()
	_options.visible = false
	_words.visible = true
	if is_instance_valid(_focus_before_offer) and _focus_before_offer.is_inside_tree():
		_focus_before_offer.grab_focus()
	_focus_before_offer = null


func _show_whole_line() -> void:
	_stop_tweens()
	_text.visible_characters = -1
	if not _holds:
		return
	_continue.modulate.a = 1.0
	if Settings.ui_motion_enabled:
		_blink = create_tween().set_loops()
		_blink.tween_property(_continue, "modulate:a", CONTINUE_BLINK_LOW_ALPHA,
				CONTINUE_BLINK_SECONDS / 2.0).set_trans(Tween.TRANS_SINE)
		_blink.tween_property(_continue, "modulate:a", 1.0,
				CONTINUE_BLINK_SECONDS / 2.0).set_trans(Tween.TRANS_SINE)


func _stop_tweens() -> void:
	if _typing != null:
		_typing.kill()
		_typing = null
	if _blink != null:
		_blink.kill()
		_blink = null
