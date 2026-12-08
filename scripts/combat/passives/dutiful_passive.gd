## Dutiful passive: once per his side's turn, when an ally attacks a foe within
## the owner's reach, he joins in with a swing of his counter move. The swing
## comes after the ally's exchange closes, as its own short exchange, and
## nothing counters it. Only an exchange both sides survive sets it off. Lookout
## on offense. (Ogre Squire.)
##
## An ally_attack_join handler: PassiveEffectsSystem.notify_attacking asks every
## live ally of the attacker; run_reaction_swings plays the swing and spends it
## (Unit.reaction_swing_spent, shared with Lookout: one reaction swing a turn).
class_name DutifulPassive
extends CombatEffect


const CALLOUT: String = "DUTIFUL"


func ally_attack_join(unit: Unit, ally: Unit, foe: Unit, _move: Move) -> String:
	assert(unit != ally, "Dutiful: the owner can't join his own attack")
	if unit.reaction_swing_spent or foe.faction == unit.faction:
		return ""
	if not DamageCalculator.is_counter_eligible(unit) \
			or not DamageCalculator.is_within_attack_range(unit, foe, unit.assigned_move):
		return ""
	return CALLOUT
