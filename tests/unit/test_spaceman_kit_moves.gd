## The Spaceman kit's new moves (Max), read from the real move bank: Anchor,
## his tier-1 gravity hold, and Haymaker, his wild swing.
extends GutTest


func _unit(label: String) -> Unit:
	var unit := Unit.new()
	autofree(unit)
	unit.unit_name = label
	unit.current_hp = 20
	unit.character_data = CharacterData.new()
	return unit


func _hit_context(attacker: Node2D, defender: Node2D, move: Move) -> CombatHitContext:
	var ctx := CombatHitContext.new()
	ctx.attacker = attacker
	ctx.defender = defender
	ctx.move = move
	ctx.apply_status = true
	return ctx


func _land(user: Unit, target: Unit, move: Move) -> void:
	var effects := CombatEffectPipeline.gather(_hit_context(user, target, move))
	await CombatEffectPipeline.run_on_hit(_hit_context(user, target, move), effects)


# =============================================================================
# Anchor: real crowd control, not a stat nudge
# =============================================================================

func test_anchor_is_a_ranged_gravity_hold() -> void:
	var anchor := MoveData.get_move("Anchor")
	assert_eq([anchor.element_type, anchor.damage_type, anchor.attack_range],
			[Enums.ElementalType.GRAVITY, Enums.DamageType.SPECIAL, 2])
	assert_eq([anchor.base_power, anchor.accuracy], [3, 90], "modest damage, the hit roll is the risk")
	assert_eq(anchor.status_effect_type, Enums.StatusEffectType.ROOTED)
	assert_almost_eq(anchor.status_effect_chance, 1.0, 0.001, "a hit always holds")
	assert_eq(anchor.status_effect_stacks, 1, "one stack is exactly one turn")


func test_anchor_roots_the_target_and_not_the_user() -> void:
	var max_stellar := _unit("max")
	var foe := _unit("foe")
	await _land(max_stellar, foe, MoveData.get_move("Anchor"))
	assert_eq(StatusEffectSystem.get_effect_stacks(foe, "ROOTED"), 1)
	assert_eq(StatusEffectSystem.get_effect_stacks(max_stellar, "ROOTED"), 0, "unlike Arm Twist")


func test_an_anchored_foe_cannot_move_on_its_turn() -> void:
	var foe := _unit("foe")
	assert_gt(foe.max_movement_range, 0)
	await _land(_unit("max"), foe, MoveData.get_move("Anchor"))
	StatusEffectSystem.process_control_locks(foe)
	assert_eq(foe.max_movement_range, 0)
	assert_true(foe.can_act, "held in place, not stunned: it can still attack what it reaches")


# =============================================================================
# Haymaker: Shocked as it's built
# =============================================================================

func test_haymaker_is_a_wild_heavy_swing() -> void:
	var haymaker := MoveData.get_move("Haymaker")
	assert_eq([haymaker.element_type, haymaker.damage_type, haymaker.attack_range],
			[Enums.ElementalType.SIMPLE, Enums.DamageType.PHYSICAL, 1])
	assert_eq([haymaker.base_power, haymaker.accuracy], [11, 50])
	assert_eq(haymaker.status_effect_type, Enums.StatusEffectType.SHOCKED)
	assert_almost_eq(haymaker.status_effect_chance, 1.0, 0.001)


func test_a_haymaker_hit_rattles_the_target() -> void:
	var foe := _unit("foe")
	await _land(_unit("max"), foe, MoveData.get_move("Haymaker"))
	assert_eq(StatusEffectSystem.get_effect_stacks(foe, "SHOCKED"), 1)


func test_shocked_only_costs_accuracy() -> void:
	var shocked: StatusEffectData = StatusEffectData.get_default_configs()["SHOCKED"]
	assert_eq([shocked.affected_stat, shocked.pct_per_stack], ["skill", -10.0])
	assert_false("skip" in shocked.description.to_lower(), "no turn skip is built, so don't promise one")
