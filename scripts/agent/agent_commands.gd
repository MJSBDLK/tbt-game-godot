## The agent CLI's commands. One that acts presses what a player would press:
## InputManager.press_tile, the action menu's own signals, a panel's button.
## An order is checked whole before the first press: a refused one changes nothing.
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
		"act":
			_act(words)
		"end":
			if _is_at("end", AgentPrompt.Kind.BOARD):
				UIManager.request_end_turn()
		"continue":
			await _continue()
		"choose":
			_choose(" ".join(words))
		_:
			if not AgentRoster.VERBS.has(verb):
				_problem = "No command '%s'. `help` lists them." % verb
			elif not SceneRouter.get_current_scene() is IntermissionHub:
				_problem = "%s works between missions, from the hub." % verb
			else:
				answer = _roster.run(verb, words)
				_problem = _roster.problem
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
	_problem = "Can't %s now. The game is waiting on this:\n\n%s" % [verb, _view.now(true)]
	return false


# =============================================================================
# NAMING THINGS
# =============================================================================

## "x,y" as a cell, or null.
static func parse_cell(word: String) -> Variant:
	var parts := word.split(",")
	if parts.size() != 2 or not parts[0].is_valid_int() or not parts[1].is_valid_int():
		return null
	return Vector2i(int(parts[0]), int(parts[1]))


## An order's words: {unit, to, move, target, side, arm, waits, problem}.
##   <unit> [to x,y] <move> on <target> [side x,y]
##   <unit> [to x,y] [arm <move>] wait
static func parse_order(words: PackedStringArray) -> Dictionary:
	var order := {"unit": "", "to": null, "move": "", "target": "", "side": null, "arm": "",
			"waits": false, "problem": ""}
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
	if not rest.is_empty() and rest[-1] == "wait":
		order.waits = true
		rest = rest.slice(0, -1)
		if not rest.is_empty() and rest[0] == "arm":
			order.arm = " ".join(rest.slice(1))
		elif not rest.is_empty():
			order.problem = "A unit attacks or waits, not both. To change its counter: arm <move> wait"
		return order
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
	order.move = " ".join(rest)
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


## One of `unit`'s moves it could use now.
func _find_move(unit: Unit, move_name: String) -> Move:
	var wanted := AgentEvents.handle_for_name(move_name)
	var names: PackedStringArray = []
	for index: int in unit.character_data.equipped_moves.size():
		var move: Move = unit.character_data.equipped_moves[index]
		if UnitSheet.is_empty_move(move):
			continue
		names.append(move.move_name)
		if AgentEvents.handle_for_name(move.move_name) != wanted:
			continue
		if unit.is_move_index_locked(index):
			_problem = "%s is locked right now." % move.move_name
		elif not move.has_uses_remaining():
			_problem = "%s has no uses left." % move.move_name
		else:
			return move
		return null
	_problem = "%s has no move '%s'. It has %s." % [_events.handle_of(unit), move_name, ", ".join(names)]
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
	var plan := _plan(words)
	if not _problem.is_empty():
		return ""
	if plan.move == null:
		_problem = "Forecast what? forecast <unit> [to x,y] <move> on <target>"
		return ""
	return AgentView.standing_at(plan.unit, plan.stand, func() -> String:
		return _view.forecast(plan.unit, plan.move, plan.aim.current_unit))


# =============================================================================
# A UNIT'S TURN
# =============================================================================

## Checks an order against the board: {unit, stand, move, aim, side, arm}.
## `aim` and `side` are tiles. Sets the problem and stops at the first thing wrong.
func _plan(words: PackedStringArray) -> Dictionary:
	var order := parse_order(words)
	var plan := {"unit": null, "stand": null, "move": null, "aim": null, "side": null, "arm": null, "waits": order.waits}
	_problem = order.problem
	if not _problem.is_empty():
		return plan
	var unit := _find_unit(order.unit)
	if unit == null:
		return plan
	plan.unit = unit
	if unit.faction != Enums.UnitFaction.PLAYER:
		_problem = "%s isn't yours." % _events.handle_of(unit)
		return plan
	if not unit.can_act:
		_problem = "%s has already acted this turn." % _events.handle_of(unit)
		return plan
	plan.stand = unit.current_tile
	if order.to != null:
		var stands := AgentView.stands_of(unit)
		plan.stand = GridManager.get_tile(order.to.x, order.to.y)
		if not stands.has(plan.stand):
			_problem = _why_not_there(unit, order.to, stands)
			return plan
	if unit.striding:
		if not order.move.is_empty() or not order.arm.is_empty():
			_problem = "%s has struck already. It can only walk or wait." % _events.handle_of(unit)
		return plan
	if not order.arm.is_empty():
		plan.arm = _find_move(unit, order.arm)
	elif not order.move.is_empty():
		plan.move = _find_move(unit, order.move)
		if plan.move != null:
			AgentView.standing_at(unit, plan.stand, _take_aim.bind(plan, order))
	elif not order.waits:
		_problem = "Then what? Add a move and a target, or wait."
	return plan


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


