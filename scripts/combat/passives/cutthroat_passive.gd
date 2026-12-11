## Cutthroat passive: +25% damage against a foe below half HP. Ruthless's
## damage twin. Pull the wounded out of his reach. (Bandit.)
##
## A modify_damage handler (no wiring), attacker-side.
class_name CutthroatPassive
extends CombatEffect


const DAMAGE_BONUS_PCT: float = 25.0


func modify_damage(ctx: CombatHitContext) -> void:
	if owner_has(ctx.attacker, "Cutthroat") and CombatPredicates.is_below_half_hp(ctx.defender):
		ctx.damage = maxi(1, roundi(ctx.damage * (1.0 + DAMAGE_BONUS_PCT / 100.0)))
