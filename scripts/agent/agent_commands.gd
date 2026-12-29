## The agent CLI's commands. What can be done, and doing it, is Actions': an
## order names an action by the words on its button, so a new one works here
## without a line of code. An order is checked whole first: a refused one
## changes nothing.
##
## A unit's turn is ordered here and a squad member's in AgentRoster. Talk, a
## level-up and a result change nothing, so those are answered by pressing on.
##
## The words are listed in tools/play/play.js (HELP).
class_name AgentCommands
extends RefCounted


## Cells a refused walk suggests instead; `options` has them all.
const NEAREST_SHOWN: int = 8

var _tree: SceneTree = null
var _events: AgentEvents = null
var _view: AgentView = null
var _roster := AgentRoster.new()
## Why the command was refused; empty while it is fine.
var _problem: String = ""


func _init(tree: SceneTree, events: AgentEvents) -> void:
	_tree = tree
	_events = events
	_view = AgentView.new(events)


## Runs one command: {ok, text}. A question answers with what it asked for; an
## action answers with what happened and what the game waits on now.
func run(args: PackedStringArray) -> Dictionary:
	if not await AgentPrompt.settle(_tree):
		return _stuck()
	# An agent may quote a whole order or none of it.
	var words := " ".join(args).split(" ", false)
	var verb := words[0] if not words.is_empty() else ""
	words = words.slice(1)
	_problem = ""
	var answer := ""
	match verb:
		"look":
			answer = _with_events(_view.now())
		"unit":
			answer = _unit_answer(words, _view.sheet)
		"options":
			answer = _unit_answer(words, _view.options)
		"forecast":
			answer = _forecast(words)
		"danger":
			answer = _danger(words)
		"roster":
			answer = _between_missions(verb, _roster.text, words)
		"act" when SceneRouter.get_current_scene() is IntermissionHub:
			answer = _between_missions(verb, _roster.act, words)
		"act":
			_act(words)
		"continue":
			await _continue()
		"choose":
			_choose(" ".join(words))
		_:
			var action := _general_action(verb)
			if action != null:
				await _take(action, " ".join(words))
			else:
				_problem = "No command '%s' here. `help` lists them." % verb
	if not _problem.is_empty():
		return {"ok": false, "text": _problem}
	if not answer.is_empty():
		return {"ok": true, "text": answer}
	if not await AgentPrompt.settle(_tree):
		return _stuck()
	return {"ok": true, "text": _with_events(_view.now(true))}


func _with_events(text: String) -> String:
	var lines := _events.take()
	return text if lines.is_empty() else "%s\n\n%s" % ["\n".join(lines), text]


## The game stopped coming back to the player: a softlock, so say all we know.
func _stuck() -> Dictionary:
	return {"ok": false, "text": _with_events(
			"STUCK: the game hasn't asked for anything in %d seconds. That's a bug. Input state %s, phase %s, scene %s." % [
			AgentPrompt.SETTLE_TIMEOUT_MSEC / 1000, Enums.InputState.keys()[GameStateManager.current_state],
			Enums.TurnPhase.keys()[TurnManager.current_phase], SceneRouter.get_current_scene()])}


func _is_at(verb: String, kind: AgentPrompt.Kind) -> bool:
	if AgentPrompt.kind() == kind:
		return true
	_problem = _not_now(verb)
	return false


func _not_now(verb: String) -> String:
	return "Can't %s now. The game is waiting on this:\n\n%s" % [verb, _view.now(true)]


func _between_missions(verb: String, answer: Callable, words: PackedStringArray) -> String:
	if AgentPrompt.kind() != AgentPrompt.Kind.MENU or not SceneRouter.get_current_scene() is IntermissionHub:
		_problem = _not_now(verb)
		return ""
	var text: String = answer.call(words)
	_problem = _roster.problem
	if not _problem.is_empty():
		return ""
	# This is Manage Units, in words: the tutor explains StatUps when it opens.
	if (SceneRouter.get_current_scene() as IntermissionHub).unspent_statups() > 0:
		UIManager.tutor.raise("statups_waiting")
	return text if not UIManager.tutor.is_speaking() else "%s\n\n%s" % [text, _view.now()]


# =============================================================================
# NAMING THINGS
# =============================================================================

