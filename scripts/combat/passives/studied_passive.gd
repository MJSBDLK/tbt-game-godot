## Studied passive: the owner's hits on a weakness (super effective) can't miss.
## Read the type chart; wide coverage is what makes it pay. (Napdawg.)
##
## A modify_accuracy handler, attacker-side; the combat preview shows the 100.
class_name StudiedPassive
extends CombatEffect


func modify_accuracy(ctx: CombatHitContext) -> void:
	if not owner_has(ctx.attacker, "Studied") or ctx.move == null:
		return
	if DamageCalculator.get_type_effectiveness(ctx.attacker, ctx.defender, ctx.move) > 1.0:
		ctx.accuracy = maxf(ctx.accuracy, DamageCalculator.CERTAIN_HIT_ACCURACY)
