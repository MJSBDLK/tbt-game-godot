## Catch Me passive: a foe the owner hits from outside that foe's reach is
## Challenged by her for a turn, so it has to come after her. Draw the
## dangerous one off her friends. (Pica.)
##
## First hit of her own attack, not a counter. "Reach" is any move the foe
## could use on her from where it stands.
class_name CatchMePassive
extends CombatEffect


const CHALLENGED_STACKS: int = 2


func on_hit(ctx: CombatHitContext) -> void:
	if not ctx.apply_status or ctx.is_counter or not owner_has(ctx.attacker, "Catch Me"):
		return
	var owner := ctx.attacker as Unit
	var foe := ctx.defender as Unit
	if foe == null or foe.is_defeated() or foe.faction == owner.faction or can_reach(foe, owner):
		return
	if StatusEffectSystem.apply_status_effect_by_name(owner, foe, "CHALLENGED", CHALLENGED_STACKS):
		owner.spawn_text_callout("CATCH ME", GameColors.TEXT_SECONDARY)


static func can_reach(foe: Unit, target: Unit) -> bool:
	return foe.get_usable_moves().any(func(move: Move) -> bool:
		return DamageCalculator.is_within_attack_range(foe, target, move))
