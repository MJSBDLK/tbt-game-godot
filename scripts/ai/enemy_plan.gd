## The enemy side's plan for one phase, made from the board as the phase
## opens: whether it strikes or forms up, whom it collapses on, and who acts
## when. EnemyTactics reads it while it scores a unit; TurnManager walks its
## order. Every unit still chooses for itself on the real board when its turn
## comes: the plan weighs and narrows, it never scripts a move.
##
##   pack   — the units that go in together: those free to fight (chargers,
##            roused holders, guards with nobody left to guard) that wait for
##            one another, within PACK_HORIZON_TURNS of walking of the one
##            nearest a foe. Nearest first.
##   stance — STRIKE once every pack member has reached the line: it stands in
##            a foe's reach or can step into it. FORM_UP until then, which
##            changes nothing: on its own sums a unit already stops short of
##            the foes' reach, so the pack masses there.
##   commit — in a STRIKE every free unit is committed: no backing off; a walk
##            closes as far as it can, give or take a step, and ends inside
##            the foes' reach when it can (narrow). The danger is shared with
##            the committed still to come (will_enter).
##   mark   — the foe the side is going for: the one its units would hurt
##            most left to themselves (the lean), plus the kill by how near
##            all of them together come to dropping it (the tally). A swing at
##            it earns a share of that kill (assist), and the committed close
##            on it (goal_for). Last phase's mark is favoured.
##   order  — sure kills first, then casts and softeners, then the other
##            swings, then the walkers.
##
## Personality bends it: a unit that doesn't wait for the pack (reckless) is
## never part of one and is committed from the start; one that trails the
## charge (cautious) commits a phase after the strike began.
class_name EnemyPlan
extends RefCounted


enum Stance { FORM_UP, STRIKE }

## A pack waits for members up to this many turns of walking behind its front.
const PACK_HORIZON_TURNS: float = 2.0
## Last phase's mark is worth this much more, so the hunt doesn't flit.
const MARK_KEEP: float = 1.5
## A kill at least this likely goes first in the order.
const SURE_KILL: float = 0.5

var stance: Stance = Stance.FORM_UP
var pack: Array[Unit] = []
var mark: Unit = null
var order: Array[Unit] = []
## {foe: expected damage}: what the side could deal each foe this turn, every
## unit's best swing at it from a stand of its own.
var tally: Dictionary = {}
## {foe: expected damage}: what it would deal each foe before a new mark is
## called, every unit taking the option it likes best.
var lean: Dictionary = {}

## The units committed this phase (see the header).
var _committed: Dictionary = {}
## {foe: {unit: true}}: the committed that stand in its reach or can step in.
var _can_enter: Dictionary = {}
## A pack member is at the line while the rest are still coming.
var _massing: bool = false
## {[goal tiles, unit type, cost relief]: route cost field}, kept for the phase.
var _routes: Dictionary = {}
## What observe gathered, for decide: each unit's read, the foes' reach they
## share, and each one's turns of walking to the nearest foe.
var _reads: Array[EnemyTactics.Read] = []
var _zones: Dictionary = {}
var _turns_out: Dictionary = {}


## The plan for `units` (one side) on the board as it stands. `previous` is
## last phase's plan; `margin` is EnemyTactics.pick's, for the choice of mark.
static func make(units: Array[Unit], previous: EnemyPlan = null, margin: float = 0.0) -> EnemyPlan:
	var plan := EnemyPlan.new()
	for unit: Unit in units:
		plan.observe(unit)
	plan.decide(previous, margin)
	return plan


## Read one unit into the plan: the costly half of making it. make does every
## unit at once; TurnManager spreads them a frame apart, so a big side's
## thinking never lands as one hitch. Nothing on the board may move between
## the first observe and decide.
func observe(unit: Unit) -> void:
	if not _stands(unit) or not unit.can_act:
		return
	var read := EnemyTactics.read(unit, _zones)
	var orders := _orders_of(unit)
	if orders != null:
		read.options = orders.within_orders(read.options)
	_reads.append(read)
	var here: Tile = unit.current_tile
	_turns_out[unit] = float(EnemyTactics.walk_turns(unit, read.foes, [here] as Array[Tile], self)[here])


