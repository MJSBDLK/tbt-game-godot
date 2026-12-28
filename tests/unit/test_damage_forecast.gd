## The number shown before a swing is the number it deals
## (DamageCalculator.forecast_damage, hits_in_exchange): passives that change
## damage count, dice don't, and swings that won't reach aren't promised.
extends GutTest


const SPACEMAN_PATH: String = "res://data/characters/spaceman.json"


func before_each() -> void:
	GridManager.clear_grid()
	for x: int in 6:
		var tile := Tile.new()
		var sprite := Sprite2D.new()
		sprite.name = "Sprite2D"
		tile.add_child(sprite)
		add_child_autofree(tile)
		tile.grid_x = x
		tile.terrain_type_name = "Plains"
		GridManager.register_tile(tile)


func after_all() -> void:
	GridManager.clear_grid()


## Fights on the enemy side level nobody up; HP to spare, so nobody falls.
func _spawn(grid_x: int, faction: Enums.UnitFaction, passives: Array = []) -> Unit:
	var unit: Unit = (load("res://scenes/battle/unit.tscn") as PackedScene).instantiate() as Unit
	unit.character_json_path = SPACEMAN_PATH
	unit.faction = faction
	add_child_autofree(unit)
	unit.initialize(GridManager.get_tile(grid_x, 0))
	unit.character_data.equipped_passives = passives
	unit.character_data.base_strength = 20
	unit.character_data.base_max_hp += 200
	unit.current_hp = unit.character_data.max_hp
	return unit


func _move(move_name: String) -> Move:
	var move := MoveData.get_move(move_name)
	move.accuracy = 500
	move.crit_chance = 0.0
	return move


func test_the_forecast_is_what_the_hit_deals() -> void:
	var plain := _spawn(1, Enums.UnitFaction.ENEMY)
	var striker := _spawn(2, Enums.UnitFaction.ENEMY, ["Follow Through"])
	var target := _spawn(3, Enums.UnitFaction.PLAYER)
	target.attacked_this_turn_by.append(plain)
	var move := _move("Bonk")
	var forecast := DamageCalculator.forecast_damage(striker, target, move)
	assert_gt(forecast, DamageCalculator.calculate_damage(striker, target, move), "the passive counts")
	watch_signals(striker)
	await CombatExchange.execute_single_hit(striker, target, move, true, RecordingPresenter.new())
	assert_signal_emitted_with_parameters(striker, "combat_hit", [striker, target, forecast])


func test_a_forecast_rolls_no_dice() -> void:
	var striker := _spawn(2, Enums.UnitFaction.PLAYER, ["Fencing Lessons"])  # may crit a counter
	var target := _spawn(3, Enums.UnitFaction.ENEMY)
	var move := _move("Bonk")
	var dice := GameRng.capture_state()
	for ask: int in 20:
		assert_eq(DamageCalculator.forecast_damage(striker, target, move, true),
				DamageCalculator.calculate_damage(striker, target, move))
	assert_eq(GameRng.capture_state(), dice)


func test_a_second_swing_that_cant_reach_isnt_promised() -> void:
	var striker := _spawn(2, Enums.UnitFaction.ENEMY)
	var target := _spawn(3, Enums.UnitFaction.PLAYER)
	striker.character_data.base_athleticism = target.character_data.athleticism * 2
	assert_eq(DamageCalculator.hits_in_exchange(striker, target, _move("Bonk")), 2, "twice as fast")
	assert_eq(DamageCalculator.hits_in_exchange(striker, target, _move("Slash")), 1, "it steps back out of reach")


func test_swings_count_until_the_shove_leaves_reach() -> void:
	var striker := _spawn(1, Enums.UnitFaction.ENEMY)
	var target := _spawn(2, Enums.UnitFaction.PLAYER)
	striker.character_data.base_athleticism = target.character_data.athleticism * 4
	var push := _move("Bonk")
	push.displace_distance = 1
	push.displace_vector = "away_from_attacker"
	push.attack_range = 2
	assert_eq(DamageCalculator.hits_in_exchange(striker, target, push), 2, "at 1 tile, at 2, then gone")


func test_a_blocked_step_back_keeps_its_second_swing() -> void:
	var striker := _spawn(0, Enums.UnitFaction.ENEMY)  # the map's edge behind it
	var target := _spawn(1, Enums.UnitFaction.PLAYER)
	striker.character_data.base_athleticism = target.character_data.athleticism * 2
	assert_eq(DamageCalculator.hits_in_exchange(striker, target, _move("Slash")), 2)
