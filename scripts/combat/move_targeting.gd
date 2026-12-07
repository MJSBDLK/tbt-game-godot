## Single source of truth for "what tiles/units can this move target?".
## Both the action menu (which moves to surface) and the input manager (which
## tiles to highlight + accept clicks on during targeting mode) call into here.
##
## Drift between these two filters is how the "First Aid hidden from menu" and
## "can't target self with First Aid" bugs both snuck in. New targeting rules
## (range modifiers, line-of-sight, AOE, terrain gates) all land here.
class_name MoveTargeting
extends RefCounted


## A footprint cell a shaped shove sweeps but nothing damages (get_footprint),
## beside AreaShape.FULL / SPLASH.
const SHOVED_ONLY: int = 3


## Returns true if `target` is a legal AND meaningful recipient of `move` cast
## by `attacker`. Faction + self filter is enforced first; then the move is
## asked whether it would actually do anything to this target (heals on full-HP
## allies, buffs at max stacks, and cleanses with nothing to strip all fail
## here). Both the menu chip filter and the in-targeting tile filter share this
## predicate, so the menu and the highlighted tiles always agree.
static func is_valid_target(target: Unit, attacker: Unit, move: Move) -> bool:
	if target == null or attacker == null or move == null:
		return false
	if target.is_defeated():
		return false
	if move.target_type == Enums.TargetType.SELF:
		# Self-cast: the caster is the ONLY legal recipient. This branch was
		# missing until Phase 4 — SELF moves fell into the "enemies only" else
		# below and failed the same-faction check against their own caster, so
		# Focus/Fortify/Bloom/Battle Cry never lit up a single tile.
		if target != attacker:
			return false
	elif move.targets_allies():
		if target.faction != attacker.faction:
			return false
		if move.target_type == Enums.TargetType.ALLY_NOT_SELF and target == attacker:
			return false
	else:
		if target.faction == attacker.faction:
			return false
	if not move.has_meaningful_effect_on(target):
		return false
	# What the user brings: something to give (Favor), a swap the ground allows (Retreat).
	for slot: String in move.give_slots:
		if not CombatPredicates.carries(attacker, CleanseEffect.SLOT_NAMES[slot]):
			return false
	return not move.swaps_places or DisplacementSystem.can_swap(attacker, target)


## Returns every tile within `move`'s effective range whose occupant is a valid,
## reachable target. Self-targetable moves (ALLY, SELF) include the attacker's
## own tile, which the grid range helper otherwise excludes.
static func get_valid_target_tiles(attacker: Unit, move: Move) -> Array[Tile]:
	var tiles: Array[Tile] = []
	if attacker == null or move == null or attacker.current_tile == null:
		return tiles

	var candidates := GridManager.get_tiles_within_range(attacker.current_tile, effective_attack_range(attacker, move))
	if move.target_type == Enums.TargetType.ALLY or move.target_type == Enums.TargetType.SELF:
		candidates.append(attacker.current_tile)

	for tile: Tile in candidates:
		if tile.current_unit == null or not tile.current_unit is Unit:
			continue
		var target := tile.current_unit as Unit
		if can_target(attacker, target, move):
			tiles.append(tile)
	return tiles


## Every tile within the move's effective reach from where the attacker stands —
## the range FOOTPRINT itself, regardless of who (if anyone) occupies it. This
## is the grid live-paint truth: while a move chip holds the menu cursor's
## attention, the board shows where that move could land ("the chip is a
## mnemonic, the board is the truth"). Geometry matches can_target exactly:
## Manhattan ball of effective range, the attacker's own tile only for
## self-targetable moves, tiles past the move's base range (Extendo's bonus
## reach) only where the forgiving reach is clear, and only the user's row and
## column for a move that aims straight (a plus).
static func get_reach_tiles(attacker: Unit, move: Move) -> Array[Tile]:
	var tiles: Array[Tile] = []
	if attacker == null or move == null or attacker.current_tile == null:
		return tiles

	var from: Tile = attacker.current_tile
	var unit_type := GridManager.get_unit_type(attacker)
	for tile: Tile in GridManager.get_tiles_within_range(from, effective_attack_range(attacker, move)):
		var distance := absi(from.grid_x - tile.grid_x) + absi(from.grid_y - tile.grid_y)
		if distance > move.attack_range and not is_reach_clear(from, tile, unit_type):
			continue
		if aims_straight_only(move) and tile.grid_x != from.grid_x and tile.grid_y != from.grid_y:
			continue
		tiles.append(tile)
	if move.target_type == Enums.TargetType.ALLY or move.target_type == Enums.TargetType.SELF:
		tiles.append(from)
	return tiles


