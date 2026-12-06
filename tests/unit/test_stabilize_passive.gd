## Stabilize: once per battle, an ally within 2 tiles of the owner that a hit
## would drop is left at 1 HP. Asked after every damage modifier
## (CombatEffectPipeline.run_modify_damage → PassiveEffectsSystem.ally_saver_for).
extends GutTest


const UNIT_SCENE: String = "res://scenes/battle/unit.tscn"
const SPACEMAN_PATH: String = "res://data/characters/spaceman.json"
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
		tile.terrain_type_name = "Plains"
		GridManager.register_tile(tile)


func _scene_unit(json_path: String, faction: Enums.UnitFaction, x: int) -> Unit:
	var unit: Unit = (load(UNIT_SCENE) as PackedScene).instantiate() as Unit
	unit.character_json_path = json_path
	unit.faction = faction
	add_child_autofree(unit)
	unit.initialize(GridManager.get_tile(x, 0))
	unit.character_data.equipped_passives = []
	unit.assigned_move = null
	return unit


## The goblin with Stabilize at `goblin_x`, a friend at 5 HP at `friend_x`.
func _setup(goblin_x: int, friend_x: int, width: int = 6) -> Array[Unit]:
	_open_row(width)
	var goblin := _scene_unit(SPACEMAN_PATH, Enums.UnitFaction.PLAYER, goblin_x)
	goblin.character_data.equipped_passives = ["Stabilize"]
	var friend := _scene_unit(SPACEMAN_PATH, Enums.UnitFaction.PLAYER, friend_x)
	friend.current_hp = 5
	TurnManager._player_units = [goblin, friend] as Array[Unit]
	TurnManager._enemy_units = [] as Array[Unit]
	return [goblin, friend]


func _damage_after_modifiers(defender: Unit, damage: int, presenter: CombatPresenter = null) -> int:
	var ctx := CombatHitContext.new()
	ctx.defender = defender
	ctx.damage = damage
	ctx.presenter = presenter
	CombatEffectPipeline.run_modify_damage(ctx, [] as Array[CombatEffect])
	return ctx.damage


func test_registry_resolves_stabilize() -> void:
	assert_true(PassiveRegistry.get_handler("Stabilize") is StabilizePassive)


func test_a_killing_blow_on_a_friend_in_reach_leaves_one_hp() -> void:
	var units := _setup(0, 2)
	assert_eq(_damage_after_modifiers(units[1], 50), 4)
	assert_true(units[0].ally_save_spent, "the save is spent")


func test_once_per_battle() -> void:
	var units := _setup(0, 1)
	_damage_after_modifiers(units[1], 50)
	assert_eq(_damage_after_modifiers(units[1], 50), 50, "the second killing blow lands")


func test_out_of_reach_no_save() -> void:
	var units := _setup(0, 3)
	assert_eq(_damage_after_modifiers(units[1], 50), 50)
	assert_false(units[0].ally_save_spent)


func test_a_hit_the_friend_survives_spends_nothing() -> void:
	var units := _setup(0, 1)
	assert_eq(_damage_after_modifiers(units[1], 3), 3)
	assert_false(units[0].ally_save_spent)


func test_never_the_owner_itself() -> void:
	var units := _setup(0, 1)
	units[0].current_hp = 5
	assert_eq(_damage_after_modifiers(units[0], 50), 50, "Still Standing is the self-save")


func test_foes_are_not_saved() -> void:
	var units := _setup(0, 2)
	var foe := _scene_unit(GRUNT_PATH, Enums.UnitFaction.ENEMY, 1)
	foe.current_hp = 5
	TurnManager._enemy_units = [foe] as Array[Unit]
	assert_eq(_damage_after_modifiers(foe, 50), 50)
	assert_false(units[0].ally_save_spent)


func test_still_standing_saves_first_and_stabilize_keeps_its_save() -> void:
	var units := _setup(0, 1)
	var friend: Unit = units[1]
	friend.character_data.equipped_passives = ["Still Standing"]
	friend.current_hp = friend.character_data.max_hp
	var ctx := CombatHitContext.new()
	ctx.defender = friend
	ctx.damage = 99
	CombatEffectPipeline.run_modify_damage(ctx, [StillStandingPassive.new()] as Array[CombatEffect])
	assert_eq(ctx.damage, friend.character_data.max_hp - 1)
	assert_false(units[0].ally_save_spent)


func test_the_save_is_announced_and_the_friend_stands() -> void:
	var units := _setup(1, 2)
	var foe := _scene_unit(GRUNT_PATH, Enums.UnitFaction.ENEMY, 3)
	TurnManager._enemy_units = [foe] as Array[Unit]
	var poke := Move.new()
	poke.move_name = "Test Poke"
	poke.base_power = 50
	poke.accuracy = 500
	poke.attack_range = 1
	poke.max_uses = 5
	poke.current_uses = 5
	var presenter := RecordingPresenter.new()
	await foe.execute_combat_sequence(units[1], poke, presenter)
	assert_false(units[1].is_defeated())
	assert_eq(units[1].current_hp, 1)
	var texts: Array = presenter.beats_named("callout").map(func(beat: Dictionary) -> String: return beat.get("text"))
	assert_has(texts, "STABILIZED")
