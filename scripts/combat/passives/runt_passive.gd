## Runt passive: foes bigger than the owner (higher Constitution) deal it +25%
## damage, but it moves through their tiles: it slips between their legs. A
## drawback with a niche: worth equipping when a big unit holds a choke point.
## (Ogre Squire.)
##
## The damage is a rule in DamageCalculator.calculate_damage (damage_scale), so
## the forecast shows it.
class_name RuntPassive
extends CombatEffect


const DAMAGE_TAKEN_SCALE: float = 1.25


func passes_through(owner: Node2D, occupant: Node2D) -> bool:
	return CombatPredicates.is_bigger(occupant, owner)


## How much harder `attacker` hits `defender`: DAMAGE_TAKEN_SCALE when the
## defender is a Runt and the attacker is bigger, else 1.
static func damage_scale(attacker: Node2D, defender: Node2D) -> float:
	if not CombatPredicates.is_bigger(attacker, defender):
		return 1.0
	for handler: CombatEffect in PassiveRegistry.get_handlers_for(defender.get("character_data"), defender):
		if handler is RuntPassive:
			return DAMAGE_TAKEN_SCALE
	return 1.0
