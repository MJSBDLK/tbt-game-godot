## Grounding passive: allies on the four tiles next to the owner can't be
## Shocked, whatever the source. An electrical ground for the crew; the owner
## itself isn't covered.
##
## A shields_neighbor_from handler: StatusEffectSystem asks every ally next to a
## status's target before the status lands.
class_name GroundingPassive
extends CombatEffect


const SHIELDED_STATUS: String = "SHOCKED"


func shields_neighbor_from(owner: Unit, neighbor: Unit, effect_type_name: String) -> bool:
	assert(owner != neighbor, "Grounding: the owner isn't its own neighbor")
	return effect_type_name == SHIELDED_STATUS
