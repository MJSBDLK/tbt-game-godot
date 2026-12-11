## Swagger passive: the owner starts each battle Rallied (4 stacks); the first
## exchange that lands a hit on it knocks the rest off. For foes: hit him first,
## with anything. (Bandit.)
##
## at_battle_start rallies it; after_attacked (after the counters, so he swings
## back with it) knocks it off, once: a Rally from an ally later stays.
class_name SwaggerPassive
extends CombatEffect


const RALLIED_STACKS: int = 4


func at_battle_start(unit: Unit) -> void:
	StatusEffectSystem.apply_status_effect_by_name(unit, unit, "RALLIED", RALLIED_STACKS)


func after_attacked(unit: Unit, _attacker: Unit, _move: Move, _presenter: CombatPresenter) -> void:
	if unit.swagger_spent:
		return
	unit.swagger_spent = true
	if StatusEffectSystem.get_effect_stacks(unit, "RALLIED") > 0:
		StatusEffectSystem.remove_status_effect(unit, "RALLIED")
		unit.spawn_text_callout("SWAGGER", GameColors.TEXT_SECONDARY)
