## Salty passive: when the owner misses, it banks a crit, as Exhale does: its
## next damaging hit does double. Temper is the small, immediate version; Salty
## waits for the hit. For foes, his miss is a warning. (Bandit.)
##
## after_attacking on Unit.missed_last_swing, so it's the exchange's LAST swing
## by the owner that counts. Banks Unit.pending_crit, which CritEffect spends.
class_name SaltyPassive
extends CombatEffect


func after_attacking(unit: Unit, _target: Unit, _target_cell: Vector2i, move: Move,
		_presenter: CombatPresenter) -> void:
	if not unit.missed_last_swing or move == null or move.damage_type == Enums.DamageType.SUPPORT:
		return
	if not unit.pending_crit:
		unit.pending_crit = true
		unit.spawn_text_callout("SALTY", GameColors.TEXT_SECONDARY)
