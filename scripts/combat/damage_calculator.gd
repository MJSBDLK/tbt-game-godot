## Pure calculation helpers for combat damage, multi-hit, and counter-attack checks.
## All static methods — no state, no side effects.
##
## Damage formula (Radiant Dawn style, additive — see damage-audit-2026-06-02.md
## for the rationale that landed us here):
##   attack_stat  = strength (physical) or special (special move)
##   defense_stat = defense (physical) or resistance (special)
##   base_damage  = (attack_stat + move.base_power) - defense_stat
##   final_damage = max(1, round(base_damage * type_multiplier * other_multipliers / move.hits))
##   (a multi-hit move's hits share one hit's damage; Bugle adds after, per hit)
##
## Additive on purpose: a multiplicative formula compounds with stat growth, and
## high-stat units turn untouchable.
class_name DamageCalculator
extends RefCounted


## Crit damage multiplier. A crit (from a banked pending_crit or a move's secondary
## crit roll) multiplies the hit by this. Started at 1.5 in playtest, bumped to 2.0
## (1.5 felt weak). Applied in CritEffect.modify_damage — single source of truth.
const CRIT_MULTIPLIER: float = 2.0
## BROKE (left by Splurge): the holder's hits deal this share.
const BROKE_DAMAGE_SCALE: float = 0.5

## The Slippery boost: what every swing at its holder loses to hit.
const SLIPPERY_ACCURACY: int = -25

## Same-type attack bonus: a move whose element matches the attacker's own typing
## hits harder (Pokemon-style STAB). Lives in the calculator, not a pipeline
## handler, for the same reason as terrain/Bellows: the combat preview calls
## calculate_damage directly and must always match the real hit.
const STAB_MULTIPLIER: float = 1.2
# Bellows: each stack on the ATTACKER adds this to fire damage (4 stacks = x2).
const BELLOWS_BONUS_PER_STACK: float = 0.25
# Bugle: a DEFENDER carrying it takes this much more from each Heraldic hit.
# In the calculator, like Bellows, so the preview and the AI see it too.
const BUGLE_BONUS_DAMAGE: int = 1


# =============================================================================
# TERRAIN COMBAT MULTIPLIERS
# =============================================================================
# Terrain attack/defense/avoid multipliers are applied HERE, in the pure
# calculator, not in a CombatEffect handler: it bends terms inside the formula.
#
# Each multiplier is tied to ONE combatant's current tile and honors that unit's
# typing (semantics defined in data/terrain_data.json):
#   attackMultiplier  — attacker's tile → scales outgoing damage   (1.4 = +40%)
#   defenseMultiplier — defender's tile → scales the defense stat   (1.3 = +30% def)
#   avoidMultiplier   — defender's tile → lowers attacker's hit %   (1.2 = +20% dodge)
#   defenseMultiplierVsMelee / VsRanged — defender's tile, layered onto
#     defenseMultiplier depending on the incoming move's style
#     (Move.is_ranged_style). Crater: dug-in vs melee, exposed to ranged.
#
# Reckless ("Increased terrain bonuses and penalties") doubles the DEVIATION from
# neutral (1.0) of the multipliers tied to the Reckless unit's OWN tile: good
# terrain helps it twice as much, bad terrain hurts it twice as much. Fieldcraft
# is the bonus half only, at half again.

## How hard Reckless leans on terrain. 2.0 = "double the bonus AND the penalty".
const RECKLESS_TERRAIN_FACTOR: float = 2.0
## How hard Fieldcraft leans on a terrain BONUS. 1.5 = "half again"; penalties stay.
const FIELDCRAFT_BONUS_FACTOR: float = 1.5