## "x,y" as a cell, or null.
static func parse_cell(word: String) -> Variant:
	var parts := word.split(",")
	if parts.size() != 2 or not parts[0].is_valid_int() or not parts[1].is_valid_int():
		return null
	return Vector2i(int(parts[0]), int(parts[1]))


## An order's words: {unit, to, action, target, side, problem}.
##   <unit> [to x,y] <action> [on <target>] [side x,y]
static func parse_order(words: PackedStringArray) -> Dictionary:
	var order := {"unit": "", "to": null, "action": "", "target": "", "side": null, "problem": ""}
	if words.is_empty():
		order.problem = "Who? Name a unit."
		return order
	order.unit = words[0]
	var rest := words.slice(1)
	if not rest.is_empty() and rest[0] == "to":
		order.to = parse_cell(rest[1]) if rest.size() > 1 else null
		if order.to == null:
			order.problem = "`to` needs a cell, like: to 3,-2"
			return order
		rest = rest.slice(2)
	var side_at := rest.find("side")
	if side_at >= 0:
		order.side = parse_cell(rest[side_at + 1]) if rest.size() > side_at + 1 else null
		if order.side == null:
			order.problem = "`side` needs a cell, like: side 3,-2"
			return order
		rest = rest.slice(0, side_at)
	var target_at := rest.rfind("on")
	if target_at >= 0:
		order.target = " ".join(rest.slice(target_at + 1))
		rest = rest.slice(0, target_at)
	order.action = " ".join(rest)
	return order


## A living unit by handle, by the start of one, or by its cell.
func _find_unit(word: String) -> Unit:
	var cell: Variant = parse_cell(word)
	var wanted := AgentEvents.handle_for_name(word)
	var starting: Array[Unit] = []
	var everyone: Array[Unit] = []
	everyone.append_array(TurnManager.get_player_units())
	everyone.append_array(TurnManager.get_enemy_units())
	for unit: Unit in everyone:
		if unit.is_defeated():
			continue
		var handle := _events.handle_of(unit)
		if handle == wanted or (cell != null and EnemyTactics.cell_of(unit.current_tile) == cell):
			return unit
		if not wanted.is_empty() and handle.begins_with(wanted):
			starting.append(unit)
	if cell == null and starting.size() == 1:
		return starting[0]
	var names: PackedStringArray = []
	for unit: Unit in (starting if cell == null and not starting.is_empty() else everyone):
		if not unit.is_defeated():
			names.append(_events.handle_of(unit))
	_problem = "%s '%s'. There's %s." % ["Several units match" if starting.size() > 1 else "No unit is called",
			word, ", ".join(names)]
	return null


# =============================================================================
# QUESTIONS
# =============================================================================

func _unit_answer(words: PackedStringArray, answer: Callable) -> String:
	if not _is_at("look at a unit", AgentPrompt.Kind.BOARD):
		return ""
	var unit := _find_unit(" ".join(words))
	return answer.call(unit) if unit != null else ""


func _danger(words: PackedStringArray) -> String:
	if not _is_at("check danger", AgentPrompt.Kind.BOARD):
		return ""
	if words.is_empty():
		return _view.danger()
	var cell: Variant = parse_cell(words[0])
	var tile := GridManager.get_tile(cell.x, cell.y) if cell != null else null
	if tile == null:
		_problem = "No tile at '%s'." % words[0]
		return ""
	return "%s is %s." % [words[0], _view.danger_at(tile)]


func _forecast(words: PackedStringArray) -> String:
	if not _is_at("forecast", AgentPrompt.Kind.BOARD):
		return ""
	var action := _plan(words)
	if action == null:
		return ""
	if not action.needs_target():
		_problem = "Forecast what? forecast <unit> [to x,y] <move> on <target>"
		return ""
	return Actions.as_if_standing(action.unit, action.stand,
			_view.forecast.bind(action.unit, action.move, action.target))


# =============================================================================
# A UNIT'S TURN
# =============================================================================

