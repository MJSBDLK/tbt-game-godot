## The Bandit's kit past batch 1: Boot Knife (a hit frees the user from Rooted),
## Sadist, Uncouth, Splurge (with BROKE) and Swagger. Specs in
## data/design/moves-and-passives.md.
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


func _open_row(width: int) -> void:
	for x: int in range(width):
		var tile := Tile.new()
		var sprite := Sprite2D.new()
		sprite.name = "Sprite2D"
		tile.add_child(sprite)
		add_child_autofree(tile)
		tile.grid_x = x
		tile.grid_y = 0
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


func _poke(accuracy: int) -> Move:
	var move := Move.new()
	move.move_name = "Test Poke"
	move.base_power = 6
	move.accuracy = accuracy
	move.attack_range = 1
	move.max_uses = 5
	move.current_uses = 5
	move.damage_type = Enums.DamageType.PHYSICAL
	return move


func _stacks(unit: Unit, effect_type_name: String) -> int:
	return StatusEffectSystem.get_effect_stacks(unit, effect_type_name)


# =============================================================================
# BOOT KNIFE
# =============================================================================

func _boot_knife(accuracy: int) -> Move:
	var move := MoveData.get_move("Boot Knife")
	move.accuracy = accuracy
	return move


func test_a_boot_knife_hit_frees_the_user_from_rooted() -> void:
	_open_row(3)
	var bandit := _unit(Enums.UnitFaction.ENEMY, 0)
	var foe := _unit(Enums.UnitFaction.PLAYER, 2)
	StatusEffectSystem.apply_status_effect_by_name(foe, bandit, "ROOTED", 1)
	await bandit.execute_combat_sequence(foe, _boot_knife(500), RecordingPresenter.new())
	assert_lt(foe.current_hp, foe.character_data.max_hp, "the knife landed")
	assert_eq(_stacks(bandit, "ROOTED"), 0)


func test_a_boot_knife_miss_leaves_him_rooted() -> void:
	_open_row(3)
	var bandit := _unit(Enums.UnitFaction.ENEMY, 0)
	var foe := _unit(Enums.UnitFaction.PLAYER, 2)
	StatusEffectSystem.apply_status_effect_by_name(foe, bandit, "ROOTED", 1)
	await bandit.execute_combat_sequence(foe, _boot_knife(-500), RecordingPresenter.new())
	assert_eq(_stacks(bandit, "ROOTED"), 1)


# =============================================================================
# SADIST
# =============================================================================

func test_sadist_shocks_the_foes_beside_a_fallen_one() -> void:
	_open_row(7)
	var owner := _unit(Enums.UnitFaction.PLAYER, 0, ["Sadist"])
	var fallen := _unit(Enums.UnitFaction.ENEMY, 3)
	var near := _unit(Enums.UnitFaction.ENEMY, 5)
	var far := _unit(Enums.UnitFaction.ENEMY, 6)
	fallen.current_hp = 0
	PassiveRegistry.get_handler("Sadist").on_foe_defeated(owner, fallen, owner)
	assert_eq(_stacks(near, "SHOCKED"), 1, "2 tiles from where it fell")
	assert_eq(_stacks(far, "SHOCKED"), 0, "3 tiles is past it")
	assert_eq(_stacks(owner, "SHOCKED"), 0, "his own side is spared")


func test_sadist_ignores_a_fall_beyond_3_tiles() -> void:
	_open_row(7)
	var owner := _unit(Enums.UnitFaction.PLAYER, 0, ["Sadist"])
	var fallen := _unit(Enums.UnitFaction.ENEMY, 4)
	var near := _unit(Enums.UnitFaction.ENEMY, 5)
	fallen.current_hp = 0
	PassiveRegistry.get_handler("Sadist").on_foe_defeated(owner, fallen, owner)
	assert_eq(_stacks(near, "SHOCKED"), 0)


# =============================================================================
# UNCOUTH
# =============================================================================

func test_uncouth_costs_its_neighbours_10_accuracy_friend_or_foe() -> void:
	_open_row(3)
	var bandit := _unit(Enums.UnitFaction.ENEMY, 0, ["Uncouth"])
	var ally := _unit(Enums.UnitFaction.ENEMY, 1)
	var foe := _unit(Enums.UnitFaction.PLAYER, 2)
	var crowded: int = DamageCalculator.hit_chance_pct(ally, foe, _poke(50))
	bandit.character_data.equipped_passives = []
	assert_eq(DamageCalculator.hit_chance_pct(ally, foe, _poke(50)), crowded + 10)