## A terrain multiplier as its own unit feels it. Reckless pushes its distance
## from neutral out both ways (1.3 → 1.6, 0.9 → 0.8); Fieldcraft pushes a bonus
## out (1.3 → 1.45) and leaves a penalty alone. They stack. Identity with neither.
static func terrain_adjust(multiplier: float, is_reckless: bool, has_fieldcraft: bool = false) -> float:
	var factor: float = RECKLESS_TERRAIN_FACTOR if is_reckless else 1.0
	if has_fieldcraft and multiplier > 1.0:
		factor *= FIELDCRAFT_BONUS_FACTOR
	return 1.0 + (multiplier - 1.0) * factor


## The terrain multiplier a unit gets from its current tile for one property,
## honoring dual typing: whichever of the unit's two effective types interacts
## most strongly with the terrain (furthest from neutral) wins, so a
## Chivalric/Fire knight still claims the Chivalric castle bonus. Returns 1.0
## when the unit has no tile (e.g. unit-test fixtures or off-grid units), so
## combat math is unchanged off the grid. `getter` is one of Tile's
## get_*_multiplier_for_unit method names.
static func terrain_multiplier_for(unit: Node2D, getter: StringName) -> float:
	if unit == null:
		return 1.0
	var tile: Variant = unit.get("current_tile")
	if tile == null:
		return 1.0
	# A tile not in the scene tree can't reach TerrainDataManager (its getters do
	# an absolute get_node), so terrain is unknowable — treat it as neutral. Real
	# game tiles are always parented under the grid builder; this only spares
	# off-grid fixtures the lookup (and the detached-node error it would raise).
	if not tile.is_inside_tree():
		return 1.0
	var primary_type := ""
	var secondary_type := ""
	var data: CharacterData = unit.get("character_data")
	if data != null:
		primary_type = Enums.elemental_type_to_string(data.effective_primary_type())
		secondary_type = Enums.elemental_type_to_string(data.effective_secondary_type())
	var primary_value: float = tile.call(getter, primary_type)
	# A mono-typed unit interacts through its primary type ONLY. Querying the
	# NONE secondary returns the terrain's default value, and "furthest from
	# neutral wins" would let that default out-deviate an explicit per-type
	# neutral override — e.g. Air's 1.0 exemption from Crater's melee cover
	# losing to the grounded 1.2 default.
	if data == null or data.effective_secondary_type() == Enums.ElementalType.NONE:
		return primary_value
	var secondary_value: float = tile.call(getter, secondary_type)
	if absf(secondary_value - 1.0) > absf(primary_value - 1.0):
		return secondary_value
	return primary_value


