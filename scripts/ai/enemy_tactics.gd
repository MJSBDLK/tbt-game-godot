## The enemy AI's brain: every option a unit has this turn (where to stand,
## which move, at whom), each scored in HP and weighted by its personality,
## then one picked. EnemyAI acts the pick out. EnemyPlan, when there is one, is
## the side's plan for the phase: it lends the assist, the crowd and the goal.
##
##   score = aggression × (damage + approach) + finisher × (kill + assist)
##           + support × support − caution × risk
##
## damage, kill, support: ActionValue, from the tile the option stands on.
## assist:   its share of the kill when it swings at the plan's mark.
## risk:     the counter it draws, plus the danger of where it ends up: what
##           each foe that reaches the tile is expected to deal it there next
##           turn, on that tile's terrain. A foe swings once, so its hit is
##           split with every other unit it could pick instead (the crowd),
##           and a foe the action drops threatens nothing. Dying costs
##           FATAL_RISK_SHARE more, by the odds that enough of them pick it.
## approach: turns of walking it saves toward its goal: the nearest foe, the
##           challenger when challenged, the mark in a strike.
##
## Two steps, so a plan can read every unit once and weigh the reads again
## after it decides: read lists the options and what each is worth, score
## weighs them. No lookahead and no peeking at rolls: expected values only.
class_name EnemyTactics
extends RefCounted


## The HP-worth of closing one turn of walking toward a foe.
const APPROACH_PER_TURN: float = 3.0
## Ending a turn where enough foes can reach to drop it costs this share of
## its max HP on top, by the odds they all pick it.
const FATAL_RISK_SHARE: float = 1.0
## The odds of dying count the hardest hitters only, this many at most.
const FATAL_HITS_COUNTED: int = 6
## pick's margin on normal: any option within 15% of the best.
const NORMAL_MARGIN: float = 0.15
## A goal with no terrain route counts this many turns away, plus the straight line.
const UNROUTED_TURNS: float = 50.0


## One way to spend the turn. `move` null: walk to `stand` (or stay) and wait.
class Option:
	var stand: Tile
	var move: Move
	var target: Unit
	## Where the turn ends: the stand, or the ally's tile after a swap (Retreat).
	var landing: Tile
	## ActionValue's pieces; empty for a wait.
	var worth: Dictionary = {}
	## The foes that reach the landing, [{foe, damage}]: each one's best hit.
	var threats: Array = []
	var score: float = 0.0
	var parts: Dictionary = {}

	func describe() -> String:
		var action := "wait" if move == null else "%s → %s" % [move.move_name, target.unit_name]
		return "%s at [%d,%d] = %.1f %s" % [action, stand.grid_x, stand.grid_y, score, parts]


## One unit's options before any weighing, and what the weighing needs again.
class Read:
	var unit: Unit
	var options: Array[Option] = []
	var foes: Array[Unit] = []
	var allies: Array[Unit] = []
	## {foe: {Vector2i: true}}: the cells each foe could strike next turn.
	var zones: Dictionary = {}


## Every option `unit` has from where it stands now, weighed.
static func options_for(unit: Unit, personality: EnemyPersonality, plan: EnemyPlan = null) -> Array[Option]:
	return score(read(unit, {}), personality, plan)


## Every option `unit` has, unweighed. The unit is staged on each tile in turn
## (logic only, the sprite never moves) and put back. `shared_zones` holds the
## foes' reach between reads of one board ({foe: cells}, filled as needed);
## pass a fresh one once anybody has moved.
static func read(unit: Unit, shared_zones: Dictionary) -> Read:
	var origin: Tile = unit.current_tile
	assert(origin != null, "EnemyTactics: %s isn't on the board" % unit.unit_name)
	var result := Read.new()
	result.unit = unit
	result.foes = live_side(unit, false)
	result.allies = live_side(unit, true)
	for foe: Unit in result.foes:
		if not shared_zones.has(foe):
			shared_zones[foe] = ThreatCalculator.threatened_cells(foe)
		result.zones[foe] = shared_zones[foe]
	var stands: Array[Tile] = [origin]
	for tile: Tile in GridManager.get_movement_range(unit):
		if tile.current_unit == null:
			stands.append(tile)
	var moves := _moves_for(unit)
	var reaches: Array[int] = []
	var candidates: Array = []
	for move: Move in moves:
		reaches.append(MoveTargeting.effective_attack_range(unit, move))
		candidates.append(_candidates(unit, move, result.foes, result.allies))
	var known_hits: Dictionary = {}
	for stand: Tile in stands:
		stage(unit, stand, result.allies)
		var threats := _threats_at(stand, stand, result, known_hits)
		result.options.append(_listed(stand, null, null, stand, {}, threats))
		for index: int in range(moves.size()):
			var move: Move = moves[index]
			for target: Unit in candidates[index]:
				# The cheap test first: most targets are out of reach from most stands.
				if absi(stand.grid_x - target.current_tile.grid_x) + absi(stand.grid_y - target.current_tile.grid_y) > reaches[index] \
						or not MoveTargeting.can_target(unit, target, move):
					continue
				var worth := ActionValue.of(unit, move, target)
				# A cast that's worth nothing is a wasted use, never a choice. A
				# swap's worth is where it lands, which the risk and approach score.
				if worth.damage + worth.kill + worth.support <= 0.0 and not move.swaps_places:
					continue
				var landing: Tile = target.current_tile if move.swaps_places else stand
				result.options.append(_listed(stand, move, target, landing, worth,
						threats if landing == stand else _threats_at(landing, stand, result, known_hits)))
	stage(unit, origin, result.allies)
	return result


