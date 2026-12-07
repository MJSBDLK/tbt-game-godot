## Entourage passive: while an ally stands next to the owner, single-target
## attacks on it hit that ally instead, the one nearest the attacker. Area
## moves get through. Cover's redirect, read from the target's side. (Napdawg.)
##
## Not a hook: MoveTargeting.resolve_actual_target asks shield_for, so the
## forecast and the exchange agree.
class_name EntouragePassive
extends CombatEffect


## The ally beside `owner` that takes `attacker`'s single-target attack, or null.
static func shield_for(owner: Unit, attacker: Unit) -> Unit:
	if not PassiveRegistry.get_handlers_for(owner.character_data, owner).any(
			func(handler: CombatEffect) -> bool: return handler is EntouragePassive):
		return null
	return ally_beside_nearest(owner, attacker)


## The live ally next to `unit` nearest `toward`; ties go to the first
## neighbour, up, right, down, left. Null with no ally beside it. (Also Blame.)
static func ally_beside_nearest(unit: Unit, toward: Unit) -> Unit:
	if unit.current_tile == null or toward.current_tile == null:
		return null
	var nearest: Unit = null
	var nearest_distance: int = 0
	for tile: Tile in GridManager.get_neighbors(unit.current_tile):
		var ally := tile.current_unit as Unit
		if ally == null or ally == toward or ally.faction != unit.faction or ally.is_defeated():
			continue
		var distance: int = absi(tile.grid_x - toward.current_tile.grid_x) \
				+ absi(tile.grid_y - toward.current_tile.grid_y)
		if nearest == null or distance < nearest_distance:
			nearest = ally
			nearest_distance = distance
	return nearest
