## Lookout: once per enemy turn, a foe that hits an ally next to the owner takes
## a swing of the owner's counter move, if it's in range, as its own short
## exchange after the foe's closes. Queued by PassiveEffectsSystem.notify_attacked,
## played by run_reaction_swings via CombatExchange.reaction_swing.
##
## Ernesto fields on the ENEMY side here: a player-side kill could level him up,
## and the level-up panel waits for a press that never comes.
extends GutTest


const UNIT_SCENE: String = "res://scenes/battle/unit.tscn"
const ERNESTO_PATH: String = "res://data/characters/ernesto.json"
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
	unit.character_data.base_max_hp += 80
	unit.current_hp = unit.character_data.max_hp
	return unit


func _poke(attack_range: int = 1, accuracy: int = 500) -> Move:
	var move := Move.new()
	move.move_name = "Test Poke"
	move.base_power = 1
	move.accuracy = accuracy
	move.attack_range = attack_range
	move.max_uses = 5
	move.current_uses = 5
	return move


## Ernesto (Lookout, a range-2 counter move) at x=2, his ally at x=3, a foe at x=4.
func _setup(ernesto_x: int = 2, ally_x: int = 3, foe_x: int = 4,
		counter_range: int = 2) -> Dictionary:
	_open_row(7)
	var ernesto := _scene_unit(ERNESTO_PATH, Enums.UnitFaction.ENEMY, ernesto_x)
	ernesto.character_data.equipped_passives = ["Lookout"]
	ernesto.assigned_move = _poke(counter_range)
	var ally := _scene_unit(GRUNT_PATH, Enums.UnitFaction.ENEMY, ally_x)
	var foe := _scene_unit(GRUNT_PATH, Enums.UnitFaction.PLAYER, foe_x)
	TurnManager._player_units = [foe] as Array[Unit]
	TurnManager._enemy_units = [ernesto, ally] as Array[Unit]
	return {"ernesto": ernesto, "ally": ally, "foe": foe}


func test_registry_resolves_lookout() -> void:
	assert_true(PassiveRegistry.get_handler("Lookout") is LookoutPassive)


func test_a_hit_on_his_neighbor_draws_his_swing() -> void:
	var units := _setup()
	var foe: Unit = units.foe
	var ernesto: Unit = units.ernesto
	var presenter := RecordingPresenter.new()
	var foe_hp_before := foe.current_hp
	await foe.execute_combat_sequence(units.ally, _poke(), presenter)
	assert_lt(foe.current_hp, foe_hp_before, "Ernesto's swing landed")
	assert_eq(ernesto.assigned_move.current_uses, 4, "it costs a use of his counter move")
	assert_true(ernesto.reaction_swing_spent)
	var opens := presenter.beats_named("open")
	assert_eq(opens.size(), 2, "the foe's exchange, then his own")
	assert_eq(opens[1].attacker, ernesto.unit_name)
	assert_eq(presenter.beats_named("callout").back().text, LookoutPassive.CALLOUT)


func test_his_swing_waits_for_the_foes_exchange_to_close() -> void:
	var units := _setup()
	var presenter := RecordingPresenter.new()
	await units.foe.execute_combat_sequence(units.ally, _poke(), presenter)
	var names := presenter.beat_names()
	assert_eq(names.find("close"), names.rfind("open") - 1, "close, then his open")


func test_once_per_enemy_turn() -> void:
	var units := _setup()
	var foe: Unit = units.foe
	var ernesto: Unit = units.ernesto
	await foe.execute_combat_sequence(units.ally, _poke(), RecordingPresenter.new())
	await foe.execute_combat_sequence(units.ally, _poke(), RecordingPresenter.new())
	assert_eq(ernesto.assigned_move.current_uses, 4, "the second hit draws nothing")
	ernesto.refresh_unit()
	await foe.execute_combat_sequence(units.ally, _poke(), RecordingPresenter.new())
	assert_eq(ernesto.assigned_move.current_uses, 3, "a new turn, a new swing")


func test_a_miss_draws_nothing() -> void:
	var units := _setup()
	await units.foe.execute_combat_sequence(units.ally, _poke(1, -500), RecordingPresenter.new())
	assert_false(units.ernesto.reaction_swing_spent)


func test_an_ally_two_tiles_off_draws_nothing() -> void:
	var units := _setup(1, 3, 4, 3)
	await units.foe.execute_combat_sequence(units.ally, _poke(), RecordingPresenter.new())
	assert_false(units.ernesto.reaction_swing_spent)


func test_a_foe_out_of_reach_draws_nothing() -> void:
	var units := _setup(2, 3, 4, 1)
	await units.foe.execute_combat_sequence(units.ally, _poke(), RecordingPresenter.new())
	assert_false(units.ernesto.reaction_swing_spent, "his counter move reaches 1, the foe is 2 off")


func test_a_hit_on_him_draws_nothing() -> void:
	var units := _setup(3, 2, 4)
	units.ernesto.assigned_move = null  # no counter muddying the count
	await units.foe.execute_combat_sequence(units.ernesto, _poke(), RecordingPresenter.new())
	assert_false(units.ernesto.reaction_swing_spent, "Lookout watches his neighbors, not himself")


func test_his_swing_can_drop_the_foe() -> void:
	var units := _setup()
	var foe: Unit = units.foe
	var ernesto: Unit = units.ernesto
	ernesto.assigned_move.base_power = 50
	foe.current_hp = 1
	units.ally.assigned_move = null
	var presenter := RecordingPresenter.new()
	await foe.execute_combat_sequence(units.ally, _poke(), presenter)
	assert_true(foe.is_defeated())
	assert_null(foe.current_tile, "its tile is cleared")
	assert_gt(presenter.beat_names().rfind("death"), presenter.beat_names().rfind("open"))
