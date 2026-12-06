## Scamper passive: the owner can step diagonally, even through the gap between
## two units standing corner to corner. A diagonal step costs its tile, like
## any other. A corner in the enemy line is its way in, or out.
##
## A pathfinding query (steps_diagonally), read once per search by
## GridManager.steps_diagonally: the movement range, the remaining range past
## a waypoint and A* all add the 4 diagonals, so the preview, the walk and the
## AI agree. Zones of control and attack reach stay orthogonal.
class_name ScamperPassive
extends CombatEffect


func steps_diagonally() -> bool:
	return true
