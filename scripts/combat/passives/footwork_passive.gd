## Footwork passive: when a foe's melee swing misses the owner, it steps 1 tile
## straight away from the foe (Moonwalk's step, on a dodge). Out of reach, the
## foe's remaining swings are forfeit, and so is the owner's own melee counter.
## A missed counter doesn't count: her own attack never walks her off. For foes:
## don't swing at her with a shaky move. (Ma'am.)
##
## An after_dodging handler. A blocked tile behind her means no step.
class_name FootworkPassive
extends CombatEffect


func after_dodging(unit: Unit, striker: Unit, move: Move, presenter: CombatPresenter) -> void:
	if move.is_ranged_style() or unit.current_tile == null or striker.current_tile == null:
		return
	var striker_cell := Vector2i(striker.current_tile.grid_x, striker.current_tile.grid_y)
	await DisplacementSystem.resolve(unit, striker, MoonwalkPassive.step_back_move(), presenter, striker_cell)
