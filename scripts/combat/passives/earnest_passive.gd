## Earnest passive: once per enemy turn, when an ally within 2 tiles is
## attacked, the owner trades places with it and takes the attack, even when
## it'll drop him. Earnest to a fault: foes can bait him off his post.
## (Ogre Squire.)
##
## Not a hook: CombatExchange._run_combat_sequence asks steps_in_for once the
## target is final (after Cover and Protector), and the swap plays as a map
## beat before the fight opens. Single-target attacks only: an area's shape
## would shift under the swap.
class_name EarnestPassive
extends CombatEffect


const CALLOUT: String = "EARNEST"
const REACH: int = 2


## The Earnest owner who takes `attacker`'s `move` in place of `defender`, or
## null. Spent owners, the defender itself and swaps the ground refuses don't count.
static func steps_in_for(attacker: Unit, defender: Unit, move: Move) -> Unit:
	if move.has_area() or move.target_type != Enums.TargetType.SINGLE \
			or defender.current_tile == null or attacker.faction == defender.faction:
		return null
	for tile: Tile in GridManager.get_tiles_within_range(defender.current_tile, REACH):
		var unit := tile.current_unit as Unit
		if unit == null or unit == defender or unit.faction != defender.faction \
				or unit.is_defeated() or unit.earnest_spent:
			continue
		if not PassiveRegistry.get_handlers_for(unit.character_data, unit).any(
				func(handler: CombatEffect) -> bool: return handler is EarnestPassive):
			continue
		if DisplacementSystem.can_swap(unit, defender):
			return unit
	return null


## `owner` spends his Earnest and trades places with `ally`, on the map.
static func step_in(owner: Unit, ally: Unit) -> void:
	owner.earnest_spent = true
	var presenter := MapPresenter.new()
	presenter.callout(owner, CALLOUT, GameColors.TEXT_SECONDARY)
	DebugConfig.log_combat("Earnest: %s steps in for %s" % [owner.unit_name, ally.unit_name])
	await DisplacementSystem.swap_places(owner, ally, presenter)
