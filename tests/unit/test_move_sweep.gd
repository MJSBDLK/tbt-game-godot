## Every move in the bank, used once the way an agent uses it: found in
## `options`, ordered with `act`. Each must do what its entry in
## basic_move_bank.json promises. A misspelled status or a rule nothing carries
## out is silent in play; here the promise goes unkept.
extends "res://tests/helpers/small_battle.gd"


const MOVE_BANK: String = "res://data/moves/basic_move_bank.json"
## Tries per move. Rummage picks one of three gifts, Roar asks who is brave.
const TRIES: int = 12
## A status that sits in each slot, for moves that name the slot.
const SLOT_EXAMPLES: Dictionary = {"BUFF": "RALLIED", "DEBUFF": "POISON"}

static var _bank: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(MOVE_BANK))

var _friend: Unit = null
var _foe_beside: Unit = null
var _commands: AgentCommands = null


func before_each() -> void:
	super()
	_friend = _spawn(1, 0, Enums.UnitFaction.PLAYER)
	_foe_beside = _spawn(5, 1, Enums.UnitFaction.ENEMY)
	TurnManager._player_units = [_hero, _bystander, _friend] as Array[Unit]
	TurnManager._enemy_units = [_foe, _foe_beside] as Array[Unit]
	TurnManager.turn_count = 1
	SceneRouter._current_scene = autofree(BattleScene.new())  # what the CLI takes for a battle
	Engine.time_scale = 100.0


func after_each() -> void:
	super()
	SceneRouter._current_scene = null
	TurnManager.turn_count = 0
	Engine.time_scale = 1.0


# =============================================================================
# THE BOARD: whatever the move needs to do its job
# =============================================================================

func _everyone() -> Array[Unit]:
	return [_hero, _bystander, _friend, _foe, _foe_beside]


## The user can't miss or fail a roll, everyone is hurt but nobody can fall,
## and there is room to be pushed, pulled or thrown.
func _set_the_board(move: Move, attempt: int) -> void:
	for unit: Unit in _everyone():
		unit.character_data.base_max_hp = 2000
		unit.character_data.constitution = 1
		unit.current_hp = 1000
		_give(unit, ["Bonk"])
	_hero.character_data.base_skill = 900
	_hero.character_data.base_special = 90
	_hero.character_data.constitution = 90
	if attempt % 2 == 1:
		_foe.character_data.equipped_passives = ["Bravery"]
	var reach := clampi(move.attack_range, 1, 2)
	_hero.move_to_tile(_tile(3, 1))
	if move.targets_allies():
		_foe.move_to_tile(_tile(6, 1))
		_foe_beside.move_to_tile(_tile(6, 2))
		_bystander.move_to_tile(_tile(3 - reach, 1))
	else:
		_foe_beside.move_to_tile(_tile(3 + reach, 2))
		_foe.move_to_tile(_tile(3 + reach, 1))
		_bystander.move_to_tile(_tile(3, 0))
	_friend.move_to_tile(_tile(3, 2))
	var target := _target_of(move)
	for unit_and_names: Array in [[target, move.cleanse_effects], [target, move.steal_slots],
			[_hero, move.give_slots], [_hero, move.self_cleanse_effects]]:
		var names: PackedStringArray = unit_and_names[1]
		if not names.is_empty():
			_carry(unit_and_names[0], names[attempt % names.size()])


func _target_of(move: Move) -> Unit:
	if move.target_type == Enums.TargetType.SELF:
		return _hero
	return _bystander if move.targets_allies() else _foe


func _carry(unit: Unit, status: String) -> void:
	assert_true(StatusEffectSystem.apply_status_effect_by_name(unit, unit, SLOT_EXAMPLES.get(status, status)),
			"%s is a status" % status)


# =============================================================================
# WHAT IT PROMISES, AND WHAT IT DID
# =============================================================================

