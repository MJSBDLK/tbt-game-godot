## The tutor: the robot who talks the player through the game. She listens
## for moments (a turn starting, a unit selected, a foe hitting back), asks
## TutorLessons for the lesson that fits, and says it in a DialoguePanel.
##
## She speaks two ways:
##   A lesson that `holds` waits until the game is at rest (the player's turn
##   with nothing selected, the hub, or Manage Units), then stops the game:
##   its speakers take the stage and the player presses through it.
##   `speaking_changed` tells a screen to make way meanwhile (the hub hides
##   its menu; Manage Units shows a unit with a StatUp to spend).
##   Any other lesson is a prompt, an aside. It sits beside the step it
##   explains and leaves when the step does. One that left before it could be
##   read comes back the next time (PROMPT_READ_SECONDS).
##
## Moments from inside a fight (a counter, a unit falling) are noted and
## raised at the next rest. A turn that ends first drops them: the lesson
## waits for the next time it happens.
##
## Lessons heard live in the campaign (CampaignManager), so each is said once
## and a save remembers. She is silent outside a campaign, when the player
## has her off in Options (Settings.tutor_enabled), and in a campaign Max
## powered her off in (CampaignManager). A child of UIManager, not an autoload.
##
## She has voices (Settings.tutor_voice, declared in the script file). A
## choice in the middle of a lesson changes the voice the lines after it are
## read in, or turns her off: then only that lesson's `off` lines are left.
class_name Tutor
extends Node


## She has taken the floor (true), or given it back.
signal speaking_changed(speaking: bool)

## A prompt counts as heard once it has been up this long.
const PROMPT_READ_SECONDS: float = 2.0

## A spot on screen is the group of the Controls marked with it.
const _TARGET_GROUP_PREFIX: String = "tutor_target_"

## The step each input state is, as a moment.
const _MOMENT_OF_STATE: Dictionary = {
	Enums.InputState.UNIT_SELECTED: "unit_selected",
	Enums.InputState.MOVEMENT_PLANNING: "path_marked",
	Enums.InputState.ACTION_MENU_OPEN: "menu_opened",
	Enums.InputState.ATTACK_TARGETING: "targeting",
}

## The script's words for a stage direction, as the stage's own.
const _EDGES: Dictionary = {
	"": DialoguePanel.StageEdge.NEAREST,
	"left": DialoguePanel.StageEdge.LEFT,
	"right": DialoguePanel.StageEdge.RIGHT,
	"bottom": DialoguePanel.StageEdge.BOTTOM,
}
const _FACINGS: Dictionary = {
	"center": DialoguePanel.Facing.CENTER,
	"left": DialoguePanel.Facing.LEFT,
	"right": DialoguePanel.Facing.RIGHT,
}

var _panel: DialoguePanel = null
## Speaker key → CharacterData, as each first speaks.
var _cast: Dictionary = {}
var _prompt_lesson: Dictionary = {}
var _prompt_shown_at_ms: int = 0
## Holding lessons, until the game is at rest.
var _waiting: Array[Dictionary] = []
## Moments from inside a fight, until the next rest.
var _noted: Array[String] = []
var _speaking: bool = false
var _in_battle: bool = false


func _ready() -> void:
	SceneRouter.scene_changed.connect(_on_scene_changed)
	TurnManager.battle_started.connect(_on_battle_started)
	TurnManager.player_phase_started.connect(_on_player_phase_started)
	TurnManager.enemy_phase_started.connect(_on_enemy_phase_started)
	TurnManager.battle_ended.connect(_on_battle_ended)
	GameStateManager.state_changed.connect(_on_state_changed)


## The lesson for `moment`, if there is one she hasn't said: a prompt goes up
## now, a holding lesson waits for the game to be at rest.
func raise(moment: String) -> void:
	assert(TutorLessons.MOMENTS.has(moment), "Tutor: '%s' is not a moment" % moment)
	if not is_on():
		return
	var lesson := TutorLessons.pick(TutorLessons.all(), moment,
			CampaignManager.get_current_mission_index() + 1,
			TurnManager.turn_count if _in_battle else 0,
			CampaignManager.lessons_heard())
	if lesson.is_empty():
		return
	if not TutorLessons.holds(lesson):
		_show_prompt(lesson)
	elif not _waiting.has(lesson):
		_waiting.append(lesson)
		_say_waiting()


## Marks `control` as (part of) a spot a line can point at, one of
## TutorLessons.TARGETS. A spot is every marked Control that is showing.
static func mark(control: Control, target: String) -> void:
	assert(TutorLessons.TARGETS.has(target), "Tutor: '%s' is no spot on screen" % target)
	control.add_to_group(target_group(target))


## The group behind a spot. Empty for none.
static func target_group(target: String) -> StringName:
	return &"" if target.is_empty() else StringName(_TARGET_GROUP_PREFIX + target)


