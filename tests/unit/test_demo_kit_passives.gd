## The demo cast's passives: Fight Dirty, Level Head, Ruthless, Discipline,
## Footwork (Ma'am), Airborne, Thrill (Pica), Salty, Cutthroat, Greed (Bandit),
## Studied, Petulant (Napdawg) and Pious (Ogre Squire). Fieldcraft is pure math
## in test_terrain_combat. Specs in data/design/moves-and-passives.md.
##
## Passive owners that swing field on the ENEMY side: a player-side kill could
## level them up, and the level-up panel waits for a press that never comes.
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


func _poke(accuracy: int, damage_type: Enums.DamageType = Enums.DamageType.PHYSICAL) -> Move:
	var move := Move.new()
	move.move_name = "Test Poke"
	move.base_power = 1
	move.accuracy = accuracy
	move.attack_range = 1
	move.max_uses = 5
	move.current_uses = 5
	move.damage_type = damage_type
	return move


func _damage_after(handler_name: String, attacker: Unit, defender: Unit, move: Move) -> int:
	var ctx := CombatHitContext.new()
	ctx.attacker = attacker
	ctx.defender = defender
	ctx.move = move
	ctx.damage = 40
	PassiveRegistry.get_handler(handler_name).modify_damage(ctx)
	return ctx.damage


func _stacks(unit: Unit, effect_type_name: String) -> int:
	return StatusEffectSystem.get_effect_stacks(unit, effect_type_name)


func _wound(unit: Unit) -> void:
	unit.current_hp = unit.character_data.max_hp / 2 - 1


# =============================================================================
# DAMAGE
# =============================================================================

func test_fight_dirty_hits_a_debuffed_foe_half_again_with_physical_moves() -> void:
	_open_row(2)
	var owner := _unit(Enums.UnitFaction.ENEMY, 0, ["Fight Dirty"])
	var foe := _unit(Enums.UnitFaction.PLAYER, 1)
	assert_eq(_damage_after("Fight Dirty", owner, foe, _poke(100)), 40, "no debuff yet")
	StatusEffectSystem.apply_status_effect_by_name(owner, foe, "VULNERABLE", 1)
	assert_eq(_damage_after("Fight Dirty", owner, foe, _poke(100)), 60)
	assert_eq(_damage_after("Fight Dirty", owner, foe, _poke(100, Enums.DamageType.SPECIAL)), 40,
			"physical hits only")


func test_cutthroat_hits_a_foe_below_half_a_quarter_harder() -> void:
	_open_row(2)
	var owner := _unit(Enums.UnitFaction.ENEMY, 0, ["Cutthroat"])
	var foe := _unit(Enums.UnitFaction.PLAYER, 1)
	assert_eq(_damage_after("Cutthroat", owner, foe, _poke(100)), 40)
	_wound(foe)
	assert_eq(_damage_after("Cutthroat", owner, foe, _poke(100)), 50)


func test_pious_resists_a_resisted_occult_hit_again() -> void:
	_open_row(2)
	var occultist := _unit(Enums.UnitFaction.ENEMY, 0)
	var owner := _unit(Enums.UnitFaction.PLAYER, 1, ["Pious"])
	var resisting := Enums.ElementalType.NONE
	for type: int in Enums.ElementalType.values():
		var multiplier: float = TypeChartManager.get_type_effectiveness(Enums.ElementalType.OCCULT, type)
		if multiplier > 0.0 and multiplier < 1.0:
			resisting = type
			break
	assert_ne(resisting, Enums.ElementalType.NONE, "some type resists Occult")
	owner.character_data.primary_type = resisting
	owner.character_data.secondary_type = Enums.ElementalType.NONE
	var hex := _poke(100, Enums.DamageType.SPECIAL)
	hex.element_type = Enums.ElementalType.OCCULT
	var multiplier: float = DamageCalculator.get_type_effectiveness(occultist, owner, hex)
	assert_eq(_damage_after("Pious", occultist, owner, hex), roundi(40 * multiplier))
	hex.element_type = Enums.ElementalType.SIMPLE
	assert_eq(_damage_after("Pious", occultist, owner, hex), 40, "Occult only")


# =============================================================================
# ACCURACY
# =============================================================================

