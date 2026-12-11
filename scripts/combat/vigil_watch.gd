## Vigil's watch: a unit holding VIGIL (its own Vigil cast) swings its assigned
## move at the first foe that ends a move within that move's reach, before the
## foe acts, then stands down. The swing is a reaction swing: one volley,
## nothing counters it. The player picks the reach with Assign before casting
## (Sling watches 3 tiles but hits weakly).
##
## EnemyAI calls answer_approach after each walk. Only the player casts Vigil
## (the AI never casts support moves), so the player's walks aren't watched.
class_name VigilWatch
extends RefCounted


const CALLOUT: String = "VIGIL"


## The foe of `mover` on watch that can swing at it from where it stands, or null.
static func watcher_for(mover: Unit) -> Unit:
	var watchers: Array[Unit] = TurnManager.get_player_units() if mover.faction == Enums.UnitFaction.ENEMY \
			else TurnManager.get_enemy_units()
	for unit: Unit in watchers:
		if not is_instance_valid(unit) or unit.is_defeated() or unit.faction == mover.faction:
			continue
		if StatusEffectSystem.get_effect_stacks(unit, "VIGIL") <= 0:
			continue
		if DamageCalculator.is_counter_eligible(unit) \
				and DamageCalculator.is_within_attack_range(unit, mover, unit.assigned_move):
			return unit
	return null


## `mover` just ended a walk: the first watcher in reach stands down and swings.
## `presenter`: null lets the swing choose its own (tests pass a RecordingPresenter).
static func answer_approach(mover: Unit, presenter: CombatPresenter = null) -> void:
	if mover.is_defeated():
		return
	var watcher := watcher_for(mover)
	if watcher == null:
		return
	StatusEffectSystem.remove_status_effect(watcher, "VIGIL")
	await CombatExchange.reaction_swing(watcher, mover, CALLOUT, presenter)
