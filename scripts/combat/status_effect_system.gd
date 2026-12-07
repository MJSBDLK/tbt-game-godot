## Autoload singleton managing status effect application, processing, and removal.
## Registered as "StatusEffectSystem" in project.godot.
## Stateless: operates on units' active_status_effects arrays.
##
## Slot model: each unit may hold ONE buff and ONE debuff at a time.
## Reapplication of the same effect adds stacks (capped at config.max_stacks).
## Application of a different effect in the same category is rejected unless the
## move/caller passes replace_existing = true.
extends Node


signal status_effect_applied(unit: Node2D, effect_type_name: String)
signal status_effect_removed(unit: Node2D, effect_type_name: String)
signal status_damage_dealt(unit: Node2D, damage: int, effect_type_name: String)

## How far around a status's target the ally-shield scan looks, in Manhattan
## tiles: the widest shields_ally_from reach (Discipline's 2). A wider shield
## raises this, or the scan never asks it.
const ALLY_SHIELD_SCAN_TILES: int = 2

var _default_configs: Dictionary = {}


func _ready() -> void:
	_default_configs = StatusEffectData.get_default_configs()
	DebugConfig.log_status("StatusEffectSystem: Loaded %d default configs" % _default_configs.size())


# =============================================================================
# APPLICATION
# =============================================================================

## Apply a status effect from a move. Routes to caster or target depending on
## move.status_effect_self_target. Rolls against move.status_effect_chance.
func apply_status_effect(caster: Node2D, target: Node2D, move: Move) -> bool:
	if move == null:
		return false
	if move.status_effect_type == Enums.StatusEffectType.NONE:
		return false
	if move.status_effect_chance <= 0.0:
		return false

	var actual_target: Node2D = caster if move.status_effect_self_target else target
	if actual_target == null:
		return false

	# The caster is the actor: their skill scales the chance, their curse cuts it.
	# Every self-targeted status is a buff today. A self-DEBUFF under 100% (a
	# drawback) would get likelier with skill: exempt drawbacks when one exists.
	var caster_data: Variant = caster.get("character_data") if caster != null else null
	var success: bool = false
	if caster_data != null:
		success = caster_data.roll_secondary(move.status_effect_chance)
	else:
		success = GameRng.randf() < move.status_effect_chance
	if not success:
		DebugConfig.log_status("StatusEffectSystem: %s missed (base chance %.2f)" % [
			Enums.StatusEffectType.keys()[move.status_effect_type], move.status_effect_chance])
		return false

	var effect_type_name: String = Enums.StatusEffectType.keys()[move.status_effect_type]
	var stacks_to_apply: int = move.status_effect_stacks  # 0 = use config default
	return apply_status_effect_by_name(
		caster, actual_target, effect_type_name, stacks_to_apply,
		move.status_effect_replaces, move.element_type, move.damage_type)


