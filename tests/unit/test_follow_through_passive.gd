## Follow Through: +20% damage against a foe an ally already attacked this turn.
## The memory is Unit.attacked_this_turn_by, filled by
## PassiveEffectsSystem.notify_attacking and cleared by refresh_unit.
extends GutTest


func _unit(label: String, faction: Enums.UnitFaction, passives: Array = []) -> Unit:
	var unit := Unit.new()
	autofree(unit)
	unit.unit_name = label
	unit.faction = faction
	unit.current_hp = 20
	var data := CharacterData.new()
	data.equipped_passives = passives.duplicate()
	unit.character_data = data
	return unit


func _damage_after(attacker: Unit, defender: Unit, damage: int) -> int:
	var ctx := CombatHitContext.new()
	ctx.attacker = attacker
	ctx.defender = defender
	ctx.damage = damage
	FollowThroughPassive.new().modify_damage(ctx)
	return ctx.damage


func test_a_foe_an_ally_hit_takes_more() -> void:
	var ernesto := _unit("Ernesto", Enums.UnitFaction.PLAYER, ["Follow Through"])
	var max_stellar := _unit("Max", Enums.UnitFaction.PLAYER)
	var foe := _unit("Foe", Enums.UnitFaction.ENEMY)
	foe.attacked_this_turn_by.append(max_stellar)
	assert_eq(_damage_after(ernesto, foe, 10), 12, "+20%")


func test_a_fresh_foe_takes_the_usual() -> void:
	var ernesto := _unit("Ernesto", Enums.UnitFaction.PLAYER, ["Follow Through"])
	var foe := _unit("Foe", Enums.UnitFaction.ENEMY)
	assert_eq(_damage_after(ernesto, foe, 10), 10)


func test_his_own_earlier_attack_doesnt_count() -> void:
	var ernesto := _unit("Ernesto", Enums.UnitFaction.PLAYER, ["Follow Through"])
	var foe := _unit("Foe", Enums.UnitFaction.ENEMY)
	foe.attacked_this_turn_by.append(ernesto)
	assert_eq(_damage_after(ernesto, foe, 10), 10)


func test_without_the_passive_nothing_changes() -> void:
	var ernesto := _unit("Ernesto", Enums.UnitFaction.PLAYER)
	var max_stellar := _unit("Max", Enums.UnitFaction.PLAYER)
	var foe := _unit("Foe", Enums.UnitFaction.ENEMY, ["Follow Through"])
	foe.attacked_this_turn_by.append(max_stellar)
	assert_eq(_damage_after(ernesto, foe, 10), 10, "the defender's copy does nothing")


func test_notify_attacking_remembers_the_attacker_once() -> void:
	var max_stellar := _unit("Max", Enums.UnitFaction.PLAYER)
	var foe := _unit("Foe", Enums.UnitFaction.ENEMY)
	foe.current_hp = 0  # a fallen target skips the "stands on its cell" check
	await PassiveEffectsSystem.notify_attacking(max_stellar, foe, Vector2i.ZERO, Move.new(),
			RecordingPresenter.new())
	await PassiveEffectsSystem.notify_attacking(max_stellar, foe, Vector2i.ZERO, Move.new(),
			RecordingPresenter.new())
	assert_eq(foe.attacked_this_turn_by, [max_stellar] as Array[Unit])


func test_a_new_turn_forgets() -> void:
	var max_stellar := _unit("Max", Enums.UnitFaction.PLAYER)
	var foe := _unit("Foe", Enums.UnitFaction.ENEMY)
	foe.attacked_this_turn_by.append(max_stellar)
	foe.refresh_unit()
	assert_true(foe.attacked_this_turn_by.is_empty())
