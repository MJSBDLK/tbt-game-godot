## The enemy AI's brain: every option a unit has this turn (where to stand,
## which move, at whom), each scored in HP and weighted by its personality,
## then one picked. EnemyAI acts the pick out.
##
##   score = aggression × (damage + approach) + finisher × kill
##           + support × support − caution × risk
##
## damage, kill, support: ActionValue, from the tile the option stands on.
## risk:     the counter it draws, plus the danger of where it ends up: what
##           the other side can deal it there next turn (danger_map), less the
##           threat of any foe the action drops. Expected to be fatal: worse.
## approach: turns of walking it saves toward the nearest foe (the challenger,
##           when challenged). What carries a unit forward with nothing in reach.
##
## No lookahead and no peeking at rolls: expected values only. One unit at a
## time on the board as it stands, so focus fire falls out of the real HP.
class_name EnemyTactics
extends RefCounted


## The HP-worth of closing one turn of walking toward a foe.
const APPROACH_PER_TURN: float = 3.0
## Ending a turn where the expected damage would drop it costs this share of
## its max HP on top.
const FATAL_RISK_SHARE: float = 1.0
## pick's margin on normal: any option within 15% of the best.
const NORMAL_MARGIN: float = 0.15
## A goal with no terrain route counts this many turns away, plus the straight line.
const UNROUTED_TURNS: float = 50.0


## One way to spend the turn. `move` null: walk to `stand` (or stay) and wait.
class Option:
	var stand: Tile
	var move: Move
	var target: Unit
	var score: float = 0.0
	var parts: Dictionary = {}

	func describe() -> String:
		var action := "wait" if move == null else "%s → %s" % [move.move_name, target.unit_name]
		return "%s at [%d,%d] = %.1f %s" % [action, stand.grid_x, stand.grid_y, score, parts]


## Every option `unit` has from where it stands now. The unit is staged on
## each tile in turn (logic only, the sprite never moves) and put back.
static func options_for(unit: Unit, personality: EnemyPersonality) -> Array[Option]:
	var origin: Tile = unit.current_tile
	assert(origin != null, "EnemyTactics: %s isn't on the board" % unit.unit_name)
	var foes := live_side(unit, false)
	var allies := live_side(unit, true)
	var danger := danger_map(unit, foes)
	var challenger := MoveTargeting.active_challenger(unit)
	var stands: Array[Tile] = [origin]
	for tile: Tile in GridManager.get_movement_range(unit):
		if tile.current_unit == null:
			stands.append(tile)
	# Every tile a turn can end on: a stand, or an ally's tile by a swap.
	var landings: Array[Tile] = stands.duplicate()
	for ally: Unit in allies:
		if not landings.has(ally.current_tile):
			landings.append(ally.current_tile)
	var walk_turns := _walk_turns(unit, [challenger] if challenger != null else foes, landings)
	var turns_from: float = walk_turns[origin]
	var moves := _moves_for(unit)
	var options: Array[Option] = []
	for stand: Tile in stands:
		unit._claim_tile_keep_position(stand)
		options.append(_option(unit, stand, null, null, {}, turns_from - walk_turns[stand], danger, personality))
		for move: Move in moves:
			for target: Unit in _candidates(unit, move, foes, allies):
				if not MoveTargeting.can_target(unit, target, move):
					continue
				var worth := ActionValue.of(unit, move, target)
				# A cast that's worth nothing is a wasted use, never a choice. A
				# swap's worth is where it lands, which _option scores.
				if worth.damage + worth.kill + worth.support <= 0.0 and not move.swaps_places:
					continue
				var approach: float = turns_from - walk_turns[_landing(stand, move, target)]
				options.append(_option(unit, stand, move, target, worth, approach, danger, personality))
	unit._claim_tile_keep_position(origin)
	return options


## The option to take: the best, or any whose score is within `margin` (a
## share of the best's size) of it, picked at random. 0 always takes the best.
static func pick(options: Array[Option], margin: float) -> Option:
	assert(not options.is_empty(), "EnemyTactics.pick: no options (waiting is always one)")
	var best: Option = options[0]
	for option: Option in options:
		if option.score > best.score:
			best = option
	if margin <= 0.0:
		return best
	var floor_score: float = best.score - margin * absf(best.score)
	var close: Array[Option] = []
	for option: Option in options:
		if option.score >= floor_score:
			close.append(option)
	return close[GameRng.randi() % close.size()]


## The danger `unit` would stand in, per cell: each foe that could attack the
## cell next turn, with the expected damage of its best hit on `unit`.
## {Vector2i: [{foe, damage}]}.
static func danger_map(unit: Unit, foes: Array[Unit]) -> Dictionary:
	var map: Dictionary = {}
	for foe: Unit in foes:
		var damage := _threat_of(foe, unit)
		if damage <= 0.0:
			continue
		for cell: Vector2i in ThreatCalculator.threatened_cells(foe):
			if not map.has(cell):
				map[cell] = []
			map[cell].append({"foe": foe, "damage": damage})
	return map


