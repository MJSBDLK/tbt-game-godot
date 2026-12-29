## What a character knows and can equip. Its class schedule (data/classes, read
## by ClassTrees) is dealt onto levels by the tier-1 rhythm below
## (class-and-promotion.md §9): the kit at level 1, then each list in order.
##
## A character uses its schedule only once EVERY entry in it is built (a move in
## the bank, a passive with a handler). Until then it keeps the placeholder
## pools from its JSON (basePoolMoves / basePoolPassives), so a half-built kit
## never sends a unit out with nothing but Bonk. Finishing a kit's last handler
## switches the character over with no other change.
##
## The pools are in priority order, and auto-equip fills from the front. A
## schedule pool is the kit, then the rest newest first, then Bonk (the fallback
## every unit has, never a lesson). A placeholder pool keeps its JSON order.
##
## Call sites: CharacterDataLoader.load_character (adopt), CharacterData's
## level-ups (on_level_reached) and save restore (learn_to_level +
## fit_equipment), BattleScene._create_unit (roll_enemy_loadout), UnitSheet
## (passive_slots), LevelUpStatPanel (learned_between) and Actions (equipping).
class_name Learnset
extends RefCounted


## The tier-1 rhythm: the level each list entry is learned at, in list order.
## StatUps take every 6th level (StatAllocation.points_awarded_at_level).
## Tiers 2 and 3 have no rhythm yet; past 20 a unit knows its whole tier-1 list.
const MOVE_LEVELS: Array[int] = [2, 4, 7, 9, 11, 14, 16, 19]
const PASSIVE_LEVELS: Array[int] = [3, 5, 8, 10, 13, 15, 17, 20]
const MOVE_SLOTS: int = 4
## A unit starts with one passive slot; one more opens at each of these levels.
## Both sides: an enemy fields as many passives as its level has slots.
const PASSIVE_SLOT_LEVELS: Array[int] = [10, 20, 30]
## The level after tier 1: its whole list is known by here.
const FIRST_PROMOTION_LEVEL: int = 21
const FALLBACK_MOVE: String = "Bonk"

# character key (its JSON's file name) -> live schedule, or {} when it has
# none or it isn't all built. Class files don't change during a run.
static var _live_by_key: Dictionary = {}


## The schedule the character whose JSON is `<character_key>.json` learns from:
## its tree's base class's schedule, when every entry in it is built; else {}.
static func live_schedule(character_key: String) -> Dictionary:
	if _live_by_key.has(character_key):
		return _live_by_key[character_key]
	var schedule: Dictionary = {}
	var tree: Variant = ClassTrees.trees().get(character_key, null)
	if tree is Dictionary:
		var entry: Variant = ClassTrees.pool().get(str(tree.get("base", "")), null)
		if entry is Dictionary and entry.get("schedule", null) is Dictionary \
				and is_built(entry["schedule"]):
			schedule = entry["schedule"]
	_live_by_key[character_key] = schedule
	return schedule


## True when every move in `schedule` is in the move bank and every passive has
## a handler: the test for going live.
static func is_built(schedule: Dictionary) -> bool:
	var lists: Dictionary = learned(schedule, FIRST_PROMOTION_LEVEL)
	for move_name: String in lists.moves:
		if not MoveData.has_move(move_name):
			return false
	for passive_name: String in lists.passives:
		if PassiveRegistry.get_handler(passive_name) == null:
			return false
	return true


static func passive_slots(level: int) -> int:
	var slots: int = 1
	for opening_level: int in PASSIVE_SLOT_LEVELS:
		if level >= opening_level:
			slots += 1
	return slots


## What `schedule` teaches from level 1 through `level`, each list in schedule
## order: {moves, passives}.
static func learned(schedule: Dictionary, level: int) -> Dictionary:
	return learned_between(schedule, 0, level)