## Stand `unit` on `tile` for the rules only: the bonuses it gives and gets by
## who stands nearby follow, the sprite never moves. `side`: its live_side.
static func stage(unit: Unit, tile: Tile, side: Array[Unit]) -> void:
	unit._claim_tile_keep_position(tile)
	PassiveEffectsSystem.recompute_faction(side)


## Weigh a read's options by `personality` and the side's `plan` (null: on
## its own). Fills each option's parts and score, and returns them.
static func score(result: Read, personality: EnemyPersonality, plan: EnemyPlan = null) -> Array[Option]:
	var unit := result.unit
	var origin: Tile = unit.current_tile
	var landings: Array[Tile] = [origin]
	for option: Option in result.options:
		if not landings.has(option.landing):
			landings.append(option.landing)
	var turns := walk_turns(unit, _goals(result, plan), landings, plan)
	var crowds := _crowds(result, plan)
	for option: Option in result.options:
		option.parts = {
			"damage": float(option.worth.get("damage", 0.0)),
			"kill": float(option.worth.get("kill", 0.0)),
			"assist": plan.assist(option) if plan != null else 0.0,
			"support": float(option.worth.get("support", 0.0)),
			"risk": _risk(unit, option, crowds),
			"approach": (float(turns[origin]) - float(turns[option.landing])) * APPROACH_PER_TURN,
		}
		option.score = personality.aggression * (option.parts.damage + option.parts.approach) \
				+ personality.finisher * (option.parts.kill + option.parts.assist) \
				+ personality.support * option.parts.support \
				- personality.caution * option.parts.risk
	return result.options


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


## Turns of walking from each of `stands` to the nearest of `goals`, by the
## terrain route (GridManager.get_approach_cost_field_to_nearest), so it walks
## around a wall rather than into the dead end nearest the goal. A stand with
## no route to any of them (an island) counts by the straight line, far behind
## any routed stand, so the unit still closes the gap. {Tile: float}, every
## stand present. A `plan` keeps the route fields for the phase.
static func walk_turns(unit: Unit, goals: Array, stands: Array[Tile], plan: EnemyPlan = null) -> Dictionary:
	var move_tiles: int = maxi(1, unit.character_data.get_effective_move_distance())
	var goal_tiles: Array[Tile] = []
	for goal: Unit in goals:
		if goal != null and goal.current_tile != null:
			goal_tiles.append(goal.current_tile)
	var costs: Dictionary = plan.route_costs(goal_tiles, unit) if plan != null \
			else GridManager.get_approach_cost_field_to_nearest(goal_tiles, unit)
	var turns: Dictionary = {}
	for stand: Tile in stands:
		if costs.has(stand):
			turns[stand] = float(costs[stand]) / (move_tiles * GridManager.MOVEMENT_SCALE)
			continue
		turns[stand] = UNROUTED_TURNS * 2.0
		for goal_tile: Tile in goal_tiles:
			var straight: int = absi(stand.grid_x - goal_tile.grid_x) + absi(stand.grid_y - goal_tile.grid_y)
			turns[stand] = minf(turns[stand], UNROUTED_TURNS + float(straight) / move_tiles)
	return turns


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


static func cell_of(tile: Tile) -> Vector2i:
	return Vector2i(tile.grid_x, tile.grid_y)


# =============================================================================
# RISK
# =============================================================================

## What ending the turn on the option's landing is expected to cost: the
## counter, each threat's hit by the odds it's alive and picks this unit, and
## the death surcharge by the odds enough of them do.
static func _risk(unit: Unit, option: Option, crowds: Dictionary) -> float:
	var kills: Dictionary = option.worth.get("kills", {})
	var counter: float = float(option.worth.get("counter", 0.0))
	var expected := counter
	var hits: Array = []
	for threat: Dictionary in option.threats:
		var odds: float = (1.0 - float(kills.get(threat.foe, 0.0))) / (1.0 + int(crowds.get(threat.foe, 0)))
		if odds <= 0.0:
			continue
		expected += odds * float(threat.damage)
		hits.append([odds, float(threat.damage)])
	return minf(expected, unit.current_hp) \
			+ FATAL_RISK_SHARE * unit.character_data.max_hp * _fatal_odds(hits, counter, unit.current_hp)


