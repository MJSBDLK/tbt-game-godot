## Moonwalk passive: after the owner attacks a foe, hit or miss, kill or not,
## it backs one tile straight away from that foe (or from where it fell). Once
## per exchange, after the counters and after the defender's own answer (Big
## Gut), so it never costs anyone a swing. A move's own recoil (Compressed Air)
## happens on the hit, so the two add up to two tiles back.
##
## An after_attacking handler (PassiveEffectsSystem.notify_attacking). The step
## is a self displacement away from the foe's cell, so it rides the same plan,
## slide and On Duty line as any shove: a blocked tile behind the owner means
## no step.
class_name MoonwalkPassive
extends CombatEffect


const STEP_TILES: int = 1


func after_attacking(unit: Unit, target: Unit, target_cell: Vector2i, _move: Move,
		presenter: CombatPresenter) -> void:
	# Self-casts (Elbows) resolve as single applications and never reach here.
	assert(unit != target, "Moonwalk: a unit can't back away from itself")
	if unit.current_tile == null:
		return
	await DisplacementSystem.resolve(unit, target, step_back_move(), presenter, target_cell)


## One tile straight back from a point. (Also Footwork, on a dodge.)
static func step_back_move() -> Move:
	var move := Move.new()
	move.move_name = "Moonwalk"
	move.displace_distance = STEP_TILES
	move.displace_subject = "self"
	move.displace_vector = "away_from_point"
	move.displace_on_blocked = "stop"
	return move
