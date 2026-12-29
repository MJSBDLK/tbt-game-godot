## What one action is worth to the unit taking it, in HP: the enemy AI's
## currency. EnemyTactics weighs the pieces by personality and sets them
## against the danger of the tile. Reads the same forecast the player's preview
## does (DamageCalculator, MoveTargeting): expected values, never a roll. The
## unit must already stand where it would act from (EnemyTactics stages it).
##
## The pieces, each in HP:
##   damage  — expected damage to foes (capped at the HP they have), minus any
##             to friends (Tantrum's "all").
##   kill    — each foe's chance to drop times its kill bonus.
##   support — statuses landed (STATUS_VALUE), healing, cleanses, steals.
##   counter — the expected answer the target swings back.
##   kills   — {unit: chance} for each foe the action may drop (its threat
##             leaves the danger map with it).
##   dealt   — {unit: expected damage} for each foe it hurts (EnemyPlan's tally).
## Not counted yet: crits, displacement, giving a buff away (Favor) and the
## swap (EnemyTactics scores Retreat by where it lands).
class_name ActionValue
extends RefCounted


## A kill is worth this share of the victim's max HP on top of the damage.
const KILL_BONUS_SHARE: float = 0.6
## A friend lost (Decimate, friendly fire) costs this share of its max HP.
const FRIEND_LOSS_SHARE: float = 1.0
## A crit banked for the next attack (Exhale).
const BANKED_CRIT_VALUE: float = 4.0

## What each status is worth per stack, in HP, to the side it helps: a buff
## on a friend, a debuff on a foe. The opposite way round it's a cost. Stat
## statuses are ~1 per 10% stack; lost turns and damage-over-time are dearer.
const STATUS_VALUE: Dictionary = {
	"RALLIED": 1.0, "FORTIFIED": 1.0, "HASTED": 0.8, "FOCUSED": 0.8,
	"REGEN": 1.5, "BELLOWS": 1.5, "COVERED": 4.0, "WARDED": 3.0, "SLIPPERY": 3.0,
	"BURN": 2.0, "POISON": 2.0, "BLEED": 2.0, "ROOTED": 4.0, "FREEZE": 8.0,
	"GRAVITY": 0.8, "VOID": 3.0, "SUBVERSION": 1.0, "VULNERABLE": 1.0,
	"SHOCKED": 1.5, "BUGLE": 1.0, "CHAIN_LIGHTNING": 3.0, "CHALLENGED": 1.5,
	"BROKE": 5.0,
}

static var _configs: Dictionary = {}


## The worth of `unit` using `move` on `target` from where it stands.
static func of(unit: Unit, move: Move, target: Unit) -> Dictionary:
	var worth := {"damage": 0.0, "kill": 0.0, "support": 0.0, "counter": 0.0, "kills": {}, "dealt": {}}
	var offensive := not move.targets_allies() and move.target_type != Enums.TargetType.SELF \
			and move.damage_type != Enums.DamageType.SUPPORT
	var primary: Unit = MoveTargeting.resolve_actual_target(unit, target, move) if offensive else target
	var is_self_area := move.target_type == Enums.TargetType.SELF and move.has_area()
	if not is_self_area:
		_add_victim(worth, unit, primary, move, DamageCalculator.volley_hits(unit, move), false)
	_add_area(worth, unit, primary, move, is_self_area)
	_add_self_riders(worth, unit, move)
	if offensive and DamageCalculator.can_counter_attack(primary, unit):
		worth.counter = (1.0 - float(worth.kills.get(primary, 0.0))) * _expected_counter(primary, unit)
	return worth


# =============================================================================
# VICTIMS
# =============================================================================

static func _add_area(worth: Dictionary, unit: Unit, primary: Unit, move: Move, is_self_area: bool) -> void:
	if not move.has_area():
		return
	var epicenter: Tile = unit.current_tile if is_self_area else primary.current_tile
	var victims: Dictionary = MoveTargeting.get_area_victims(unit, epicenter, move)
	victims.erase(primary)
	if victims.is_empty():
		return
	if move.decimate_share > 0.0:
		_add_decimate(worth, move, victims.keys())
		return
	var hits: float = 1.0
	if move.random_targets:
		hits = float(DamageCalculator.volley_hits(unit, move)) / victims.size()
	for victim: Unit in victims:
		_add_victim(worth, unit, victim, move, hits, victims[victim] == AreaShape.SPLASH)


