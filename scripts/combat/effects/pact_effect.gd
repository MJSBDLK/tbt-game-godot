## Parley's pact: the user takes PACT naming the target, so until the user's
## side starts its next turn neither can aim a single-target move at the other
## (MoveTargeting.can_target). It takes the user's buff slot, replacing what was
## there. Gathered when move.makes_pact; first hit only, like afflictions.
class_name PactEffect
extends CombatEffect


func on_hit(ctx: CombatHitContext) -> void:
	if not ctx.apply_status or ctx.attacker == null or ctx.defender == null:
		return
	# The target is the caster, so the status stamps it as the pact's other party.
	var made := StatusEffectSystem.apply_status_effect_by_name(ctx.defender, ctx.attacker, "PACT", 1, true)
	assert(made, "PactEffect: %s's pact with %s didn't land" % [ctx.attacker.get("unit_name"), ctx.defender.get("unit_name")])