## Who the move hits from the stand the unit is staged on, and for a sideways
## push which way.
func _take_aim(plan: Dictionary, order: Dictionary) -> void:
	var unit: Unit = plan.unit
	var move: Move = plan.move
	var from := "%d,%d" % [plan.stand.grid_x, plan.stand.grid_y]
	var tiles := MoveTargeting.get_valid_target_tiles(unit, move)
	var names: PackedStringArray = []
	for tile: Tile in tiles:
		names.append(_events.handle_of(tile.current_unit))
	if tiles.is_empty():
		_problem = "%s has nobody to hit from %s." % [move.move_name, from]
		return
	if order.target.is_empty():
		if tiles.size() > 1:
			_problem = "%s on whom? From %s: %s." % [move.move_name, from, ", ".join(names)]
			return
		plan.aim = tiles[0]
	else:
		var target := _find_unit(order.target)
		if target == null:
			return
		if not tiles.has(target.current_tile):
			_problem = "%s can't hit %s from %s. It can hit %s." % [move.move_name,
					_events.handle_of(target), from, ", ".join(names)]
			return
		plan.aim = target.current_tile
	if move.displace_vector != "sideways" or move.displace_distance <= 0:
		return
	var landings: Array = DisplacementSystem.side_landings(unit, plan.aim.current_unit).values()
	if landings.is_empty():
		return
	for landing: Tile in landings:
		if order.side == EnemyTactics.cell_of(landing):
			plan.side = landing
	if plan.side == null:
		_problem = "%s pushes sideways. Add which cell: side %s" % [move.move_name,
				" or side ".join(AgentView.cells_text(landings).split(" "))]


func _act(words: PackedStringArray) -> void:
	if not _is_at("act", AgentPrompt.Kind.BOARD):
		return
	var plan := _plan(words)
	if _problem.is_empty():
		_press(plan)


func _press(plan: Dictionary) -> void:
	var unit: Unit = plan.unit
	var is_striding := unit.striding
	if not is_striding:
		InputManager.press_tile(unit.current_tile)
		_events.note_aside()
	# The stand twice marks the walk and confirms it; its own tile stays put.
	if plan.stand != unit.current_tile:
		InputManager.press_tile(plan.stand)
	InputManager.press_tile(plan.stand)
	if is_striding:
		return
	assert(GameStateManager.current_state == Enums.InputState.ACTION_MENU_OPEN,
			"AgentCommands: the walk should end in the action menu")
	_events.note_aside()
	var menu := UIManager.get_action_menu_panel() as ActionMenuPanel
	if plan.arm != null:
		menu.assign_move_selected.emit(plan.arm)
	if plan.move == null:
		menu.wait_selected.emit()
		return
	menu.move_selected.emit(plan.move)
	_events.note_aside()
	InputManager.press_tile(plan.aim)
	if plan.side != null:
		InputManager.press_tile(plan.side)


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


func _choose(wanted: String) -> void:
	var choices := _view.choices()
	if choices.is_empty():
		_problem = "Nothing to choose. The game is waiting on this:\n\n%s" % _view.now(true)
		return
	var picked: Dictionary = {}
	if wanted.is_valid_int() and int(wanted) >= 1 and int(wanted) <= choices.size():
		picked = choices[int(wanted) - 1]
	for choice: Dictionary in choices:
		if picked.is_empty() and not wanted.is_empty() \
				and str(choice.label).to_lower().begins_with(wanted.to_lower()):
			picked = choice
	if picked.is_empty():
		_problem = "'%s' isn't on the list.\n\n%s" % [wanted, _view.now()]
		return
	(picked.press as Callable).call()