## What `entry` of the move bank says the move does, in _done_since's words.
func _promises(entry: Dictionary) -> Array[String]:
	var promises: Array[String] = []
	if entry.get("heal", false):
		promises.append("healing")
	elif entry.basePower > 0 or entry.has("decimate"):
		promises.append("damage")
	var on_hit: Dictionary = entry.get("onHit", {})
	if on_hit.has("displace") or on_hit.has("swap"):
		promises.append("a unit moved")
	if on_hit.has("pact"):
		promises.append("gains PACT")
	for lost: String in on_hit.get("cleanse", []) + on_hit.get("selfCleanse", []):
		promises.append("loses " + str(SLOT_EXAMPLES.get(lost.to_upper(), lost.to_upper())))
	for passed: String in on_hit.get("steal", []) + on_hit.get("give", []):
		promises.append("loses " + str(SLOT_EXAMPLES[passed.to_upper()]))
		promises.append("gains " + str(SLOT_EXAMPLES[passed.to_upper()]))
	if on_hit.has("scheduled"):
		promises.append("gains " + str(on_hit.scheduled.marker).to_upper())
	var gifts: Array = [on_hit.get("selfEffect", {})] + on_hit.get("oneOf", [])
	var status: Dictionary = entry.get("statusEffect", {})
	gifts.append(status)
	var by_predicate: Dictionary = status.get("conditional", {})
	gifts.append_array([by_predicate.get("then", {}), by_predicate.get("else", {})])
	for gift: Dictionary in gifts:
		if gift.has("effect"):
			promises.append("gains " + str(gift.effect).to_upper())
		elif gift.has("healPct"):
			promises.append("healing")
	return promises


func _snapshot() -> Dictionary:
	var before: Dictionary = {}
	for unit: Unit in _everyone():
		var statuses: Dictionary = {}
		for effect: StatusEffect in unit.active_status_effects:
			statuses[effect.effect_type_name] = effect.stacks
		if unit.pending_crit:
			statuses["CRITICAL"] = 1
		before[unit] = {"hp": unit.current_hp, "tile": unit.current_tile, "statuses": statuses}
	return before


## What changed since `before`. A counter hurts only the user, and that isn't
## the move's doing.
func _done_since(before: Dictionary, told: String) -> Array[String]:
	var done: Array[String] = []
	var now := _snapshot()
	for unit: Unit in now:
		var was: Dictionary = before[unit]
		if now[unit].hp > was.hp:
			done.append("healing")
		elif now[unit].hp < was.hp and unit != _hero:
			done.append("damage")
		if now[unit].tile != was.tile:
			done.append("a unit moved")
		for status: String in now[unit].statuses:
			if now[unit].statuses[status] > was.statuses.get(status, 0):
				done.append("gains " + status)
		for status: String in was.statuses:
			if not now[unit].statuses.has(status):
				done.append("loses " + status)
	if told.contains("CRIT"):
		done.append("gains CRITICAL")  # spent on the hit itself
	return done


# =============================================================================
# THE SWEEP
# =============================================================================

func _ask(words: String) -> String:
	var reply: Dictionary = await _commands.run(words.split(" "))
	assert_true(reply.ok, "%s: %s" % [words, reply.text])
	return reply.text


func test_a_move_does_what_it_promises(move_name: String = use_parameters(MoveData.get_move_names())) -> void:
	var unkept := _promises(_bank[move_name])
	assert_gt(unkept.size(), 0, "%s promises nothing" % move_name)
	for attempt: int in TRIES:
		if unkept.is_empty():
			break
		if attempt > 0:
			after_each()
			before_each()
		GameRng.use_seed(attempt)
		_set_the_board(MoveData.get_move(move_name), attempt)
		_give(_hero, [move_name])
		await _use(_hero.character_data.equipped_moves[0], unkept)
	assert_true(unkept.is_empty(), "%s never: %s" % [move_name, ", ".join(unkept)])


## Orders `move` as an agent would and strikes what it did off `unkept`.
func _use(move: Move, unkept: Array[String]) -> void:
	var events := AgentEvents.new()
	events._meet_everyone()
	_commands = AgentCommands.new(get_tree(), events)
	var target := _target_of(move)
	var user := events.handle_of(_hero)
	assert_string_contains(await _ask("options " + user), "\n  %s from " % move.move_name)
	var order := "%s %s" % [user, move.move_name]
	if target != _hero:
		order += " on " + events.handle_of(target)
	for landing: Tile in Actions.use(_hero, move, target).landings.get(target, {}).values():
		if landing.current_unit == null:
			order += " side " + AgentView.cells_text([landing])
			break
	await _ask("forecast " + order)
	var before := _snapshot()
	var told := await _ask("act " + order)
	assert_false(_hero.can_act, "its turn is spent")
	assert_eq(move.current_uses, move.max_uses - 1, "and one use")
	for done: String in _done_since(before, told):
		unkept.erase(done)