## Calculate damage for a single hit.
static func calculate_damage(attacker: Node2D, defender: Node2D, move: Move) -> int:
	if attacker == null or defender == null or move == null:
		return 1

	var attacker_data: CharacterData = attacker.get("character_data")
	var defender_data: CharacterData = defender.get("character_data")
	if attacker_data == null or defender_data == null:
		return 1

	# Pick attack/defense stats based on damage type
	var attack_stat: int
	var defense_stat: int
	if move.damage_type == Enums.DamageType.PHYSICAL:
		attack_stat = attacker_data.strength
		defense_stat = defender_data.defense
	else:
		attack_stat = attacker_data.special
		defense_stat = defender_data.resistance

	# Type effectiveness
	var type_multiplier := get_type_effectiveness(attacker, defender, move)

	# Same-type attack bonus
	var stab_multiplier := get_stab_multiplier(attacker, move)

	# Bellows: +25% fire damage per stack — one helper, shared with the hit
	# sequence's "BELLOWS xN" announcement so the two can't disagree.
	var bellows_scale := bellows_multiplier(attacker, move)

	# Terrain: the attacker's tile scales outgoing damage; the defender's tile
	# scales its defense stat. Reckless or Fieldcraft on either side leans on its
	# own terrain. See the TERRAIN COMBAT MULTIPLIERS block above.
	var attack_terrain := terrain_adjust(
			terrain_multiplier_for(attacker, &"get_attack_multiplier_for_unit"),
			attacker_data.has_equipped_passive("Reckless"),
			attacker_data.has_equipped_passive("Fieldcraft"))
	# Style split: some terrains defend differently against melee vs ranged
	# (Crater). The style multiplier layers onto the base one, and both share
	# the defender's Reckless/Fieldcraft lean since they're the same tile's gift.
	var style_defense_getter: StringName = &"get_defense_vs_ranged_multiplier_for_unit" \
			if move.is_ranged_style() else &"get_defense_vs_melee_multiplier_for_unit"
	var defense_terrain := terrain_adjust(
			terrain_multiplier_for(defender, &"get_defense_multiplier_for_unit")
					* terrain_multiplier_for(defender, style_defense_getter),
			defender_data.has_equipped_passive("Reckless"),
			defender_data.has_equipped_passive("Fieldcraft"))
	# Defense-pierce (Pick): the move ignores a share of the defending stat.
	var effective_defense := roundi(defense_stat * defense_terrain * (1.0 - move.defense_pierce_pct))

	# Additive RD-style formula: stat + might - def. Stat growth still matters
	# but doesn't compound with weapon power, so high-level units don't snowball.
	var base_damage: int = (attack_stat + move.base_power) - effective_defense
	# A multi-hit move splits one hit's damage between its hits: the formula
	# counts the attack stat once, so unsplit hits would multiply it. Bugle's
	# flat +1 lands after the split, on every hit.
	var broke_scale: float = BROKE_DAMAGE_SCALE if StatusEffectSystem.get_effect_stacks(attacker, "BROKE") > 0 else 1.0
	var runt_scale: float = RuntPassive.damage_scale(attacker, defender)
	var final_damage := maxi(1, roundi(base_damage * type_multiplier * stab_multiplier * bellows_scale * attack_terrain
			* broke_scale * runt_scale / float(move.hits)))
	var bugle := bugle_bonus(defender, move)
	final_damage += bugle

	DebugConfig.log_combat("DamageCalc: atk=%d + power=%d - def=%d(x%.2f) = %d * type=%.2f * stab=%.2f * bellows=%.2f * atkterrain=%.2f * broke=%.2f * runt=%.2f / hits=%d + bugle=%d -> %d" % [
		attack_stat, move.base_power, defense_stat, defense_terrain, base_damage, type_multiplier, stab_multiplier, bellows_scale, attack_terrain, broke_scale, runt_scale, move.hits, bugle, final_damage])

	return final_damage


## What one hit will deal if it lands, crits aside: calculate_damage, then both
## sides' passives as the swing itself asks them. The number to show a player,
## and the one the enemy AI weighs.
static func forecast_damage(attacker: Node2D, defender: Node2D, move: Move, counter := false) -> int:
	var damage := calculate_damage(attacker, defender, move)
	if attacker == null or defender == null or move == null:
		return damage
	var ctx := CombatHitContext.new()
	ctx.attacker = attacker
	ctx.defender = defender
	ctx.move = move
	ctx.is_counter = counter
	ctx.is_forecast = true
	ctx.base_damage = damage
	ctx.damage = damage
	for handler: CombatEffect in _passive_handlers(attacker, defender):
		handler.modify_damage(ctx)
	return ctx.damage


## Bugle: a marked unit takes BUGLE_BONUS_DAMAGE more from every Heraldic hit,
## flat, after the multipliers. Stacks are its duration, not its size.
static func bugle_bonus(defender: Node2D, move: Move) -> int:
	if move.element_type != Enums.ElementalType.HERALDIC:
		return 0
	var effects: Variant = defender.get("active_status_effects")
	if effects == null:
		return 0
	for effect: StatusEffect in effects:
		if effect.effect_type_name == "BUGLE" and effect.stacks > 0:
			return BUGLE_BONUS_DAMAGE
	return 0


