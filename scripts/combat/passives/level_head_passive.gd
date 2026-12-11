## Level Head passive: Challenged and Shocked don't land on the owner, so taunts
## and rattles are wasted on her. Grounding's status check, turned on the owner.
## (Ma'am.)
class_name LevelHeadPassive
extends CombatEffect


const RESISTED: Array[String] = ["CHALLENGED", "SHOCKED"]


func resists_status(_unit: Unit, effect_type_name: String) -> bool:
	return RESISTED.has(effect_type_name)
