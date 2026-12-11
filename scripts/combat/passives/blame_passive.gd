## Blame passive: a debuff a foe aims at the owner lands on an ally next to it
## instead, the one nearest that foe. Entourage's twin for statuses. (Napdawg.)
##
## Not a hook: StatusEffectSystem.apply_status_effect_by_name asks scapegoat_for
## before anything else, so the scapegoat's own wards and resistances still apply.
class_name BlamePassive
extends CombatEffect


const CALLOUT: String = "BLAME"


## Who takes a debuff `caster` aims at `target`: an ally beside a Blame target,
## or null to leave it where it was aimed.
static func scapegoat_for(caster: Node2D, target: Node2D) -> Unit:
	if not target is Unit or not caster is Unit:
		return null
	var owner := target as Unit
	var foe := caster as Unit
	if foe.faction == owner.faction or owner.character_data == null:
		return null
	if not PassiveRegistry.get_handlers_for(owner.character_data, owner).any(
			func(handler: CombatEffect) -> bool: return handler is BlamePassive):
		return null
	return EntouragePassive.ally_beside_nearest(owner, foe)