## STAB for one attacker/move pairing: STAB_MULTIPLIER when the move's element
## matches either of the attacker's effective types, else 1.0. Reads the
## effective_* accessors so Crystallization stripping a type also strips its STAB.
## Bellows for one attacker/move pairing: 1 + BELLOWS_BONUS_PER_STACK per
## BELLOWS stack the ATTACKER carries, fire moves only; 1.0 otherwise. Exposed
## on its own (RQD 2026-08-21, todo #2A) so CombatExchange.execute_single_hit can
## announce a boosted swing with the exact number the calculator applies.
static func bellows_multiplier(attacker: Node2D, move: Move) -> float:
	if attacker == null or move == null or move.element_type != Enums.ElementalType.FIRE:
		return 1.0
	# Tree-residency guard: autoload lookup rides the attacker node, and an
	# off-tree unit (test harnesses) makes an absolute get_node push an
	# engine error before returning null. Same null, minus the noise.
	var status_system: Node = attacker.get_node_or_null("/root/StatusEffectSystem") \
			if attacker.is_inside_tree() else null
	if status_system == null:
		return 1.0
	var stacks: int = status_system.get_effect_stacks(attacker, "BELLOWS")
	if stacks <= 0:
		return 1.0
	return 1.0 + stacks * BELLOWS_BONUS_PER_STACK


static func get_stab_multiplier(attacker: Node2D, move: Move) -> float:
	if attacker == null or move == null:
		return 1.0
	if move.element_type == Enums.ElementalType.NONE:
		return 1.0
	var data: CharacterData = attacker.get("character_data")
	if data == null:
		return 1.0
	if move.element_type == data.effective_primary_type() \
			or move.element_type == data.effective_secondary_type():
		return STAB_MULTIPLIER
	return 1.0


## Final hit chance (0-100), RD-style. Both panels (combat preview, move detail)
## and the combat resolver call this so a displayed Hit% always matches reality.
##
## Formula: clamp(0, 100, move.accuracy + skill_agility_edge(attacker.skill, defender.agility)
##                          + attacker accuracy passives − defender avoid passives)
##
## Passive accuracy/avoid modifiers are CombatEffect handlers (Reliable,
## Low Profile, and follow-ups Impulsive/Flippant/Zone Control) dispatched via
## their modify_accuracy hook — see PassiveRegistry. Each handler checks the ctx
## for the relevant unit, so both combatants' passives can run in one pass.
const RELIABLE_ACCURACY_BONUS: int = 50
## "Can't miss" (Ruthless, Studied): far above the 100 clamp, so a later
## penalty (Slippery, dodge terrain) can't bring it back under.
const CERTAIN_HIT_ACCURACY: float = 1000.0
const LOW_PROFILE_AVOID_BONUS: int = 25
const SKILL_AGILITY_WEIGHT: float = 1.5
## Extra weight on a DEFENDER's edge (agility above the attacker's skill); 1.0 is
## symmetric. Weighted by direction, not across the board: a flat agility weight
## would drag every hit rate down as both stats grow with level, while this keeps
## an even matchup at the move's own accuracy. The lever if agility proves weak.
const AGILITY_EDGE_WEIGHT: float = 1.0


## Hit-chance points from the attacker's skill against the defender's agility:
## the gap × SKILL_AGILITY_WEIGHT, and × agility_edge_weight too when the defender
## has the edge. Linear per point on purpose — a StatUp in either stat keeps its
## value at every level.
static func skill_agility_edge(skill: int, agility: int,
		agility_edge_weight: float = AGILITY_EDGE_WEIGHT) -> float:
	# A negative weight would turn a dodge edge into a hit bonus.
	assert(agility_edge_weight >= 0.0, "agility_edge_weight must be >= 0, got %s" % agility_edge_weight)
	var edge: float = (skill - agility) * SKILL_AGILITY_WEIGHT
	if edge < 0.0:
		edge *= agility_edge_weight
	return edge


