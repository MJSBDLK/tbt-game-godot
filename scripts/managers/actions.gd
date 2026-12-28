## Everything that can be done in the game, and the only way to do it. Whoever
## plays asks for the list, picks a GameAction and performs it:
##
##   ActionMenuPanel, SystemMenuPanel   draw the list as buttons
##   AgentCommands (tools/play)         reads it out and takes orders
##   EnemyAI                            acts through it
##
## A new action starts here: give it a Kind, list it (for_unit or general) with
## what blocks it, and do it in `perform`. The menus and the CLI then have it.
## Screens may change the game no other way (tests/unit/test_action_drift.gd,
## which also lists what hasn't moved here yet: most of what happens between
## missions).
##
## A player's walk isn't an action. It can be planned and taken back freely
## (Unit.add_waypoint to cancel_movement) and turns final with the action it
## leads to.
##
## Registered as Autoload "Actions".
extends Node


## A unit's turn is about to play out: its walk, then its swing.
signal unit_acting(action: GameAction)
## It has. `action.unit` is done, or its kill lets it walk again (striding).
signal unit_acted(action: GameAction)


# =============================================================================
# THE LIST
# =============================================================================

## What `unit` can do from where it stands, or as if it stood on `stand`.
## Empty once it has acted.
func for_unit(unit: Unit, stand: Tile = null) -> Array[GameAction]:
	if stand != null and stand != unit.current_tile:
		return as_if_standing(unit, stand, for_unit.bind(unit))
	var actions: Array[GameAction] = []
	if not unit.can_act:
		return actions
	if not unit.striding and unit.character_data != null:
		var moves := unit.character_data.equipped_moves.filter(
				func(move: Move) -> bool: return not UnitSheet.is_empty_move(move))
		for move: Move in moves:
			actions.append(_use_of(unit, move))
		for move: Move in moves:
			var arming := GameAction.new(GameAction.Kind.ARM_MOVE, "Arm " + move.move_name, unit, move)
			arming.blocked = unit.why_move_blocked(move)
			actions.append(arming)
	actions.append(wait_of(unit))
	return actions


## What the player can do that belongs to no unit.
func general() -> Array[GameAction]:
	var scene: Node = SceneRouter.get_current_scene()
	var actions: Array[GameAction] = []
	if scene == null or scene is BattleScene:  # null: a test's bare board
		actions.append(end_turn())
	if not scene is StartScreen:
		actions.append(save())
	actions.append(load_from())
	return actions


func _use_of(unit: Unit, move: Move) -> GameAction:
	var action := GameAction.new(GameAction.Kind.USE_MOVE, move.move_name, unit, move)
	for tile: Tile in MoveTargeting.get_valid_target_tiles(unit, move):
		var target: Unit = tile.current_unit
		action.targets.append(target)
		var sides := DisplacementSystem.side_landings(unit, target, move)
		if not sides.is_empty():
			action.landings[target] = sides
	action.blocked = unit.why_move_blocked(move)
	if action.targets.is_empty() and action.blocked != GameAction.LOCKED:
		action.blocked = GameAction.REACHES_NOBODY
	return action


## `move` aimed at `target`, from where `unit` stands.
func use(unit: Unit, move: Move, target: Unit, side: int = 0) -> GameAction:
	var action := _use_of(unit, move)
	action.target = target
	action.side = side
	return action


func wait_of(unit: Unit) -> GameAction:
	return GameAction.new(GameAction.Kind.WAIT, "Wait", unit)


func end_turn() -> GameAction:
	var action := GameAction.new(GameAction.Kind.END_TURN, "End Turn")
	if not TurnManager.is_player_phase():
		action.blocked = "it isn't your turn"
	return action


## `path`: the slot to overwrite, once choices_for asks for one.
func save(path: String = "") -> GameAction:
	var action := GameAction.new(GameAction.Kind.SAVE, "Save")
	action.save_path = path
	action.blocked = "only a campaign can be saved" if not CampaignManager.is_active() else _mid_stride()
	return action


func load_from(path: String = "") -> GameAction:
	var action := GameAction.new(GameAction.Kind.LOAD, "Load")
	action.save_path = path
	action.blocked = _mid_stride()
	return action


## A save doesn't record a Stride: loaded back, the unit would have its whole
## turn again.
func _mid_stride() -> String:
	var striding := _striding_units()
	return "" if striding.is_empty() \
			else "%s is in the middle of its Stride, so it walks or waits first" % striding[0].unit_name


func _striding_units() -> Array[Unit]:
	var striding: Array[Unit] = []
	for unit: Variant in TurnManager.get_player_units():  # freed ones linger after a battle
		if is_instance_valid(unit) and unit.striding:
			striding.append(unit)
	return striding


