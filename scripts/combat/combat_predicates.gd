## Named per-unit predicates for conditional combat effects (Phase 4).
## One registry so move JSON can reference conditions by name — a conditional
## statusEffect branches on one ("brave" → Roar's CHALLENGED-vs-SHOCKED split),
## a move-wide immune_predicate exempts matching units entirely (Shriek).
##
## Adding a predicate = one match arm here + its name in JSON. Keep them PURE
## (read unit state, mutate nothing) — they run inside targeting filters and
## the action menu's meaningful-effect check, not just combat execution.
class_name CombatPredicates
extends RefCounted


## Evaluate `predicate` against `unit`. Unknown names warn and return false —
## a typo'd immunity must not silently exempt everyone (fail toward "the move
## works normally", surfaced in the log).
static func evaluate(predicate: String, unit: Node2D) -> bool:
	match predicate:
		"brave":
			return is_brave(unit)
		"not_brave":
			return not is_brave(unit)
		"electric":
			return is_electric(unit)
		_:
			push_warning("CombatPredicates: unknown predicate '%s'" % predicate)
			return false


## The fear-cluster keystone: brave units are challenged by Roar (CHALLENGED
## instead of SHOCKED) and immune to Shriek of the Damned. Brave = Chivalric
## PRIMARY type (per the Phase 4 spec — a Chivalric secondary isn't enough) or
## the Bravery passive, which grants the mechanical courage without the type's
## weaknesses/resistances. Uses effective_primary_type, so Crystallization
## stripping the type strips the courage with it — the passive is the way to
## be brave that nothing can take from you.
static func is_brave(unit: Node2D) -> bool:
	if unit == null:
		return false
	var data: Variant = unit.get("character_data")
	if data == null:
		return false
	if data.effective_primary_type() == Enums.ElementalType.CHIVALRIC:
		return true
	for handler: CombatEffect in PassiveRegistry.get_handlers_for(data, unit):
		if handler.grants_bravery():
			return true
	return false


## Lightning doesn't bother the already-charged: ELECTRIC on EITHER effective
## type slot makes the unit immune to every hop of a chain-lightning strike
## (ScheduledEffects skips them as arc candidates; RQD 2026-08-03).
static func is_electric(unit: Node2D) -> bool:
	if unit == null:
		return false
	var data: Variant = unit.get("character_data")
	if data == null:
		return false
	return data.effective_primary_type() == Enums.ElementalType.ELECTRIC \
			or data.effective_secondary_type() == Enums.ElementalType.ELECTRIC


## Below half its max HP. (Ruthless, Cutthroat.)
static func is_below_half_hp(unit: Node2D) -> bool:
	if not unit is Unit or (unit as Unit).character_data == null:
		return false
	return (unit as Unit).current_hp * 2 < (unit as Unit).character_data.max_hp


## `unit` is bigger than `than`: higher Constitution. (Runt, Underdog.)
static func is_bigger(unit: Node2D, than: Node2D) -> bool:
	var unit_data: Variant = unit.get("character_data") if unit != null else null
	var than_data: Variant = than.get("character_data") if than != null else null
	if unit_data == null or than_data == null:
		return false
	return unit_data.constitution > than_data.constitution


## Holds something in its `category` slot. (Fight Dirty: a debuff; Sticky
## Fingers: a buff.)
static func carries(unit: Node2D, category: Enums.EffectCategory) -> bool:
	var effects: Variant = unit.get("active_status_effects") if unit != null else null
	if effects == null:
		return false
	for effect: StatusEffect in effects:
		if effect.category == category:
			return true
	return false
