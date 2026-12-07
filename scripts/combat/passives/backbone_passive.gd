## Backbone passive: allies next to the owner use its Defense when it's higher
## than theirs. It grows with his stats. Put the fragile ones beside him.
## (Ogre Squire.)
##
## Stat aura: the ally's bonus is the gap between the two levelled Defenses
## (buffs and other auras not counted). Two Backbones beside one ally don't
## add up: the stronger one gives.
class_name BackbonePassive
extends CombatEffect


func apply_stat_aura(unit: Unit, faction_units: Array[Unit]) -> void:
	if unit.current_tile == null:
		return
	for ally: Unit in faction_units:
		if ally == unit or not _beside(ally, unit) or strongest_beside(ally, faction_units) != unit:
			continue
		var gap: int = _defense(unit) - _defense(ally)
		if gap > 0:
			ally.character_data.add_passive_bonus("defense", gap, "Backbone")


## The Backbone owner next to `ally` with the most Defense, or null.
static func strongest_beside(ally: Unit, faction_units: Array[Unit]) -> Unit:
	var strongest: Unit = null
	for unit: Unit in faction_units:
		if unit == ally or not _beside(ally, unit) or unit.is_defeated() \
				or (strongest != null and _defense(unit) <= _defense(strongest)):
			continue
		if PassiveRegistry.get_handlers_for(unit.character_data, unit).any(
				func(handler: CombatEffect) -> bool: return handler is BackbonePassive):
			strongest = unit
	return strongest


static func _beside(first: Unit, second: Unit) -> bool:
	if first.current_tile == null or second.current_tile == null or first.is_defeated():
		return false
	return absi(first.current_tile.grid_x - second.current_tile.grid_x) \
			+ absi(first.current_tile.grid_y - second.current_tile.grid_y) == 1


static func _defense(unit: Unit) -> int:
	return unit.character_data.get_base_plus_growth("defense")
