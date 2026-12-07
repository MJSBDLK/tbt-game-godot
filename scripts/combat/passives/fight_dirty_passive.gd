## Fight Dirty passive: the owner's physical hits deal +50% to a foe carrying a
## debuff. Disable first, or finish the foe a crewmate already rattled. (Ma'am.)
##
## A modify_damage handler (no wiring), attacker-side.
class_name FightDirtyPassive
extends CombatEffect


const DAMAGE_BONUS_PCT: float = 50.0


func modify_damage(ctx: CombatHitContext) -> void:
	if ctx.move == null or ctx.move.damage_type != Enums.DamageType.PHYSICAL:
		return
	if owner_has(ctx.attacker, "Fight Dirty") and CombatPredicates.carries(ctx.defender, Enums.EffectCategory.DEBUFF):
		ctx.damage = maxi(1, roundi(ctx.damage * (1.0 + DAMAGE_BONUS_PCT / 100.0)))
