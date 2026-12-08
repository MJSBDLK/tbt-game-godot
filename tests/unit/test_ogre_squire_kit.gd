## The Ogre Squire's kit: Runt, Dutiful, Vigil (VIGIL and VigilWatch),
## Underdog, Earnest (DisplacementSystem.swap_places) and Backbone. Specs in
## data/design/moves-and-passives.md.
##
## Swinging owners field on the ENEMY side: a player-side kill could level them
## up, and the level-up panel waits for a press that never comes.
extends GutTest


const UNIT_SCENE: String = "res://scenes/battle/unit.tscn"
const GRUNT_PATH: String = "res://data/characters/grunt.json"

var _saved_players: Array[Unit] = []
var _saved_enemies: Array[Unit] = []


func before_each() -> void:
	GridManager.clear_grid()
	_saved_players = TurnManager._player_units
	_saved_enemies = TurnManager._enemy_units


func after_each() -> void:
	TurnManager._player_units = _saved_players
	TurnManager._enemy_units = _saved_enemies


func after_all() -> void:
	GridManager.clear_grid()


func _open_row(width: int) -> void:
	for x: int in range(width):
		var tile := Tile.new()
		var sprite := Sprite2D.new()
		sprite.name = "Sprite2D"
		tile.add_child(sprite)
		add_child_autofree(tile)
		tile.grid_x = x
		tile.grid_y = 0
		tile.position = Vector2(x * 16, 0)
		tile.terrain_type_name = "Plains"
		GridManager.register_tile(tile)


func _unit(faction: Enums.UnitFaction, x: int, passives: Array = [], constitution: int = 5) -> Unit:
	var unit: Unit = (load(UNIT_SCENE) as PackedScene).instantiate() as Unit
	unit.character_json_path = GRUNT_PATH
	unit.faction = faction
	add_child_autofree(unit)
	unit.initialize(GridManager.get_tile(x, 0))
	unit.character_data.equipped_passives = passives
	unit.character_data.constitution = constitution
	unit.assigned_move = null
	unit.character_data.base_max_hp += 80
	unit.current_hp = unit.character_data.max_hp
	return unit


func _poke(attack_range: int = 1, accuracy: int = 500) -> Move:
	var move := Move.new()
	move.move_name = "Test Poke"
	move.base_power = 6
	move.accuracy = accuracy
	move.attack_range = attack_range
	move.max_uses = 5
	move.current_uses = 5
	move.damage_type = Enums.DamageType.PHYSICAL
	return move


## Fresh arrays: assign() would write into the saved ones after_each restores.
func _track(players: Array, enemies: Array) -> void:
	var player_units: Array[Unit] = []
	player_units.assign(players)
	var enemy_units: Array[Unit] = []
	enemy_units.assign(enemies)
	TurnManager._player_units = player_units
	TurnManager._enemy_units = enemy_units


# =============================================================================
# THE "BIGGER" RULE
# =============================================================================

func test_bigger_means_more_constitution() -> void:
	_open_row(3)
	var small := _unit(Enums.UnitFaction.ENEMY, 0, [], 5)
	var big := _unit(Enums.UnitFaction.PLAYER, 1, [], 9)
	var peer := _unit(Enums.UnitFaction.PLAYER, 2, [], 5)
	assert_true(CombatPredicates.is_bigger(big, small))
	assert_false(CombatPredicates.is_bigger(small, big))
	assert_false(CombatPredicates.is_bigger(peer, small), "the same size isn't bigger")


# =============================================================================
# RUNT
# =============================================================================

func test_runt_slips_through_a_bigger_foe() -> void:
	_open_row(3)
	var runt := _unit(Enums.UnitFaction.ENEMY, 0, ["Runt"], 5)
	_unit(Enums.UnitFaction.PLAYER, 1, [], 9)
	assert_false(GridManager._tile_blocks_passage(GridManager.get_tile(1, 0), runt))


func test_runt_is_blocked_by_a_foe_no_bigger() -> void:
	_open_row(3)
	var runt := _unit(Enums.UnitFaction.ENEMY, 0, ["Runt"], 5)
	_unit(Enums.UnitFaction.PLAYER, 1, [], 5)
	assert_true(GridManager._tile_blocks_passage(GridManager.get_tile(1, 0), runt))


