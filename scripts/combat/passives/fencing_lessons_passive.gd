## Fencing Lessons passive: the owner's counters have a 30% chance to crit,
## the noble training slipping out when she's cornered. For foes: don't corner
## her carelessly. (Pica.)
##
## The chance is skill-scaled like a move's crit (CritEffect.try_crit), and a
## Wary defender can't be crit.
class_name FencingLessonsPassive
extends CombatEffect


const CRIT_CHANCE: float = 0.3


func modify_damage(ctx: CombatHitContext) -> void:
	if ctx.is_counter and owner_has(ctx.attacker, "Fencing Lessons"):
		CritEffect.try_crit(ctx, CRIT_CHANCE)
