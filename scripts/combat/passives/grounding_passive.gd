## Grounding passive: allies on the four tiles next to the owner can't be
## Shocked, whatever the source. An electrical ground for the crew; the owner
## itself isn't covered.
##
## A shields_ally_from handler: StatusEffectSystem asks every ally near a
## status's target before the status lands.
class_name GroundingPassive
extends CombatEffect


const SHIELDED_STATUS: String = "SHOCKED"


func shields_ally_from(owner: Unit, ally: Unit, effect_type_name: String, distance: int) -> bool:
	assert(owner != ally, "Grounding: the owner isn't its own neighbor")
	return distance == 1 and effect_type_name == SHIELDED_STATUS