func test_a_bigger_foe_hits_a_runt_25_percent_harder() -> void:
	_open_row(2)
	var runt := _unit(Enums.UnitFaction.ENEMY, 0, [], 5)
	var big := _unit(Enums.UnitFaction.PLAYER, 1, [], 9)
	var move := _poke()
	move.base_power = 40
	var plain: int = DamageCalculator.calculate_damage(big, runt, move)
	runt.character_data.equipped_passives = ["Runt"]
	assert_almost_eq(DamageCalculator.calculate_damage(big, runt, move), roundi(plain * 1.25), 1)


func test_a_foe_no_bigger_hits_a_runt_as_usual() -> void:
	_open_row(2)
	var runt := _unit(Enums.UnitFaction.ENEMY, 0, [], 5)
	var peer := _unit(Enums.UnitFaction.PLAYER, 1, [], 5)
	var move := _poke()
	move.base_power = 40
	var plain: int = DamageCalculator.calculate_damage(peer, runt, move)
	runt.character_data.equipped_passives = ["Runt"]
	assert_eq(DamageCalculator.calculate_damage(peer, runt, move), plain)


# =============================================================================
# UNDERDOG
# =============================================================================

func test_a_bigger_foes_counter_loses_25_accuracy() -> void:
	_open_row(2)
	var squire := _unit(Enums.UnitFaction.ENEMY, 0, [], 5)
	var big := _unit(Enums.UnitFaction.PLAYER, 1, [], 9)
	var plain: int = DamageCalculator.hit_chance_pct(big, squire, _poke(1, 60), true)
	squire.character_data.equipped_passives = ["Underdog"]
	assert_eq(DamageCalculator.hit_chance_pct(big, squire, _poke(1, 60), true), plain - 25)


func test_underdog_leaves_a_bigger_foes_own_attack_alone() -> void:
	_open_row(2)
	var squire := _unit(Enums.UnitFaction.ENEMY, 0, [], 5)
	var big := _unit(Enums.UnitFaction.PLAYER, 1, [], 9)
	var plain: int = DamageCalculator.hit_chance_pct(big, squire, _poke(1, 60))
	squire.character_data.equipped_passives = ["Underdog"]
	assert_eq(DamageCalculator.hit_chance_pct(big, squire, _poke(1, 60)), plain)


func test_underdog_leaves_a_smaller_foes_counter_alone() -> void:
	_open_row(2)
	var squire := _unit(Enums.UnitFaction.ENEMY, 0, [], 5)
	var small := _unit(Enums.UnitFaction.PLAYER, 1, [], 3)
	var plain: int = DamageCalculator.hit_chance_pct(small, squire, _poke(1, 60), true)
	squire.character_data.equipped_passives = ["Underdog"]
	assert_eq(DamageCalculator.hit_chance_pct(small, squire, _poke(1, 60), true), plain)


# =============================================================================
# BACKBONE
# =============================================================================

func test_an_ally_beside_him_uses_his_defense() -> void:
	_open_row(3)
	var squire := _unit(Enums.UnitFaction.ENEMY, 0, ["Backbone"])
	var ally := _unit(Enums.UnitFaction.ENEMY, 1)
	var far := _unit(Enums.UnitFaction.ENEMY, 2)
	squire.character_data.base_defense += 6
	var ally_before: int = ally.character_data.defense
	var far_before: int = far.character_data.defense
	PassiveEffectsSystem.recompute_faction([squire, ally, far] as Array[Unit])
	assert_eq(ally.character_data.defense, ally_before + 6)
	assert_eq(far.character_data.defense, far_before, "two tiles away isn't beside him")


func test_backbone_never_lowers_a_sturdier_ally() -> void:
	_open_row(2)
	var squire := _unit(Enums.UnitFaction.ENEMY, 0, ["Backbone"])
	var ally := _unit(Enums.UnitFaction.ENEMY, 1)
	ally.character_data.base_defense += 6
	var before: int = ally.character_data.defense
	PassiveEffectsSystem.recompute_faction([squire, ally] as Array[Unit])
	assert_eq(ally.character_data.defense, before)


func test_two_backbones_dont_add_up() -> void:
	_open_row(3)
	var strong := _unit(Enums.UnitFaction.ENEMY, 0, ["Backbone"])
	var ally := _unit(Enums.UnitFaction.ENEMY, 1)
	var weak := _unit(Enums.UnitFaction.ENEMY, 2, ["Backbone"])
	strong.character_data.base_defense += 6
	weak.character_data.base_defense += 3
	var before: int = ally.character_data.defense
	PassiveEffectsSystem.recompute_faction([strong, ally, weak] as Array[Unit])
	assert_eq(ally.character_data.defense, before + 6, "the stronger one gives")


