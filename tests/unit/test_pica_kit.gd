## Pica's kit: Sticky Fingers, Pickpocket, Fencing Lessons, Catch Me, Updraft
## (ALOFT), Parley (PACT) and Gust (a sideways push, its side picked while
## aiming). Specs in data/design/moves-and-passives.md.
##
## Swinging owners field on the ENEMY side: a player-side kill could level them
## up, and the level-up panel waits for a press that never comes.
extends GutTest


const UNIT_SCENE: String = "res://scenes/battle/unit.tscn"
const GRUNT_PATH: String = "res://data/characters/grunt.json"


func before_each() -> void:
	GridManager.clear_grid()


func after_all() -> void:
	GridManager.clear_grid()


func _open_row(width: int, terrain_by_x: Dictionary = {}) -> void:
	for x: int in range(width):
		var tile := Tile.new()
		var sprite := Sprite2D.new()
		sprite.name = "Sprite2D"
		tile.add_child(sprite)
		add_child_autofree(tile)
		tile.grid_x = x
		tile.grid_y = 0
		tile.terrain_type_name = terrain_by_x.get(x, "Plains")
		GridManager.register_tile(tile)


func _open_square(size: int) -> void:
	for y: int in range(size):
		for x: int in range(size):
			var tile := Tile.new()
			var sprite := Sprite2D.new()
			sprite.name = "Sprite2D"
			tile.add_child(sprite)
			add_child_autofree(tile)
			tile.grid_x = x
			tile.grid_y = y
			tile.terrain_type_name = "Plains"
			GridManager.register_tile(tile)


func _unit(faction: Enums.UnitFaction, x: int, passives: Array = [], unit_name := "", y := 0) -> Unit:
	var unit: Unit = (load(UNIT_SCENE) as PackedScene).instantiate() as Unit
	unit.character_json_path = GRUNT_PATH
	unit.faction = faction
	add_child_autofree(unit)
	unit.initialize(GridManager.get_tile(x, y))
	unit.character_data.equipped_passives = passives
	unit.assigned_move = null
	unit.character_data.base_max_hp += 80
	unit.current_hp = unit.character_data.max_hp
	if unit_name != "":
		unit.unit_name = unit_name
	return unit


func _poke(accuracy: int, attack_range := 1) -> Move:
	var move := Move.new()
	move.move_name = "Test Poke"
	move.base_power = 6
	move.accuracy = accuracy
	move.attack_range = attack_range
	move.max_uses = 5
	move.current_uses = 5
	move.damage_type = Enums.DamageType.PHYSICAL
	return move


func _stacks(unit: Unit, effect_type_name: String) -> int:
	return StatusEffectSystem.get_effect_stacks(unit, effect_type_name)


func _buff(unit: Unit, effect_type_name: String, stacks: int) -> void:
	StatusEffectSystem.apply_status_effect_by_name(unit, unit, effect_type_name, stacks)


func _turn_start(unit: Unit) -> void:
	PassiveRegistry.get_handler("Sticky Fingers").on_turn_start(unit, [] as Array[Unit])


# =============================================================================
# STICKY FINGERS
# =============================================================================

func test_sticky_fingers_takes_a_foes_buff_before_an_allys() -> void:
	_open_row(3)
	var ally := _unit(Enums.UnitFaction.PLAYER, 0)
	var pica := _unit(Enums.UnitFaction.PLAYER, 1, ["Sticky Fingers"])
	var foe := _unit(Enums.UnitFaction.ENEMY, 2)
	_buff(ally, "RALLIED", 2)
	_buff(foe, "FORTIFIED", 3)
	_turn_start(pica)
	assert_eq(_stacks(pica, "FORTIFIED"), 3, "the foe's, stacks and all")
	assert_eq(_stacks(foe, "FORTIFIED"), 0)
	assert_eq(_stacks(ally, "RALLIED"), 2, "one buff a turn: the ally keeps theirs")