## One unit on the receiving end: damage or healing, then the move's riders.
static func _add_victim(worth: Dictionary, unit: Unit, victim: Unit, move: Move, hits: float, splash: bool) -> void:
	var friendly := victim.faction == unit.faction
	if move.heals:
		var missing: int = victim.character_data.max_hp - victim.current_hp
		worth.support += mini(DamageCalculator.calculate_heal_amount(unit, victim, move), missing)
	elif move.base_power > 0:
		_add_strike(worth, unit, victim, move, hits, splash, friendly)
	if splash:
		return
	if move.status_effect_type != Enums.StatusEffectType.NONE and not move.status_effect_self_target:
		var effect_name: String = Enums.StatusEffectType.keys()[move.status_effect_type]
		worth.support += move.status_effect_chance * status_value(effect_name, move.status_effect_stacks,
				victim, unit, move.status_effect_replaces)
	if not move.status_conditional.is_empty():
		var branch: Dictionary = move.status_conditional["then"] \
				if CombatPredicates.evaluate(move.status_conditional["predicate"], victim) \
				else move.status_conditional["else"]
		if not branch.is_empty():
			worth.support += float(branch.get("chance", 1.0)) * status_value(branch["effect"],
					int(branch.get("stacks", 0)), victim, unit, bool(branch.get("replaces", false)))
	for effect_name: String in move.cleanse_effects:
		worth.support -= _held_value(victim, effect_name, unit)
	for slot: String in move.steal_slots:
		worth.support += 2.0 * absf(_slot_value(victim, CleanseEffect.SLOT_NAMES[slot], unit))


## Expected damage to `victim` over `hits` swings, capped at its HP; a foe's
## chance to drop is a kill, a friend's is a loss.
static func _add_strike(worth: Dictionary, unit: Unit, victim: Unit, move: Move, hits: float,
		splash: bool, friendly: bool) -> void:
	var per_hit: int = DamageCalculator.forecast_damage(unit, victim, move)
	if splash:
		per_hit = AreaShape.splash_damage(per_hit)
	var chance: float = clampf(DamageCalculator.hit_chance_pct(unit, victim, move) / 100.0, 0.0, 1.0)
	var outcome := expected_outcome(per_hit, hits, chance, victim.current_hp)
	if friendly:
		worth.damage -= outcome.damage
		worth.kill -= outcome.kill_chance * FRIEND_LOSS_SHARE * victim.character_data.max_hp
	else:
		worth.damage += outcome.damage
		worth.kill += outcome.kill_chance * KILL_BONUS_SHARE * victim.character_data.max_hp
		worth.kills[victim] = maxf(float(worth.kills.get(victim, 0.0)), outcome.kill_chance)
		worth.dealt[victim] = float(worth.dealt.get(victim, 0.0)) + float(outcome.damage)


## Decimate: one of `victims` at random loses the share; the rest take the
## move's status. Every one of them is a friend.
static func _add_decimate(worth: Dictionary, move: Move, victims: Array) -> void:
	var share := 1.0 / victims.size()
	var effect_name: String = Enums.StatusEffectType.keys()[move.status_effect_type]
	for victim: Unit in victims:
		var loss: int = maxi(1, ceili(victim.character_data.max_hp * move.decimate_share))
		worth.damage -= share * mini(loss, victim.current_hp)
		if loss >= victim.current_hp:
			worth.kill -= share * FRIEND_LOSS_SHARE * victim.character_data.max_hp
		if move.status_effect_type != Enums.StatusEffectType.NONE:
			worth.support += (1.0 - share) * status_value(effect_name, move.status_effect_stacks,
					victim, victim, move.status_effect_replaces)


## What the move does to its own user: a status it takes (March's Rally, Arm
## Twist's root) or a crit it banks (Exhale).
static func _add_self_riders(worth: Dictionary, unit: Unit, move: Move) -> void:
	if move.status_effect_type != Enums.StatusEffectType.NONE and move.status_effect_self_target:
		var effect_name: String = Enums.StatusEffectType.keys()[move.status_effect_type]
		worth.support += move.status_effect_chance * status_value(effect_name, move.status_effect_stacks,
				unit, unit, move.status_effect_replaces)
	if not move.self_rider.is_empty():
		worth.support += status_value(move.self_rider["effect"], int(move.self_rider["stacks"]), unit, unit, false)
	if move.crit_self_target and move.crit_chance > 0.0 and not unit.pending_crit:
		worth.support += move.crit_chance * BANKED_CRIT_VALUE