func test_backbone_follows_a_displacement() -> void:
	_open_row(4)
	var squire := _unit(Enums.UnitFaction.ENEMY, 0, ["Backbone"])
	var ally := _unit(Enums.UnitFaction.ENEMY, 3)
	squire.character_data.base_defense += 6
	_track([], [squire, ally])
	var before: int = ally.character_data.defense
	await DisplacementSystem.swap_places(squire, _unit(Enums.UnitFaction.ENEMY, 2), MapPresenter.new())
	assert_eq(ally.character_data.defense, before + 6, "the swap put him beside the ally")


# =============================================================================
# DUTIFUL
# =============================================================================

## The squire (Dutiful, a range-2 counter move) at x=1, his ally at x=2, a foe at x=3.
func _dutiful_setup(squire_x: int = 1) -> Dictionary:
	_open_row(4)
	var squire := _unit(Enums.UnitFaction.ENEMY, squire_x, ["Dutiful"])
	squire.assigned_move = _poke(2)
	var ally := _unit(Enums.UnitFaction.ENEMY, 2)
	var foe := _unit(Enums.UnitFaction.PLAYER, 3)
	_track([foe], [squire, ally])
	return {"squire": squire, "ally": ally, "foe": foe}


func test_he_joins_an_allys_attack_on_a_foe_in_reach() -> void:
	var units := _dutiful_setup()
	var presenter := RecordingPresenter.new()
	await units.ally.execute_combat_sequence(units.foe, _poke(), presenter)
	var opens := presenter.beats_named("open")
	assert_eq(opens.size(), 2, "the ally's exchange, then his swing")
	assert_eq(opens[1].attacker, units.squire.unit_name)
	assert_eq(presenter.beats_named("callout").back().text, DutifulPassive.CALLOUT)
	assert_true(units.squire.reaction_swing_spent)
	assert_eq(units.squire.assigned_move.current_uses, 4)


func test_he_doesnt_join_once_his_swing_is_spent() -> void:
	var units := _dutiful_setup()
	units.squire.reaction_swing_spent = true
	var presenter := RecordingPresenter.new()
	await units.ally.execute_combat_sequence(units.foe, _poke(), presenter)
	assert_eq(presenter.beats_named("open").size(), 1)


func test_he_doesnt_join_against_a_foe_out_of_reach() -> void:
	var units := _dutiful_setup(0)
	units.squire.assigned_move = _poke(1)
	var presenter := RecordingPresenter.new()
	await units.ally.execute_combat_sequence(units.foe, _poke(), presenter)
	assert_eq(presenter.beats_named("open").size(), 1)


# =============================================================================
# EARNEST
# =============================================================================

## The squire (Earnest) at x=0, his ally at x=2, a foe at x=3.
func _earnest_setup() -> Dictionary:
	_open_row(4)
	var squire := _unit(Enums.UnitFaction.ENEMY, 0, ["Earnest"])
	var ally := _unit(Enums.UnitFaction.ENEMY, 2)
	var foe := _unit(Enums.UnitFaction.PLAYER, 3)
	_track([foe], [squire, ally])
	return {"squire": squire, "ally": ally, "foe": foe}


func test_he_trades_places_with_an_ally_and_takes_the_attack() -> void:
	var units := _earnest_setup()
	var squire: Unit = units.squire
	var ally: Unit = units.ally
	await units.foe.execute_combat_sequence(ally, _poke(), RecordingPresenter.new())
	assert_eq(squire.current_tile, GridManager.get_tile(2, 0))
	assert_eq(ally.current_tile, GridManager.get_tile(0, 0))
	assert_eq(GridManager.get_tile(2, 0).current_unit, squire, "occupancy moved too")
	assert_lt(squire.current_hp, squire.character_data.max_hp, "he took it")
	assert_eq(ally.current_hp, ally.character_data.max_hp)
	assert_true(squire.earnest_spent)


func test_earnest_steps_in_once_a_turn() -> void:
	var units := _earnest_setup()
	units.squire.earnest_spent = true
	assert_null(EarnestPassive.steps_in_for(units.foe, units.ally, _poke()))


