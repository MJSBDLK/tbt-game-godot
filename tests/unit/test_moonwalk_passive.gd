## Moonwalk: after the owner attacks a foe, hit or miss, kill or not, it backs
## one tile straight away from it (or from where it fell), once per exchange,
## after the counters and Big Gut.
## Dispatched by CombatExchange._run_offensive_exchange through
## PassiveEffectsSystem.notify_attacking.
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
	return unit


## Max with Moonwalk at `max_x`, a sturdy foe with no counter at `foe_x`. The
## kill tests field Max on the enemy side: a player-side level-up would wait
## for a press that never comes.
func _setup(max_x: int = 2, foe_x: int = 3, width: int = 6,
		max_side: Enums.UnitFaction = Enums.UnitFaction.PLAYER) -> Array[Unit]:
	_open_row(width)
	var foe_side := Enums.UnitFaction.ENEMY if max_side == Enums.UnitFaction.PLAYER \
			else Enums.UnitFaction.PLAYER
	var max_stellar := _scene_unit(SPACEMAN_PATH, max_side, max_x)
	max_stellar.character_data.equipped_passives = ["Moonwalk"]
	var foe := _scene_unit(GRUNT_PATH, foe_side, foe_x)
	foe.character_data.base_max_hp += 80
	foe.current_hp = foe.character_data.max_hp
	return [max_stellar, foe]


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


func test_registry_resolves_moonwalk() -> void:
	assert_true(PassiveRegistry.get_handler("Moonwalk") is MoonwalkPassive)


func test_a_hit_backs_him_off() -> void:
	var units := _setup()
	await units[0].execute_combat_sequence(units[1], _poke(), RecordingPresenter.new())
	assert_eq(_x(units[0]), 1, "one tile straight back")
	assert_eq(_x(units[1]), 3, "the foe stays put")


func test_a_miss_backs_him_off_too() -> void:
	var units := _setup()
	await units[0].execute_combat_sequence(units[1], _poke(1, -500), RecordingPresenter.new())
	assert_eq(_x(units[0]), 1)


func test_a_ranged_shot_backs_him_off() -> void:
	var units := _setup(2, 4)
	await units[0].execute_combat_sequence(units[1], _poke(2), RecordingPresenter.new())
	assert_eq(_x(units[0]), 1)


func test_without_the_passive_he_holds() -> void:
	var units := _setup()
	units[0].character_data.equipped_passives = []
	await units[0].execute_combat_sequence(units[1], _poke(), RecordingPresenter.new())
	assert_eq(_x(units[0]), 2)


func test_a_friend_behind_him_means_no_step() -> void:
	var units := _setup()
	var friend := _scene_unit(SPACEMAN_PATH, Enums.UnitFaction.PLAYER, 1)
	await units[0].execute_combat_sequence(units[1], _poke(), RecordingPresenter.new())
	assert_eq(_x(units[0]), 2, "the tile behind is taken")
	assert_eq(_x(friend), 1)


func test_a_kill_backs_him_off_from_where_it_fell() -> void:
	var units := _setup(2, 3, 6, Enums.UnitFaction.ENEMY)
	units[1].current_hp = 1
	var finisher := _poke()
	finisher.base_power = 50
	var presenter := RecordingPresenter.new()
	await units[0].execute_combat_sequence(units[1], finisher, presenter)
	assert_true(units[1].is_defeated())
	assert_eq(_x(units[0]), 1, "one tile back from the cell the foe fell on")
	var names := presenter.beat_names()
	assert_gt(names.rfind("displace"), names.rfind("death"), "the foe falls first, then he steps")


func test_a_kill_on_a_bonus_hit_backs_him_off_too() -> void:
	var units := _setup(2, 3, 6, Enums.UnitFaction.ENEMY)
	units[0].character_data.base_athleticism = units[1].character_data.athleticism * 2 + 1
	assert_eq(DamageCalculator.calculate_attack_count(units[0], units[1]), 2, "precondition: he doubles")
	var poke := _poke()
	var per_hit := DamageCalculator.calculate_damage(units[0], units[1], poke)
	assert_gt(per_hit, 0, "precondition: the poke does damage")
	units[1].current_hp = per_hit + 1
	await units[0].execute_combat_sequence(units[1], poke, RecordingPresenter.new())
	assert_true(units[1].is_defeated(), "the second hit finishes it")
	assert_eq(_x(units[0]), 1)


func test_the_step_waits_for_the_counter() -> void:
	var units := _setup()
	units[1].assigned_move = _poke()
	var max_hp_before := units[0].current_hp
	var presenter := RecordingPresenter.new()
	await units[0].execute_combat_sequence(units[1], _poke(), presenter)
	assert_lt(units[0].current_hp, max_hp_before, "the foe got its counter in")
	var names := presenter.beat_names()
	assert_gt(names.rfind("displace"), names.rfind("strike"), "the step comes after every swing")
	assert_eq(_x(units[0]), 1)


func test_compressed_air_and_moonwalk_add_up() -> void:
	var units := _setup(3, 5, 6)
	var compressed_air := MoveData.get_move("Compressed Air")
	compressed_air.accuracy = 500
	await units[0].execute_combat_sequence(units[1], compressed_air, RecordingPresenter.new())
	assert_eq(_x(units[0]), 1, "recoil 1 on the hit, then Moonwalk 1")


func test_big_gut_bounces_first_then_he_steps() -> void:
	var units := _setup()
	units[1].character_data.equipped_passives = ["Big Gut"]
	units[1].character_data.constitution = 8
	units[0].character_data.constitution = 5
	await units[0].execute_combat_sequence(units[1], _poke(), RecordingPresenter.new())
	assert_eq(_x(units[0]), 0, "bounced to 1, then backed off to 0")


func test_a_self_cast_doesnt_step() -> void:
	var units := _setup()
	var elbows := MoveData.get_move("Elbows")
	elbows.accuracy = 500
	await units[0].execute_combat_sequence(units[0], elbows, RecordingPresenter.new())
	assert_eq(_x(units[0]), 2, "Elbows has no single foe to back away from")