## The move's attack range including the attacker's passive range bonuses
## (Extendo). Single source of truth so the menu, highlights, AI, click shortcut,
## and counters all agree. Tiles gained beyond move.attack_range are only legal
## with a clear reach — see can_target. Typed Node2D so combat-side callers
## (DamageCalculator.can_counter_attack) can pass their duck-typed combatants.
static func effective_attack_range(attacker: Node2D, move: Move) -> int:
	if move == null:
		return 0
	var total := move.attack_range
	if attacker != null:
		var data: Variant = attacker.get("character_data")
		for handler: CombatEffect in PassiveRegistry.get_handlers_for(data, attacker):
			total += handler.extra_attack_range(move)
	return total


## True if `attacker` can legally fire `move` at `target` from where it stands: a
## valid recipient (faction/self/meaningful effect), within effective range, and —
## for tiles past the move's base range (Extendo's reach) — with an unobstructed
## path that doesn't cross terrain impassable for the attacker's type. The single
## predicate behind the menu, highlights, AI, and the click-to-attack shortcut.
static func can_target(attacker: Unit, target: Unit, move: Move) -> bool:
	if not is_valid_target(target, attacker, move):
		return false
	if attacker.current_tile == null or target.current_tile == null:
		return false
	var distance := absi(attacker.current_tile.grid_x - target.current_tile.grid_x) \
			+ absi(attacker.current_tile.grid_y - target.current_tile.grid_y)
	if distance > effective_attack_range(attacker, move):
		return false
	# Base range behaves exactly as before; only the bonus reach needs LoS, so
	# non-range-passive units are unaffected.
	if distance > move.attack_range:
		if not is_reach_clear(attacker.current_tile, target.current_tile, GridManager.get_unit_type(attacker)):
			return false
	if aims_straight_only(move) and attacker.current_tile.grid_x != target.current_tile.grid_x \
			and attacker.current_tile.grid_y != target.current_tile.grid_y:
		return false
	# CHALLENGED: a single-target move at a foe may only go to the challenger,
	# player side and AI alike. PACT: never between the two parties, either way.
	# Area and self moves are free of both.
	if move.target_type == Enums.TargetType.SINGLE and not move.targets_allies() and not move.has_area():
		var challenger := active_challenger(attacker)
		if challenger != null and target != challenger:
			return false
		if pact_partner(attacker) == target or pact_partner(target) == attacker:
			return false
	return true


## The live unit `unit` has been challenged by (CHALLENGED's source_unit,
## stamped at apply time, re-pointed when a new challenger restacks it), or null
## once the status runs out or the challenger falls.
static func active_challenger(unit: Unit) -> Unit:
	return _live_source(unit, "CHALLENGED")


## The foe `unit` has a pact with (Parley; PACT's source_unit), or null.
static func pact_partner(unit: Unit) -> Unit:
	return _live_source(unit, "PACT")


static func _live_source(unit: Unit, effect_type_name: String) -> Unit:
	if unit == null:
		return null
	for effect: StatusEffect in unit.active_status_effects:
		if effect.effect_type_name != effect_type_name or effect.stacks <= 0:
			continue
		var source := effect.source_unit as Unit
		if source != null and is_instance_valid(source) and not source.is_defeated():
			return source
	return null


