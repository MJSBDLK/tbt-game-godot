## Slapdash: a single-target swing the owner misses from 2+ tiles lands on a
## random unit next to the target instead, friends included, as a sure hit.
## CombatExchange.execute_single_hit's miss path → _stray_hit.
extends GutTest


const UNIT_SCENE: String = "res://scenes/battle/unit.tscn"
const SPACEMAN_PATH: String = "res://data/characters/spaceman.json"
const GRUNT_PATH: String = "res://data/characters/grunt.json"


func before_each() -> void:
	GridManager.clear_grid()


func after_all() -> void:
	GridManager.clear_grid()


func _open_grid(width: int, height: int) -> void:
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


## A throw that always misses its target; a stray lands for 20 power.
func _wild_throw(attack_range: int = 3) -> Move:
	var move := Move.new()
	move.move_name = "Test Throw"
	move.base_power = 20
	move.accuracy = -500
	move.attack_range = attack_range
	move.max_uses = 5
	move.current_uses = 5
	return move


## The goblin with Slapdash at (0, 0), its target 3 tiles off at (3, 0).
func _setup() -> Array[Unit]:
	_open_grid(5, 2)
	var goblin := _scene_unit(SPACEMAN_PATH, Enums.UnitFaction.PLAYER, 0)
	goblin.character_data.equipped_passives = ["Slapdash"]
	var target := _scene_unit(GRUNT_PATH, Enums.UnitFaction.ENEMY, 3)
	return [goblin, target]


func _hurt(unit: Unit) -> bool:
	return unit.current_hp < unit.character_data.max_hp


func test_registry_resolves_slapdash() -> void:
	assert_true(PassiveRegistry.get_handler("Slapdash") is SlapdashPassive)


func test_a_missed_throw_lands_on_the_foe_beside_the_target() -> void:
	var units := _setup()
	var bystander := _scene_unit(GRUNT_PATH, Enums.UnitFaction.ENEMY, 3, 1)
	var presenter := RecordingPresenter.new()
	await units[0].execute_combat_sequence(units[1], _wild_throw(), presenter)
	assert_false(_hurt(units[1]), "the target was missed")
	assert_true(_hurt(bystander), "the throw landed next door")
	var texts: Array = presenter.beats_named("callout").map(func(beat: Dictionary) -> String: return beat.get("text"))
	assert_has(texts, "SLAPDASH")


func test_friends_included() -> void:
	var units := _setup()
	var friend := _scene_unit(SPACEMAN_PATH, Enums.UnitFaction.PLAYER, 4)
	await units[0].execute_combat_sequence(units[1], _wild_throw(), RecordingPresenter.new())
	assert_true(_hurt(friend))


func test_a_melee_miss_is_just_a_miss() -> void:
	_open_grid(3, 2)
	var goblin := _scene_unit(SPACEMAN_PATH, Enums.UnitFaction.PLAYER, 0)
	goblin.character_data.equipped_passives = ["Slapdash"]
	var target := _scene_unit(GRUNT_PATH, Enums.UnitFaction.ENEMY, 1)
	var bystander := _scene_unit(GRUNT_PATH, Enums.UnitFaction.ENEMY, 1, 1)
	await goblin.execute_combat_sequence(target, _wild_throw(1), RecordingPresenter.new())
	assert_false(_hurt(bystander))


func test_no_one_beside_the_target_no_stray() -> void:
	var units := _setup()
	await units[0].execute_combat_sequence(units[1], _wild_throw(), RecordingPresenter.new())
	assert_false(_hurt(units[0]), "never onto the thrower")
	assert_false(_hurt(units[1]))


func test_only_slapdash_strays() -> void:
	var units := _setup()
	units[0].character_data.equipped_passives = []
	var bystander := _scene_unit(GRUNT_PATH, Enums.UnitFaction.ENEMY, 3, 1)
	await units[0].execute_combat_sequence(units[1], _wild_throw(), RecordingPresenter.new())
	assert_false(_hurt(bystander))


func test_an_area_move_never_strays() -> void:
	var units := _setup()
	var bystander := _scene_unit(GRUNT_PATH, Enums.UnitFaction.ENEMY, 4, 1)
	var fumes := MoveData.get_move("Fumes")
	fumes.accuracy = -500
	fumes.attack_range = 3
	await units[0].execute_combat_sequence(units[1], fumes, RecordingPresenter.new())
	assert_false(_hurt(bystander), "outside the cloud, and a missed cloud stays missed")


func test_the_target_never_answers_a_hit_it_didnt_take() -> void:
	var units := _setup()
	units[1].character_data.equipped_passives = ["Skittish"]
	_scene_unit(GRUNT_PATH, Enums.UnitFaction.ENEMY, 3, 1)
	await units[0].execute_combat_sequence(units[1], _wild_throw(), RecordingPresenter.new())
	assert_eq(units[1].current_tile.grid_x, 3, "no flinch: the swing at it missed")
	assert_true(units[0].missed_last_swing)