## Settle the plan from what was observed.
func decide(previous: EnemyPlan = null, margin: float = 0.0) -> void:
	assert(order.is_empty(), "EnemyPlan.decide: a plan is decided once")
	if _reads.is_empty() or _reads[0].foes.is_empty():
		for read: EnemyTactics.Read in _reads:
			order.append(read.unit)
	else:
		_gather_pack(previous != null and previous.stance == Stance.STRIKE)
		_count_tally()
		# Last phase's mark still pulls while the side takes stock.
		var kept: Unit = previous.mark if previous != null and _stands(previous.mark) else null
		mark = kept
		_count_lean()
		_choose_mark(_reads[0].foes, kept, margin)
		_set_order()
	_reads.clear()
	_zones.clear()


# =============================================================================
# WHAT ENEMY TACTICS ASKS
# =============================================================================

## A swing's share of the kill on the mark: the kill bonus, by how near the
## side's tally comes to dropping it, split by the damage dealt. A swing that
## may drop it by itself already has that much as its own kill.
func assist(option: EnemyTactics.Option) -> float:
	if not _stands(mark):
		return 0.0
	var dealt: float = float(option.worth.get("dealt", {}).get(mark, 0.0))
	var side: float = float(tally.get(mark, 0.0))
	if dealt <= 0.0 or side <= 0.0:
		return 0.0
	var own_kill: float = float(option.worth.get("kills", {}).get(mark, 0.0))
	var in_reach: float = minf(1.0, side / mark.current_hp)
	return (1.0 - own_kill) * in_reach * ActionValue.KILL_BONUS_SHARE * mark.character_data.max_hp \
			* dealt / maxf(side, mark.current_hp)


## Whom `unit` closes on: the mark, once it's committed. Null: any foe.
func goal_for(unit: Unit) -> Unit:
	return mark if _committed.has(unit) and _stands(mark) else null


## A committed unit that hasn't moved yet and can step into `foe`'s reach is
## counted as already there: the foe will have it to swing at too.
func will_enter(ally: Unit, foe: Unit) -> bool:
	return ally.can_act and _can_enter.has(foe) and _can_enter[foe].has(ally)


## Is the pack waiting at the line for the rest of it?
func is_massing() -> bool:
	return _massing


## Is `unit` committed this phase: no backing off, no dawdling?
func commits(unit: Unit) -> bool:
	return _committed.has(unit)


## The options a committed unit may take: any move, or a walk that closes as
## far as it can, give or take a step (with no ground to gain, one that loses
## none). When such a walk can end inside a foe's reach it must: the ones that
## stop short of the line are gone, so the pack crosses it together. Everyone
## else keeps every option.
func narrow(unit: Unit, options: Array[EnemyTactics.Option]) -> Array[EnemyTactics.Option]:
	if not commits(unit):
		return options
	var best_walk := 0.0
	for option: EnemyTactics.Option in options:
		if option.move == null:
			best_walk = maxf(best_walk, float(option.parts.approach))
	var one_step: float = EnemyTactics.APPROACH_PER_TURN / maxi(1, unit.character_data.get_effective_move_distance())
	var least: float = maxf(0.0, best_walk - one_step - 0.001)
	var crosses := false
	for option: EnemyTactics.Option in options:
		if option.move == null and float(option.parts.approach) >= least and not option.threats.is_empty():
			crosses = true
			break
	var kept: Array[EnemyTactics.Option] = []
	for option: EnemyTactics.Option in options:
		if option.move != null or (float(option.parts.approach) >= least
				and (not crosses or not option.threats.is_empty())):
			kept.append(option)
	assert(not kept.is_empty(), "EnemyPlan.narrow: staying put loses no ground, so one option always stays")
	return kept