## Cover's bodyguard for `unit`: the COVERED status' source, while they live,
## stand on the unit's side, and stay next to it. Pushed away, they cover nothing.
static func covering_bodyguard(unit: Unit) -> Unit:
	if unit == null or unit.current_tile == null:
		return null
	for effect: StatusEffect in unit.active_status_effects:
		if effect.effect_type_name != "COVERED" or effect.stacks <= 0:
			continue
		var bodyguard := effect.source_unit as Unit
		if bodyguard == null or not is_instance_valid(bodyguard) or bodyguard.is_defeated():
			continue
		if bodyguard == unit or bodyguard.faction != unit.faction or bodyguard.current_tile == null:
			continue
		var distance := absi(bodyguard.current_tile.grid_x - unit.current_tile.grid_x) \
				+ absi(bodyguard.current_tile.grid_y - unit.current_tile.grid_y)
		if distance == 1:
			return bodyguard
	return null


## The unit an attack actually lands on. A COVERED target's bodyguard (Cover)
## takes any single-target attack while standing next to it; next, an
## Entourage target's nearest ally beside it does. Otherwise, if a
## ranged offensive shot from
## `attacker` at `intended` passes over an ally of `intended` that body-blocks
## (Protector), the NEAREST such bodyguard takes the hit instead. Returns
## `intended` unchanged for ally-targeting/non-single/area moves, off-axis shots, or
## adjacency (no cell between = nothing to block — which is why this is naturally
## "ranged only"). Called from Unit.execute_combat_sequence (covers player + AI
## execution in one place) and the combat preview, so both always agree.
static func resolve_actual_target(attacker: Unit, intended: Unit, move: Move) -> Unit:
	if attacker == null or intended == null or move == null:
		return intended
	# Only offensive single-target attacks redirect; healing/buffing never does,
	# and an area lands where it was aimed.
	if move.targets_allies() or move.target_type != Enums.TargetType.SINGLE or move.has_area():
		return intended
	if intended.faction == attacker.faction:
		return intended
	if attacker.current_tile == null or intended.current_tile == null:
		return intended
	# Cover: a bodyguard standing next to the target takes the hit, melee or
	# ranged, before any Protector on the line gets a say.
	var bodyguard := covering_bodyguard(intended)
	if bodyguard != null and bodyguard != attacker:
		return bodyguard
	# Entourage: the target hides behind an ally next to it.
	var shield := EntouragePassive.shield_for(intended, attacker)
	if shield != null:
		return shield

	var from := Vector2i(attacker.current_tile.grid_x, attacker.current_tile.grid_y)
	var to := Vector2i(intended.current_tile.grid_x, intended.current_tile.grid_y)
	# cells_between_on_axis is ordered from the cell next to the attacker, so the
	# first qualifying bodyguard is the nearest one — the body the shot hits first.
	for cell: Vector2i in GridGeometry.cells_between_on_axis(from, to):
		var tile := GridManager.get_tile(cell.x, cell.y)
		if tile == null or tile.current_unit == null or not tile.current_unit is Unit:
			continue
		var blocker := tile.current_unit as Unit
		# Allies-only: a bodyguard shields its own faction (the intended target's).
		if blocker.is_defeated() or blocker.faction != intended.faction:
			continue
		if _intercepts(blocker, attacker, intended, move):
			return blocker
	return intended


## Does any of `blocker`'s passives elect to intercept this attack? The resolver
## has already confirmed `blocker` is a between, non-defeated ally of the target
## on an offensive single-target shot; the handler adds its own conditions.
static func _intercepts(blocker: Unit, attacker: Unit, target: Unit, move: Move) -> bool:
	for handler: CombatEffect in PassiveRegistry.get_handlers_for(blocker.character_data, blocker):
		if handler.intercepts_attack(blocker, attacker, target, move):
			return true
	return false


