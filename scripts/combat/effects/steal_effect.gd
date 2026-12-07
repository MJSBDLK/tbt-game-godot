## Whatever the target holds in a status slot moves to the user, stacks and
## all: Shake Down pockets the target's buff. give_slots runs it the other way:
## Favor hands the user's buff to an ally. Gathered when either list is
## non-empty; runs every hit, like cleanse (a second hit finds the slot empty).
## The status replaces whatever the taker had in that slot.
class_name StealEffect
extends CombatEffect


func on_hit(ctx: CombatHitContext) -> void:
	if ctx.attacker == null or ctx.defender == null or ctx.attacker == ctx.defender:
		return
	for slot: String in ctx.move.steal_slots:
		take_slot(ctx.attacker, ctx.defender, CleanseEffect.SLOT_NAMES[slot])
	for slot: String in ctx.move.give_slots:
		take_slot(ctx.defender, ctx.attacker, CleanseEffect.SLOT_NAMES[slot])


## Moves every effect in `category` from `victim` to `taker`, stacks and all.
## Returns how many moved. (Also Greed, on a kill.)
static func take_slot(taker: Node2D, victim: Node2D, category: Enums.EffectCategory) -> int:
	var taken: Array[StatusEffect] = []
	for effect: StatusEffect in victim.get("active_status_effects"):
		if effect.category == category:
			taken.append(effect)
	for effect: StatusEffect in taken:
		StatusEffectSystem.remove_status_effect(victim, effect.effect_type_name)
		StatusEffectSystem.apply_status_effect_by_name(taker, taker,
				effect.effect_type_name, effect.stacks, true)
		DebugConfig.log_combat("Steal: %s took %s (%d) from %s" % [
			taker.unit_name, effect.effect_type_name, effect.stacks, victim.unit_name])
	return taken.size()
