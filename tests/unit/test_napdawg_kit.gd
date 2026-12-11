## Napdawg's kit: Entourage, Blame and Dread, and the moves Favor (give),
## Upheaval (a self-cast area status that skips the caster), Decimate (one
## picked, the rest Rallied) and Retreat (swap at range). Specs in
## data/design/moves-and-passives.md.
##
## Napdawg fields on the ENEMY side, as in the demo: a player-side kill could
## level him up, and the level-up panel waits for a press that never comes.
extends GutTest


const UNIT_SCENE: String = "res://scenes/battle/unit.tscn"
const GRUNT_PATH: String = "res://data/characters/grunt.json"


func before_each() -> void:
	GridManager.clear_grid()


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


func _unit(faction: Enums.UnitFaction, x: int, passives: Array = []) -> Unit:
	var unit: Unit = (load(UNIT_SCENE) as PackedScene).instantiate() as Unit
	unit.character_json_path = GRUNT_PATH
	unit.faction = faction
	add_child_autofree(unit)
	unit.initialize(GridManager.get_tile(x, 0))
	unit.character_data.equipped_passives = passives
	unit.assigned_move = null
	unit.character_data.base_max_hp += 80
	unit.current_hp = unit.character_data.max_hp
	return unit


func _poke(attack_range: int = 1) -> Move:
	var move := Move.new()
	move.move_name = "Test Poke"
	move.base_power = 6
	move.accuracy = 500
	move.attack_range = attack_range
	move.max_uses = 5
	move.current_uses = 5
	move.damage_type = Enums.DamageType.PHYSICAL
	return move


func _stacks(unit: Unit, effect_type_name: String) -> int:
	return StatusEffectSystem.get_effect_stacks(unit, effect_type_name)


func _hurt(unit: Unit) -> bool:
	return unit.current_hp < unit.character_data.max_hp


# =============================================================================
# ENTOURAGE
# =============================================================================

func test_an_attack_on_him_hits_the_ally_beside_him() -> void:
	_open_row(4)
	var napdawg := _unit(Enums.UnitFaction.ENEMY, 1, ["Entourage"])
	var man := _unit(Enums.UnitFaction.ENEMY, 0)
	var foe := _unit(Enums.UnitFaction.PLAYER, 3)
	await foe.execute_combat_sequence(napdawg, _poke(2), RecordingPresenter.new())
	assert_true(_hurt(man), "his man took it")
	assert_false(_hurt(napdawg))


func test_entourage_picks_the_man_nearest_the_attacker() -> void:
	_open_row(6)
	var far_man := _unit(Enums.UnitFaction.ENEMY, 0)
	var napdawg := _unit(Enums.UnitFaction.ENEMY, 1, ["Entourage"])
	var near_man := _unit(Enums.UnitFaction.ENEMY, 2)
	var foe := _unit(Enums.UnitFaction.PLAYER, 5)
	assert_eq(MoveTargeting.resolve_actual_target(foe, napdawg, _poke(4)), near_man)
	assert_ne(MoveTargeting.resolve_actual_target(foe, napdawg, _poke(4)), far_man)


func test_area_moves_get_through_entourage() -> void:
	_open_row(4)
	var napdawg := _unit(Enums.UnitFaction.ENEMY, 1, ["Entourage"])
	_unit(Enums.UnitFaction.ENEMY, 0)
	var foe := _unit(Enums.UnitFaction.PLAYER, 3)
	var burst := _poke(2)
	burst.area = MoveData.get_move("Subversion").area
	assert_eq(MoveTargeting.resolve_actual_target(foe, napdawg, burst), napdawg)


func test_alone_he_takes_it_himself() -> void:
	_open_row(4)
	var napdawg := _unit(Enums.UnitFaction.ENEMY, 1, ["Entourage"])
	var foe := _unit(Enums.UnitFaction.PLAYER, 3)
	assert_eq(MoveTargeting.resolve_actual_target(foe, napdawg, _poke(2)), napdawg)