func test_sticky_fingers_takes_an_allys_buff_when_no_foe_has_one() -> void:
	_open_row(3)
	var ally := _unit(Enums.UnitFaction.PLAYER, 0)
	var pica := _unit(Enums.UnitFaction.PLAYER, 1, ["Sticky Fingers"])
	_unit(Enums.UnitFaction.ENEMY, 2)
	_buff(ally, "RALLIED", 2)
	_turn_start(pica)
	assert_eq(_stacks(pica, "RALLIED"), 2)
	assert_eq(_stacks(ally, "RALLIED"), 0)


func test_sticky_fingers_leaves_others_alone_while_she_holds_a_buff() -> void:
	_open_row(2)
	var pica := _unit(Enums.UnitFaction.PLAYER, 0, ["Sticky Fingers"])
	var foe := _unit(Enums.UnitFaction.ENEMY, 1)
	_buff(pica, "HASTED", 1)
	_buff(foe, "FORTIFIED", 3)
	_turn_start(pica)
	assert_eq(_stacks(foe, "FORTIFIED"), 3)
	assert_eq(_stacks(pica, "HASTED"), 1)


func test_sticky_fingers_only_reaches_next_door() -> void:
	_open_row(3)
	var pica := _unit(Enums.UnitFaction.PLAYER, 0, ["Sticky Fingers"])
	var foe := _unit(Enums.UnitFaction.ENEMY, 2)
	_buff(foe, "FORTIFIED", 3)
	_turn_start(pica)
	assert_eq(_stacks(foe, "FORTIFIED"), 3)


# =============================================================================
# PICKPOCKET
# =============================================================================

func test_a_missed_melee_swing_loses_its_buff_to_pickpocket() -> void:
	_open_row(2)
	var foe := _unit(Enums.UnitFaction.ENEMY, 0)
	var pica := _unit(Enums.UnitFaction.PLAYER, 1, ["Pickpocket"])
	_buff(foe, "RALLIED", 2)
	await foe.execute_combat_sequence(pica, _poke(-500), RecordingPresenter.new())
	assert_eq(_stacks(pica, "RALLIED"), 2)
	assert_eq(_stacks(foe, "RALLIED"), 0)


func test_pickpocket_cant_reach_a_ranged_attacker() -> void:
	_open_row(3)
	var foe := _unit(Enums.UnitFaction.ENEMY, 0)
	var pica := _unit(Enums.UnitFaction.PLAYER, 2, ["Pickpocket"])
	_buff(foe, "RALLIED", 2)
	var shot := _poke(-500, 2)
	assert_true(shot.is_ranged_style(), "fixture: a range-2 move swings ranged")
	PassiveRegistry.get_handler("Pickpocket").after_dodging(pica, foe, shot, null)
	assert_eq(_stacks(foe, "RALLIED"), 2)


func test_pickpocket_doesnt_count_a_missed_counter() -> void:
	_open_row(2)
	var pica := _unit(Enums.UnitFaction.ENEMY, 0, ["Pickpocket"])
	var foe := _unit(Enums.UnitFaction.PLAYER, 1)
	foe.assigned_move = _poke(-500)
	_buff(foe, "RALLIED", 2)
	await pica.execute_combat_sequence(foe, _poke(500), RecordingPresenter.new())
	assert_eq(_stacks(foe, "RALLIED"), 2)


# =============================================================================
# FENCING LESSONS
# =============================================================================

func _crit_callouts(presenter: RecordingPresenter, unit_name: String) -> int:
	return presenter.beats_named("callout").filter(func(beat: Dictionary) -> bool:
		return beat.text == "CRIT!" and beat.unit == unit_name).size()


## A foe swings and misses; Pica counters. Skill this high makes the 30% sure.
func _countered(passives: Array) -> RecordingPresenter:
	_open_row(2)
	var foe := _unit(Enums.UnitFaction.PLAYER, 0, [], "Foe")
	var pica := _unit(Enums.UnitFaction.ENEMY, 1, passives, "Pica")
	pica.character_data.base_skill = 300
	pica.assigned_move = _poke(500)
	var presenter := RecordingPresenter.new()
	await foe.execute_combat_sequence(pica, _poke(-500), presenter)
	assert_lt(foe.current_hp, foe.character_data.max_hp, "fixture: her counter landed")
	return presenter


