## Triage passive: the owner's heals on an ally below half HP heal double.
## Heal the scratch now, or wait for half and heal twice as much, if the ally
## lives that long. Foes standing in a Splash get the plain heal.
##
## A modify_heal handler (DamageCalculator.calculate_heal_amount), so the
## combat preview shows the doubled number before the cast.
class_name TriagePassive
extends CombatEffect


const MULTIPLIER: int = 2


func modify_heal(healer: Node2D, target: Node2D, amount: int) -> int:
	if target == null or healer == null or target.get("faction") != healer.get("faction"):
		return amount
	var data: CharacterData = target.get("character_data")
	if data == null or int(target.get("current_hp")) * 2 >= data.max_hp:
		return amount
	return amount * MULTIPLIER