## The saves or slots `action` still needs one picked from, as SaveManager
## lists them. Reads the disk, so only when it's about to be asked.
func choices_for(action: GameAction) -> Array[Dictionary]:
	match action.kind:
		GameAction.Kind.SAVE:
			if SaveManager.find_free_manual_slot().is_empty():
				return SaveManager.list_manual_slots()
		GameAction.Kind.LOAD:
			return SaveManager.list_saves()
	return []


# =============================================================================
# WHERE A UNIT CAN STAND
# =============================================================================

## The tiles `unit` can end its walk on, the one it stands on first.
func stands_for(unit: Unit) -> Array[Tile]:
	var stands: Array[Tile] = [unit.current_tile]
	var reach := GridManager.get_remaining_movement_range(unit) if unit.striding \
			else GridManager.get_movement_range(unit)
	for tile: Tile in reach:
		if tile.current_unit == null:
			stands.append(tile)
	return stands


## Asks `question` as if `unit` stood on `stand` (EnemyTactics.stage).
func as_if_standing(unit: Unit, stand: Tile, question: Callable) -> Variant:
	var origin := unit.current_tile
	if stand == origin:
		return question.call()
	var side := EnemyTactics.live_side(unit, true)
	EnemyTactics.stage(unit, stand, side)
	var answer: Variant = question.call()
	EnemyTactics.stage(unit, origin, side)
	return answer


# =============================================================================
# DOING IT
# =============================================================================

## Why `action`, as filled in, can't be done; empty when it can.
func why_not(action: GameAction) -> String:
	if not action.blocked.is_empty():
		return action.blocked
	if action.unit != null and action.stand != action.unit.current_tile \
			and not stands_for(action.unit).has(action.stand):
		return "it can't end its walk there"
	if action.needs_target():
		if not action.targets.has(action.target):
			return "it can't be aimed there"
		# A foe doesn't pick: the push takes whichever side is open.
		if action.unit.faction == Enums.UnitFaction.PLAYER and action.landings.has(action.target) \
				and not action.landings[action.target].has(action.side):
			return "it needs a side to push to"
	if action.save_path.is_empty():
		if action.kind == GameAction.Kind.LOAD:
			return "there is no save to load" if choices_for(action).is_empty() else "it needs a save"
		if action.kind == GameAction.Kind.SAVE and not choices_for(action).is_empty():
			return "every slot is taken, so it needs one to overwrite"
	return ""


## Does `action`. False when it was refused, or the save or load failed.
## Awaiting a unit's turn sits through its whole fight, a level-up's press
## included: a caller that answers those presses itself must not await.
func perform(action: GameAction) -> bool:
	var problem := why_not(action)
	if not problem.is_empty():
		push_error("Actions: refused '%s': %s" % [action.label, problem])
		return false
	match action.kind:
		GameAction.Kind.USE_MOVE, GameAction.Kind.WAIT:
			await _play_turn(action)
		GameAction.Kind.ARM_MOVE:
			action.unit.assign_move(action.move)
		GameAction.Kind.END_TURN:
			TurnManager.force_end_player_turn()
		GameAction.Kind.SAVE:
			var written := SaveManager.write_manual_save() if action.save_path.is_empty() \
					else SaveManager.write_manual_save_to(action.save_path)
			return not written.is_empty()
		GameAction.Kind.LOAD:
			return SaveManager.load_save_and_continue(action.save_path)
	return true


## Using a move arms it. Vigil watches with the move already armed, and a foe
## keeps the last one it can counter with.
func arm_by_use(unit: Unit, move: Move) -> void:
	var arms := not move.keeps_watch if unit.faction == Enums.UnitFaction.PLAYER \
			else move.damage_type != Enums.DamageType.SUPPORT and move.attack_range > 0
	if arms:
		unit.assign_move(move)


func _play_turn(action: GameAction) -> void:
	var unit := action.unit
	if unit.faction == Enums.UnitFaction.PLAYER:
		for other: Unit in _striding_units():
			if other != unit:
				other.set_acted()  # it gave its second walk up
	unit_acting.emit(action)
	if action.stand != unit.current_tile:
		unit.clear_waypoints()
		unit.add_waypoint(action.stand)
		await unit.execute_planned_movement()
	await unit.play_deferred_walk()
	if action.kind == GameAction.Kind.USE_MOVE:
		arm_by_use(unit, action.move)
		action.move.displace_side = action.side
		await unit.execute_combat_sequence(action.target, action.move)
		action.move.displace_side = 0
	_settle(action)


## The fight is over, so the unit is done, unless its kill earned a Stride.
func _settle(action: GameAction) -> void:
	var unit := action.unit
	var is_players := unit.faction == Enums.UnitFaction.PLAYER
	if is_players and StridePassive.earned(unit, action.target):
		unit.commit_walk()
		unit.striding = true
		unit.spawn_text_callout("STRIDE", GameColors.TEXT_SECONDARY)
	else:
		unit.set_acted()
	unit_acted.emit(action)
	if is_players:
		# Deferred: whoever ordered this may still be putting the board back.
		TurnManager.check_end_player_turn.call_deferred()
