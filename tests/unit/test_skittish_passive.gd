## Skittish: when a hit leaves the owner standing, it steps one tile straight
## away from the attacker, after the counters (PassiveEffectsSystem.
## notify_attacked → after_attacked, Big Gut's hook).
extends GutTest


const UNIT_SCENE: String = "res://scenes/battle/unit.tscn"
const SPACEMAN_PATH: String = "res://data/characters/spaceman.json"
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


func _scene_unit(json_path: String, faction: Enums.UnitFaction, x: int) -> Unit:
	var unit: Unit = (load(UNIT_SCENE) as PackedScene).instantiate() as Unit
	unit.character_json_path = json_path
	unit.faction = faction
	add_child_autofree(unit)
	unit.initialize(GridManager.get_tile(x, 0))
	unit.character_data.equipped_passives = []
	unit.assigned_move = null
	unit.character_data.base_max_hp += 100
	unit.current_hp = unit.character_data.max_hp
	return unit


## The goblin with Skittish at `goblin_x`, a foe at `foe_x` that hits him.
func _setup(goblin_x: int, foe_x: int, width: int = 6) -> Array[Unit]:
	_open_row(width)
	var goblin := _scene_unit(SPACEMAN_PATH, Enums.UnitFaction.PLAYER, goblin_x)
	goblin.character_data.equipped_passives = ["Skittish"]
	var foe := _scene_unit(GRUNT_PATH, Enums.UnitFaction.ENEMY, foe_x)
	return [goblin, foe]


func _poke(attack_range: int = 1, accuracy: int = 500) -> Move:
	var move := Move.new()
	move.move_name = "Test Poke"
	move.base_power = 1
	move.accuracy = accuracy
	move.attack_range = attack_range
	move.max_uses = 5
	move.current_uses = 5
	return move


func _x(unit: Unit) -> int:
	return unit.current_tile.grid_x


func test_registry_resolves_skittish() -> void:
	assert_true(PassiveRegistry.get_handler("Skittish") is SkittishPassive)


func test_a_hit_sends_him_a_tile_away() -> void:
	var units := _setup(2, 3)
	await units[1].execute_combat_sequence(units[0], _poke(), RecordingPresenter.new())
	assert_eq(_x(units[0]), 1)


func test_a_ranged_hit_too() -> void:
	var units := _setup(2, 4)
	await units[1].execute_combat_sequence(units[0], _poke(2), RecordingPresenter.new())
	assert_eq(_x(units[0]), 1)


func test_a_miss_leaves_him_where_he_is() -> void:
	var units := _setup(2, 3)
	await units[1].execute_combat_sequence(units[0], _poke(1, -500), RecordingPresenter.new())
	assert_eq(_x(units[0]), 2)


func test_a_taken_tile_behind_him_means_no_step() -> void:
	var units := _setup(1, 2)
	_scene_unit(SPACEMAN_PATH, Enums.UnitFaction.PLAYER, 0)
	await units[1].execute_combat_sequence(units[0], _poke(), RecordingPresenter.new())
	assert_eq(_x(units[0]), 1)


func test_only_skittish_flinches() -> void:
	var units := _setup(2, 3)
	units[0].character_data.equipped_passives = []
	await units[1].execute_combat_sequence(units[0], _poke(), RecordingPresenter.new())
	assert_eq(_x(units[0]), 2)