func test_fencing_lessons_crits_a_counter() -> void:
	var presenter := await _countered(["Fencing Lessons"])
	assert_eq(_crit_callouts(presenter, "Pica"), 1)


func test_without_fencing_lessons_the_counter_doesnt_crit() -> void:
	var presenter := await _countered([])
	assert_eq(_crit_callouts(presenter, "Pica"), 0)


func test_fencing_lessons_leaves_her_own_attacks_alone() -> void:
	_open_row(2)
	var pica := _unit(Enums.UnitFaction.ENEMY, 0, ["Fencing Lessons"])
	var foe := _unit(Enums.UnitFaction.PLAYER, 1)
	pica.character_data.base_skill = 300
	var ctx := CombatHitContext.new()
	ctx.attacker = pica
	ctx.defender = foe
	ctx.move = _poke(100)
	ctx.damage = 10
	PassiveRegistry.get_handler("Fencing Lessons").modify_damage(ctx)
	assert_false(ctx.is_crit)
	ctx.is_counter = true
	PassiveRegistry.get_handler("Fencing Lessons").modify_damage(ctx)
	assert_true(ctx.is_crit)
	assert_eq(ctx.damage, roundi(10 * DamageCalculator.CRIT_MULTIPLIER))


func test_a_crit_isnt_crit_twice() -> void:
	_open_row(2)
	var pica := _unit(Enums.UnitFaction.ENEMY, 0)
	var foe := _unit(Enums.UnitFaction.PLAYER, 1)
	pica.character_data.base_skill = 300
	var ctx := CombatHitContext.new()
	ctx.attacker = pica
	ctx.defender = foe
	ctx.move = _poke(100)
	ctx.damage = 20
	ctx.is_crit = true
	assert_false(CritEffect.try_crit(ctx, 1.0))
	assert_eq(ctx.damage, 20)


# =============================================================================
# CATCH ME
# =============================================================================

func _hit(pica: Unit, foe: Unit) -> CombatHitContext:
	var ctx := CombatHitContext.new()
	ctx.attacker = pica
	ctx.defender = foe
	ctx.move = _poke(100, 2)
	ctx.apply_status = true
	return ctx


func test_catch_me_challenges_a_foe_that_cant_reach_her() -> void:
	_open_row(8)
	var pica := _unit(Enums.UnitFaction.ENEMY, 0, ["Catch Me"])
	var foe := _unit(Enums.UnitFaction.PLAYER, 7)
	assert_false(CatchMePassive.can_reach(foe, pica), "fixture: 7 tiles is past the grunt's moves")
	PassiveRegistry.get_handler("Catch Me").on_hit(_hit(pica, foe))
	assert_eq(_stacks(foe, "CHALLENGED"), 2, "a turn on the foe's side")


func test_catch_me_leaves_a_foe_that_could_hit_back() -> void:
	_open_row(2)
	var pica := _unit(Enums.UnitFaction.ENEMY, 0, ["Catch Me"])
	var foe := _unit(Enums.UnitFaction.PLAYER, 1)
	assert_true(CatchMePassive.can_reach(foe, pica), "fixture: the grunt reaches next door")
	PassiveRegistry.get_handler("Catch Me").on_hit(_hit(pica, foe))
	assert_eq(_stacks(foe, "CHALLENGED"), 0)


func test_catch_me_doesnt_fire_on_a_counter() -> void:
	_open_row(8)
	var pica := _unit(Enums.UnitFaction.ENEMY, 0, ["Catch Me"])
	var foe := _unit(Enums.UnitFaction.PLAYER, 7)
	var ctx := _hit(pica, foe)
	ctx.is_counter = true
	PassiveRegistry.get_handler("Catch Me").on_hit(ctx)
	assert_eq(_stacks(foe, "CHALLENGED"), 0)


# =============================================================================
# UPDRAFT (ALOFT)
# =============================================================================

