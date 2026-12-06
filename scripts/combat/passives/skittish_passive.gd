## Skittish passive: when a hit leaves the owner standing, it steps one tile
## straight away from the attacker. Hard to pin in melee, but every hit pulls
## it off whoever it was standing by.
##
## An after_attacked handler (PassiveEffectsSystem.notify_attacked): once per
## exchange, after the counters, so it never costs the owner its own counter.
## The step is a self displacement, Scratch's recoil, so it rides the same
## plan, slide and On Duty line as any shove: a taken tile behind means no step.
class_name SkittishPassive
extends CombatEffect


const STEP_TILES: int = 1


func after_attacked(unit: Unit, attacker: Unit, _move: Move, presenter: CombatPresenter) -> void:
	assert(unit != attacker, "Skittish: a unit can't flinch from itself")
	if unit.current_tile == null or attacker.current_tile == null:
		return
	await DisplacementSystem.resolve(unit, attacker, step_away_move(), presenter)


static func step_away_move() -> Move:
	var move := Move.new()
	move.move_name = "Skittish"
	move.displace_distance = STEP_TILES
	move.displace_subject = "self"
	move.displace_vector = "away_from_target"
	move.displace_on_blocked = "stop"
	return move