## Apply a status effect by name. Returns true if applied (or successfully restacked).
## stacks_to_apply: 0 = use the effect's default_apply_stacks.
## replace_existing: bypass same-category immunity, removing any active effect of the same category.
## source_element/source_damage_type: stamped onto the StatusEffect for injury attribution
## if a DoT tick from this effect kills the target.
func apply_status_effect_by_name(caster: Node2D, target: Node2D, effect_type_name: String, stacks_to_apply: int = 0, replace_existing: bool = false, source_element: Enums.ElementalType = Enums.ElementalType.NONE, source_damage_type: Enums.DamageType = Enums.DamageType.PHYSICAL) -> bool:
	if target == null:
		return false

	var config: StatusEffectData = _default_configs.get(effect_type_name, null)
	if config == null:
		DebugConfig.log_error("StatusEffectSystem: Unknown effect type '%s'" % effect_type_name)
		return false

	if config.category == Enums.EffectCategory.DEBUFF:
		var scapegoat: Unit = BlamePassive.scapegoat_for(caster, target)
		if scapegoat != null:
			DebugConfig.log_status("StatusEffectSystem: %s blames %s for %s" % [
				target.get("unit_name"), scapegoat.unit_name, effect_type_name])
			target.spawn_text_callout(BlamePassive.CALLOUT, GameColors.TEXT_SECONDARY)
			target = scapegoat

	var active_effects: Array = target.get("active_status_effects")
	if active_effects == null:
		DebugConfig.log_error("StatusEffectSystem: Target has no active_status_effects")
		return false

	if _shielded_by_an_ally(target, effect_type_name):
		return false
	if _resisted_by_own_passive(target, effect_type_name):
		return false

	# Charm: a debuff someone else aims at a Warded unit fails and spends the
	# ward. A unit's own rider (Arm Twist roots the user) is a cost it chose.
	if config.category == Enums.EffectCategory.DEBUFF and caster != target \
			and get_effect_stacks(target, "WARDED") > 0:
		remove_status_effect(target, "WARDED")
		DebugConfig.log_status("StatusEffectSystem: %s on %s fails; the ward is spent" % [
			effect_type_name, target.get("unit_name")])
		return false

	if stacks_to_apply <= 0:
		stacks_to_apply = config.default_apply_stacks
	if config.category == Enums.EffectCategory.DEBUFF and _lightens_debuffs(target):
		stacks_to_apply = maxi(1, stacks_to_apply - 1)
	# The cap still holds: the restack and the new effect below both clamp.
	if config.category == Enums.EffectCategory.BUFF and _deepens_buffs(target):
		stacks_to_apply += 1

	# Check for an existing effect (same type → restack, same category → immunity check)
	var existing_same_type: StatusEffect = null
	var existing_same_category: StatusEffect = null
	for entry: StatusEffect in active_effects:
		if entry.effect_type_name == effect_type_name:
			existing_same_type = entry
		elif entry.category == config.category:
			existing_same_category = entry

	# Same type already on target — add stacks (capped)
	if existing_same_type != null:
		var before: int = existing_same_type.stacks
		existing_same_type.stacks = mini(existing_same_type.stacks + stacks_to_apply, config.max_stacks)
		_refresh_effect_on_restack(existing_same_type, config, caster, target)
		DebugConfig.log_status("StatusEffectSystem: %s stacks %d → %d on %s" % [
			effect_type_name, before, existing_same_type.stacks, target.get("unit_name")])
		_recalculate_stat_modifiers(target)
		status_effect_applied.emit(target, effect_type_name)
		return true

	# Different effect already in this category — blocked unless replace requested
	if existing_same_category != null:
		if not replace_existing:
			DebugConfig.log_status("StatusEffectSystem: %s blocked on %s (already has %s)" % [
				effect_type_name, target.get("unit_name"), existing_same_category.effect_type_name])
			return false
		# Replace: remove the existing same-category effect
		active_effects.erase(existing_same_category)
		status_effect_removed.emit(target, existing_same_category.effect_type_name)
		DebugConfig.log_status("StatusEffectSystem: %s replaced by %s on %s" % [
			existing_same_category.effect_type_name, effect_type_name, target.get("unit_name")])

	# Create a new effect
	var effect := StatusEffect.new()
	effect.effect_type_name = effect_type_name
	effect.category = config.category
	effect.affected_stat = config.affected_stat
	effect.stacks = mini(stacks_to_apply, config.max_stacks)
	effect.source_element = source_element
	effect.source_damage_type = source_damage_type
	effect.source_unit = caster

	var caster_data: Variant = caster.get("character_data") if caster != null else null
	effect.caster_level = caster_data.level if caster_data != null else 1

	# Cache DoT/HoT values at apply time so future rebalancing doesn't retroactively change them
	if config.dot_damage_per_stack > 0:
		effect.dot_damage_per_tick = _calculate_dot_damage_value(effect.caster_level, target)
	if config.hot_heal_per_stack > 0:
		effect.hot_heal_per_tick = _calculate_dot_damage_value(effect.caster_level, target)

	# VOID: lock random move/passive slot(s) — one per stack
	if effect_type_name == "VOID":
		_assign_void_locks(effect, target)

	active_effects.append(effect)
	_recalculate_stat_modifiers(target)

	DebugConfig.log_status("StatusEffectSystem: Applied %s (%d stacks) to %s" % [
		effect_type_name, effect.stacks, target.get("unit_name")])
	status_effect_applied.emit(target, effect_type_name)
	return true


