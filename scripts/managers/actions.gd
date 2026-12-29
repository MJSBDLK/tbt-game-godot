## Everything that can be done in the game, and the only way to do it. Whoever
## plays asks for the list, picks a GameAction and performs it:
##
##   for_unit     a unit's turn        ActionMenuPanel
##   for_member   between missions     Manage Units (rail, sheet, workbench, bEXP)
##   general      the rest             SystemMenuPanel, the hub, the main menu
##
## The agent CLI (AgentCommands, tools/play) reads out all three and takes
## orders; EnemyAI acts through `perform` too.
##
## A new action starts here: give it a Kind, list it with what blocks it, and do
## it in `perform`. The CLI then has it, and its screen draws it from the list.
## Screens may change the game no other way (tests/unit/test_action_drift.gd).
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
## Something was done to a squad member between missions.
signal squad_changed()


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


## What can be done with a member of the squad between missions.
func for_member(member: CharacterData) -> Array[GameAction]:
	var actions: Array[GameAction] = [seating_of(member)]
	for row: Array in UnitSheet.STAT_ROWS:
		actions.append(stat_up(member, row[0]))
	for row: Array in UnitSheet.STAT_ROWS:
		actions.append(take_back_stat_up(member, row[0]))
	for move_name: String in Learnset.unequipped_moves(member):
		actions.append(equip(member, move_name))
	for passive_name: String in Learnset.unequipped_passives(member):
		actions.append(equip(member, passive_name))
	actions.append(give_bonus_xp(member))
	return actions


## What the player can do in `scene` that belongs to nobody in particular.
func general(scene: Node = SceneRouter.get_current_scene()) -> Array[GameAction]:
	if not CampaignManager.get_recruit_offer().is_empty():
		return [recruit()]
	var actions: Array[GameAction] = []
	if scene == null or scene is BattleScene:  # null: a test's bare board
		actions.append(end_turn())
	if scene is IntermissionHub:
		actions.append(begin_mission())
	if scene is StartScreen:
		actions.append(new_campaign())
	else:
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


## Deploy or Bench, whichever would change something.
func seating_of(member: CharacterData) -> GameAction:
	if CampaignManager.is_deployed(member.character_id):
		return _about(member, GameAction.Kind.BENCH, "Bench")
	var action := _about(member, GameAction.Kind.DEPLOY, "Deploy")
	var cap := CampaignManager.get_squad_cap()
	if cap > 0 and CampaignManager.get_deployed_roster().size() >= cap:
		action.blocked = "the squad is full"
	return action


## `stat_name` is CharacterData's ("strength"). A StatUp may pass the class cap.
func stat_up(member: CharacterData, stat_name: String) -> GameAction:
	var action := _about(member, GameAction.Kind.STAT_UP, "StatUp " + UnitSheet.stat_label(stat_name), stat_name)
	if member.get_allocated_points(stat_name) >= StatAllocation.PER_STAT_CAP:
		action.blocked = "%d points is the per-stat cap" % StatAllocation.PER_STAT_CAP
	elif member.unspent_stat_ups() <= 0:
		action.blocked = "no StatUp to spend"
	return action


func take_back_stat_up(member: CharacterData, stat_name: String) -> GameAction:
	var action := _about(member, GameAction.Kind.TAKE_BACK_STAT_UP,
			"Take back " + UnitSheet.stat_label(stat_name), stat_name)
	if member.get_allocated_points(stat_name) <= 0:
		action.blocked = "nothing allocated here"
	return action


## A move or a passive; no two share a name. Slots count from 1.
func equip(member: CharacterData, equipment: String, slot: int = 0) -> GameAction:
	var action := _about(member, GameAction.Kind.EQUIP, "Equip " + equipment, equipment)
	action.counts = "slot"
	action.number = slot
	if Learnset.unequipped_moves(member).has(equipment):
		action.move = MoveData.get_move(equipment)
		action.most = Learnset.MOVE_SLOTS
	elif Learnset.unequipped_passives(member).has(equipment):
		action.most = Learnset.passive_slots(member.level)
	else:
		action.blocked = "it isn't one %s has spare" % member.character_name
	return action


## Never more than fills the level at hand: each level is its own decision.
func give_bonus_xp(member: CharacterData, amount: int = 0) -> GameAction:
	var action := _about(member, GameAction.Kind.GIVE_BONUS_XP, "Give bonus XP")
	action.counts = "amount"
	action.number = amount
	action.most = mini(SquadManager.bonus_xp_pool, CharacterData.XP_PER_LEVEL - member.experience)
	if SquadManager.bonus_xp_pool <= 0:
		action.blocked = "there's no bonus XP to give"
	return action