# =============================================================================
# BLAME
# =============================================================================

func test_a_foes_debuff_lands_on_the_man_beside_him() -> void:
	_open_row(4)
	var napdawg := _unit(Enums.UnitFaction.ENEMY, 1, ["Blame"])
	var man := _unit(Enums.UnitFaction.ENEMY, 0)
	var foe := _unit(Enums.UnitFaction.PLAYER, 3)
	assert_true(StatusEffectSystem.apply_status_effect_by_name(foe, napdawg, "SHOCKED", 2))
	assert_eq(_stacks(napdawg, "SHOCKED"), 0)
	assert_eq(_stacks(man, "SHOCKED"), 2)


func test_blame_leaves_his_own_sides_debuffs_and_any_buff_alone() -> void:
	_open_row(4)
	var napdawg := _unit(Enums.UnitFaction.ENEMY, 1, ["Blame"])
	var man := _unit(Enums.UnitFaction.ENEMY, 0)
	var foe := _unit(Enums.UnitFaction.PLAYER, 3)
	StatusEffectSystem.apply_status_effect_by_name(man, napdawg, "SHOCKED", 2)
	assert_eq(_stacks(napdawg, "SHOCKED"), 2, "from his own side, it's his")
	StatusEffectSystem.apply_status_effect_by_name(foe, napdawg, "RALLIED", 2)
	assert_eq(_stacks(man, "RALLIED"), 0, "a buff isn't blamed on anyone")


func test_with_no_one_to_blame_he_takes_it() -> void:
	_open_row(4)
	var napdawg := _unit(Enums.UnitFaction.ENEMY, 1, ["Blame"])
	var foe := _unit(Enums.UnitFaction.PLAYER, 3)
	StatusEffectSystem.apply_status_effect_by_name(foe, napdawg, "SHOCKED", 2)
	assert_eq(_stacks(napdawg, "SHOCKED"), 2)


# =============================================================================
# DREAD
# =============================================================================

func test_his_allies_within_2_tiles_count_as_brave() -> void:
	_open_row(4)
	var napdawg := _unit(Enums.UnitFaction.ENEMY, 0, ["Dread"])
	var near := _unit(Enums.UnitFaction.ENEMY, 2)
	var far := _unit(Enums.UnitFaction.ENEMY, 3)
	var foe := _unit(Enums.UnitFaction.PLAYER, 1)
	assert_true(CombatPredicates.is_brave(near))
	assert_false(CombatPredicates.is_brave(far), "3 tiles is past it")
	assert_false(CombatPredicates.is_brave(foe), "his foes still fear their own")
	assert_false(CombatPredicates.is_brave(napdawg), "Dread isn't courage for himself")


# =============================================================================
# FAVOR
# =============================================================================

func test_favor_hands_his_buff_to_an_ally() -> void:
	_open_row(3)
	var napdawg := _unit(Enums.UnitFaction.ENEMY, 0)
	var champion := _unit(Enums.UnitFaction.ENEMY, 2)
	StatusEffectSystem.apply_status_effect_by_name(napdawg, napdawg, "RALLIED", 3)
	await napdawg.execute_combat_sequence(champion, MoveData.get_move("Favor"), RecordingPresenter.new())
	assert_eq(_stacks(champion, "RALLIED"), 3, "stacks and all")
	assert_eq(_stacks(napdawg, "RALLIED"), 0)


func test_favor_needs_a_buff_to_give() -> void:
	_open_row(3)
	var napdawg := _unit(Enums.UnitFaction.ENEMY, 0)
	var champion := _unit(Enums.UnitFaction.ENEMY, 2)
	var favor := MoveData.get_move("Favor")
	assert_false(MoveTargeting.is_valid_target(champion, napdawg, favor))
	StatusEffectSystem.apply_status_effect_by_name(napdawg, napdawg, "RALLIED", 3)
	assert_true(MoveTargeting.is_valid_target(champion, napdawg, favor))


