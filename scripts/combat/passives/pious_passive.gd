## Pious passive: the owner's resistance to Occult counts twice, so a resisted
## Occult hit is resisted again. He's the one to send at the occultists. (Ogre
## Squire.)
##
## A modify_damage handler, defender-side: the type multiplier is applied once
## more when it's below 1.
class_name PiousPassive
extends CombatEffect


func modify_damage(ctx: CombatHitContext) -> void:
	if ctx.move == null or ctx.move.element_type != Enums.ElementalType.OCCULT:
		return
	if not owner_has(ctx.defender, "Pious"):
		return
	var effectiveness: float = DamageCalculator.get_type_effectiveness(ctx.attacker, ctx.defender, ctx.move)
	if effectiveness > 0.0 and effectiveness < 1.0:
		ctx.damage = maxi(1, roundi(ctx.damage * effectiveness))