func test_updraft_lifts_an_ally_for_two_turn_starts() -> void:
	_open_row(2)
	var pica := _unit(Enums.UnitFaction.PLAYER, 0)
	var ally := _unit(Enums.UnitFaction.PLAYER, 1)
	await pica.execute_combat_sequence(ally, MoveData.get_move("Updraft"), RecordingPresenter.new())
	assert_eq(_stacks(ally, "ALOFT"), 2)
	StatusEffectSystem.process_turn_start_effects(ally)
	assert_eq(_stacks(ally, "ALOFT"), 1, "up through its next turn")
	StatusEffectSystem.process_turn_start_effects(ally)
	assert_eq(_stacks(ally, "ALOFT"), 0)


func test_an_aloft_unit_crosses_water() -> void:
	_open_row(3, {1: "Water"})
	var ally := _unit(Enums.UnitFaction.PLAYER, 0)
	assert_false(GridManager.get_movement_range(ally).has(GridManager.get_tile(2, 0)), "fixture: water stops it")
	_buff(ally, "ALOFT", 2)
	assert_eq(GridManager.get_unit_type(ally), Enums.elemental_type_to_string(Enums.ElementalType.AIR))
	assert_true(GridManager.get_movement_range(ally).has(GridManager.get_tile(2, 0)))


func test_aloft_stays_up_over_water() -> void:
	_open_row(2, {0: "Water"})
	var ally := _unit(Enums.UnitFaction.PLAYER, 0)
	_buff(ally, "ALOFT", 1)
	StatusEffectSystem.process_turn_start_effects(ally)
	assert_eq(_stacks(ally, "ALOFT"), 1, "never dropped in the lake")
	ally.current_tile = GridManager.get_tile(1, 0)
	StatusEffectSystem.process_turn_start_effects(ally)
	assert_eq(_stacks(ally, "ALOFT"), 0, "lands over ground")


# =============================================================================
# PARLEY (PACT)
# =============================================================================

func _parley() -> Array[Unit]:
	_open_row(4)
	var pica := _unit(Enums.UnitFaction.PLAYER, 0, [], "Pica")
	var ally := _unit(Enums.UnitFaction.PLAYER, 1, [], "Ally")
	var foe := _unit(Enums.UnitFaction.ENEMY, 2, [], "Foe")
	_buff(pica, "RALLIED", 2)
	await pica.execute_combat_sequence(foe, MoveData.get_move("Parley"), RecordingPresenter.new())
	return [pica, ally, foe] as Array[Unit]


func test_parley_stops_both_sides_aiming_at_each_other() -> void:
	var units := await _parley()
	var pica := units[0]
	var foe := units[2]
	assert_eq(MoveTargeting.pact_partner(pica), foe)
	assert_false(MoveTargeting.can_target(foe, pica, _poke(100, 3)))
	assert_false(MoveTargeting.can_target(pica, foe, _poke(100, 3)))
	assert_true(MoveTargeting.can_target(foe, units[1], _poke(100, 3)), "the pact is only hers")


func test_parley_takes_her_buff_slot() -> void:
	var units := await _parley()
	assert_eq(_stacks(units[0], "RALLIED"), 0)
	assert_eq(_stacks(units[0], "PACT"), 1)


func test_the_pact_ends_when_her_next_turn_starts() -> void:
	var units := await _parley()
	StatusEffectSystem.process_turn_start_effects(units[0])
	assert_true(MoveTargeting.can_target(units[0], units[2], _poke(100, 3)))


# =============================================================================
# GUST
# =============================================================================

## Pica at (0,1) gusts a foe at (1,1), on a 3x3 board: its sides are (1,2) and
## (1,0). Her Special outweighs it unless `foe_constitution` says otherwise.
func _gust_setup(foe_constitution := 1) -> Array[Unit]:
	_open_square(3)
	var pica := _unit(Enums.UnitFaction.ENEMY, 0, [], "Pica", 1)
	var foe := _unit(Enums.UnitFaction.PLAYER, 1, [], "Foe", 1)
	pica.character_data.base_special = 30
	foe.character_data.constitution = foe_constitution
	return [pica, foe] as Array[Unit]


