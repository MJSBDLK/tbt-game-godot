## Ruthless passive: the owner's hits on a foe below half HP can't miss. The
## crew chips, she finishes. (Ma'am.)
##
## A modify_accuracy handler, attacker-side; the combat preview shows the 100.
class_name RuthlessPassive
extends CombatEffect


func modify_accuracy(ctx: CombatHitContext) -> void:
	if owner_has(ctx.attacker, "Ruthless") and CombatPredicates.is_below_half_hp(ctx.defender):
		ctx.accuracy = maxf(ctx.accuracy, DamageCalculator.CERTAIN_HIT_ACCURACY)
