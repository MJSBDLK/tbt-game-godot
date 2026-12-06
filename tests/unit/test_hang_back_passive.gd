## Hang Back: a turn the owner ends without attacking heals it 25% of max HP.
## Support casts aren't attacks (Unit.damaging_moves_this_turn). Dispatched by
## TurnManager._process_passive_turn_end as each side's phase closes.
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


## The goblin with Hang Back, 40 HP down.
func _goblin() -> Unit:
	var goblin := _scene_unit(SPACEMAN_PATH, Enums.UnitFaction.PLAYER, 0)
	goblin.character_data.equipped_passives = ["Hang Back"]
	goblin.current_hp -= 40
	return goblin


func _quarter(unit: Unit) -> int:
	return int(floor(unit.character_data.max_hp * HangBackPassive.HEAL_PCT_OF_MAX_HP))


func test_registry_resolves_hang_back() -> void:
	assert_true(PassiveRegistry.get_handler("Hang Back") is HangBackPassive)


func test_a_quiet_turn_heals_a_quarter() -> void:
	_open_row(3)
	var goblin := _goblin()
	var before := goblin.current_hp
	TurnManager._process_passive_turn_end([goblin] as Array[Unit])
	assert_eq(goblin.current_hp, before + _quarter(goblin))


func test_a_heal_is_not_an_attack() -> void:
	_open_row(3)
	var goblin := _goblin()
	var friend := _scene_unit(SPACEMAN_PATH, Enums.UnitFaction.PLAYER, 1)
	friend.current_hp -= 10
	await goblin.execute_combat_sequence(friend, MoveData.get_move("First Aid"), RecordingPresenter.new())
	assert_eq([goblin.attacks_this_turn, goblin.damaging_moves_this_turn], [1, 0])
	var before := goblin.current_hp
	TurnManager._process_passive_turn_end([goblin] as Array[Unit])
	assert_eq(goblin.current_hp, before + _quarter(goblin))


func test_a_throw_costs_the_heal() -> void:
	_open_row(3)
	var goblin := _goblin()
	var foe := _scene_unit(GRUNT_PATH, Enums.UnitFaction.ENEMY, 2)
	var lob := MoveData.get_move("Lob")
	lob.accuracy = 500
	await goblin.execute_combat_sequence(foe, lob, RecordingPresenter.new())
	assert_eq(goblin.damaging_moves_this_turn, 1)
	var before := goblin.current_hp
	TurnManager._process_passive_turn_end([goblin] as Array[Unit])
	assert_eq(goblin.current_hp, before)


func test_the_count_clears_each_turn() -> void:
	_open_row(3)
	var goblin := _goblin()
	goblin.damaging_moves_this_turn = 2
	goblin.refresh_unit()
	assert_eq(goblin.damaging_moves_this_turn, 0)


func test_only_hang_back_heals_at_turn_end() -> void:
	_open_row(3)
	var goblin := _goblin()
	goblin.character_data.equipped_passives = []
	var before := goblin.current_hp
	TurnManager._process_passive_turn_end([goblin] as Array[Unit])
	assert_eq(goblin.current_hp, before)