# =============================================================================
# RETREAT
# =============================================================================

func test_retreat_swaps_him_with_an_ally_3_tiles_away() -> void:
	_open_row(4)
	var napdawg := _unit(Enums.UnitFaction.ENEMY, 0)
	var man := _unit(Enums.UnitFaction.ENEMY, 3)
	var retreat := MoveData.get_move("Retreat")
	assert_true(MoveTargeting.can_target(napdawg, man, retreat))
	await napdawg.execute_combat_sequence(man, retreat, RecordingPresenter.new())
	assert_eq(napdawg.current_tile, GridManager.get_tile(3, 0))
	assert_eq(man.current_tile, GridManager.get_tile(0, 0))


# =============================================================================
# UPHEAVAL
# =============================================================================

func test_upheaval_roots_the_foes_within_2_tiles_but_not_him() -> void:
	_open_row(4)
	var napdawg := _unit(Enums.UnitFaction.ENEMY, 0)
	var near := _unit(Enums.UnitFaction.PLAYER, 2)
	var far := _unit(Enums.UnitFaction.PLAYER, 3)
	await napdawg.execute_combat_sequence(napdawg, MoveData.get_move("Upheaval"), RecordingPresenter.new())
	assert_eq(_stacks(near, "ROOTED"), 1)
	assert_eq(_stacks(far, "ROOTED"), 0)
	assert_eq(_stacks(napdawg, "ROOTED"), 0, "the ground rises around him, not under him")


func test_an_area_status_is_no_self_payload_but_lanterns_still_is() -> void:
	assert_false(CombatExchange.self_cast_has_self_payload(MoveData.get_move("Upheaval")))
	assert_true(CombatExchange.self_cast_has_self_payload(MoveData.get_move("Lantern")))


# =============================================================================
# DECIMATE
# =============================================================================

func test_decimate_punishes_one_and_rallies_the_rest() -> void:
	_open_row(4)
	var napdawg := _unit(Enums.UnitFaction.ENEMY, 0)
	var men: Array[Unit] = [_unit(Enums.UnitFaction.ENEMY, 1), _unit(Enums.UnitFaction.ENEMY, 2)]
	await napdawg.execute_combat_sequence(napdawg, MoveData.get_move("Decimate"), RecordingPresenter.new())
	var punished: Array[Unit] = men.filter(func(man: Unit) -> bool: return _hurt(man))
	assert_eq(punished.size(), 1, "one picked")
	var picked: Unit = punished[0]
	assert_eq(picked.character_data.max_hp - picked.current_hp, ceili(picked.character_data.max_hp * 0.25))
	assert_eq(_stacks(picked, "RALLIED"), 0)
	var spared: Unit = men[0] if picked == men[1] else men[1]
	assert_eq(_stacks(spared, "RALLIED"), 3)
	assert_eq(_stacks(napdawg, "RALLIED"), 0, "he doesn't rally himself")


func test_decimate_can_drop_the_one_it_picks() -> void:
	_open_row(2)
	var napdawg := _unit(Enums.UnitFaction.ENEMY, 0)
	var man := _unit(Enums.UnitFaction.ENEMY, 1)
	man.current_hp = 1
	await napdawg.execute_combat_sequence(napdawg, MoveData.get_move("Decimate"), RecordingPresenter.new())
	assert_true(man.is_defeated())


# =============================================================================
# THE WHOLE KIT
# =============================================================================

func test_napdawg_is_live_on_his_schedule() -> void:
	for passive_name: String in ["Entourage", "Blame", "Dread"]:
		assert_eq(PassiveRegistry.name_of(PassiveRegistry.get_handler(passive_name)), passive_name)
		assert_true(PassiveData.get_passive(passive_name) != null, "%s has a passives.json entry" % passive_name)
	assert_false(Learnset.live_schedule("napdawg").is_empty(),
			"every move and passive on Napdawg's schedule is built")
