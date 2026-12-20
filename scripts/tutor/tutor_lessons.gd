## The tutor's script: what she says, and at which moment. It is read from
## data/tutor/lessons.json, so the words change without touching code.
##
## The file:
##   voices    the ways the robot can talk, id → its name in Options
##             ("plain": "Normal", "corpo": "Corpo"). Adding one is adding its
##             id here and its text to each line.
##   speakers  who can talk in a lesson, key → { character, side }: their
##             character JSON, and the side of the stage they stand on
##             ("left", the default, or "right"). "robot" is her.
##   lessons   in order.
##
## A lesson: { id, when, lines, holds?, mission?, turn? }
##   id       its name in the save's list of lessons heard
##   when     the moment it answers, one of MOMENTS
##   lines    one box of text each (three rows: DialoguePanel), see below
##   holds    true: the game waits, the speakers take the stage and the
##            player presses through each line.
##            false (the default): a prompt, one line beside the step it
##            explains, gone when the step is.
##   mission  only on this mission (1 is the first)
##   turn     only on this turn of a battle
##
## A line is one of:
##   "text"                                the robot, the same in every voice
##   { "plain": "..", "corpo": ".." }      the robot, by voice
##   { "who": "maam", "says": ".." }       someone else, in every voice
##   { "who": "max", "corpo": ".." }       someone else, in that voice only
##   { "who": "max", "choose_voice": { "plain": "..", "corpo": "..", "off": ".." } }
##                                         a choice: each option is a voice, or
##                                         "off", and what the speaker says to
##                                         pick it
##   { "off": ".." }                       said only once she is turned off
## A line with no text for the voice she is in is skipped. Picking "off"
## powers her off for the campaign (CampaignManager): the rest of that lesson
## is its `off` lines and nothing else, and she says no more lessons in it.
## A '#' in a text is static: DialoguePanel redraws it at random while it is up.
##
## Stage directions, on any line of a lesson that holds:
##   "enters": "left" | "right" | "bottom"   how the speaker slides on, if not
##                                           standing yet. Unsaid: from the
##                                           screen edge on their own side.
##   "exits":  "left" | "right" | "bottom"   the speaker slides off after the line
##   "faces":  "left" | "right" | "center"   the way they look, until told again.
##                                           Unsaid: the middle of the stage.
## A line with a direction and no words ({ "who": "maam", "exits": "right" })
## only moves its speaker: it takes no press.
##
## Pointing, on any line of a lesson that holds:
##   "points_at": one of TARGETS             the scene stays dimmed but for that
##                                           spot, while the line is up. The
##                                           next line points again or doesn't.
##
## A lesson is heard once a campaign. When a moment comes, the first lesson in
## the file that fits it and hasn't been heard is the one she says.
##
## A line's ID (line_id), shown in the box while DebugConfig.debug_dialogue_line_ids
## is on, is how a playtester names it: "hub_welcome.5.corpo" is the fifth entry
## in hub_welcome's lines, read in the corpo voice. The count is the file's,
## direction-only lines and lines for other voices included, so it moves when
## a line is added above.
class_name TutorLessons
extends RefCounted


const PATH: String = "res://data/tutor/lessons.json"
## The robot's key in `speakers`: who a line belongs to when it names no one.
const ROBOT: String = "robot"
## The option that is no voice: she is turned off. Also the Options row's.
const OFF: String = "off"
## Where a speaker can stand. The first is where one stands unless told.
const SIDES: Array[String] = ["left", "right"]
## Where a speaker can slide on from or off to, and the ways they can look.
const EDGES: Array[String] = ["left", "right", "bottom"]
const FACINGS: Array[String] = ["center", "left", "right"]
## A line's stage directions, and what each can say.
const DIRECTIONS: Dictionary = { "enters": EDGES, "exits": EDGES, "faces": FACINGS }
## What a line can hold besides one text per voice.
const LINE_FIELDS: Array[String] = ["who", "says", "choose_voice", OFF, "enters", "exits", "faces",
		"points_at"]

## The spots on screen a line can point at, and where each is. A screen marks
## the Controls behind a spot (Tutor.mark); she lights whichever are showing.
const TARGETS: Dictionary = {
	"statup_badge": "Manage Units: the star on a roster card with a StatUp to spend",
	"statup_pool": "Manage Units: the sheet's unspent StatUps, right of STATS",
	"stat_plus": "Manage Units: the sheet's + on every stat row",
	"stat_minus": "Manage Units: the sheet's - on every stat row",
}

