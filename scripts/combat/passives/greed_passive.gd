## Greed passive: when the owner drops a foe, it takes that foe's buff, stacks
## and all (Shake Down's steal, on the kill). Don't let him finish a buffed
## unit. (Bandit.)
class_name GreedPassive
extends CombatEffect


func on_kill(ctx: CombatHitContext) -> void:
	if not owner_has(ctx.attacker, "Greed") or ctx.defender == null or ctx.attacker == ctx.defender:
		return
	if StealEffect.take_slot(ctx.attacker, ctx.defender, Enums.EffectCategory.BUFF) > 0:
		(ctx.attacker as Unit).spawn_text_callout("GREED", GameColors.TEXT_SECONDARY)