## `counter`: the defender answering the exchange's attacker (Underdog reads it).
static func hit_chance_pct(attacker: Node2D, defender: Node2D, move: Move, counter := false) -> int:
	if move == null:
		return 100
	if attacker == null or defender == null:
		return move.accuracy

	var attacker_data: CharacterData = attacker.get("character_data")
	var defender_data: CharacterData = defender.get("character_data")
	if attacker_data == null or defender_data == null:
		return move.accuracy

	var stat_contribution: float = skill_agility_edge(attacker_data.skill, defender_data.agility)

	var ctx := CombatHitContext.new()
	ctx.attacker = attacker
	ctx.defender = defender
	ctx.move = move
	ctx.is_counter = counter
	# Dedicated avoid channel (aura-written, e.g. Glib) — separate from agility so
	# it stays a flat dodge the stat term doesn't rescale. Conditional per-hit
	# avoid (Low Profile) still rides modify_accuracy below.
	ctx.accuracy = move.accuracy + stat_contribution - defender_data.passive_bonus_avoid
	if StatusEffectSystem.get_effect_stacks(defender, "SLIPPERY") > 0:
		ctx.accuracy += SLIPPERY_ACCURACY
	# Uncouth reaches whoever stands next to its owner, friend or foe, so it's a
	# rule here, not a handler: neither combatant need carry it.
	if UncouthPassive.drags_down(attacker):
		ctx.accuracy += UncouthPassive.ACCURACY

	# Run passive accuracy/avoid modifiers. Both combatants' handlers participate;
	# each gates on the relevant unit (attacker for accuracy, defender for avoid).
	for handler: CombatEffect in _passive_handlers(attacker, defender):
		handler.modify_accuracy(ctx)

	# Terrain avoid: the defender's tile makes it harder to hit. A 1.2 avoid
	# multiplier means ~20% fewer hits land; Reckless or Fieldcraft on the defender
	# amplifies it. Treated as a linear dodge and floored at 0, so a Reckless
	# dodge-terrain stack can drive hit chance to 0 but never invert into a bonus.
	var avoid_terrain := terrain_adjust(
			terrain_multiplier_for(defender, &"get_avoid_multiplier_for_unit"),
			defender_data.has_equipped_passive("Reckless"),
			defender_data.has_equipped_passive("Fieldcraft"))
	ctx.accuracy *= maxf(0.0, 2.0 - avoid_terrain)

	return clampi(roundi(ctx.accuracy), 0, 100)


## Both combatants' passive handlers, the attacker's first, deduped. Takes the
## units (not just their data) so VOID-locked passives are excluded.
static func _passive_handlers(attacker: Node2D, defender: Node2D) -> Array[CombatEffect]:
	var handlers: Array[CombatEffect] = []
	for handler: CombatEffect in PassiveRegistry.get_handlers_for(attacker.get("character_data"), attacker):
		if not handlers.has(handler):
			handlers.append(handler)
	for handler: CombatEffect in PassiveRegistry.get_handlers_for(defender.get("character_data"), defender):
		if not handlers.has(handler):
			handlers.append(handler)
	return handlers


## Hits in one swing of `move`: its own count (Move.hits), plus what the
## attacker's passives add to a multi-hit move (Outburst). The exchange runs
## calculate_attack_count swings of this many hits each.
static func volley_hits(attacker: Node2D, move: Move) -> int:
	if move == null:
		return 1
	var hits: int = move.hits
	if attacker == null or move.hits <= 1:
		return hits
	for handler: CombatEffect in PassiveRegistry.get_handlers_for(attacker.get("character_data"), attacker):
		hits += handler.extra_volley_hits(attacker, move)
	return hits


## Every hit `attacker` lands on `defender` with `move` in one exchange, if
## nobody falls first: the speed swings times each swing's hits, less those the
## move's own shove or step puts out of reach. The forecast's "xN".
static func hits_in_exchange(attacker: Node2D, defender: Node2D, move: Move) -> int:
	return DisplacementSystem.hits_before_out_of_reach(attacker, defender, move,
			calculate_attack_count(attacker, defender) * volley_hits(attacker, move))