## Every moment the Tutor raises.
const MOMENTS: Array[String] = [
	"hub_opened",     # the intermission hub came up
	"turn_started",   # the player's turn began
	"unit_selected",  # a unit is selected and its walk range is lit
	"path_marked",    # a destination marker is on the board
	"menu_opened",    # the action menu is up
	"targeting",      # a move is chosen and its reach is lit
	"unit_acted",     # one of the player's units finished its action
	"countered",      # a foe hit back during the player's attack
	"enemy_fell",
	"ally_fell",
	"enemies_turn",   # the enemy's turn began
	"statups_waiting",  # Manage Units opened while a unit has a StatUp to spend
]

## Moments with no rest to wait for: a step in progress, the enemy's turn.
## A lesson for one of these can't hold.
const PROMPT_ONLY_MOMENTS: Array[String] = [
	"unit_selected", "path_marked", "menu_opened", "targeting", "enemies_turn",
]

## The file as read: { voices, speakers, lessons }.
static var _script: Dictionary = {}


## Every lesson, in the file's order.
static func all() -> Array[Dictionary]:
	return _loaded()["lessons"]


## The ways she can talk: voice id → its name in Options, in the file's order.
static func voices() -> Dictionary:
	return _loaded()["voices"]


## `voice` if she has it, else the first she has.
static func voice_or_first(voice: String) -> String:
	return voice if voices().has(voice) else str(voices().keys()[0])


## The character JSON behind a speaker's key.
static func speaker_path(who: String) -> String:
	return str(_speaker(who).get("character", ""))


## The side of the stage a speaker stands on: "left" or "right".
static func speaker_side(who: String) -> String:
	return str(_speaker(who).get("side", SIDES[0]))


static func _speaker(who: String) -> Dictionary:
	var speaker: Variant = _loaded()["speakers"].get(who)
	return speaker if speaker is Dictionary else {}


static func _loaded() -> Dictionary:
	if _script.is_empty():
		_script = read(PATH)
		var found := problems(_script)
		assert(found.is_empty(), "TutorLessons: %s" % "; ".join(found))
	return _script


static func read(path: String) -> Dictionary:
	var lessons: Array[Dictionary] = []
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	var file: Dictionary = parsed if parsed is Dictionary else {}
	for entry: Variant in file.get("lessons", []):
		if entry is Dictionary:
			lessons.append(entry)
	return {
		"voices": file.get("voices", {}),
		"speakers": file.get("speakers", {}),
		"lessons": lessons,
	}


## The lesson to say at `moment`: the first that fits and isn't in `heard`.
## Empty when there is none. `mission` counts from 1; 0 fits no lesson that
## names a mission.
static func pick(lessons: Array[Dictionary], moment: String, mission: int, turn: int,
		heard: Array[String]) -> Dictionary:
	for lesson: Dictionary in lessons:
		if lesson.get("when", "") != moment or heard.has(str(lesson.get("id", ""))):
			continue
		if lesson.has("mission") and int(lesson["mission"]) != mission:
			continue
		if lesson.has("turn") and int(lesson["turn"]) != turn:
			continue
		return lesson
	return {}


static func holds(lesson: Dictionary) -> bool:
	return bool(lesson.get("holds", false))


# =============================================================================
# A LINE
# =============================================================================

## Who says a line: a key in the file's `speakers`.
static func speaker_of(line: Variant) -> String:
	return str(line.get("who", ROBOT)) if line is Dictionary else ROBOT


## What a line says in `voice`. Empty when it has nothing for that voice, and
## for a choice. Turned off (OFF), only a line's own `off` text is said.
static func text_of(line: Variant, voice: String) -> String:
	var for_every_voice: Variant = line.get("says", "") if line is Dictionary else line
	if voice == OFF:
		for_every_voice = ""
	if line is Dictionary:
		return str(line.get(voice, for_every_voice)).strip_edges()
	return str(for_every_voice).strip_edges()


## A choice's options: voice id, or OFF → what the speaker says to pick it.
## Empty for a line that isn't a choice.
static func choice_of(line: Variant) -> Dictionary:
	if line is Dictionary and line.get("choose_voice") is Dictionary:
		return line["choose_voice"]
	return {}


## A line's stage direction ("enters", "exits" or "faces"). Empty when it has none.
static func direction_of(line: Variant, direction: String) -> String:
	return str(line.get(direction, "")) if line is Dictionary else ""


## The spot a line points at, one of TARGETS. Empty when it points at none.
static func points_at(line: Variant) -> String:
	return str(line.get("points_at", "")) if line is Dictionary else ""


## True for a line that only moves its speaker: directions, and no words in
## any voice.
static func is_direction_only(line: Variant) -> bool:
	if not line is Dictionary:
		return false
	var directed: bool = false
	for field: Variant in line:
		if DIRECTIONS.has(field):
			directed = true
		elif field != "who":
			return false
	return directed