## Hardy: a passive on the target that makes debuffs land a stack lighter.
func _lightens_debuffs(target: Node2D) -> bool:
	var data: Variant = target.get("character_data")
	if data == null:
		return false
	for handler: CombatEffect in PassiveRegistry.get_handlers_for(data, target):
		if handler.lightens_debuffs():
			return true
	return false


## Grounding, Discipline: an ally near the target has a passive that stops this
## status. Its name pops up over the target. A target off the grid has no allies
## near it.
func _shielded_by_an_ally(target: Node2D, effect_type_name: String) -> bool:
	if not target is Unit or (target as Unit).current_tile == null:
		return false
	var unit := target as Unit
	for dx: int in range(-ALLY_SHIELD_SCAN_TILES, ALLY_SHIELD_SCAN_TILES + 1):
		for dy: int in range(-ALLY_SHIELD_SCAN_TILES, ALLY_SHIELD_SCAN_TILES + 1):
			var distance: int = absi(dx) + absi(dy)
			if distance == 0 or distance > ALLY_SHIELD_SCAN_TILES:
				continue
			var tile := GridManager.get_tile(unit.current_tile.grid_x + dx,
					unit.current_tile.grid_y + dy) as Tile
			if tile == null or not tile.current_unit is Unit:
				continue
			var ally := tile.current_unit as Unit
			if ally.is_defeated() or ally.faction != unit.faction or ally.character_data == null:
				continue
			for handler: CombatEffect in PassiveRegistry.get_handlers_for(ally.character_data, ally):
				if handler.shields_ally_from(ally, unit, effect_type_name, distance):
					var passive_name: String = PassiveRegistry.name_of(handler)
					DebugConfig.log_status("StatusEffectSystem: %s can't land on %s (%s's %s)" % [
						effect_type_name, unit.unit_name, ally.unit_name, passive_name])
					unit.spawn_text_callout(passive_name.to_upper(), GameColors.TEXT_SECONDARY)
					return true
	return false


## A passive on the target itself that stops this status (Airborne, Level
## Head). Its name pops up over the target, so the player sees why.
func _resisted_by_own_passive(target: Node2D, effect_type_name: String) -> bool:
	if not target is Unit or (target as Unit).character_data == null:
		return false
	var unit := target as Unit
	for handler: CombatEffect in PassiveRegistry.get_handlers_for(unit.character_data, unit):
		if handler.resists_status(unit, effect_type_name):
			var passive_name: String = PassiveRegistry.name_of(handler)
			DebugConfig.log_status("StatusEffectSystem: %s can't land on %s (%s)" % [
				effect_type_name, unit.unit_name, passive_name])
			unit.spawn_text_callout(passive_name.to_upper(), GameColors.TEXT_SECONDARY)
			return true
	return false


## Grateful: a passive on the target that makes buffs land a stack heavier.
func _deepens_buffs(target: Node2D) -> bool:
	var data: Variant = target.get("character_data")
	if data == null:
		return false
	for handler: CombatEffect in PassiveRegistry.get_handlers_for(data, target):
		if handler.deepens_buffs():
			return true
	return false


# =============================================================================
# TICK PROCESSING
# =============================================================================