## What levels `from_level` + 1 through `to_level` teach: {moves, passives}. The
## kit counts as level 1. The level-up panel's "Learned" beat.
static func learned_between(schedule: Dictionary, from_level: int, to_level: int) -> Dictionary:
	var moves: Array[String] = []
	var passives: Array[String] = []
	if schedule.is_empty():
		return {"moves": moves, "passives": passives}
	var kit: Dictionary = schedule.get("kit", {})
	if from_level < 1 and to_level >= 1:
		moves.append_array(_names(kit.get("moves", [])))
		passives.append_array(_names(kit.get("passives", [])))
	moves.append_array(_dealt(_names(schedule.get("moves", [])), MOVE_LEVELS, from_level, to_level))
	passives.append_array(_dealt(_names(schedule.get("passives", [])), PASSIVE_LEVELS, from_level, to_level))
	return {"moves": moves, "passives": passives}


## Fresh load: take the live schedule for `character_key`, learn to the
## character's level and equip. Placeholder characters keep their JSON pools.
static func adopt(character: CharacterData, character_key: String) -> void:
	character.schedule = live_schedule(character_key)
	learn_to_level(character)
	fit_equipment(character)


## Rebuild the pools for the character's level (schedule characters only).
static func learn_to_level(character: CharacterData) -> void:
	if character.schedule.is_empty():
		return
	var kit: Dictionary = character.schedule.get("kit", {})
	var kit_moves: Array[String] = _names(kit.get("moves", []))
	var kit_passives: Array[String] = _names(kit.get("passives", []))
	var lists: Dictionary = learned(character.schedule, character.level)
	character.base_pool_moves = _priority_order(kit_moves, lists.moves)
	character.base_pool_moves.append(FALLBACK_MOVE)
	character.base_pool_passives = _priority_order(kit_passives, lists.passives)


## A level just arrived (CharacterData's level-ups): learn what it teaches, and
## let anything new fill an empty slot (or Bonk's).
static func on_level_reached(character: CharacterData) -> void:
	if character.schedule.is_empty():
		return
	learn_to_level(character)
	fit_equipment(character)


## Equipment that fits the pools and the slots: drop what the pools don't hold,
## trim passives to the slots, then fill empty slots from the front of the pools.
## On a schedule, Bonk always fits but gives its slot up to any real move that's
## waiting. A placeholder pool equips its front entries verbatim, Bonk where it
## sits: balance guards pin that opening four (test_enemy_loadouts).
static func fit_equipment(character: CharacterData) -> void:
	var bonk_yields: bool = not character.schedule.is_empty()
	var moves: Array[Move] = []
	for move: Move in character.equipped_moves:
		if move == null or not MoveData.has_move(move.move_name) or _has_move_named(moves, move.move_name):
			continue
		if move.move_name == FALLBACK_MOVE or character.base_pool_moves.has(move.move_name):
			moves.append(move)
	for move_name: String in character.base_pool_moves:
		if _has_move_named(moves, move_name) or not MoveData.has_move(move_name) \
				or (bonk_yields and move_name == FALLBACK_MOVE):
			continue
		if moves.size() < MOVE_SLOTS:
			moves.append(MoveData.get_move(move_name))
		elif bonk_yields and _has_move_named(moves, FALLBACK_MOVE):
			moves[_index_of_move(moves, FALLBACK_MOVE)] = MoveData.get_move(move_name)
	if bonk_yields and moves.size() < MOVE_SLOTS and not _has_move_named(moves, FALLBACK_MOVE):
		moves.append(MoveData.get_move(FALLBACK_MOVE))
	character.equipped_moves = moves

	var slots: int = passive_slots(character.level)
	var passives: Array = []
	for passive: Variant in character.equipped_passives:
		if passive != null and character.base_pool_passives.has(str(passive)) \
				and not passives.has(str(passive)) and passives.size() < slots:
			passives.append(str(passive))
	for passive_name: String in character.base_pool_passives:
		if passives.size() >= slots:
			break
		if not passives.has(passive_name) and PassiveRegistry.get_handler(passive_name) != null:
			passives.append(passive_name)
	character.equipped_passives = passives
	assert(character.equipped_moves.size() <= MOVE_SLOTS and character.equipped_passives.size() <= slots,
			"Learnset.fit_equipment: %s's equipment overflows its slots" % character.character_name)


