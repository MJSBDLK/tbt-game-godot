## Lookout passive: once per enemy turn, a foe that hits an ally next to the
## owner takes a swing of the owner's counter move, if it's in range. The swing
## comes after that foe's exchange closes, as its own short exchange, and
## nothing counters it. Only a hit both sides survive sets it off.
##
## An ally_attack_answer handler: PassiveEffectsSystem.notify_attacked asks
## every live ally of the unit that was hit; run_reaction_swings plays the swing
## and spends it (Unit.reaction_swing_spent, reset each turn refresh).
class_name LookoutPassive
extends CombatEffect


const CALLOUT: String = "LOOKOUT"


func ally_attack_answer(unit: Unit, attacker: Unit, ally: Unit, _move: Move) -> String:
	assert(unit != ally, "Lookout: the owner can't be its own neighbor")
	if unit.reaction_swing_spent or attacker.faction == unit.faction:
		return ""
	if unit.current_tile == null or ally.current_tile == null:
		return ""
	var distance: int = absi(unit.current_tile.grid_x - ally.current_tile.grid_x) \
			+ absi(unit.current_tile.grid_y - ally.current_tile.grid_y)
	if distance != 1:
		return ""
	if not DamageCalculator.is_counter_eligible(unit) \
			or not DamageCalculator.is_within_attack_range(unit, attacker, unit.assigned_move):
		return ""
	return CALLOUT
