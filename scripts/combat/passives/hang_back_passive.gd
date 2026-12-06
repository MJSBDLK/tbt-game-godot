## Hang Back passive: a turn the owner ends without attacking heals it a
## quarter of its max HP. Heals and other support casts aren't attacks: the
## healer who only heals stays fresh, and a throw costs him the rest.
##
## An on_turn_end handler (TurnManager._process_passive_turn_end), reading
## Unit.damaging_moves_this_turn before the next refresh clears it.
class_name HangBackPassive
extends CombatEffect


const HEAL_PCT_OF_MAX_HP: float = 0.25


func on_turn_end(unit: Unit) -> void:
	if unit.character_data == null or unit.damaging_moves_this_turn > 0:
		return
	var base_heal: int = maxi(1, int(floor(unit.character_data.max_hp * HEAL_PCT_OF_MAX_HP)))
	unit.heal(DamageCalculator.apply_healing_reduction(unit, base_heal))