## The action an order describes, filled in and ready to perform; null, with
## the problem set, at the first thing wrong.
func _plan(words: PackedStringArray) -> GameAction:
	var order := parse_order(words)
	_problem = order.problem
	if not _problem.is_empty():
		return null
	var unit := _find_unit(order.unit)
	if unit == null:
		return null
	if unit.faction != Enums.UnitFaction.PLAYER:
		_problem = "%s isn't yours." % _events.handle_of(unit)
		return null
	if not unit.can_act:
		_problem = "%s has already acted this turn." % _events.handle_of(unit)
		return null
	var stand := unit.current_tile
	if order.to != null:
		var stands := Actions.stands_for(unit)
		stand = GridManager.get_tile(order.to.x, order.to.y)
		if not stands.has(stand):
			_problem = _why_not_there(unit, order.to, stands)
			return null
	var action := _named_action(unit, stand, order.action)
	if action == null:
		return null
	if action.is_free() and stand != unit.current_tile:
		_problem = "%s doesn't take a turn, so it comes without a walk. Order it first, then the walk." % action.label
	elif action.needs_target():
		_take_aim(action, order)
	elif not order.target.is_empty():
		_problem = "%s isn't aimed at anyone." % action.label
	return action if _problem.is_empty() else null


func _why_not_there(unit: Unit, cell: Vector2i, stands: Array[Tile]) -> String:
	var tile := GridManager.get_tile(cell.x, cell.y)
	var reason := "that's out of its reach"
	if tile == null:
		reason = "the map has no such cell"
	elif tile.current_unit != null:
		reason = "%s stands there" % _events.handle_of(tile.current_unit)
	var steps_from_it := func(stand: Tile) -> int:
		return absi(stand.grid_x - cell.x) + absi(stand.grid_y - cell.y)
	stands.sort_custom(func(first: Tile, second: Tile) -> bool:
		return steps_from_it.call(first) < steps_from_it.call(second))
	return "%s can't end its walk at %d,%d: %s. The nearest it can: %s" % [_events.handle_of(unit),
			cell.x, cell.y, reason, AgentView.cells_text(stands.slice(0, NEAREST_SHOWN))]


## The action called `words` that `unit` could take from `stand`.
func _named_action(unit: Unit, stand: Tile, words: String) -> GameAction:
	var wanted := AgentEvents.handle_for_name(words)
	var labels: PackedStringArray = []
	for action: GameAction in Actions.for_unit(unit, stand):
		# A second walk (Stride) has nothing to do at the end of it but stop.
		if AgentEvents.handle_for_name(action.label) == wanted or (unit.striding and wanted.is_empty()):
			if action.blocked.is_empty():
				return action
			_problem = "Not %s from %s: %s." % [action.label, AgentView.cells_text([stand]), action.blocked]
			return null
		labels.append(action.label)
	if unit.striding:
		_problem = "%s has struck already. It can only walk or wait." % _events.handle_of(unit)
	else:
		_problem = "%s It can: %s." % ["Then what?" if wanted.is_empty()
				else "%s has no '%s'." % [_events.handle_of(unit), words], ", ".join(labels)]
	return null


## Whom the action is aimed at, and for a sideways push which way.
func _take_aim(action: GameAction, order: Dictionary) -> void:
	var from := AgentView.cells_text([action.stand])
	var names: PackedStringArray = []
	for target: Unit in action.targets:
		names.append(_events.handle_of(target))
	if order.target.is_empty():
		if action.targets.size() > 1:
			_problem = "%s on whom? From %s: %s." % [action.label, from, ", ".join(names)]
			return
		action.target = action.targets[0]
	else:
		action.target = _find_unit(order.target)
		if action.target == null:
			return
		if not action.targets.has(action.target):
			_problem = "%s can't hit %s from %s. It can hit %s." % [action.label,
					_events.handle_of(action.target), from, ", ".join(names)]
			return
	var sides: Dictionary = action.landings.get(action.target, {})
	for side: int in sides:
		if order.side == EnemyTactics.cell_of(sides[side]):
			action.side = side
	if not sides.is_empty() and action.side == 0:
		_problem = "%s pushes sideways. Add which cell: side %s" % [action.label,
				" or side ".join(AgentView.cells_text(sides.values()).split(" "))]


func _act(words: PackedStringArray) -> void:
	if not _is_at("act", AgentPrompt.Kind.BOARD):
		return
	var action := _plan(words)
	if action == null:
		return
	_hear_the_steps(action)
	Actions.perform(action)  # not awaited: it may stop for a level-up, which `continue` answers


