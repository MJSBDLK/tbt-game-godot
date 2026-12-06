## Petulant passive: after the owner misses, an ally next to it is Shocked for
## a turn. The men it hides behind are the ones it takes it out on. (Napdawg.)
##
## after_attacking on Unit.missed_last_swing, like Salty. The ally is the first
## one found north, east, south, west.
class_name PetulantPassive
extends CombatEffect


func after_attacking(unit: Unit, _target: Unit, _target_cell: Vector2i, move: Move,
		_presenter: CombatPresenter) -> void:
	if not unit.missed_last_swing or move == null or move.damage_type == Enums.DamageType.SUPPORT:
		return
	var ally := first_adjacent_ally(unit)
	if ally != null and StatusEffectSystem.apply_status_effect_by_name(unit, ally, "SHOCKED", 1):
		unit.spawn_text_callout("PETULANT", GameColors.TEXT_SECONDARY)


static func first_adjacent_ally(unit: Unit) -> Unit:
	if unit.current_tile == null:
		return null
	for tile: Tile in GridManager.get_neighbors(unit.current_tile):
		var neighbor := tile.current_unit as Unit
		if neighbor != null and neighbor != unit and not neighbor.is_defeated() \
				and neighbor.faction == unit.faction:
			return neighbor
	return null
