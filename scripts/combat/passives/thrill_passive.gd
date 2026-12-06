## Thrill passive: with 2 or more foes next to the owner, it moves 2 tiles
## farther. Dive in for the big escape; foes kill her there or don't crowd her.
## (Pica.)
##
## Read live whenever the move range is asked for, which before she moves is
## the start of her turn. The enemy-range overlay asks it too, so the player
## sees the longer reach while she's crowded.
class_name ThrillPassive
extends CombatEffect


const FOES_NEEDED: int = 2
const EXTRA_TILES: int = 2


func extra_move_tiles(unit: Unit) -> int:
	if unit.current_tile == null:
		return 0
	var foes: int = 0
	for tile: Tile in GridManager.get_neighbors(unit.current_tile):
		var neighbor := tile.current_unit as Unit
		if neighbor != null and not neighbor.is_defeated() and neighbor.faction != unit.faction:
			foes += 1
	return EXTRA_TILES if foes >= FOES_NEEDED else 0