func test_uncouth_doesnt_drag_down_its_owner() -> void:
	_open_row(2)
	var bandit := _unit(Enums.UnitFaction.ENEMY, 0, ["Uncouth"])
	_unit(Enums.UnitFaction.PLAYER, 1)
	assert_false(UncouthPassive.drags_down(bandit))


# =============================================================================
# SPLURGE AND BROKE
# =============================================================================

func test_splurge_crits_triple() -> void:
	_open_row(2)
	var bandit := _unit(Enums.UnitFaction.ENEMY, 0, ["Splurge"])
	var foe := _unit(Enums.UnitFaction.PLAYER, 1)
	var ctx := CombatHitContext.new()
	ctx.attacker = bandit
	ctx.defender = foe
	ctx.move = _poke(100)
	ctx.damage = 10
	bandit.pending_crit = true
	CritEffect.new().modify_damage(ctx)
	assert_eq(ctx.damage, 30)


func test_a_splurge_crit_leaves_him_broke_until_his_next_attack_is_over() -> void:
	_open_row(2)
	var bandit := _unit(Enums.UnitFaction.ENEMY, 0, ["Splurge"])
	var foe := _unit(Enums.UnitFaction.PLAYER, 1)
	bandit.pending_crit = true
	await bandit.execute_combat_sequence(foe, _poke(500), RecordingPresenter.new())
	assert_eq(_stacks(bandit, "BROKE"), 1, "the crit's own attack doesn't spend it")
	await bandit.execute_combat_sequence(foe, _poke(500), RecordingPresenter.new())
	assert_eq(_stacks(bandit, "BROKE"), 0, "spent by the next attack")


func test_broke_halves_its_holders_damage() -> void:
	_open_row(2)
	var bandit := _unit(Enums.UnitFaction.ENEMY, 0)
	var foe := _unit(Enums.UnitFaction.PLAYER, 1)
	var move := _poke(100)
	move.base_power = 40
	var full: int = DamageCalculator.calculate_damage(bandit, foe, move)
	StatusEffectSystem.apply_status_effect_by_name(bandit, bandit, "BROKE", 1)
	assert_almost_eq(DamageCalculator.calculate_damage(bandit, foe, move), full / 2, 1)


# =============================================================================
# SWAGGER
# =============================================================================

func test_swagger_starts_the_battle_rallied() -> void:
	_open_row(1)
	var bandit := _unit(Enums.UnitFaction.ENEMY, 0, ["Swagger"])
	PassiveRegistry.get_handler("Swagger").at_battle_start(bandit)
	assert_eq(_stacks(bandit, "RALLIED"), 4)


func test_the_first_hit_knocks_swagger_off_once() -> void:
	_open_row(2)
	var bandit := _unit(Enums.UnitFaction.ENEMY, 0, ["Swagger"])
	var foe := _unit(Enums.UnitFaction.PLAYER, 1)
	var swagger := PassiveRegistry.get_handler("Swagger")
	swagger.at_battle_start(bandit)
	swagger.after_attacked(bandit, foe, _poke(100), null)
	assert_eq(_stacks(bandit, "RALLIED"), 0)
	StatusEffectSystem.apply_status_effect_by_name(foe, bandit, "RALLIED", 2)
	swagger.after_attacked(bandit, foe, _poke(100), null)
	assert_eq(_stacks(bandit, "RALLIED"), 2, "an ally's Rally later stays")


# =============================================================================
# THE WHOLE KIT
# =============================================================================

func test_the_bandit_is_live_on_his_schedule() -> void:
	for passive_name: String in ["Sadist", "Uncouth", "Splurge", "Swagger"]:
		assert_eq(PassiveRegistry.name_of(PassiveRegistry.get_handler(passive_name)), passive_name)
		assert_true(PassiveData.get_passive(passive_name) != null, "%s has a passives.json entry" % passive_name)
	assert_false(Learnset.live_schedule("bandit").is_empty(),
			"every move and passive on the Bandit schedule is built")