# =============================================================================
# THE PIECES
# =============================================================================

## Over `hits` swings of `per_hit` landing at `chance` each, at a target with
## `hp`: {damage: expected, capped at hp; kill_chance}. A fractional `hits`
## (a random area's share) counts its expected damage only.
static func expected_outcome(per_hit: int, hits: float, chance: float, hp: int) -> Dictionary:
	if per_hit <= 0 or hits <= 0.0 or hp <= 0:
		return {"damage": 0.0, "kill_chance": 0.0}
	var whole := int(hits)
	if float(whole) != hits:
		return {"damage": minf(per_hit * hits * chance, hp), "kill_chance": 0.0}
	var damage := 0.0
	var kill_chance := 0.0
	for landed: int in range(whole + 1):
		var odds: float = _binomial(whole, landed) * pow(chance, landed) * pow(1.0 - chance, whole - landed)
		damage += odds * mini(landed * per_hit, hp)
		if landed * per_hit >= hp:
			kill_chance += odds
	return {"damage": damage, "kill_chance": kill_chance}


## What `defender`'s answer to `attacker` is expected to take, capped at the
## attacker's HP.
static func _expected_counter(defender: Unit, attacker: Unit) -> float:
	var counter_move: Move = defender.assigned_move
	var per_hit: int = DamageCalculator.forecast_damage(defender, attacker, counter_move, true)
	var chance: float = clampf(DamageCalculator.hit_chance_pct(defender, attacker, counter_move, true) / 100.0, 0.0, 1.0)
	return expected_outcome(per_hit, DamageCalculator.volley_hits(defender, counter_move), chance,
			attacker.current_hp).damage


## The worth of `caster` landing `stacks` of `effect_name` on `holder`: plus
## when it helps the caster's side, minus when it hurts it; 0 when it wouldn't
## land (the slot is held by another and it doesn't replace) or adds nothing.
static func status_value(effect_name: String, stacks: int, holder: Unit, caster: Unit, replaces: bool) -> float:
	var config: StatusEffectData = _config(effect_name)
	if config == null:
		return 0.0
	if stacks <= 0:
		stacks = config.default_apply_stacks
	var held := StatusEffectSystem.get_effect_stacks(holder, effect_name)
	var added: int = mini(stacks, config.max_stacks - held)
	if added <= 0:
		return 0.0
	var replaced := 0.0
	for effect: StatusEffect in holder.active_status_effects:
		if effect.category == config.category and effect.effect_type_name != effect_name:
			if not replaces:
				return 0.0
			replaced = _held_value(holder, effect.effect_type_name, caster)
	var worth: float = float(STATUS_VALUE.get(effect_name, 1.0)) * added
	var helps_caster := (config.category == Enums.EffectCategory.BUFF) == (holder.faction == caster.faction)
	return (worth if helps_caster else -worth) - replaced


## The worth to `viewer`'s side of what `holder` holds of `effect_name` (a
## status name, or a slot: "BUFF" / "DEBUFF").
static func _held_value(holder: Unit, effect_name: String, viewer: Unit) -> float:
	var slot: Variant = CleanseEffect.SLOT_NAMES.get(effect_name.to_upper(), null)
	if slot != null:
		return _slot_value(holder, slot, viewer)
	var config: StatusEffectData = _config(effect_name.to_upper())
	var stacks := StatusEffectSystem.get_effect_stacks(holder, effect_name.to_upper())
	if config == null or stacks <= 0:
		return 0.0
	var worth: float = float(STATUS_VALUE.get(effect_name.to_upper(), 1.0)) * stacks
	var helps_viewer := (config.category == Enums.EffectCategory.BUFF) == (holder.faction == viewer.faction)
	return worth if helps_viewer else -worth


static func _slot_value(holder: Unit, category: Enums.EffectCategory, viewer: Unit) -> float:
	var total := 0.0
	for effect: StatusEffect in holder.active_status_effects:
		if effect.category == category:
			total += _held_value(holder, effect.effect_type_name, viewer)
	return total


static func _config(effect_name: String) -> StatusEffectData:
	if _configs.is_empty():
		_configs = StatusEffectData.get_default_configs()
	return _configs.get(effect_name, null)


static func _binomial(n: int, k: int) -> float:
	var result := 1.0
	for i: int in range(k):
		result = result * (n - i) / (i + 1)
	return result
