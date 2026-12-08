## Splurge passive: the owner's crits do triple damage, and leave it BROKE:
## half damage until its next attack is over. Feast and famine. When to cash
## the crit is the choice; foes strike back while it's broke. (Bandit.)
##
## crit_multiplier makes the crit triple (CritEffect); on_hit leaves BROKE once
## the crit has landed. BROKE takes the debuff slot, replacing what's there:
## the cost always lands.
class_name SplurgePassive
extends CombatEffect


const CRIT_MULTIPLIER: float = 3.0


func crit_multiplier() -> float:
	return CRIT_MULTIPLIER


func on_hit(ctx: CombatHitContext) -> void:
	if not ctx.is_crit or not owner_has(ctx.attacker, "Splurge") or ctx.attacker.is_defeated():
		return
	if StatusEffectSystem.apply_status_effect_by_name(ctx.attacker, ctx.attacker, "BROKE", 1, true):
		(ctx.attacker as Unit).spawn_text_callout("SPLURGE", GameColors.TEXT_SECONDARY)
