## Follow Through passive: +20% damage against a foe an ally already attacked
## this turn. Max swings, Moonwalk backs him off, Ernesto steps into the gap.
##
## A modify_damage handler (no wiring). Attacker-side: the pipeline pools both
## combatants' passives, so it checks ctx.attacker carries it. Reads
## Unit.attacked_this_turn_by, which holds only exchanges a unit started, so
## counters, area splash and self-casts (Elbows) don't set it up.
class_name FollowThroughPassive
extends CombatEffect


const DAMAGE_BONUS_PCT: float = 20.0


func modify_damage(ctx: CombatHitContext) -> void:
	var attacker := ctx.attacker as Unit
	var defender := ctx.defender as Unit
	if attacker == null or defender == null or attacker.character_data == null:
		return
	if not attacker.character_data.has_equipped_passive("Follow Through"):
		return
	if not an_ally_attacked_first(attacker, defender):
		return
	ctx.damage = maxi(1, roundi(ctx.damage * (1.0 + DAMAGE_BONUS_PCT / 100.0)))


static func an_ally_attacked_first(attacker: Unit, defender: Unit) -> bool:
	# Untyped on purpose: an ally that attacked and then fell may be freed.
	for earlier: Variant in defender.attacked_this_turn_by:
		if not is_instance_valid(earlier):
			continue
		var ally := earlier as Unit
		if ally != attacker and ally.faction == attacker.faction:
			return true
	return false
