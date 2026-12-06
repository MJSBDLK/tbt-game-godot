## Discipline passive: allies within 2 tiles of the owner can't be Challenged.
## Level Head's crew-side twin; the owner itself isn't covered. Keep the crew
## close and taunts don't pull it apart. (Ma'am.)
##
## A shields_ally_from handler, like Grounding with a longer reach.
class_name DisciplinePassive
extends CombatEffect


const SHIELDED_STATUS: String = "CHALLENGED"
const REACH_TILES: int = 2


func shields_ally_from(owner: Unit, ally: Unit, effect_type_name: String, distance: int) -> bool:
	assert(owner != ally, "Discipline: the owner isn't its own ally")
	return distance <= REACH_TILES and effect_type_name == SHIELDED_STATUS