## What `character` knows and hasn't equipped, by name.
static func unequipped_moves(character: CharacterData) -> Array[String]:
	var spare: Array[String] = []
	for move_name: String in character.base_pool_moves:
		if MoveData.has_move(move_name) and not _has_move_named(character.equipped_moves, move_name):
			spare.append(move_name)
	spare.sort()
	return spare


static func unequipped_passives(character: CharacterData) -> Array[String]:
	var spare: Array[String] = []
	for passive_name: String in character.base_pool_passives:
		if not character.equipped_passives.has(passive_name):
			spare.append(passive_name)
	spare.sort()
	return spare


## Into slot `slot_index` (from 0); what was there is spare again. Slots
## skipped on the way stay empty.
static func equip_move(character: CharacterData, slot_index: int, move_name: String) -> void:
	while character.equipped_moves.size() <= slot_index:
		character.equipped_moves.append(Move.EMPTY)
	character.equipped_moves[slot_index] = MoveData.get_move(move_name)


static func equip_passive(character: CharacterData, slot_index: int, passive_name: String) -> void:
	while character.equipped_passives.size() <= slot_index:
		character.equipped_passives.append(null)
	character.equipped_passives[slot_index] = passive_name


## Enemies field a random loadout from what their level taught (§9): 4 random
## moves (Bonk only when they know fewer), and random passives up to their
## slots. Placeholder characters keep fit_equipment's front-of-pool picks.
static func roll_enemy_loadout(character: CharacterData) -> void:
	if character.schedule.is_empty():
		return
	var move_names: Array[String] = []
	for move_name: String in character.base_pool_moves:
		if move_name != FALLBACK_MOVE:
			move_names.append(move_name)
	GameRng.shuffle(move_names)
	# The AI never casts support moves, so a draw of four with nothing that
	# hits trades its last slot for the first damaging move further down.
	var first_hitter: int = -1
	for i: int in move_names.size():
		if MoveData.get_move(move_names[i]).damage_type != Enums.DamageType.SUPPORT:
			first_hitter = i
			break
	if first_hitter >= MOVE_SLOTS:
		move_names[MOVE_SLOTS - 1] = move_names[first_hitter]
	var moves: Array[Move] = []
	for move_name: String in move_names.slice(0, MOVE_SLOTS):
		moves.append(MoveData.get_move(move_name))
	if moves.size() < MOVE_SLOTS:
		moves.append(MoveData.get_move(FALLBACK_MOVE))
	character.equipped_moves = moves
	var passive_names: Array[String] = character.base_pool_passives.duplicate()
	GameRng.shuffle(passive_names)
	character.equipped_passives = passive_names.slice(0, passive_slots(character.level))


static func _dealt(names: Array[String], levels: Array[int], from_level: int, to_level: int) -> Array[String]:
	var out: Array[String] = []
	for i: int in mini(names.size(), levels.size()):
		if levels[i] > from_level and levels[i] <= to_level:
			out.append(names[i])
	# Past the rhythm's last level, a longer list's leftovers are the
	# second-pass extras (§9), not lessons.
	return out


## The kit first, then everything else learned, newest first.
static func _priority_order(kit: Array[String], learned_names: Array[String]) -> Array[String]:
	var out: Array[String] = kit.duplicate()
	for i: int in range(learned_names.size() - 1, -1, -1):
		if not out.has(learned_names[i]):
			out.append(learned_names[i])
	return out


static func _names(values: Variant) -> Array[String]:
	var out: Array[String] = []
	if values is Array:
		for value: Variant in values:
			out.append(str(value))
	return out


static func _has_move_named(moves: Array[Move], move_name: String) -> bool:
	return _index_of_move(moves, move_name) >= 0


static func _index_of_move(moves: Array[Move], move_name: String) -> int:
	for i: int in moves.size():
		if moves[i].move_name == move_name:
			return i
	return -1