## The tutor's asides sit beside the screen steps an order skips. She'd have
## said them to a player taking the same turn, so they are raised here.
func _hear_the_steps(action: GameAction) -> void:
	if action.is_free() or action.unit.striding:
		return
	var steps: Array[String] = ["unit_selected", "menu_opened"]
	if action.stand != action.unit.current_tile:
		steps.insert(1, "path_marked")
	if action.needs_target():
		steps.append("targeting")
	for step: String in steps:
		UIManager.tutor.raise(step)
		_events.note_aside()


# =============================================================================
# WHAT BELONGS TO NOBODY
# =============================================================================

## End Turn, Begin Mission, Save: called by the first word on their button.
func _general_action(verb: String) -> GameAction:
	for action: GameAction in Actions.general():
		if AgentView.verb_of(action) == verb:
			return action
	return null


## `wanted`: which save, slot or recruit, when it asks.
func _take(action: GameAction, wanted: String) -> void:
	if not AgentPrompt.kind() in [AgentPrompt.Kind.BOARD, AgentPrompt.Kind.MENU, AgentPrompt.Kind.RECRUIT]:
		_problem = _not_now(AgentView.verb_of(action))
		return
	var choices := Actions.choices_for(action) if action.blocked.is_empty() else ([] as Array[Dictionary])
	if not choices.is_empty():
		var labels: PackedStringArray = []
		for choice: Dictionary in choices:
			labels.append(AgentView.choice_text(action, choice))
		var picked := _pick(labels, wanted)
		if picked < 0:
			_problem = AgentView.which_text(action, labels)
			return
		action.path = choices[picked].path
	var reason := Actions.why_not(action)
	if not reason.is_empty():
		_problem = "Can't %s: %s." % [AgentView.verb_of(action), reason]
	elif choices.is_empty() and not wanted.is_empty():
		_problem = "%s takes nothing after it. Nothing was done." % action.label
	elif not await Actions.perform(action):
		_problem = "%s failed." % action.label


# =============================================================================
# EVERYTHING THAT ISN'T THE BOARD
# =============================================================================

func _continue() -> void:
	match AgentPrompt.kind():
		AgentPrompt.Kind.LEVEL_UP:
			var panel := UIManager._level_up_celebration
			while not panel._finished:
				panel._on_press()  # the first may only skip the reveal
		AgentPrompt.Kind.RESULT:
			UIManager._battle_result_panel._on_continue_pressed()
		AgentPrompt.Kind.CAMPAIGN_OVER:
			(SceneRouter.get_current_scene() as CampaignCompleteScreen)._on_continue_pressed()
		AgentPrompt.Kind.DIALOGUE:
			await _hear_out()
		_:
			_problem = "Nothing to continue. The game is waiting on this:\n\n%s" % _view.now(true)


## Presses through the talk up to its end or a question, noting each line after
## the one the last answer showed.
func _hear_out() -> void:
	if UIManager.tutor.panel().is_offering():
		_problem = "That one needs an answer:\n\n%s" % _view.now()
		return
	var shown := AgentView.spoken_line()
	while AgentPrompt.kind() == AgentPrompt.Kind.DIALOGUE and not UIManager.tutor.panel().is_offering():
		var box := UIManager.tutor.panel()
		if AgentView.spoken_line() != shown:
			_events.note(AgentView.spoken_line())
		if box.is_typing():
			box.press()
		box.press()
		await _tree.process_frame


## An answer to the tutor.
func _choose(wanted: String) -> void:
	if AgentPrompt.kind() != AgentPrompt.Kind.DIALOGUE or not UIManager.tutor.panel().is_offering():
		_problem = "Nothing to choose. The game is waiting on this:\n\n%s" % _view.now(true)
		return
	var answers := UIManager.tutor.panel().options_on_screen()
	var picked := _pick(PackedStringArray(answers.values()), wanted)
	if picked < 0:
		_problem = "'%s' isn't on the list.\n\n%s" % [wanted, _view.now()]
		return
	UIManager.tutor.panel().choose(answers.keys()[picked])


## The place in `labels` of a number, or of how one begins; -1 for neither.
static func _pick(labels: PackedStringArray, wanted: String) -> int:
	if wanted.is_valid_int():
		return int(wanted) - 1 if int(wanted) >= 1 and int(wanted) <= labels.size() else -1
	var beginning := AgentEvents.handle_for_name(wanted)
	for index: int in labels.size():
		if not beginning.is_empty() and AgentEvents.handle_for_name(labels[index]).begins_with(beginning):
			return index
	return -1
