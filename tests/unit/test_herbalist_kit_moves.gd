## The Herbalist kit's moves (the Goblin Healer), read from the real move bank:
## the poison flasks (Lob, Fumes), his Monster claws (Scratch, Mob), the casts
## (Poultice, Tonic, Charm, Splash, Cure-All, Antidote) and Jagged Blade, which
## the Bandit learns too. Charm's ward is the WARDED buff
## (StatusEffectSystem.apply_status_effect_by_name spends it).
extends GutTest


const UNIT_SCENE: String = "res://scenes/battle/unit.tscn"
const SPACEMAN_PATH: String = "res://data/characters/spaceman.json"
const GRUNT_PATH: String = "res://data/characters/grunt.json"


func before_each() -> void:
	GridManager.clear_grid()


func after_all() -> void:
	GridManager.clear_grid()


func _open_grid(width: int, height: int = 1) -> void:
	for x: int in range(width):
		for y: int in range(height):
			var tile := Tile.new()
			var sprite := Sprite2D.new()
			sprite.name = "Sprite2D"
			tile.add_child(sprite)
			add_child_autofree(tile)
			tile.grid_x = x
			tile.grid_y = y
			tile.terrain_type_name = "Plains"
			GridManager.register_tile(tile)


## A sturdy unit (100 HP more than its sheet) so no test ends in a fall.
func _scene_unit(json_path: String, faction: Enums.UnitFaction, x: int, y: int = 0) -> Unit:
	var unit: Unit = (load(UNIT_SCENE) as PackedScene).instantiate() as Unit
	unit.character_json_path = json_path
	unit.faction = faction
	add_child_autofree(unit)
	unit.initialize(GridManager.get_tile(x, y))
	unit.character_data.equipped_passives = []
	unit.assigned_move = null
	unit.character_data.base_max_hp += 100
	unit.current_hp = unit.character_data.max_hp
	return unit


## The bank's move with its rolls pinned: always hits, its status always lands.
func _sure(move_name: String) -> Move:
	var move := MoveData.get_move(move_name)
	move.accuracy = 500
	move.status_effect_chance = 1.0
	return move


func _x(unit: Unit) -> int:
	return unit.current_tile.grid_x


# =============================================================================
# Parsed shapes
# =============================================================================

func test_lob_is_a_thrown_poison() -> void:
	var lob := MoveData.get_move("Lob")
	assert_eq([lob.base_power, lob.attack_range, lob.accuracy, lob.max_uses], [3, 3, 85, 30])
	assert_eq([lob.damage_type, lob.element_type], [Enums.DamageType.SPECIAL, Enums.ElementalType.SIMPLE])
	assert_eq(lob.status_effect_type, Enums.StatusEffectType.POISON)
	assert_almost_eq(lob.status_effect_chance, 0.5, 0.001)


func test_fumes_is_lobs_grenade() -> void:
	var fumes := MoveData.get_move("Fumes")
	var lob := MoveData.get_move("Lob")
	assert_eq([fumes.base_power, fumes.attack_range, fumes.accuracy, fumes.max_uses], [2, 2, 90, 8])
	assert_true(fumes.has_area())
	assert_eq(fumes.aoe_affects, "all", "friends in the cloud choke too")
	assert_eq(fumes.status_effect_type, Enums.StatusEffectType.POISON)
	assert_lt(fumes.attack_range, lob.attack_range, "Lob keeps the reach")


func test_scratch_and_mob_are_the_monster_moves() -> void:
	var scratch := MoveData.get_move("Scratch")
	assert_eq([scratch.base_power, scratch.attack_range, scratch.accuracy], [3, 1, 95])
	assert_eq(scratch.element_type, Enums.ElementalType.MONSTER)
	assert_eq([scratch.displace_subject, scratch.displace_vector, scratch.displace_distance],
			["self", "away_from_target", 1])
	var mob := MoveData.get_move("Mob")
	assert_eq([mob.base_power, mob.attack_range, mob.accuracy], [2, 1, 95])
	assert_eq(mob.element_type, Enums.ElementalType.MONSTER)
	assert_eq(mob.status_effect_type, Enums.StatusEffectType.BUGLE)
	assert_almost_eq(mob.status_effect_chance, 1.0, 0.001)


func test_mob_is_not_a_downgrade_of_swarm() -> void:
	var mob := MoveData.get_move("Mob")
	var swarm := MoveData.get_move("Swarm")
	assert_gt(mob.status_effect_chance, swarm.status_effect_chance, "Mob always Bugles")
	assert_lt(mob.base_power, swarm.base_power, "Swarm hits harder")