func _gust() -> Move:
	var move := MoveData.get_move("Gust")
	move.accuracy = 500
	return move


func test_gust_pushes_to_the_picked_side() -> void:
	for side: int in [1, -1]:
		GridManager.clear_grid()
		var units := _gust_setup()
		var move := _gust()
		move.displace_side = side
		await units[0].execute_combat_sequence(units[1], move, RecordingPresenter.new())
		assert_eq(units[1].current_tile, GridManager.get_tile(1, 1 + side), "side %d" % side)


func test_an_unaimed_gust_takes_the_open_side() -> void:
	var units := _gust_setup()
	_unit(Enums.UnitFaction.PLAYER, 1, [], "Blocker", 2)
	await units[0].execute_combat_sequence(units[1], _gust(), RecordingPresenter.new())
	assert_eq(units[1].current_tile, GridManager.get_tile(1, 0), "the AI and counters don't pick")


func test_a_sturdier_target_stands_its_ground() -> void:
	var units := _gust_setup(40)
	var move := _gust()
	move.displace_side = 1
	await units[0].execute_combat_sequence(units[1], move, RecordingPresenter.new())
	assert_eq(units[1].current_tile, GridManager.get_tile(1, 1))


func test_gust_weighs_special_against_constitution_and_strength() -> void:
	var units := _gust_setup(4)
	var pica_data := units[0].character_data
	var foe_data := units[1].character_data
	var move := _gust()
	pica_data.base_special += foe_data.constitution + foe_data.strength - pica_data.special
	assert_true(DisplacementSystem._contest_displaces(units[0], units[1], move), "a tie blows it over")
	foe_data.base_strength += 1
	assert_false(DisplacementSystem._contest_displaces(units[0], units[1], move))


func test_aiming_a_gust_asks_for_the_side() -> void:
	var units := _gust_setup()
	var targeting := AttackTargeting.new()
	targeting.begin(units[0], _gust())
	var foe_tile := units[1].current_tile
	assert_true(targeting.lock_target(foe_tile))
	assert_true(targeting.is_target_tile(GridManager.get_tile(1, 2)), "a landing tile")
	assert_false(targeting.is_target_tile(foe_tile), "the target itself is picked already")
	assert_eq(targeting.forecast_for(GridManager.get_tile(1, 0)).target, units[1])
	assert_eq(targeting.move.displace_side, -1, "the forecast shows the side it'll take")
	targeting.unlock()
	assert_eq(targeting.tiles, [foe_tile] as Array[Tile])
	assert_eq(targeting.move.displace_side, 0)


func test_a_plain_attack_doesnt_ask() -> void:
	var units := _gust_setup()
	var targeting := AttackTargeting.new()
	targeting.begin(units[0], _poke(100, 2))
	assert_false(targeting.lock_target(units[1].current_tile))


func test_back_from_the_side_pick_returns_to_the_targets() -> void:
	var units := _gust_setup()
	InputManager.start_attack_targeting(units[0], _gust())
	InputManager._try_attack_tile(units[1].current_tile)
	assert_true(InputManager._targeting.is_picking_side())
	InputManager._handle_escape()
	assert_false(InputManager._targeting.is_picking_side())
	assert_true(InputManager._targeting.is_active(), "one step back, still aiming")
	InputManager.cancel_attack_targeting()
	GameStateManager.change_state(Enums.InputState.DEFAULT)


# =============================================================================
# THE WHOLE KIT
# =============================================================================

func test_picas_passives_and_moves_are_built() -> void:
	for passive_name: String in ["Sticky Fingers", "Pickpocket", "Fencing Lessons", "Catch Me"]:
		assert_eq(PassiveRegistry.name_of(PassiveRegistry.get_handler(passive_name)), passive_name)
		assert_true(PassiveData.get_passive(passive_name) != null, "%s has a passives.json entry" % passive_name)
	for move_name: String in ["Updraft", "Parley", "Gust"]:
		assert_not_null(MoveData.get_move(move_name), move_name)
	assert_false(Learnset.live_schedule("elf_pirate").is_empty(),
			"every move and passive on the Pirate schedule is built")