## The terrain route field to the nearest of `goal_tiles` for `unit`, worked
## out once a phase for everyone who walks the way it does.
func route_costs(goal_tiles: Array[Tile], unit: Unit) -> Dictionary:
	var key: Array = [goal_tiles, GridManager.get_unit_type(unit), GridManager.terrain_cost_relief(unit)]
	if not _routes.has(key):
		_routes[key] = GridManager.get_approach_cost_field_to_nearest(goal_tiles, unit)
	return _routes[key]


func describe() -> String:
	var names := func(units: Array[Unit]) -> String:
		var listed: Array[String] = []
		for unit: Unit in units:
			listed.append(unit.unit_name)
		return ", ".join(listed)
	return "%s; pack [%s]; mark %s (lean %.1f, tally %.1f); order [%s]" % [Stance.keys()[stance], names.call(pack),
			mark.unit_name if mark != null else "none", float(lean.get(mark, 0.0)), float(tally.get(mark, 0.0)),
			names.call(order)]


# =============================================================================
# MAKING IT
# =============================================================================

## The pack and its stance, then who is committed. `strike_under_way`: the
## side was already striking last phase, so those that trail the charge join.
func _gather_pack(strike_under_way: bool) -> void:
	var free: Array[EnemyTactics.Read] = []
	var waiters: Dictionary = {}
	var front: float = INF
	for read: EnemyTactics.Read in _reads:
		var orders := _orders_of(read.unit)
		if orders != null and not orders.fights_freely():
			continue
		free.append(read)
		if _personality_of(read.unit).waits_for_pack:
			waiters[read.unit] = true
			front = minf(front, _turns_out[read.unit])
	var formed := true
	for read: EnemyTactics.Read in free:
		if not waiters.has(read.unit) or _turns_out[read.unit] > front + PACK_HORIZON_TURNS:
			continue
		pack.append(read.unit)
		if _zones_reached(read).is_empty():
			formed = false
		else:
			_massing = true
	# Nearest the foes first: the plan's cues are called over pack[0].
	var came_in: Array[Unit] = pack.duplicate()
	pack.sort_custom(func(a: Unit, b: Unit) -> bool:
		if _turns_out[a] != _turns_out[b]:
			return _turns_out[a] < _turns_out[b]
		return came_in.find(a) < came_in.find(b))
	stance = Stance.STRIKE if formed and not pack.is_empty() else Stance.FORM_UP
	_massing = _massing and stance == Stance.FORM_UP
	for read: EnemyTactics.Read in free:
		var personality := _personality_of(read.unit)
		if not personality.waits_for_pack or (stance == Stance.STRIKE
				and (strike_under_way or not personality.trails_charge)):
			_committed[read.unit] = true
			for foe: Unit in _zones_reached(read):
				if not _can_enter.has(foe):
					_can_enter[foe] = {}
				_can_enter[foe][read.unit] = true


## The foes whose reach the read's unit stands in or can step into. (Every
## stand has a wait.)
static func _zones_reached(read: EnemyTactics.Read) -> Array[Unit]:
	var reached: Array[Unit] = []
	for foe: Unit in read.foes:
		var zone: Dictionary = read.zones[foe]
		for option: EnemyTactics.Option in read.options:
			if option.move == null and zone.has(EnemyTactics.cell_of(option.stand)):
				reached.append(foe)
				break
	return reached


## What the side can deal each foe this turn: the hardest swings first, one
## per unit and one unit per stand.
func _count_tally() -> void:
	for foe: Unit in _reads[0].foes:
		var swings: Array = []
		for read: EnemyTactics.Read in _reads:
			for option: EnemyTactics.Option in read.options:
				var dealt: float = float(option.worth.get("dealt", {}).get(foe, 0.0))
				if dealt > 0.0:
					swings.append([dealt, read.unit, option.stand])
		swings.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
		var swung: Dictionary = {}
		var taken: Dictionary = {}
		var total := 0.0
		for swing: Array in swings:
			if swung.has(swing[1]) or taken.has(swing[2]):
				continue
			swung[swing[1]] = true
			taken[swing[2]] = true
			total += float(swing[0])
		if total > 0.0:
			tally[foe] = total