## The ID of the line at `index` in a lesson's lines, read in `voice`.
static func line_id(lesson: Dictionary, index: int, voice: String) -> String:
	assert(index >= 0 and index < (lesson.get("lines", []) as Array).size(),
			"TutorLessons: '%s' has no line %d" % [lesson.get("id", ""), index])
	return "%s.%d.%s" % [lesson.get("id", ""), index + 1, voice]


## A lesson's lines that say something in `voice`, in order.
static func spoken_lines(lesson: Dictionary, voice: String) -> Array:
	var spoken: Array = []
	for line: Variant in lesson.get("lines", []):
		if not text_of(line, voice).is_empty():
			spoken.append(line)
	return spoken


# =============================================================================
# IS THE SCRIPT SOUND
# =============================================================================

## What is wrong with a script (as `read` returns it), one sentence per fault.
## Empty when it's sound.
static func problems(script: Dictionary) -> Array[String]:
	var found: Array[String] = []
	var voice_ids: Array = (script.get("voices", {}) as Dictionary).keys()
	var speakers: Dictionary = script.get("speakers", {})
	var lessons: Array[Dictionary] = script.get("lessons", [] as Array[Dictionary])
	if voice_ids.is_empty():
		found.append("no voices are declared")
	if voice_ids.has(OFF):
		found.append("a voice can't be called '%s'" % OFF)
	if not speakers.has(ROBOT):
		found.append("the speakers don't include '%s'" % ROBOT)
	for who: Variant in speakers:
		var speaker: Variant = speakers[who]
		if not speaker is Dictionary or str(speaker.get("character", "")).is_empty():
			found.append("the speaker '%s' has no character" % who)
		elif not SIDES.has(speaker.get("side", SIDES[0])):
			found.append("the speaker '%s' stands on '%s', which is no side" % [who, speaker["side"]])
	if lessons.is_empty():
		found.append("no lessons were read")
	var ids: Dictionary = {}
	for lesson: Dictionary in lessons:
		var id: String = str(lesson.get("id", ""))
		if id.is_empty():
			found.append("a lesson has no id")
			continue
		if ids.has(id):
			found.append("two lessons are called '%s'" % id)
		ids[id] = true
		var moment: String = str(lesson.get("when", ""))
		if not MOMENTS.has(moment):
			found.append("'%s' answers no known moment ('%s')" % [id, moment])
		if holds(lesson) and PROMPT_ONLY_MOMENTS.has(moment):
			found.append("'%s' holds at a moment that can't wait ('%s')" % [id, moment])
		found.append_array(_line_problems(id, lesson, voice_ids, speakers))
	return found


static func _line_problems(id: String, lesson: Dictionary, voice_ids: Array,
		speakers: Dictionary) -> Array[String]:
	var found: Array[String] = []
	var lines: Array = lesson.get("lines", [])
	for line: Variant in lines:
		if not speakers.has(speaker_of(line)):
			found.append("'%s' has a line by '%s', who isn't a speaker" % [id, speaker_of(line)])
		for option: Variant in choice_of(line):
			if not voice_ids.has(option) and option != OFF:
				found.append("'%s' offers '%s', which isn't a voice" % [id, option])
		if line is Dictionary:
			for field: Variant in line:
				if not LINE_FIELDS.has(field) and not voice_ids.has(field):
					found.append("'%s' has a line with '%s', which is no voice and no field" % [id, field])
		for direction: String in DIRECTIONS:
			var said: String = direction_of(line, direction)
			if not said.is_empty() and not (DIRECTIONS[direction] as Array).has(said):
				found.append("'%s' has a line that %s '%s', which it can't" % [id, direction, said])
			if not said.is_empty() and not holds(lesson):
				found.append("'%s' is a prompt, and a prompt has no stage to direct" % id)
		var pointed: String = points_at(line)
		if not pointed.is_empty() and not TARGETS.has(pointed):
			found.append("'%s' points at '%s', which is no spot on screen" % [id, pointed])
		if not pointed.is_empty() and not holds(lesson):
			found.append("'%s' is a prompt, and a prompt has no stage to point from" % id)
		if not holds(lesson) and (line is Dictionary) \
				and (line.has("who") or not choice_of(line).is_empty()):
			found.append("'%s' is a prompt, and only the robot's own line can be one" % id)
	for voice: Variant in voice_ids:
		var spoken: int = spoken_lines(lesson, str(voice)).size()
		if spoken == 0:
			found.append("'%s' says nothing in '%s'" % [id, voice])
		elif not holds(lesson) and spoken > 1:
			found.append("'%s' is a prompt with more than one line in '%s'" % [id, voice])
	return found
