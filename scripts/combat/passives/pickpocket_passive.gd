## Pickpocket passive: when a foe's melee swing misses the owner, it takes
## that foe's buff, stacks and all. For foes: don't swing at her with a buffed
## unit unless it's sure to hit. (Pica.)
##
## An after_dodging handler, like Footwork: a missed counter doesn't count.
class_name PickpocketPassive
extends CombatEffect


func after_dodging(unit: Unit, striker: Unit, move: Move, _presenter: CombatPresenter) -> void:
	if move.is_ranged_style():
		return
	if StealEffect.take_slot(unit, striker, Enums.EffectCategory.BUFF) > 0:
		unit.spawn_text_callout("PICKPOCKET", GameColors.TEXT_SECONDARY)
