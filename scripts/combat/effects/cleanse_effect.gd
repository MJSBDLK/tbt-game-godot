## Removes the move's `onHit.cleanse` effects from the target, and its
## `selfCleanse` effects from the user (Boot Knife). Gathered when either is
## set. Runs every hit (not gated by apply_status). "BUFF" / "DEBUFF" clear
## whatever sits in that slot (one of each per unit), so Pry needn't list every
## buff by name.
class_name CleanseEffect
extends CombatEffect


const SLOT_NAMES: Dictionary = {
	"BUFF": Enums.EffectCategory.BUFF,
	"DEBUFF": Enums.EffectCategory.DEBUFF,
}


func on_hit(ctx: CombatHitContext) -> void:
	_cleanse(ctx.attacker, ctx.defender, ctx.move.cleanse_effects)
	_cleanse(ctx.attacker, ctx.attacker, ctx.move.self_cleanse_effects)


func _cleanse(user: Node2D, unit: Node2D, effect_names: PackedStringArray) -> void:
	for effect_name: String in effect_names:
		if SLOT_NAMES.has(effect_name):
			_clear_slot(unit, SLOT_NAMES[effect_name])
		else:
			StatusEffectSystem.remove_status_effect(unit, effect_name)
		DebugConfig.log_combat("Cleanse: %s removed %s from %s" % [
			user.unit_name, effect_name, unit.unit_name])


func _clear_slot(unit: Node2D, category: Enums.EffectCategory) -> void:
	var names: Array[String] = []
	for effect: StatusEffect in unit.get("active_status_effects"):
		if effect.category == category:
			names.append(effect.effect_type_name)
	for effect_name: String in names:
		StatusEffectSystem.remove_status_effect(unit, effect_name)