# =============================================================================
# SCORING
# =============================================================================

static func _option(unit: Unit, stand: Tile, move: Move, target: Unit, worth: Dictionary,
		approach_turns: float, danger: Dictionary, personality: EnemyPersonality) -> Option:
	var option := Option.new()
	option.stand = stand
	option.move = move
	option.target = target
	var landing := _landing(stand, move, target)
	var kills: Dictionary = worth.get("kills", {})
	var danger_there := 0.0
	for threat: Dictionary in danger.get(Vector2i(landing.grid_x, landing.grid_y), []):
		danger_there += (1.0 - float(kills.get(threat.foe, 0.0))) * float(threat.damage)
	var exposure: float = float(worth.get("counter", 0.0)) + danger_there
	var risk: float = minf(exposure, unit.current_hp)
	if exposure >= unit.current_hp:
		risk += FATAL_RISK_SHARE * unit.character_data.max_hp
	option.parts = {
		"damage": float(worth.get("damage", 0.0)),
		"kill": float(worth.get("kill", 0.0)),
		"support": float(worth.get("support", 0.0)),
		"risk": risk,
		"approach": approach_turns * APPROACH_PER_TURN,
	}
	option.score = personality.aggression * (option.parts.damage + option.parts.approach) \
			+ personality.finisher * option.parts.kill \
			+ personality.support * option.parts.support \
			- personality.caution * option.parts.risk
	return option


## Where the turn ends: Retreat swaps onto the ally's tile, so danger and
## ground count there.
static func _landing(stand: Tile, move: Move, target: Unit) -> Tile:
	return target.current_tile if move != null and move.swaps_places else stand


## The expected damage of `foe`'s best damaging hit on `unit` as both stand now.
static func _threat_of(foe: Unit, unit: Unit) -> float:
	var best := 0.0
	for move: Move in foe.get_usable_moves():
		if move.base_power <= 0 or move.heals or move.damage_type == Enums.DamageType.SUPPORT:
			continue
		var per_hit: int = DamageCalculator.calculate_damage(foe, unit, move)
		var chance: float = clampf(DamageCalculator.hit_chance_pct(foe, unit, move) / 100.0, 0.0, 1.0)
		var outcome := ActionValue.expected_outcome(per_hit, DamageCalculator.volley_hits(foe, move),
				chance, unit.current_hp)
		best = maxf(best, outcome.damage)
	return best


## Turns of walking from each of `stands` to the nearest of `goals`, by the
## terrain route (GridManager.get_approach_cost_field), so it walks around a
## wall rather than into the dead end nearest the goal. A goal with no route
## (an island) counts by the straight line, far behind any routed goal, so the
## unit still closes the gap. {Tile: float}, every stand present.
static func _walk_turns(unit: Unit, goals: Array, stands: Array[Tile]) -> Dictionary:
	var move_tiles: int = maxi(1, unit.character_data.get_effective_move_distance())
	var turns: Dictionary = {}
	for stand: Tile in stands:
		turns[stand] = UNROUTED_TURNS * 2.0
	for goal: Unit in goals:
		if goal == null or goal.current_tile == null:
			continue
		var costs: Dictionary = GridManager.get_approach_cost_field(goal.current_tile, unit)
		for stand: Tile in stands:
			var walk: float
			if costs.has(stand):
				walk = float(costs[stand]) / (move_tiles * GridManager.MOVEMENT_SCALE)
			else:
				var straight: int = absi(stand.grid_x - goal.current_tile.grid_x) + absi(stand.grid_y - goal.current_tile.grid_y)
				walk = UNROUTED_TURNS + float(straight) / move_tiles
			turns[stand] = minf(turns[stand], walk)
	return turns


# =============================================================================
# CANDIDATES
# =============================================================================

## The moves it may use: Capricious swings only what it rolled.
static func _moves_for(unit: Unit) -> Array[Move]:
	for handler: CombatEffect in PassiveRegistry.get_handlers_for(unit.character_data, unit):
		if handler.randomizes_move():
			var rolled: Array[Move] = []
			if unit.assigned_move != null and unit.assigned_move.has_uses_remaining():
				rolled.append(unit.assigned_move)
			return rolled
	return unit.get_usable_moves()


static func _candidates(unit: Unit, move: Move, foes: Array[Unit], allies: Array[Unit]) -> Array[Unit]:
	if move.target_type == Enums.TargetType.SELF:
		return [unit] as Array[Unit]
	return allies if move.targets_allies() else foes


## The live units on the board on `unit`'s side (`same_side`, itself included)
## or the other.
static func live_side(unit: Unit, same_side: bool) -> Array[Unit]:
	var everyone: Array[Unit] = []
	everyone.append_array(TurnManager.get_player_units())
	everyone.append_array(TurnManager.get_enemy_units())
	var side: Array[Unit] = []
	for other: Unit in everyone:
		if is_instance_valid(other) and not other.is_defeated() and other.current_tile != null \
				and (other.faction == unit.faction) == same_side:
			side.append(other)
	return side
