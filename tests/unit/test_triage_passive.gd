## Triage: the owner's heals on an ally below half HP heal double. A
## modify_heal handler, read through DamageCalculator.calculate_heal_amount
## (the preview's number and the exchange's).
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


## A unit with 100 HP more than its sheet, so a doubled heal never hits the cap.
func _scene_unit(json_path: String, faction: Enums.UnitFaction, x: int) -> Unit:
	var unit: Unit = (load(UNIT_SCENE) as PackedScene).instantiate() as Unit
	unit.character_json_path = json_path
	unit.faction = faction
	add_child_autofree(unit)
	unit.initialize(GridManager.get_tile(x, 0))
	unit.character_data.equipped_passives = []
	unit.character_data.base_max_hp += 100
	unit.current_hp = unit.character_data.max_hp
	return unit


func test_registry_resolves_triage() -> void:
	assert_true(PassiveRegistry.get_handler("Triage") is TriagePassive)


func test_a_friend_below_half_heals_double() -> void:
	_open_row(3)
	var goblin := _scene_unit(SPACEMAN_PATH, Enums.UnitFaction.PLAYER, 0)
	var friend := _scene_unit(SPACEMAN_PATH, Enums.UnitFaction.PLAYER, 1)
	var first_aid := MoveData.get_move("First Aid")
	friend.current_hp = friend.character_data.max_hp / 2 - 1
	var plain := DamageCalculator.calculate_heal_amount(goblin, friend, first_aid)
	goblin.character_data.equipped_passives = ["Triage"]
	assert_eq(DamageCalculator.calculate_heal_amount(goblin, friend, first_aid), plain * 2)


func test_at_half_or_above_the_heal_is_plain() -> void:
	_open_row(3)
	var goblin := _scene_unit(SPACEMAN_PATH, Enums.UnitFaction.PLAYER, 0)
	var friend := _scene_unit(SPACEMAN_PATH, Enums.UnitFaction.PLAYER, 1)
	var first_aid := MoveData.get_move("First Aid")
	friend.current_hp = int(ceil(friend.character_data.max_hp / 2.0))
	var plain := DamageCalculator.calculate_heal_amount(goblin, friend, first_aid)
	goblin.character_data.equipped_passives = ["Triage"]
	assert_eq(DamageCalculator.calculate_heal_amount(goblin, friend, first_aid), plain)


func test_a_foe_in_the_splash_gets_the_plain_heal() -> void:
	_open_row(3)
	var goblin := _scene_unit(SPACEMAN_PATH, Enums.UnitFaction.PLAYER, 0)
	var foe := _scene_unit(GRUNT_PATH, Enums.UnitFaction.ENEMY, 1)
	var splash := MoveData.get_move("Splash")
	foe.current_hp = 5
	var plain := DamageCalculator.calculate_heal_amount(goblin, foe, splash)
	goblin.character_data.equipped_passives = ["Triage"]
	assert_eq(DamageCalculator.calculate_heal_amount(goblin, foe, splash), plain)


func test_the_exchange_lands_the_doubled_heal() -> void:
	_open_row(3)
	var goblin := _scene_unit(SPACEMAN_PATH, Enums.UnitFaction.PLAYER, 0)
	var friend := _scene_unit(SPACEMAN_PATH, Enums.UnitFaction.PLAYER, 1)
	goblin.character_data.equipped_passives = ["Triage"]
	friend.current_hp = 10
	var first_aid := MoveData.get_move("First Aid")
	var expected := DamageCalculator.calculate_heal_amount(goblin, friend, first_aid)
	await goblin.execute_combat_sequence(friend, first_aid, RecordingPresenter.new())
	assert_eq(friend.current_hp, 10 + expected)
	assert_eq(expected, (first_aid.base_power + goblin.character_data.special) * 2)