## Calculate number of attacks based on athleticism ratio.
## 4× → 4 hits, 3× → 3 hits, 2× → 2 hits, else 1; always 1 against a defender
## whose passives prevent bonus hits (Thick Skin). Framed as a "Brave"-weapon-style
## power spike: early-game stat spreads rarely reach 2×, so multi-hit is naturally
## rare; it becomes a meaningful payoff for investing into a runaway athleticism
## lead later on. The ratio cliffs are deliberate, not a flat +N threshold
## (damage-audit-2026-06-02.md).
static func calculate_attack_count(attacker: Node2D, defender: Node2D) -> int:
	if attacker == null or defender == null:
		return 1

	var attacker_data: CharacterData = attacker.get("character_data")
	var defender_data: CharacterData = defender.get("character_data")
	if attacker_data == null or defender_data == null:
		return 1
	for handler: CombatEffect in PassiveRegistry.get_handlers_for(defender_data, defender):
		if handler.prevents_bonus_hits():
			return 1

	var attacker_athleticism := maxi(1, attacker_data.athleticism)
	var defender_athleticism := maxi(1, defender_data.athleticism)
	var ratio := float(attacker_athleticism) / float(defender_athleticism)

	if ratio >= 4.0:
		return 4
	elif ratio >= 3.0:
		return 3
	elif ratio >= 2.0:
		return 2
	return 1


## Get combined type effectiveness (handles dual-type defenders).
static func get_type_effectiveness(attacker: Node2D, defender: Node2D, move: Move) -> float:
	if move == null:
		return 1.0

	var defender_data: CharacterData = defender.get("character_data")
	if defender_data == null:
		return 1.0

	var type_chart_manager: Node = Engine.get_singleton("TypeChartManager") if Engine.has_singleton("TypeChartManager") else null
	if type_chart_manager == null and attacker.is_inside_tree():
		# Fallback: try autoload path (tree-residency guarded — an off-tree
		# unit's absolute get_node pushes an engine error before nulling).
		type_chart_manager = attacker.get_node_or_null("/root/TypeChartManager")
	if type_chart_manager == null:
		return 1.0

	# Use effective types so Crystallization-injured units lose their typing.
	return type_chart_manager.get_combined_effectiveness(
		move.element_type,
		defender_data.effective_primary_type(),
		defender_data.effective_secondary_type())


## Raw heal output of a move before per-target modifiers (Laceration, missing-HP clamp).
## This is the "formula" — when stronger support moves come online they extend this
## (e.g. multi-stat scaling, fixed amounts, percentages of max HP).
static func move_heal_output(caster: Node2D, move: Move) -> int:
	if caster == null or move == null:
		return 0
	var raw: int = move.base_power
	var caster_data: CharacterData = caster.get("character_data")
	if caster_data != null:
		raw += caster_data.special
	return raw


## Apply target-side healing modifiers (Laceration `healing_reduction_pct`, missing-HP clamp).
## Used by every heal source so reduction is computed in one place: move heals,
## Regen ticks, anything else that lands HP on a unit.
static func apply_healing_reduction(target: Node2D, raw_amount: int) -> int:
	if target == null or raw_amount <= 0:
		return 0
	var target_data: CharacterData = target.get("character_data")
	var actual: int = raw_amount
	if target_data != null and target_data.healing_reduction_pct > 0.0:
		actual = maxi(1, int(floor(raw_amount * (1.0 - target_data.healing_reduction_pct / 100.0))))
	var current_hp: int = target.get("current_hp")
	var max_hp: int = target_data.max_hp if target_data != null else current_hp
	return maxi(0, mini(actual, max_hp - current_hp))


