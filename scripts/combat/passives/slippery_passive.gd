## Slippery passive: after the first foe swings at the owner each turn, hit or
## miss, the owner gets the SLIPPERY boost until its side's next turn starts:
## every later swing at it loses 25 accuracy (DamageCalculator.hit_chance_pct),
## so the combat scene shows the drop. It replaces whatever boost the owner
## held: slipping away costs the loot.
class_name SlipperyPassive
extends CombatEffect


func after_engaged(unit: Unit, attacker: Unit, first_this_turn: bool) -> void:
	if first_this_turn and attacker.faction != unit.faction:
		StatusEffectSystem.apply_status_effect_by_name(unit, unit, "SLIPPERY", 0, true)
