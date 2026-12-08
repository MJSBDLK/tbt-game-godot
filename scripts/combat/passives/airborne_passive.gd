## Airborne passive: Rooted doesn't land on the owner. She's the one to send
## against hooks, holds and vines. (Pica.)
class_name AirbornePassive
extends CombatEffect


func resists_status(_unit: Unit, effect_type_name: String) -> bool:
	return effect_type_name == "ROOTED"