func test_ruthless_cant_miss_a_foe_below_half() -> void:
	_open_row(2)
	var owner := _unit(Enums.UnitFaction.ENEMY, 0, ["Ruthless"])
	var foe := _unit(Enums.UnitFaction.PLAYER, 1)
	var wild := _poke(20)
	assert_lt(DamageCalculator.hit_chance_pct(owner, foe, wild), 100)
	_wound(foe)
	StatusEffectSystem.apply_status_effect_by_name(foe, foe, "SLIPPERY", 1)
	assert_eq(DamageCalculator.hit_chance_pct(owner, foe, wild), 100, "even through Slippery")


func test_studied_cant_miss_a_weakness() -> void:
	_open_row(2)
	var owner := _unit(Enums.UnitFaction.ENEMY, 0, ["Studied"])
	var foe := _unit(Enums.UnitFaction.PLAYER, 1)
	var wild := _poke(20)
	var weakness := -1
	for element: int in Enums.ElementalType.values():
		wild.element_type = element
		if DamageCalculator.get_type_effectiveness(owner, foe, wild) > 1.0:
			weakness = element
			break
	assert_ne(weakness, -1, "the Grunt has a weakness")
	assert_eq(DamageCalculator.hit_chance_pct(owner, foe, wild), 100)
	wild.element_type = Enums.ElementalType.NONE
	assert_lt(DamageCalculator.hit_chance_pct(owner, foe, wild), 100, "a neutral hit can still miss")


# =============================================================================
# STATUSES
# =============================================================================

func test_airborne_cant_be_rooted() -> void:
	_open_row(1)
	var owner := _unit(Enums.UnitFaction.PLAYER, 0, ["Airborne"])
	assert_false(StatusEffectSystem.apply_status_effect_by_name(owner, owner, "ROOTED", 1))
	assert_eq(_stacks(owner, "ROOTED"), 0)
	assert_true(StatusEffectSystem.apply_status_effect_by_name(owner, owner, "BURN", 1), "only Rooted")


func test_level_head_cant_be_challenged_or_shocked() -> void:
	_open_row(1)
	var owner := _unit(Enums.UnitFaction.PLAYER, 0, ["Level Head"])
	assert_false(StatusEffectSystem.apply_status_effect_by_name(owner, owner, "CHALLENGED", 1))
	assert_false(StatusEffectSystem.apply_status_effect_by_name(owner, owner, "SHOCKED", 1))
	assert_true(StatusEffectSystem.apply_status_effect_by_name(owner, owner, "ROOTED", 1))


func test_discipline_keeps_allies_within_two_tiles_from_being_challenged() -> void:
	_open_row(5)
	var owner := _unit(Enums.UnitFaction.PLAYER, 0, ["Discipline"])
	var near := _unit(Enums.UnitFaction.PLAYER, 2)
	var far := _unit(Enums.UnitFaction.PLAYER, 3)
	var foe := _unit(Enums.UnitFaction.ENEMY, 4)
	assert_false(StatusEffectSystem.apply_status_effect_by_name(foe, near, "CHALLENGED", 1))
	assert_true(StatusEffectSystem.apply_status_effect_by_name(foe, far, "CHALLENGED", 1), "3 tiles is past her reach")
	assert_true(StatusEffectSystem.apply_status_effect_by_name(foe, owner, "CHALLENGED", 1), "she isn't covered herself")
	assert_true(StatusEffectSystem.apply_status_effect_by_name(foe, near, "SHOCKED", 1), "only Challenged")


func test_the_shield_scan_reaches_every_shield() -> void:
	assert_true(DisciplinePassive.REACH_TILES <= StatusEffectSystem.ALLY_SHIELD_SCAN_TILES,
			"a shield wider than the scan is never asked")


func test_a_void_locked_resistance_lets_the_status_through() -> void:
	_open_row(1)
	var owner := _unit(Enums.UnitFaction.PLAYER, 0, ["Airborne"])
	var void_lock := StatusEffect.new()
	void_lock.effect_type_name = "VOID"
	void_lock.stacks = 1
	void_lock.locked_slots = [{"kind": StatusEffect.SLOT_PASSIVE, "index": 0}] as Array[Dictionary]
	owner.active_status_effects = [void_lock]
	# VOID fills the one debuff slot, so Rooted has to replace it to land at all.
	assert_true(StatusEffectSystem.apply_status_effect_by_name(owner, owner, "ROOTED", 1, true))


# =============================================================================
# MOVEMENT
# =============================================================================