## Process all status effects at the start of a unit's turn.
## Deals DoT damage, decrements stacks of turn_start-tick effects, removes empty effects.
func process_turn_start_effects(unit: Node2D) -> void:
	if unit == null:
		return

	var active_effects: Array = unit.get("active_status_effects")
	if active_effects == null or active_effects.is_empty():
		return

	var effects_to_remove: Array[StatusEffect] = []

	for effect: StatusEffect in active_effects:
		var config: StatusEffectData = _default_configs.get(effect.effect_type_name, null)
		if config == null:
			continue
		if config.tick_trigger != "turn_start":
			continue

		# Movement/action locks (ROOTED, FREEZE) are gated AND decremented in
		# process_control_locks, which runs AFTER refresh so the lock latches for
		# this turn before the stack drops. Skip them here or we'd double-decrement
		# and break "1 stack = 1 turn".
		if effect.effect_type_name == "ROOTED" or effect.effect_type_name == "FREEZE":
			continue

		# DoT: deal cached per-tick damage before consuming the stack
		if effect.dot_damage_per_tick > 0:
			var source: Dictionary = {
				"element": effect.source_element,
				"damage_type": effect.source_damage_type,
				"name": effect.effect_type_name,
			}
			unit.call("take_damage", effect.dot_damage_per_tick, source)
			DebugConfig.log_status("StatusEffectSystem: %s took %d %s damage" % [
				unit.get("unit_name"), effect.dot_damage_per_tick, effect.effect_type_name])
			status_damage_dealt.emit(unit, effect.dot_damage_per_tick, effect.effect_type_name)

		# HoT: heal before consuming the stack. Route through the shared reducer so
		# Laceration applies to ticks identically to single-shot heals.
		if effect.hot_heal_per_tick > 0:
			var applied_heal: int = DamageCalculator.apply_healing_reduction(unit, effect.hot_heal_per_tick)
			if applied_heal > 0:
				unit.call("heal", applied_heal)
				DebugConfig.log_status("StatusEffectSystem: %s healed %d from %s" % [
					unit.get("unit_name"), applied_heal, effect.effect_type_name])

		# Consume one stack
		effect.stacks -= 1
		# Borrowed flight never drops a unit where it couldn't stand (a lake, a
		# wall): it stays up until it's over ground again.
		if effect.stacks <= 0 and effect.effect_type_name == "ALOFT" and _over_ground_it_cant_stand_on(unit):
			effect.stacks = 1
		if effect.stacks <= 0:
			effects_to_remove.append(effect)
		else:
			DebugConfig.log_status("StatusEffectSystem: %s stacks → %d on %s" % [
				effect.effect_type_name, effect.stacks, unit.get("unit_name")])
			# VOID: pop the most recently locked slot when stacks drop
			if effect.effect_type_name == "VOID" and effect.locked_slots.size() > effect.stacks:
				effect.locked_slots.pop_back()

	for effect: StatusEffect in effects_to_remove:
		active_effects.erase(effect)
		DebugConfig.log_status("StatusEffectSystem: %s expired on %s" % [
			effect.effect_type_name, unit.get("unit_name")])
		status_effect_removed.emit(unit, effect.effect_type_name)

	if effects_to_remove.size() > 0:
		_recalculate_stat_modifiers(unit)


# =============================================================================
# QUERIES
# =============================================================================