func test_the_casts_are_support_moves_with_their_uses() -> void:
	var expected := {"Poultice": 15, "Tonic": 15, "Charm": 15, "Splash": 8, "Cure-All": 2, "Antidote": 30}
	for move_name: String in expected:
		var move := MoveData.get_move(move_name)
		assert_eq(move.damage_type, Enums.DamageType.SUPPORT, move_name)
		assert_eq(move.max_uses, expected[move_name], move_name)


func test_poultice_puts_regen_on_someone_else() -> void:
	var poultice := MoveData.get_move("Poultice")
	assert_eq(poultice.target_type, Enums.TargetType.ALLY, "a friend or himself")
	assert_eq([poultice.status_effect_type, poultice.status_effect_stacks],
			[Enums.StatusEffectType.REGEN, 4])
	assert_false(poultice.status_effect_self_target)


func test_tonic_draws_one_of_three_buffs_that_replace() -> void:
	var tonic := MoveData.get_move("Tonic")
	assert_eq(tonic.target_type, Enums.TargetType.ALLY_NOT_SELF)
	var drawn: Array = []
	for payload: Dictionary in tonic.random_payloads:
		drawn.append(payload.effect)
		assert_true(payload.replaces, "%s pushes out the buff the ally had" % payload.effect)
	assert_eq(drawn, ["RALLIED", "HASTED", "FORTIFIED"])


func test_charm_wards_someone_else() -> void:
	var charm := MoveData.get_move("Charm")
	assert_eq(charm.target_type, Enums.TargetType.ALLY_NOT_SELF)
	assert_eq([charm.status_effect_type, charm.status_effect_stacks], [Enums.StatusEffectType.WARDED, 1])


func test_splash_heals_a_plus_on_everyone() -> void:
	var splash := MoveData.get_move("Splash")
	assert_true(splash.heals)
	assert_eq([splash.attack_range, splash.target_type], [2, Enums.TargetType.ALLY])
	assert_true(splash.has_area())
	assert_eq(splash.aoe_affects, "all")


func test_cure_all_is_the_big_heal_with_two_uses() -> void:
	var cure_all := MoveData.get_move("Cure-All")
	var first_aid := MoveData.get_move("First Aid")
	assert_true(cure_all.heals)
	assert_eq([cure_all.base_power, cure_all.max_uses], [13, 2])
	assert_eq(Array(cure_all.cleanse_effects), ["DEBUFF"])
	assert_gt(cure_all.base_power, first_aid.base_power)
	assert_gt(first_aid.max_uses, cure_all.max_uses, "First Aid's niche: uses")


func test_antidote_clears_poison_and_burn_only() -> void:
	var antidote := MoveData.get_move("Antidote")
	assert_eq(Array(antidote.cleanse_effects), ["POISON", "BURN"])
	assert_gt(antidote.max_uses, MoveData.get_move("Lighten").max_uses, "its niche over Lighten")


func test_jagged_blade_always_bleeds() -> void:
	var blade := MoveData.get_move("Jagged Blade")
	assert_eq([blade.base_power, blade.attack_range, blade.accuracy], [4, 1, 85])
	assert_eq(blade.status_effect_type, Enums.StatusEffectType.BLEED)
	assert_almost_eq(blade.status_effect_chance, 1.0, 0.001)


# =============================================================================
# In an exchange
# =============================================================================

func test_lob_poisons_from_three_tiles() -> void:
	_open_grid(4)
	var goblin := _scene_unit(SPACEMAN_PATH, Enums.UnitFaction.PLAYER, 0)
	var foe := _scene_unit(GRUNT_PATH, Enums.UnitFaction.ENEMY, 3)
	await goblin.execute_combat_sequence(foe, _sure("Lob"), RecordingPresenter.new())
	assert_gt(StatusEffectSystem.get_effect_stacks(foe, "POISON"), 0)


func test_fumes_chokes_a_friend_beside_the_target_but_never_the_thrower() -> void:
	_open_grid(4, 2)
	var goblin := _scene_unit(SPACEMAN_PATH, Enums.UnitFaction.PLAYER, 0)
	var foe := _scene_unit(GRUNT_PATH, Enums.UnitFaction.ENEMY, 2)
	var friend := _scene_unit(SPACEMAN_PATH, Enums.UnitFaction.PLAYER, 2, 1)
	await goblin.execute_combat_sequence(foe, _sure("Fumes"), RecordingPresenter.new())
	assert_gt(StatusEffectSystem.get_effect_stacks(foe, "POISON"), 0, "the target")
	assert_gt(StatusEffectSystem.get_effect_stacks(friend, "POISON"), 0, "the friend in the cloud")
	assert_eq(StatusEffectSystem.get_effect_stacks(goblin, "POISON"), 0, "the thrower")