func test_thrill_runs_two_farther_with_two_foes_next_to_it() -> void:
	_open_row(3)
	var owner := _unit(Enums.UnitFaction.PLAYER, 1, ["Thrill"])
	var base: int = owner.max_movement_range
	_unit(Enums.UnitFaction.ENEMY, 0)
	assert_eq(owner.max_movement_range, base, "one foe isn't enough")
	_unit(Enums.UnitFaction.ENEMY, 2)
	assert_eq(owner.max_movement_range, base + 2 * Unit.MOVEMENT_SCALE)


# =============================================================================
# MISSES AND KILLS (a real exchange)
# =============================================================================

func test_salty_banks_a_crit_on_a_miss() -> void:
	_open_row(2)
	var owner := _unit(Enums.UnitFaction.ENEMY, 0, ["Salty"])
	var foe := _unit(Enums.UnitFaction.PLAYER, 1)
	await owner.execute_combat_sequence(foe, _poke(-500), RecordingPresenter.new())
	assert_eq(foe.current_hp, foe.character_data.max_hp, "the swing missed")
	assert_true(owner.pending_crit)


func test_salty_banks_nothing_on_a_hit() -> void:
	_open_row(2)
	var owner := _unit(Enums.UnitFaction.ENEMY, 0, ["Salty"])
	var foe := _unit(Enums.UnitFaction.PLAYER, 1)
	await owner.execute_combat_sequence(foe, _poke(500), RecordingPresenter.new())
	assert_false(owner.pending_crit)


func test_petulant_shocks_an_ally_next_to_it_after_a_miss() -> void:
	_open_row(3)
	var ally := _unit(Enums.UnitFaction.ENEMY, 0)
	var owner := _unit(Enums.UnitFaction.ENEMY, 1, ["Petulant"])
	var foe := _unit(Enums.UnitFaction.PLAYER, 2)
	await owner.execute_combat_sequence(foe, _poke(-500), RecordingPresenter.new())
	assert_eq(_stacks(ally, "SHOCKED"), 1)
	assert_eq(_stacks(foe, "SHOCKED"), 0, "an ally, never the foe")


func test_footwork_steps_back_from_a_missed_melee_swing() -> void:
	_open_row(3)
	var foe := _unit(Enums.UnitFaction.ENEMY, 0)
	var owner := _unit(Enums.UnitFaction.PLAYER, 1, ["Footwork"])
	await foe.execute_combat_sequence(owner, _poke(-500), RecordingPresenter.new())
	assert_eq(owner.current_tile, GridManager.get_tile(2, 0), "one tile straight back")


func test_footwork_holds_its_ground_when_its_own_attack_is_countered() -> void:
	_open_row(3)
	var owner := _unit(Enums.UnitFaction.ENEMY, 1, ["Footwork"])
	var foe := _unit(Enums.UnitFaction.PLAYER, 0)
	foe.assigned_move = _poke(-500)
	await owner.execute_combat_sequence(foe, _poke(500), RecordingPresenter.new())
	assert_lt(foe.current_hp, foe.character_data.max_hp, "her swing landed")
	assert_eq(owner.current_tile, GridManager.get_tile(1, 0), "a missed counter isn't a dodge")


func test_greed_takes_the_fallen_foes_buff() -> void:
	_open_row(2)
	var owner := _unit(Enums.UnitFaction.ENEMY, 0, ["Greed"])
	var foe := _unit(Enums.UnitFaction.PLAYER, 1)
	StatusEffectSystem.apply_status_effect_by_name(foe, foe, "RALLIED", 2)
	foe.current_hp = 1
	await owner.execute_combat_sequence(foe, _poke(500), RecordingPresenter.new())
	assert_true(foe.is_defeated())
	assert_eq(_stacks(owner, "RALLIED"), 2, "stacks and all")


func test_every_new_passive_is_registered() -> void:
	for passive_name: String in ["Fight Dirty", "Level Head", "Ruthless", "Airborne", "Thrill",
			"Salty", "Cutthroat", "Greed", "Studied", "Petulant", "Pious", "Discipline",
			"Footwork", "Fieldcraft"]:
		assert_not_null(PassiveRegistry.get_handler(passive_name), passive_name)
		assert_eq(PassiveRegistry.name_of(PassiveRegistry.get_handler(passive_name)), passive_name)
		assert_true(PassiveData.get_passive(passive_name) != null, "%s has a passives.json entry" % passive_name)


func test_maam_is_live_on_her_schedule() -> void:
	assert_false(Learnset.live_schedule("maam").is_empty(),
			"every move and passive on the Skulk schedule is built")
