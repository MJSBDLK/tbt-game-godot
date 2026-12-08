## Stride passive: after the owner drops a foe on its own turn, it moves again
## with what's left of its movement, and that's all it does. The kill that opens
## a way out. (Ma'am, Pica.)
##
## No hook: the player's attack flow asks `earned` once the exchange resolves
## (InputManager._stride_or_finish). Foes don't stride; the AI ends its turn on
## the attack.
class_name StridePassive
extends CombatEffect


## `unit` just dropped `target`, carries Stride (not Void-locked), still stands,
## and has a tile it can still reach.
static func earned(unit: Unit, target: Unit) -> bool:
	if unit == null or unit.is_defeated() or target == null or not target.is_defeated():
		return false
	if unit.character_data == null or not PassiveRegistry.get_handlers_for(unit.character_data, unit).any(
			func(handler: CombatEffect) -> bool: return handler is StridePassive):
		return false
	return not GridManager.get_remaining_movement_range(unit).is_empty()