func test_scratch_steps_the_goblin_back() -> void:
	_open_grid(4)
	var goblin := _scene_unit(SPACEMAN_PATH, Enums.UnitFaction.PLAYER, 1)
	var foe := _scene_unit(GRUNT_PATH, Enums.UnitFaction.ENEMY, 2)
	await goblin.execute_combat_sequence(foe, _sure("Scratch"), RecordingPresenter.new())
	assert_eq(_x(goblin), 0, "a scramble back, out of the foe's reach")


func test_mob_bugles_the_target() -> void:
	_open_grid(2)
	var goblin := _scene_unit(SPACEMAN_PATH, Enums.UnitFaction.PLAYER, 0)
	var foe := _scene_unit(GRUNT_PATH, Enums.UnitFaction.ENEMY, 1)
	await goblin.execute_combat_sequence(foe, _sure("Mob"), RecordingPresenter.new())
	assert_gt(StatusEffectSystem.get_effect_stacks(foe, "BUGLE"), 0)


func test_poultice_regens_a_friend() -> void:
	_open_grid(2)
	var goblin := _scene_unit(SPACEMAN_PATH, Enums.UnitFaction.PLAYER, 0)
	var friend := _scene_unit(SPACEMAN_PATH, Enums.UnitFaction.PLAYER, 1)
	await goblin.execute_combat_sequence(friend, MoveData.get_move("Poultice"), RecordingPresenter.new())
	assert_eq(StatusEffectSystem.get_effect_stacks(friend, "REGEN"), 4)


func test_tonic_pushes_out_the_friends_buff() -> void:
	_open_grid(2)
	var goblin := _scene_unit(SPACEMAN_PATH, Enums.UnitFaction.PLAYER, 0)
	var friend := _scene_unit(SPACEMAN_PATH, Enums.UnitFaction.PLAYER, 1)
	StatusEffectSystem.apply_status_effect_by_name(goblin, friend, "FOCUSED", 2)
	await goblin.execute_combat_sequence(friend, MoveData.get_move("Tonic"), RecordingPresenter.new())
	assert_eq(StatusEffectSystem.get_effect_stacks(friend, "FOCUSED"), 0, "the old buff is gone")
	var drawn := 0
	for effect_name: String in ["RALLIED", "HASTED", "FORTIFIED"]:
		drawn += StatusEffectSystem.get_effect_stacks(friend, effect_name)
	assert_eq(drawn, 2, "one of the three, two stacks")


func test_splash_heals_a_friend_and_the_foe_beside_it() -> void:
	_open_grid(3, 2)
	var goblin := _scene_unit(SPACEMAN_PATH, Enums.UnitFaction.PLAYER, 0)
	var friend := _scene_unit(SPACEMAN_PATH, Enums.UnitFaction.PLAYER, 2)
	var foe := _scene_unit(GRUNT_PATH, Enums.UnitFaction.ENEMY, 2, 1)
	friend.current_hp -= 10
	foe.current_hp -= 10
	await goblin.execute_combat_sequence(friend, MoveData.get_move("Splash"), RecordingPresenter.new())
	assert_gt(friend.current_hp, friend.character_data.max_hp - 10, "the friend it was thrown at")
	assert_gt(foe.current_hp, foe.character_data.max_hp - 10, "the foe standing in the splash")


func test_healing_a_foe_pays_no_xp() -> void:
	_open_grid(3)
	var goblin := _scene_unit(SPACEMAN_PATH, Enums.UnitFaction.PLAYER, 0)
	var friend := _scene_unit(SPACEMAN_PATH, Enums.UnitFaction.PLAYER, 1)
	var foe := _scene_unit(GRUNT_PATH, Enums.UnitFaction.ENEMY, 2)
	var before := goblin.character_data.experience
	goblin.award_heal_xp(foe, 5)
	assert_eq(goblin.character_data.experience, before, "the enemy's heal teaches nothing")
	goblin.award_heal_xp(friend, 5)
	assert_gt(goblin.character_data.experience, before, "a friend's does")


