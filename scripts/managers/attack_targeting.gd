## Attack targeting: who the chosen move can hit, and what the forecast shows
## for a tile. InputManager owns the session (start, cancel, swing) and its
## wiring to the UI, the board cursor and the state machine; this holds the
## session's state and its rules, the way BoardCursor holds the cursor's.
class_name AttackTargeting
extends RefCounted


## What a tap does while targeting on touch (target_tap).
enum TargetTap { ARM, ATTACK, CANCEL }
## What the forecast shows for a tile (forecast_for).
enum Forecast { NONE, ATTACK, HEAL, SUPPORT }

var attacker: Unit = null
var move: Move = null
## The tiles holding someone the move can hit.
var tiles: Array[Tile] = []
## Touch only: the target a first tap armed; a second tap on it attacks.
var armed_tile: Tile = null

## A sideways push (Gust) asks which side once the target is picked. While it
## asks, the target is locked and `tiles` are where it could land, so the
## cursor, the hover forecast and touch's arm-then-attack work on them as they
## do on targets; the side in the forecast is the side the swing takes.
var locked_target: Unit = null
var _landings: Dictionary = {}  # side (+1 / -1) -> Tile
var _target_tiles: Array[Tile] = []


func is_active() -> bool:
	return attacker != null and move != null


func begin(attacking_unit: Unit, chosen_move: Move) -> void:
	attacker = attacking_unit
	move = chosen_move
	tiles = MoveTargeting.get_valid_target_tiles(attacking_unit, chosen_move)
	armed_tile = null
	locked_target = null
	move.displace_side = 0


## The move's displace_side stays as picked: the swing that follows reads it.
func end() -> void:
	attacker = null
	move = null
	tiles = []
	armed_tile = null
	locked_target = null


## A tile holding a unit the move can hit; while picking a side, a landing tile.
func is_target_tile(tile: Tile) -> bool:
	if not is_active() or tile == null or not tiles.has(tile):
		return false
	if is_picking_side():
		return true
	if tile.current_unit is not Unit:
		return false
	return MoveTargeting.is_valid_target(tile.current_unit as Unit, attacker, move)


func is_picking_side() -> bool:
	return locked_target != null


## Locks `tile`'s unit in and asks for the side: true when the move pushes
## sideways and a side is on the board.
func lock_target(tile: Tile) -> bool:
	if move.displace_vector != "sideways" or move.displace_distance <= 0:
		return false
	var landings := DisplacementSystem.side_landings(attacker, tile.current_unit)
	if landings.is_empty():
		return false
	locked_target = tile.current_unit as Unit
	_landings = landings
	_target_tiles = tiles
	var landing_tiles: Array[Tile] = []
	landing_tiles.assign(landings.values())
	tiles = landing_tiles
	armed_tile = null
	return true


## Back from the side pick to the targets.
func unlock() -> void:
	assert(is_picking_side(), "AttackTargeting.unlock: no target is locked")
	locked_target = null
	tiles = _target_tiles
	armed_tile = null
	move.displace_side = 0


## Points the push at `tile`, one of the landing tiles.
func choose_side(tile: Tile) -> bool:
	var side: Variant = _landings.find_key(tile)
	if side == null:
		return false
	move.displace_side = side
	return true


## Touch has no hover to show the forecast before the press, so the tap that
## picks a target can't also be the one that attacks: the first tap on a
## target ARMs it (forecast up), a second tap on the armed target ATTACKs, a
## tap on another target re-arms, and a tap off the targets CANCELs, as a
## click would.
static func target_tap(armed: Tile, tapped: Tile, tapped_is_target: bool) -> TargetTap:
	if not tapped_is_target:
		return TargetTap.CANCEL
	return TargetTap.ATTACK if tapped == armed else TargetTap.ARM


## A touch tap on `tile`; an ARM remembers the tile.
func tap(tile: Tile) -> TargetTap:
	var result := target_tap(armed_tile, tile, is_target_tile(tile))
	if result == TargetTap.ARM:
		armed_tile = tile
	return result


## What the forecast panel shows for `tile`: {kind, target, heal_amount}.
## ATTACK names the unit the shot will actually hit: a Protector between the
## attacker and the aimed-at enemy body-blocks, so it's the one previewed.
## SUPPORT (an ally move that doesn't heal, or a support cast at a foe like
## Staredown: no damage, no counter) has no preview yet.
func forecast_for(tile: Tile) -> Dictionary:
	if not is_target_tile(tile):
		return {kind = Forecast.NONE}
	if is_picking_side():
		choose_side(tile)
		return {kind = Forecast.ATTACK,
				target = MoveTargeting.resolve_actual_target(attacker, locked_target, move)}
	var target := tile.current_unit as Unit
	if move.heals:
		return {kind = Forecast.HEAL, target = target,
				heal_amount = DamageCalculator.calculate_heal_amount(attacker, target, move)}
	if move.targets_allies() or move.damage_type == Enums.DamageType.SUPPORT:
		return {kind = Forecast.SUPPORT}
	return {kind = Forecast.ATTACK,
			target = MoveTargeting.resolve_actual_target(attacker, target, move)}
