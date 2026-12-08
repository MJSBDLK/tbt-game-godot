## Underdog passive: a counter from a foe bigger than the owner (higher
## Constitution) gets -25 accuracy: a sure 95 becomes a risky 70. Send him at
## the big ones, at a risk, not for free. (Ogre Squire.)
class_name UnderdogPassive
extends CombatEffect


const ACCURACY: int = -25


func modify_accuracy(ctx: CombatHitContext) -> void:
	if ctx.is_counter and owner_has(ctx.defender, "Underdog") \
			and CombatPredicates.is_bigger(ctx.attacker, ctx.defender):
		ctx.accuracy += ACCURACY