## Where the side's damage goes before a new mark is called: each unit's best
## option as the plan stands, summed per foe.
func _count_lean() -> void:
	for read: EnemyTactics.Read in _reads:
		var dealt: Dictionary = _best_of(read).worth.get("dealt", {})
		for foe: Unit in dealt:
			lean[foe] = float(lean.get(foe, 0.0)) + float(dealt[foe])


## The mark: of the foes somebody means to swing at, the one with the most
## lean plus the kill bonus by how much of its HP the tally covers. With
## nobody swinging, a striking side takes the foe nearest all its pack in a
## straight line; a side that isn't striking has no mark. `kept` is last
## phase's mark, if it still stands.
func _choose_mark(foes: Array[Unit], kept: Unit, margin: float) -> void:
	mark = null
	var candidates: Array[EnemyTactics.Option] = []
	for foe: Unit in foes:
		var candidate := EnemyTactics.Option.new()
		candidate.target = foe
		if lean.has(foe):
			candidate.score = minf(lean[foe], foe.current_hp) + ActionValue.KILL_BONUS_SHARE \
					* foe.character_data.max_hp * minf(1.0, float(tally.get(foe, lean[foe])) / foe.current_hp)
		elif lean.is_empty() and stance == Stance.STRIKE:
			var tiles_away := 0
			for unit: Unit in pack:
				tiles_away += absi(unit.current_tile.grid_x - foe.current_tile.grid_x) \
						+ absi(unit.current_tile.grid_y - foe.current_tile.grid_y)
			candidate.score = 1.0 / (1.0 + tiles_away)
		else:
			continue
		if foe == kept:
			candidate.score *= MARK_KEEP
		candidates.append(candidate)
	if not candidates.is_empty():
		mark = EnemyTactics.pick(candidates, margin).target


## Who acts when. Each unit's best option under the plan sorts it: a sure kill
## (0), a cast or a swing that leaves a status (1), any other swing (2), a
## walk (3). Within a group the higher score goes first; walkers keep the
## order they came in.
func _set_order() -> void:
	var entries: Array = []
	for read: EnemyTactics.Read in _reads:
		var best := _best_of(read)
		var group := 3
		if best.move == null:
			pass
		elif _surest_kill(best) >= SURE_KILL:
			group = 0
		elif best.move.damage_type == Enums.DamageType.SUPPORT or float(best.parts.support) > 0.0:
			group = 1
		else:
			group = 2
		entries.append([group, 0.0 if best.move == null else -best.score, entries.size(), read.unit])
	entries.sort_custom(func(a: Array, b: Array) -> bool:
		if a[0] != b[0]:
			return a[0] < b[0]
		if a[1] != b[1]:
			return a[1] < b[1]
		return a[2] < b[2])
	for entry: Array in entries:
		order.append(entry[3])


## The option a read's unit likes best as the plan stands now.
func _best_of(read: EnemyTactics.Read) -> EnemyTactics.Option:
	return EnemyTactics.pick(narrow(read.unit, EnemyTactics.score(read, _personality_of(read.unit), self)), 0.0)


static func _surest_kill(option: EnemyTactics.Option) -> float:
	var surest := 0.0
	for chance: float in (option.worth.get("kills", {}) as Dictionary).values():
		surest = maxf(surest, chance)
	return surest


static func _orders_of(unit: Unit) -> EnemyAI:
	return unit.get_node_or_null("EnemyAI") as EnemyAI


## Its rolled personality; the default for a unit with no EnemyAI (tests).
static func _personality_of(unit: Unit) -> EnemyPersonality:
	var orders := _orders_of(unit)
	return orders.personality if orders != null and orders.personality != null else EnemyPersonality.named("")


static func _stands(unit: Unit) -> bool:
	return unit != null and is_instance_valid(unit) and not unit.is_defeated() and unit.current_tile != null