func _about(member: CharacterData, kind: GameAction.Kind, label: String, subject: String = "") -> GameAction:
	var action := GameAction.new(kind, label)
	action.member = member
	action.subject = subject
	return action


func new_campaign() -> GameAction:
	return GameAction.new(GameAction.Kind.NEW_CAMPAIGN, "New Campaign")


func begin_mission() -> GameAction:
	var action := GameAction.new(GameAction.Kind.BEGIN_MISSION, "Begin Mission")
	if not CampaignManager.is_active():
		action.blocked = "there's no campaign"
	elif CampaignManager.get_deployed_roster().is_empty():
		action.blocked = "deploy at least one unit"
	return action


func recruit(json_path: String = "") -> GameAction:
	var action := GameAction.new(GameAction.Kind.RECRUIT, "Recruit")
	action.path = json_path
	if CampaignManager.get_recruit_offer().is_empty():
		action.blocked = "nobody is asking to join"
	return action


## `path`: the slot to overwrite, once choices_for asks for one.
func save(path: String = "") -> GameAction:
	var action := GameAction.new(GameAction.Kind.SAVE, "Save")
	action.path = path
	action.blocked = "only a campaign can be saved" if not CampaignManager.is_active() else _mid_stride()
	return action


func load_from(path: String = "") -> GameAction:
	var action := GameAction.new(GameAction.Kind.LOAD, "Load")
	action.path = path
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


## What `action` still needs one picked from, each with its `path`: saves and
## slots as SaveManager lists them, or recruits. Saves are read off the disk, so
## only when it's about to be asked.
func choices_for(action: GameAction) -> Array[Dictionary]:
	match action.kind:
		GameAction.Kind.SAVE:
			if SaveManager.find_free_manual_slot().is_empty():
				return SaveManager.list_manual_slots()
		GameAction.Kind.LOAD:
			return SaveManager.list_saves()
		GameAction.Kind.RECRUIT:
			var offered: Array[Dictionary] = []
			for json_path: String in CampaignManager.get_recruit_offer():
				offered.append({"path": json_path})
			return offered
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
	if action.most > 0 and (action.number < 1 or action.number > action.most):
		return "it needs a number: %s 1 to %d" % [action.counts, action.most]
	if action.path.is_empty():
		if action.kind == GameAction.Kind.LOAD:
			return "there is no save to load" if choices_for(action).is_empty() else "it needs a save"
		if action.kind == GameAction.Kind.SAVE and not choices_for(action).is_empty():
			return "every slot is taken, so it needs one to overwrite"
	if action.kind == GameAction.Kind.RECRUIT and not CampaignManager.get_recruit_offer().has(action.path):
		return "it needs one of those who ask to join"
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
			var written := SaveManager.write_manual_save() if action.path.is_empty() \
					else SaveManager.write_manual_save_to(action.path)
			return not written.is_empty()
		GameAction.Kind.LOAD:
			return SaveManager.load_save_and_continue(action.path)
		GameAction.Kind.NEW_CAMPAIGN:
			CampaignManager.start_campaign(StartScreen.START_LEVEL, StartScreen.CAMPAIGN_MISSIONS,
					StartScreen.RECRUIT_POOL)
		GameAction.Kind.BEGIN_MISSION:
			CampaignManager.deploy_to_current_mission()
		GameAction.Kind.RECRUIT:
			CampaignManager.take_recruit(action.path)
		_:
			_change_squad(action)
	return true


func _change_squad(action: GameAction) -> void:
	var member := action.member
	match action.kind:
		GameAction.Kind.DEPLOY, GameAction.Kind.BENCH:
			CampaignManager.seat(member.character_id, action.kind == GameAction.Kind.DEPLOY)
		GameAction.Kind.STAT_UP:
			member.set_allocated_points(action.subject, member.get_allocated_points(action.subject) + 1)
		GameAction.Kind.TAKE_BACK_STAT_UP:
			member.set_allocated_points(action.subject, member.get_allocated_points(action.subject) - 1)
		GameAction.Kind.EQUIP:
			if action.move != null:
				Learnset.equip_move(member, action.number - 1, action.subject)
			else:
				Learnset.equip_passive(member, action.number - 1, action.subject)
		GameAction.Kind.GIVE_BONUS_XP:
			SquadManager.commit_bexp_pour(member, action.number)
	squad_changed.emit()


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
