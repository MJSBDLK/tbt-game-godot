## Uncouth passive: every unit next to the owner, friend or foe, has -10
## accuracy. Alone among foes he's hard to hit; packed in with his allies he
## drags them down. Where he stands is the choice. (Bandit.)
##
## No hooks: DamageCalculator.hit_chance_pct asks drags_down for every swing,
## so the combat preview shows it. Registered so Learnset.is_built counts it.
class_name UncouthPassive
extends CombatEffect


const ACCURACY: int = -10


## True when `unit` stands next to a live unit with Uncouth (not Void-locked).
## One Uncouth neighbour or four, it's -10: the auras don't stack.
static func drags_down(unit: Node2D) -> bool:
	var tile: Variant = unit.get("current_tile")
	if not tile is Tile:
		return false
	for neighbor_tile: Tile in GridManager.get_neighbors(tile):
		var neighbor := neighbor_tile.current_unit as Unit
		if neighbor == null or neighbor == unit or neighbor.is_defeated() or neighbor.character_data == null:
			continue
		for handler: CombatEffect in PassiveRegistry.get_handlers_for(neighbor.character_data, neighbor):
			if handler is UncouthPassive:
				return true
	return false
