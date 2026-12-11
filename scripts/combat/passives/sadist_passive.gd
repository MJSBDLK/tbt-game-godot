## Sadist passive: when a foe falls within 3 tiles of the owner, every foe
## within 2 tiles of where it fell is Shocked for a turn. Shaken's mirror. Pull
## the wounded away from it before they drop. (Napdawg, Bandit.)
##
## An on_foe_defeated handler (PassiveEffectsSystem.notify_defeated_by): kills
## by a hit only, like Shaken.
class_name SadistPassive
extends CombatEffect


const OWNER_REACH_TILES: int = 3
const SHOCK_REACH_TILES: int = 2
const SHOCKED_STACKS: int = 1


func on_foe_defeated(unit: Unit, fallen: Unit, _killer: Unit) -> void:
	if unit.current_tile == null or fallen.current_tile == null:
		return
	if _distance(unit.current_tile, fallen.current_tile) > OWNER_REACH_TILES:
		return
	var shocked_any := false
	for tile: Tile in GridManager.get_tiles_within_range(fallen.current_tile, SHOCK_REACH_TILES):
		var foe := tile.current_unit as Unit
		if foe == null or foe == fallen or foe.is_defeated() or foe.faction != fallen.faction:
			continue
		if StatusEffectSystem.apply_status_effect_by_name(unit, foe, "SHOCKED", SHOCKED_STACKS):
			shocked_any = true
	if shocked_any:
		unit.spawn_text_callout("SADIST", GameColors.TEXT_SECONDARY)


static func _distance(from: Tile, to: Tile) -> int:
	return absi(from.grid_x - to.grid_x) + absi(from.grid_y - to.grid_y)
