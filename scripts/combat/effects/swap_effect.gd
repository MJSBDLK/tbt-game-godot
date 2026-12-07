## Retreat: the user and the target trade tiles, at any distance
## (DisplacementSystem.swap_places). Gathered when move.swaps_places; first hit
## only. MoveTargeting.is_valid_target refuses a swap the ground won't allow.
class_name SwapEffect
extends CombatEffect


func on_hit(ctx: CombatHitContext) -> void:
	if not ctx.apply_status or ctx.attacker == null or ctx.defender == null or ctx.attacker == ctx.defender:
		return
	await DisplacementSystem.swap_places(ctx.attacker, ctx.defender, ctx.presenter)