## True while she has anything to say: on in Options, in a campaign, and not
## powered off in it.
func is_on() -> bool:
	return Settings.tutor_enabled and CampaignManager.is_active() \
			and not CampaignManager.is_tutor_powered_off()


## True when a holding lesson may stop the game: nothing is mid-flight.
func is_at_rest() -> bool:
	if _in_battle:
		return TurnManager.is_player_phase() and not TurnManager.is_battle_ended() \
				and GameStateManager.current_state == Enums.InputState.DEFAULT \
				and InputManager.input_enabled
	var scene: Node = SceneRouter.get_current_scene()
	return scene is IntermissionHub or scene is ManageUnitsScreen


## The box on screen, or null.
func panel() -> DialoguePanel:
	return _panel


## The voice she is in. A saved voice the script no longer has falls back to
## the first it does.
func voice() -> String:
	return TutorLessons.voice_or_first(Settings.tutor_voice)


func is_speaking() -> bool:
	return _speaking


# =============================================================================
# SAYING IT
# =============================================================================

func _say_waiting() -> void:
	if _speaking or _waiting.is_empty() or not is_at_rest():
		return
	_speaking = true
	speaking_changed.emit(true)
	while not _waiting.is_empty() and is_at_rest():
		await _speak(_waiting.pop_front())
	_speaking = false
	speaking_changed.emit(false)


func _speak(lesson: Dictionary) -> void:
	_dismiss_prompt()
	var holds_the_board: bool = _in_battle
	if holds_the_board:
		GameStateManager.push_state(Enums.InputState.DIALOGUE)
	var box := DialoguePanel.new()
	_panel = box
	add_child(box)
	box.open(true)
	var reading: String = voice()
	var lines: Array = lesson.get("lines", [])
	for index: int in lines.size():
		var line: Variant = lines[index]
		var turned_off: bool = reading == TutorLessons.OFF
		var who := TutorLessons.speaker_of(line)
		# A line that only moves its speaker takes no press.
		if TutorLessons.is_direction_only(line):
			if not turned_off:
				_direct_on(box, line, who)
				_direct_off(box, line, who)
			continue
		var options: Dictionary = {} if turned_off else TutorLessons.choice_of(line)
		var text := TutorLessons.text_of(line, reading)
		if options.is_empty() and text.is_empty():
			continue
		_direct_on(box, line, who)
		box.point_at(target_group(TutorLessons.points_at(line)))
		box.tag_line(TutorLessons.line_id(lesson, index, reading))
		if options.is_empty():
			box.say(_speaker(who), text, _side(who))
		else:
			box.offer(_speaker(who), options, _side(who))
		var chosen: String = await box.moved_on
		if box.is_closed():
			break
		_direct_off(box, line, who)
		if not chosen.is_empty():
			reading = chosen
			_take_choice(chosen)
	# Cut off from outside, it wasn't heard: she says it again another time.
	if not box.is_closed():
		CampaignManager.mark_lesson_heard(str(lesson["id"]))
	box.queue_free()
	_panel = null
	if holds_the_board and GameStateManager.current_state == Enums.InputState.DIALOGUE:
		GameStateManager.pop_state()


## A line's "enters" and "faces": its speaker comes on, and turns.
func _direct_on(box: DialoguePanel, line: Variant, who: String) -> void:
	var enters := TutorLessons.direction_of(line, "enters")
	var faces := TutorLessons.direction_of(line, "faces")
	if not enters.is_empty() or not faces.is_empty():
		box.enter(_speaker(who), _side(who), _EDGES[enters])
	if not faces.is_empty():
		box.face(_speaker(who), _FACINGS[faces])


## A line's "exits": its speaker goes off once the line is done.
func _direct_off(box: DialoguePanel, line: Variant, who: String) -> void:
	var exits := TutorLessons.direction_of(line, "exits")
	if not exits.is_empty():
		box.leave(_speaker(who), _EDGES[exits])


## Max's answer to how she should talk: a voice, or off.
func _take_choice(chosen: String) -> void:
	if chosen != TutorLessons.OFF:
		Settings.set_tutor_voice(chosen)
		return
	CampaignManager.set_tutor_powered_off(true)
	_waiting.clear()
	_noted.clear()


func _show_prompt(lesson: Dictionary) -> void:
	if _speaking:
		return
	_dismiss_prompt()
	_prompt_lesson = lesson
	_prompt_shown_at_ms = Time.get_ticks_msec()
	_panel = DialoguePanel.new()
	add_child(_panel)
	_panel.open(false)
	# A prompt is one line of hers in each voice (TutorLessons.problems).
	var line: Variant = TutorLessons.spoken_lines(lesson, voice())[0]
	# By value, and exact: no other line of a prompt speaks in this voice.
	_panel.tag_line(TutorLessons.line_id(lesson, (lesson["lines"] as Array).find(line), voice()))
	_panel.say(_speaker(TutorLessons.ROBOT), TutorLessons.text_of(line, voice()))