func test_earnest_reaches_2_tiles() -> void:
	_open_row(5)
	var squire := _unit(Enums.UnitFaction.ENEMY, 0, ["Earnest"])
	var near := _unit(Enums.UnitFaction.ENEMY, 2)
	var far := _unit(Enums.UnitFaction.ENEMY, 3)
	var foe := _unit(Enums.UnitFaction.PLAYER, 4)
	assert_eq(EarnestPassive.steps_in_for(foe, near, _poke()), squire)
	assert_null(EarnestPassive.steps_in_for(foe, far, _poke()))


func test_earnest_answers_only_a_foes_attack() -> void:
	var units := _earnest_setup()
	assert_null(EarnestPassive.steps_in_for(units.ally, units.ally, _poke()), "not for itself")
	units.squire.faction = Enums.UnitFaction.PLAYER
	assert_null(EarnestPassive.steps_in_for(units.foe, units.ally, _poke()), "not for a foe")


func test_a_swap_slides_both_units_tile_by_tile() -> void:
	_open_row(3)
	var first := _unit(Enums.UnitFaction.ENEMY, 0)
	var second := _unit(Enums.UnitFaction.ENEMY, 2)
	var presenter := RecordingPresenter.new()
	await DisplacementSystem.swap_places(first, second, presenter)
	assert_eq(first.current_tile, GridManager.get_tile(2, 0))
	assert_eq(second.current_tile, GridManager.get_tile(0, 0))
	var paths: Array = DisplacementSystem._steps_between(GridManager.get_tile(0, 0), GridManager.get_tile(2, 0))
	assert_eq(paths, [GridManager.get_tile(1, 0), GridManager.get_tile(2, 0)])


# =============================================================================
# VIGIL
# =============================================================================

func test_vigil_is_a_watch_cast_that_puts_him_on_watch() -> void:
	_open_row(1)
	var squire := _unit(Enums.UnitFaction.ENEMY, 0)
	var vigil := MoveData.get_move("Vigil")
	assert_true(vigil.keeps_watch, "casting it keeps the assigned move")
	await squire.execute_combat_sequence(squire, vigil, RecordingPresenter.new())
	assert_eq(StatusEffectSystem.get_effect_stacks(squire, "VIGIL"), 1)


## The squire on watch at x=0 with a range-2 move, a foe that walked to x=2.
func _vigil_setup(watch_range: int = 2) -> Dictionary:
	_open_row(4)
	var squire := _unit(Enums.UnitFaction.ENEMY, 0)
	squire.assigned_move = _poke(watch_range)
	StatusEffectSystem.apply_status_effect_by_name(squire, squire, "VIGIL", 1)
	var foe := _unit(Enums.UnitFaction.PLAYER, 2)
	_track([foe], [squire])
	return {"squire": squire, "foe": foe}


func test_a_foe_that_walks_into_reach_takes_his_swing_first() -> void:
	var units := _vigil_setup()
	var presenter := RecordingPresenter.new()
	await VigilWatch.answer_approach(units.foe, presenter)
	assert_lt(units.foe.current_hp, units.foe.character_data.max_hp)
	assert_eq(presenter.beats_named("callout").back().text, VigilWatch.CALLOUT)
	assert_eq(StatusEffectSystem.get_effect_stacks(units.squire, "VIGIL"), 0, "he stands down")


func test_vigil_lets_a_foe_out_of_reach_be() -> void:
	var units := _vigil_setup(1)
	var presenter := RecordingPresenter.new()
	await VigilWatch.answer_approach(units.foe, presenter)
	assert_eq(units.foe.current_hp, units.foe.character_data.max_hp)
	assert_eq(StatusEffectSystem.get_effect_stacks(units.squire, "VIGIL"), 1, "still on watch")


func test_without_vigil_no_one_is_watching() -> void:
	var units := _vigil_setup()
	StatusEffectSystem.remove_status_effect(units.squire, "VIGIL")
	assert_null(VigilWatch.watcher_for(units.foe))


# =============================================================================
# THE WHOLE KIT
# =============================================================================

func test_the_ogre_squire_is_live_on_his_schedule() -> void:
	for passive_name: String in ["Runt", "Dutiful", "Underdog", "Earnest", "Backbone"]:
		assert_eq(PassiveRegistry.name_of(PassiveRegistry.get_handler(passive_name)), passive_name)
		assert_true(PassiveData.get_passive(passive_name) != null, "%s has a passives.json entry" % passive_name)
	assert_false(Learnset.live_schedule("ogre_squire").is_empty(),
			"every move and passive on the Ogre Squire schedule is built")