## Latch movement/action locks from control debuffs (ROOTED, FREEZE) for THIS
## turn, then consume one stack. MUST run AFTER the unit is refreshed (which
## resets can_move/can_act to true) so the lock sticks for the turn instead of
## being immediately reset.
##
## Gate-first-decrement-second is the whole point: a stack applied at ANY time
## before the unit's turn (player phase, enemy phase, or via counterattack) still
## gates that turn before being consumed, so one stack reliably costs exactly one
## turn. ROOTED locks movement only; FREEZE locks movement and action.
## process_turn_start_effects deliberately skips these two so they aren't
## double-decremented.
func process_control_locks(unit: Node2D) -> void:
	if unit == null:
		return
	var active_effects: Array = unit.get("active_status_effects")
	if active_effects == null or active_effects.is_empty():
		return

	var effects_to_remove: Array[StatusEffect] = []
	for effect: StatusEffect in active_effects:
		if effect.effect_type_name == "ROOTED":
			unit.set("can_move", false)
		elif effect.effect_type_name == "FREEZE":
			unit.set("can_move", false)
			unit.set("can_act", false)
		else:
			continue
		# Gate is latched for this turn — now consume one stack.
		effect.stacks -= 1
		if effect.stacks <= 0:
			effects_to_remove.append(effect)
		else:
			DebugConfig.log_status("StatusEffectSystem: %s stacks → %d on %s" % [
				effect.effect_type_name, effect.stacks, unit.get("unit_name")])

	for effect: StatusEffect in effects_to_remove:
		active_effects.erase(effect)
		DebugConfig.log_status("StatusEffectSystem: %s expired on %s" % [
			effect.effect_type_name, unit.get("unit_name")])
		status_effect_removed.emit(unit, effect.effect_type_name)


## Check if unit can move. Reads the turn-scoped latch set by
## process_control_locks (the source of truth), not live stacks.
func can_unit_move(unit: Node2D) -> bool:
	if unit == null:
		return false
	return bool(unit.get("can_move"))


## Check if unit can act (blocked by FREEZE). Reads the can_act latch.
func can_unit_act(unit: Node2D) -> bool:
	if unit == null:
		return false
	return bool(unit.get("can_act"))


## Get the current stack count for an effect on a unit. Returns 0 if not present.
## The statuses `unit` holds that its next attack spends (tick_trigger
## "on_attack": BROKE). CombatExchange.run removes them once the attack is over.
func spent_on_attack(unit: Node2D) -> Array[String]:
	var names: Array[String] = []
	var effects: Variant = unit.get("active_status_effects")
	if effects == null:
		return names
	for effect: StatusEffect in effects:
		var config: StatusEffectData = _default_configs.get(effect.effect_type_name, null)
		if config != null and config.tick_trigger == "on_attack":
			names.append(effect.effect_type_name)
	return names


func _over_ground_it_cant_stand_on(unit: Node2D) -> bool:
	var tile: Tile = unit.get("current_tile")
	return tile != null and not tile.can_unit_move_to(GridManager.grounded_unit_type(unit))


func get_effect_stacks(unit: Node2D, effect_type_name: String) -> int:
	if unit == null:
		return 0
	var active_effects: Array = unit.get("active_status_effects")
	if active_effects == null:
		return 0
	for effect: StatusEffect in active_effects:
		if effect.effect_type_name == effect_type_name:
			return effect.stacks
	return 0


## Get the maximum stack count for an effect type from its config. Returns 0 if unknown.
func get_effect_max_stacks(effect_type_name: String) -> int:
	var config: StatusEffectData = _default_configs.get(effect_type_name, null)
	if config == null:
		return 0
	return config.max_stacks


## Check if a specific move slot index is locked by VOID.
func is_move_locked(unit: Node2D, move_index: int) -> bool:
	return _is_slot_locked(unit, StatusEffect.SLOT_MOVE, move_index)


## Check if a specific passive slot index is locked by VOID.
func is_passive_locked(unit: Node2D, passive_index: int) -> bool:
	return _is_slot_locked(unit, StatusEffect.SLOT_PASSIVE, passive_index)


func _is_slot_locked(unit: Node2D, kind: String, index: int) -> bool:
	if unit == null:
		return false
	var active_effects: Array = unit.get("active_status_effects")
	if active_effects == null:
		return false
	for effect: StatusEffect in active_effects:
		if effect.effect_type_name == "VOID" and effect._has_locked_slot(kind, index):
			return true
	return false


# =============================================================================
# REMOVAL
# =============================================================================