## Everyone a move's area touches when it lands on `epicenter`, keyed to their
## tier (AreaShape.FULL / SPLASH): units on the move's picture, turned to the
## attack, minus the caster (your own shout never hits you), filtered by the
## move's aoe_affects faction rule (relative to the CASTER: "enemies" default /
## "allies" / "all") and its immune_predicate (e.g. Shriek's "brave": those
## units are passed over entirely). The unit on the epicenter is included.
## Execution (CombatExchange's area pass), the action menu's "would this even
## do anything" check and the board footprint all read this, so they agree.
static func get_area_victims(caster: Unit, epicenter: Tile, move: Move) -> Dictionary:
	var victims := {}
	if caster == null or epicenter == null or move == null or not move.has_area():
		return victims
	var covered := AreaShape.cells(move.area, _cell(epicenter), _facing(caster, epicenter))
	for cell: Vector2i in covered:
		var tile := GridManager.get_tile(cell.x, cell.y)
		if tile == null or tile.current_unit == null or not tile.current_unit is Unit:
			continue
		var unit := tile.current_unit as Unit
		if unit == caster or unit.is_defeated():
			continue
		match move.aoe_affects:
			"allies":
				if unit.faction != caster.faction:
					continue
			"all":
				pass
			_:  # "enemies" — the default
				if unit.faction == caster.faction:
					continue
		if not move.immune_predicate.is_empty() \
				and CombatPredicates.evaluate(move.immune_predicate, unit):
			continue
		victims[unit] = covered[cell]
	return victims


## The board cells `move` covers when aimed at `epicenter`: its area keyed to
## AreaShape tiers, and the cells a shaped shove (others_in_shape) sweeps
## without damage as SHOVED_ONLY. The aimed cell is always a full hit. Empty
## for a plain one-target move: nothing to paint.
static func get_footprint(caster: Unit, epicenter: Tile, move: Move) -> Dictionary:
	var footprint := {}
	if caster == null or epicenter == null or move == null:
		return footprint
	var landing := _cell(epicenter)
	var facing := _facing(caster, epicenter)
	if move.displace_distance > 0 and move.displace_subject == "others_in_shape":
		for cell: Vector2i in AreaShape.cells(move.displace_shape, landing, facing):
			footprint[cell] = SHOVED_ONLY
	if move.has_area():
		footprint.merge(AreaShape.cells(move.area, landing, facing), true)
	if not footprint.is_empty():
		footprint[landing] = AreaShape.FULL
	return footprint


## An uneven shape (a row, a line: anything that changes when turned) aims only
## along the user's row or column, so it never lands on a diagonal. Even shapes
## aim anywhere. A shaped shove counts: it turns with the attack too.
static func aims_straight_only(move: Move) -> bool:
	if move == null:
		return false
	if move.has_area() and not AreaShape.is_even(move.area):
		return true
	return move.displace_distance > 0 and move.displace_subject == "others_in_shape" \
			and not AreaShape.is_even(move.displace_shape)


## The way an attack from `caster` at `epicenter` faces; zero for a self-cast.
static func _facing(caster: Unit, epicenter: Tile) -> Vector2i:
	if caster.current_tile == null:
		return Vector2i.ZERO
	return GridGeometry.direction_toward(_cell(caster.current_tile), _cell(epicenter))


static func _cell(tile: Tile) -> Vector2i:
	return Vector2i(tile.grid_x, tile.grid_y)


## Extended-reach line check: can a poke from `from_tile` get to `to_tile`
## without crossing terrain impassable for `unit_type`? Units in the way do NOT
## block (the reach goes over them) — only terrain does (the design call from the
## LoS explorer). Forgiving "reach-around" rule via GridGeometry.reach_is_clear.
static func is_reach_clear(from_tile: Tile, to_tile: Tile, unit_type: String) -> bool:
	if from_tile == null or to_tile == null:
		return false
	var from := Vector2i(from_tile.grid_x, from_tile.grid_y)
	var to := Vector2i(to_tile.grid_x, to_tile.grid_y)
	var is_blocked := func(cell: Vector2i) -> bool:
		var tile := GridManager.get_tile(cell.x, cell.y)
		return tile == null or not tile.can_unit_move_to(unit_type)
	return GridGeometry.reach_is_clear(from, to, is_blocked)
