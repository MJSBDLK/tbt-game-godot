## Dread passive: allies within 2 tiles of the owner count as brave
## (CombatPredicates.is_brave): they fear him more than the enemy. Roar
## challenges them instead of rattling them; Shriek passes them over. (Napdawg.)
class_name DreadPassive
extends CombatEffect


const REACH: int = 2


## Is `unit` within reach of an ally with Dread (not itself)?
static func steels(unit: Node2D) -> bool:
	var tile: Tile = unit.get("current_tile")
	if tile == null:
		return false
	for nearby: Tile in GridManager.get_tiles_within_range(tile, REACH):
		var ally := nearby.current_unit as Unit
		if ally == null or ally == unit or ally.faction != unit.get("faction") or ally.is_defeated():
			continue
		if PassiveRegistry.get_handlers_for(ally.character_data, ally).any(
				func(handler: CombatEffect) -> bool: return handler is DreadPassive):
			return true
	return false
