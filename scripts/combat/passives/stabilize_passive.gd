## Stabilize passive: once per battle, an ally within REACH tiles of the owner
## that a hit would drop is left at 1 HP instead: Still Standing's save, for
## someone else. Foes have to finish that ally twice; the owner's choice is
## where to stand.
##
## A save_ally_from_fall handler, asked by PassiveEffectsSystem.ally_saver_for
## after every damage modifier (CombatEffectPipeline.run_modify_damage). The
## once-per-battle mark lives on the owner (Unit.ally_save_spent).
class_name StabilizePassive
extends CombatEffect


const REACH: int = 2


func save_ally_from_fall(unit: Unit, ally: Unit) -> bool:
	assert(unit != ally, "Stabilize saves someone else; Still Standing is the self-save")
	if unit.ally_save_spent:
		return false
	if unit.current_tile == null or ally.current_tile == null:
		return false
	var distance := absi(unit.current_tile.grid_x - ally.current_tile.grid_x) \
			+ absi(unit.current_tile.grid_y - ally.current_tile.grid_y)
	if distance > REACH:
		return false
	unit.ally_save_spent = true
	return true
