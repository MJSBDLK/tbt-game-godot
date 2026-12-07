## Sticky Fingers passive: at the start of the owner's turn, if it holds no
## buff, it takes the buff of a unit next to it, stacks and all: a foe's first,
## then an ally's, the first found up, right, down, left. Keep buffed foes away
## from her; park a buffed friend beside her to hand it over. (Pica.)
class_name StickyFingersPassive
extends CombatEffect


func on_turn_start(unit: Unit, _allies: Array[Unit]) -> void:
	if unit.current_tile == null or CombatPredicates.carries(unit, Enums.EffectCategory.BUFF):
		return
	for from_a_foe: bool in [true, false]:
		for tile: Tile in GridManager.get_neighbors(unit.current_tile):
			var neighbor := tile.current_unit as Unit
			if neighbor == null or neighbor.is_defeated() \
					or (neighbor.faction != unit.faction) != from_a_foe:
				continue
			if StealEffect.take_slot(unit, neighbor, Enums.EffectCategory.BUFF) > 0:
				unit.spawn_text_callout("STICKY FINGERS", GameColors.TEXT_SECONDARY)
				return