## Final, ready-to-apply heal amount: move output → target reduction → missing-HP clamp.
## Both the combat preview panel and CombatExchange._execute_heal_hit route through this so
## the preview is guaranteed to match what actually lands.
static func calculate_heal_amount(caster: Node2D, target: Node2D, move: Move) -> int:
	var output := move_heal_output(caster, move)
	if caster != null:
		for handler: CombatEffect in PassiveRegistry.get_handlers_for(caster.get("character_data"), caster):
			output = handler.modify_heal(caster, target, output)
	return apply_healing_reduction(target, output)


## Check if defender can counter-attack the attacker from where everyone
## stands RIGHT NOW. Planning-time verdict — combat execution splits this into
## is_counter_eligible (locked in up front) + per-hit is_within_attack_range,
## because displacement can grant or deny the range half mid-combat.
static func can_counter_attack(defender: Node2D, attacker: Node2D) -> bool:
	if not is_counter_eligible(defender) or attacker == null:
		return false

	# Must be in range — including the defender's own range passives (Extendo), so
	# an extended-reach unit counters at its bonus range too. Beyond base range,
	# the counter needs a clear reach just like an opening attack would.
	return is_within_attack_range(defender, attacker, defender.get("assigned_move"))


## The position-INDEPENDENT half of can_counter_attack: alive, holding a
## damaging assigned move with uses left. A defender who passes this but
## stands out of range still gains its counter if displacement (Grav Hook's
## pull) drags it into reach mid-combat.
static func is_counter_eligible(defender: Node2D) -> bool:
	if defender == null:
		return false

	# Must not be defeated
	var defender_hp: int = defender.get("current_hp")
	if defender_hp <= 0:
		return false

	# Must have an assigned move with uses remaining
	var defender_move: Move = defender.get("assigned_move")
	if defender_move == null or not defender_move.has_uses_remaining():
		return false

	# Support moves don't deal damage, so they can't counter-attack.
	# A unit with only support moves equipped is helpless on retaliation by design.
	return defender_move.damage_type != Enums.DamageType.SUPPORT


## The position-sensitive half of can_counter_attack: is `target` within
## `unit`'s effective range for `move` (Extendo included), with a clear reach
## when beyond base range? Re-checked MID-combat by execute_combat_sequence
## before counters and bonus hits — displacement can move either combatant
## between hits, and a shove out of range denies the follow-up.
static func is_within_attack_range(unit: Node2D, target: Node2D, move: Move) -> bool:
	if unit == null or target == null or move == null:
		return false
	var distance := get_manhattan_distance(unit, target)
	if distance > MoveTargeting.effective_attack_range(unit, move):
		return false
	if distance > move.attack_range:
		var unit_tile: Variant = unit.get("current_tile")
		var target_tile: Variant = target.get("current_tile")
		if not MoveTargeting.is_reach_clear(unit_tile, target_tile, GridManager.get_unit_type(unit)):
			return false
	return true


## How "heavy" a hit feels, from 0.0 (trivial) to 1.0 (devastating).
## Uses the higher of raw-damage ratio and %HP ratio so both big numbers
## and chunk-damage on fragile units register appropriately.
const MAX_REASONABLE_DAMAGE: float = 50.0

static func calculate_impact_weight(damage: int, target_max_hp: int) -> float:
	var raw_ratio := float(damage) / MAX_REASONABLE_DAMAGE
	var hp_ratio := float(damage) / maxf(1.0, float(target_max_hp))
	return clampf(maxf(raw_ratio, hp_ratio), 0.0, 1.0)


## Manhattan distance between two units via their current tiles.
static func get_manhattan_distance(unit_a: Node2D, unit_b: Node2D) -> int:
	var tile_a: Variant = unit_a.get("current_tile")
	var tile_b: Variant = unit_b.get("current_tile")
	if tile_a == null or tile_b == null:
		return 999
	return absi(tile_a.grid_x - tile_b.grid_x) + absi(tile_a.grid_y - tile_b.grid_y)