## Remove all effects of a given type from a unit.
func remove_status_effect(unit: Node2D, effect_type_name: String) -> void:
	if unit == null:
		return
	var active_effects: Array = unit.get("active_status_effects")
	if active_effects == null:
		return

	var to_remove: Array[StatusEffect] = []
	for effect: StatusEffect in active_effects:
		if effect.effect_type_name == effect_type_name:
			to_remove.append(effect)

	for effect: StatusEffect in to_remove:
		active_effects.erase(effect)

	if to_remove.size() > 0:
		_recalculate_stat_modifiers(unit)
		status_effect_removed.emit(unit, effect_type_name)


## Remove all status effects from a unit.
func clear_all_effects(unit: Node2D) -> void:
	if unit == null:
		return
	var active_effects: Array = unit.get("active_status_effects")
	if active_effects == null:
		return
	active_effects.clear()
	_recalculate_stat_modifiers(unit)


# =============================================================================
# PASSIVE TRIGGERS
# =============================================================================

# Per-hit passive triggers (e.g. Bellows) moved to the combat effect pipeline as
# CombatEffect handlers — see BellowsPassive / PassiveRegistry. They're gathered
# per hit in CombatEffectPipeline.gather instead of a dedicated call here.


# =============================================================================
# PRIVATE HELPERS
# =============================================================================

# Stats Cavalier shields from move buffs/debuffs (the "attacking stats").
const CAVALIER_PROTECTED_STATS: Array[String] = ["strength", "special"]


## Recalculate every status_modifier_* on a unit's character_data using the
## three-pass percentage model:
##   pass 1 (raw_passive) = base + growth + allocated + bond + passive
##   pass 2 (unmodified)  = raw_passive + injury_modifier  (% of raw_passive — handled by InjurySystem)
##   pass 3 (effective)   = unmodified + status_modifier   (% of unmodified — this function)
##
## Buffs/debuffs scale off the unit's already-injured stat (pass 2), so an injured
## unit gets less out of buffs. status_modifier is computed by summing all percentages
## affecting a given stat and then applying that combined % to the unmodified stat.
## Result is rounded toward zero with a minimum magnitude of 1 if the summed % is non-zero.
func _recalculate_stat_modifiers(unit: Node2D) -> void:
	var character_data: Variant = unit.get("character_data")
	if character_data == null:
		return

	character_data.reset_status_modifiers()

	var active_effects: Array = unit.get("active_status_effects")
	if active_effects == null:
		return

	# Per stat, [chip name, pct] in application order: the order the breakdown
	# tooltip attributes the one rounded total in (StatBreakdown.pct_lines).
	var stat_contributions: Dictionary = {}  # stat_name → Array of [label, pct]
	for effect: StatusEffect in active_effects:
		if effect.affected_stat == "":
			continue
		var config: StatusEffectData = _default_configs.get(effect.effect_type_name, null)
		if config == null or config.pct_per_stack == 0.0:
			continue
		var label: String = config.abbrev_name if config.abbrev_name != "" \
				else effect.effect_type_name.capitalize()
		var contributions: Array = stat_contributions.get(effect.affected_stat, [])
		contributions.append([label, config.pct_per_stack * effect.stacks])
		stat_contributions[effect.affected_stat] = contributions

	# Maximum (passive or Stellar aura): status debuffs can't lower stats below
	# base — floor any negative modifier at 0. Buffs are unaffected.
	var maximum_protected: bool = character_data.has_maximum_protection()
	# Cavalier: the unit's attacking stats can't be buffed OR debuffed by moves —
	# their status modifier is forced to 0 regardless of sign.
	var cavalier: bool = character_data.has_equipped_passive("Cavalier")

	# The summed % lands on the unmodified stat as ONE rounded modifier; a
	# protecting passive then goes in the ledger as the line that undid it.
	for stat_name: String in stat_contributions.keys():
		var unmodified: int = character_data.get_unmodified_stat(stat_name)
		var entries: Array[Dictionary] = StatBreakdown.pct_lines(unmodified,
				stat_contributions[stat_name], _apply_pct_with_floor)
		var modifier: int = StatBreakdown.total_of(entries)
		if cavalier and stat_name in CAVALIER_PROTECTED_STATS:
			if modifier != 0:
				entries.append({"label": "Cavalier", "amount": -modifier})
			modifier = 0
		elif maximum_protected and modifier < 0:
			entries.append({"label": "Maximum", "amount": -modifier})
			modifier = 0
		character_data.set(CharacterData.modifier_field("status_modifier_", stat_name), modifier)
		character_data.status_modifier_sources[stat_name] = entries