func _speaker(who: String) -> CharacterData:
	if not _cast.has(who):
		_cast[who] = CharacterDataLoader.load_character(TutorLessons.speaker_path(who))
	assert(_cast[who] != null, "Tutor: no character for the speaker '%s'" % who)
	return _cast[who]


func _side(who: String) -> DialoguePanel.StageSide:
	return DialoguePanel.StageSide.RIGHT if TutorLessons.speaker_side(who) == "right" \
			else DialoguePanel.StageSide.LEFT


## The step is over. The prompt is heard if it was up long enough to read.
func _dismiss_prompt() -> void:
	if _prompt_lesson.is_empty():
		return
	if Time.get_ticks_msec() - _prompt_shown_at_ms >= int(PROMPT_READ_SECONDS * 1000.0):
		CampaignManager.mark_lesson_heard(str(_prompt_lesson["id"]))
	_prompt_lesson = {}
	_panel.queue_free()
	_panel = null


## Everything on screen and everything pending goes: the scene it was about
## is gone.
func _fall_silent() -> void:
	_waiting.clear()
	_noted.clear()
	_dismiss_prompt()
	if _panel != null:
		_panel.close()


# =============================================================================
# LISTENING
# =============================================================================

func _on_scene_changed(new_scene: Node) -> void:
	_fall_silent()
	_in_battle = false
	# At once, not next frame: the hub's menu must not show and then hide.
	if new_scene is IntermissionHub:
		raise("hub_opened")
	elif new_scene is ManageUnitsScreen:
		_raise_in_manage_units(new_scene)


## A frame later: what she points at has to find its place first.
func _raise_in_manage_units(screen: ManageUnitsScreen) -> void:
	await get_tree().process_frame
	if is_instance_valid(screen) and SceneRouter.get_current_scene() == screen \
			and screen.has_statups_waiting():
		raise("statups_waiting")


func _on_battle_started(_player_units: Array[Unit]) -> void:
	_enter_battle()


## Also the way in for a battle loaded mid-flight, which never starts.
func _enter_battle() -> void:
	_in_battle = true
	for unit: Unit in TurnManager.get_player_units() + TurnManager.get_enemy_units():
		if not unit.combat_started.is_connected(_on_combat_started):
			unit.combat_started.connect(_on_combat_started)
			unit.combat_hit.connect(_on_combat_hit)
			unit.unit_defeated.connect(_on_unit_defeated)


func _on_battle_ended(_is_victory: bool) -> void:
	_fall_silent()
	_in_battle = false


func _on_player_phase_started(_turn_count: int) -> void:
	if not _in_battle:
		_enter_battle()
	_dismiss_prompt()
	_rest_soon("turn_started")


func _on_enemy_phase_started() -> void:
	_noted.clear()
	raise("enemies_turn")


func _on_state_changed(old_state: Enums.InputState, new_state: Enums.InputState) -> void:
	if new_state == Enums.InputState.DIALOGUE:
		return
	_dismiss_prompt()
	# A level-up mid-fight pops back to the step the fight began from. That
	# isn't the step starting.
	if old_state == Enums.InputState.LEVEL_UP_CELEBRATION:
		return
	if _MOMENT_OF_STATE.has(new_state):
		raise(_MOMENT_OF_STATE[new_state])
	elif new_state == Enums.InputState.DEFAULT and _in_battle and TurnManager.is_player_phase():
		if not TurnManager.unacted_player_units().is_empty() \
				and TurnManager.unacted_player_units().size() < _standing_player_units():
			_note("unit_acted")
		_rest_soon()


## A fight is on screen: no prompt belongs over it.
func _on_combat_started(_attacker: Unit, _defender: Unit) -> void:
	_dismiss_prompt()


func _on_combat_hit(striker: Unit, _target: Unit, _damage: int) -> void:
	# A foe striking on the player's turn is hitting back.
	if striker.faction == Enums.UnitFaction.ENEMY and TurnManager.is_player_phase():
		_note("countered")


func _on_unit_defeated(unit: Unit) -> void:
	_note("ally_fell" if unit.faction == Enums.UnitFaction.PLAYER else "enemy_fell")


func _note(moment: String) -> void:
	if not _noted.has(moment):
		_noted.append(moment)


func _standing_player_units() -> int:
	var standing: int = 0
	for unit: Unit in TurnManager.get_player_units():
		if not unit.is_defeated():
			standing += 1
	return standing


## Raises `moment` and whatever was noted, once the caller has finished what
## it was doing: a turn that is about to pass to the enemy isn't at rest yet.
func _rest_soon(moment: String = "") -> void:
	await get_tree().process_frame
	if not is_at_rest():
		return
	var moments: Array[String] = _noted.duplicate()
	_noted.clear()
	if not moment.is_empty():
		moments.push_front(moment)
	for raised: String in moments:
		raise(raised)
	_say_waiting()