## The odds that `sure` damage plus whichever of `hits` ([odds, damage] each,
## landing independently) come in reaches `hp`.
static func _fatal_odds(hits: Array, sure: float, hp: int) -> float:
	var everything := sure
	for hit: Array in hits:
		everything += float(hit[1])
	if everything < hp:
		return 0.0
	if sure >= hp:
		return 1.0
	hits.sort_custom(func(a: Array, b: Array) -> bool: return a[1] > b[1])
	var counted: int = mini(hits.size(), FATAL_HITS_COUNTED)
	var fatal := 0.0
	for landed: int in range(1 << counted):
		var odds := 1.0
		var damage := sure
		for index: int in range(counted):
			if landed & (1 << index):
				odds *= float(hits[index][0])
				damage += float(hits[index][1])
			else:
				odds *= 1.0 - float(hits[index][0])
		if damage >= hp:
			fatal += odds
	return fatal


## How many others each foe could swing at instead of this unit: its allies
## standing in the foe's reach, and in a strike the pack members still to
## step into it. {foe: int}.
static func _crowds(result: Read, plan: EnemyPlan) -> Dictionary:
	var crowds: Dictionary = {}
	for foe: Unit in result.foes:
		var zone: Dictionary = result.zones[foe]
		var crowd := 0
		for ally: Unit in result.allies:
			if ally != result.unit and (zone.has(cell_of(ally.current_tile))
					or (plan != null and plan.will_enter(ally, foe))):
				crowd += 1
		crowds[foe] = crowd
	return crowds


## The foes that reach `landing`, each with the expected damage of its best
## hit on the unit: [{foe, damage}]. The hit is worked out where the unit is
## staged (`staged_on`; a swap's landing borrows its stand's), and kept in
## `known_hits` for the tiles that would come out the same.
static func _threats_at(landing: Tile, staged_on: Tile, result: Read, known_hits: Dictionary) -> Array:
	var cell := cell_of(landing)
	var data := result.unit.character_data
	var threats: Array = []
	for foe: Unit in result.foes:
		if not result.zones[foe].has(cell):
			continue
		# The terrain, and what allies nearby can change about being hit.
		var key: Array = [foe, staged_on.terrain_type_name, data.defense, data.resistance,
				data.agility, data.passive_bonus_avoid]
		if not known_hits.has(key):
			known_hits[key] = _threat_of(foe, result.unit)
		if known_hits[key] > 0.0:
			threats.append({"foe": foe, "damage": known_hits[key]})
	return threats


## The expected damage of `foe`'s best damaging hit on `unit` as both stand now.
static func _threat_of(foe: Unit, unit: Unit) -> float:
	var best := 0.0
	for move: Move in foe.get_usable_moves():
		if move.base_power <= 0 or move.heals or move.damage_type == Enums.DamageType.SUPPORT:
			continue
		var per_hit: int = DamageCalculator.forecast_damage(foe, unit, move)
		var chance: float = clampf(DamageCalculator.hit_chance_pct(foe, unit, move) / 100.0, 0.0, 1.0)
		var outcome := ActionValue.expected_outcome(per_hit, DamageCalculator.volley_hits(foe, move),
				chance, unit.current_hp)
		best = maxf(best, outcome.damage)
	return best


# =============================================================================
# CANDIDATES
# =============================================================================

static func _listed(stand: Tile, move: Move, target: Unit, landing: Tile, worth: Dictionary, threats: Array) -> Option:
	var option := Option.new()
	option.stand = stand
	option.move = move
	option.target = target
	option.landing = landing
	option.worth = worth
	option.threats = threats
	return option


## Whom the unit closes on: its challenger, the plan's goal for it, or any foe.
static func _goals(result: Read, plan: EnemyPlan) -> Array:
	var challenger := MoveTargeting.active_challenger(result.unit)
	if challenger != null:
		return [challenger]
	var goal: Unit = plan.goal_for(result.unit) if plan != null else null
	return [goal] if goal != null else result.foes


## The moves it may use: Capricious swings only what it rolled.
static func _moves_for(unit: Unit) -> Array[Move]:
	for handler: CombatEffect in PassiveRegistry.get_handlers_for(unit.character_data, unit):
		if handler.randomizes_move():
			var rolled: Array[Move] = []
			if unit.assigned_move != null and unit.why_move_blocked(unit.assigned_move).is_empty():
				rolled.append(unit.assigned_move)
			return rolled
	return unit.get_usable_moves()


static func _candidates(unit: Unit, move: Move, foes: Array[Unit], allies: Array[Unit]) -> Array[Unit]:
	if move.target_type == Enums.TargetType.SELF:
		return [unit] as Array[Unit]
	return allies if move.targets_allies() else foes