## Public entry point to recompute a unit's status stat modifiers. Called by
## PassiveEffectsSystem after the aura pass so Maximum/Stellar protection reflects
## the latest aura flags (Stellar's grant changes with positions).
func recalculate_stat_modifiers(unit: Node2D) -> void:
	_recalculate_stat_modifiers(unit)


## Apply a percentage to a base value with floor-toward-zero rounding and a
## minimum non-zero magnitude. Used so that small modifiers always have at
## least ±1 effect when applied to a non-zero base.
func _apply_pct_with_floor(base: int, pct: float) -> int:
	if is_zero_approx(pct):
		return 0
	var raw: float = base * (pct / 100.0)
	var magnitude: int = int(floor(absf(raw)))
	if magnitude == 0:
		magnitude = 1
	return magnitude if pct > 0.0 else -magnitude


## Compute DoT per-tick damage from caster level and target HP.
func _calculate_dot_damage_value(caster_level: int, target: Node2D) -> int:
	var character_data: Variant = target.get("character_data") if target != null else null
	if character_data == null:
		return 1
	var max_hp: int = character_data.max_hp
	@warning_ignore("integer_division")
	return maxi(1, caster_level + max_hp / 10)


## On reapplication of an existing effect, refresh runtime values that depend
## on the (possibly newer) caster.
func _refresh_effect_on_restack(effect: StatusEffect, config: StatusEffectData, caster: Node2D, target: Node2D) -> void:
	# Re-point the source: a fresh CHALLENGED from a NEW challenger takes over
	# the compulsion (last roar wins).
	if caster != null:
		effect.source_unit = caster
	var caster_data: Variant = caster.get("character_data") if caster != null else null
	if caster_data != null:
		effect.caster_level = caster_data.level
	if config.dot_damage_per_stack > 0:
		effect.dot_damage_per_tick = _calculate_dot_damage_value(effect.caster_level, target)
	if config.hot_heal_per_stack > 0:
		effect.hot_heal_per_tick = _calculate_dot_damage_value(effect.caster_level, target)
	if effect.effect_type_name == "VOID":
		# Top up locked slots to match new stack count
		_assign_void_locks(effect, target)


## Lock random unlocked slots until effect.locked_slots matches effect.stacks,
## drawing from a single combined pool of the target's move AND passive slots.
## Each new lock is appended in acquisition order (so the most recent pops first
## when a stack expires). A move slot and a passive slot can share an index — the
## pool tags each entry with its kind to keep them distinct.
func _assign_void_locks(effect: StatusEffect, target: Node2D) -> void:
	var character_data: Variant = target.get("character_data") if target != null else null
	if character_data == null:
		return
	var move_count: int = character_data.equipped_moves.size()
	var passive_count: int = 0
	var passives: Variant = character_data.get("equipped_passives")
	if passives != null:
		passive_count = passives.size()

	while effect.locked_slots.size() < effect.stacks:
		var candidates: Array[Dictionary] = []
		for i: int in range(move_count):
			if not effect.is_move_slot_locked(i):
				candidates.append({"kind": StatusEffect.SLOT_MOVE, "index": i})
		for i: int in range(passive_count):
			if not effect.is_passive_slot_locked(i):
				candidates.append({"kind": StatusEffect.SLOT_PASSIVE, "index": i})
		if candidates.is_empty():
			break
		effect.locked_slots.append(candidates[GameRng.randi() % candidates.size()])