func test_cure_all_heals_and_clears_the_debuff() -> void:
	_open_grid(2)
	var goblin := _scene_unit(SPACEMAN_PATH, Enums.UnitFaction.PLAYER, 0)
	var friend := _scene_unit(SPACEMAN_PATH, Enums.UnitFaction.PLAYER, 1)
	friend.current_hp = 5
	StatusEffectSystem.apply_status_effect_by_name(goblin, friend, "ROOTED", 1)
	await goblin.execute_combat_sequence(friend, MoveData.get_move("Cure-All"), RecordingPresenter.new())
	assert_gte(friend.current_hp, 5 + 13, "power 13 plus his special")
	assert_eq(StatusEffectSystem.get_effect_stacks(friend, "ROOTED"), 0)


func test_antidote_only_where_poison_or_burn_is() -> void:
	_open_grid(2)
	var goblin := _scene_unit(SPACEMAN_PATH, Enums.UnitFaction.PLAYER, 0)
	var friend := _scene_unit(SPACEMAN_PATH, Enums.UnitFaction.PLAYER, 1)
	var antidote := MoveData.get_move("Antidote")
	StatusEffectSystem.apply_status_effect_by_name(goblin, friend, "ROOTED", 1)
	assert_false(antidote.has_meaningful_effect_on(friend), "Rooted isn't a poison")
	StatusEffectSystem.remove_status_effect(friend, "ROOTED")
	StatusEffectSystem.apply_status_effect_by_name(goblin, friend, "POISON", 2)
	assert_true(antidote.has_meaningful_effect_on(friend))
	await goblin.execute_combat_sequence(friend, antidote, RecordingPresenter.new())
	assert_eq(StatusEffectSystem.get_effect_stacks(friend, "POISON"), 0)


func test_charm_spends_itself_on_the_next_foes_debuff() -> void:
	_open_grid(3)
	var goblin := _scene_unit(SPACEMAN_PATH, Enums.UnitFaction.PLAYER, 0)
	var friend := _scene_unit(SPACEMAN_PATH, Enums.UnitFaction.PLAYER, 1)
	var foe := _scene_unit(GRUNT_PATH, Enums.UnitFaction.ENEMY, 2)
	await goblin.execute_combat_sequence(friend, MoveData.get_move("Charm"), RecordingPresenter.new())
	assert_eq(StatusEffectSystem.get_effect_stacks(friend, "WARDED"), 1)
	await foe.execute_combat_sequence(friend, _sure("Mob"), RecordingPresenter.new())
	assert_eq(StatusEffectSystem.get_effect_stacks(friend, "BUGLE"), 0, "the charm turned it")
	assert_eq(StatusEffectSystem.get_effect_stacks(friend, "WARDED"), 0, "and is spent")
	await foe.execute_combat_sequence(friend, _sure("Mob"), RecordingPresenter.new())
	assert_gt(StatusEffectSystem.get_effect_stacks(friend, "BUGLE"), 0, "the next one lands")


func test_a_ward_ignores_buffs_and_the_units_own_riders() -> void:
	_open_grid(3)
	var goblin := _scene_unit(SPACEMAN_PATH, Enums.UnitFaction.PLAYER, 0)
	var friend := _scene_unit(SPACEMAN_PATH, Enums.UnitFaction.PLAYER, 1)
	StatusEffectSystem.apply_status_effect_by_name(goblin, friend, "WARDED", 1)
	StatusEffectSystem.apply_status_effect_by_name(goblin, friend, "REGEN", 2)
	assert_eq(StatusEffectSystem.get_effect_stacks(friend, "WARDED"), 1, "a buff isn't turned away")
	StatusEffectSystem.apply_status_effect_by_name(friend, friend, "ROOTED", 1)
	assert_gt(StatusEffectSystem.get_effect_stacks(friend, "ROOTED"), 0, "Arm Twist's self-root is a cost it chose")
	assert_eq(StatusEffectSystem.get_effect_stacks(friend, "WARDED"), 1)


func test_charm_needs_a_free_buff_slot() -> void:
	_open_grid(2)
	var goblin := _scene_unit(SPACEMAN_PATH, Enums.UnitFaction.PLAYER, 0)
	var friend := _scene_unit(SPACEMAN_PATH, Enums.UnitFaction.PLAYER, 1)
	var charm := MoveData.get_move("Charm")
	assert_true(charm.has_meaningful_effect_on(friend))
	StatusEffectSystem.apply_status_effect_by_name(goblin, friend, "FORTIFIED", 2)
	assert_false(charm.has_meaningful_effect_on(friend), "it's Charm, Tonic or Poultice on an ally")
