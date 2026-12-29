## Stride: after the player's unit drops a foe, it moves again with what's left
## of its movement, and nothing else. Drives the real flow from the moment the
## attack resolves (Actions._settle); the exchange itself is stood in for by a
## fallen foe, so no kill XP can open a level-up panel.
extends GutTest


const UNIT_SCENE: String = "res://scenes/battle/unit.tscn"
const SPACEMAN_PATH: String = "res://data/characters/spaceman.json"  # move 5


func before_each() -> void:
	GridManager.clear_grid()


func after_each() -> void:
	ActionMenuManager.hide_action_menu()
	InputManager._cancel_and_deselect()
	InputManager.enable_input()
	GameStateManager.clear_state_stack()
	GameStateManager.change_state(Enums.InputState.DEFAULT)


func after_all() -> void:
	GridManager.clear_grid()


func _open_row(max_x: int) -> void:
	for x: int in range(max_x + 1):
		var tile := Tile.new()
		var sprite := Sprite2D.new()
		sprite.name = "Sprite2D"
		tile.add_child(sprite)
		add_child_autofree(tile)
		tile.position = Vector2(x * 16, 0)
		tile.grid_x = x
		tile.grid_y = 0
		tile.terrain_type_name = "Plains"
		GridManager.register_tile(tile)


func _spawn(x: int, faction: Enums.UnitFaction, passives: Array = []) -> Unit:
	var unit: Unit = (load(UNIT_SCENE) as PackedScene).instantiate() as Unit
	unit.character_json_path = SPACEMAN_PATH
	unit.faction = faction
	add_child_autofree(unit)
	unit.initialize(GridManager.get_tile(x, 0))
	unit.character_data.equipped_passives = passives
	return unit


func _tile(x: int) -> Tile:
	return GridManager.get_tile(x, 0)


## The player's unit walks 0 → 2 (staged, then played, as an attack commits)
## and a foe out of reach has just fallen to it.
func _walk_two_and_kill(passives: Array) -> Array[Unit]:
	_open_row(9)
	var unit := _spawn(0, Enums.UnitFaction.PLAYER, passives)
	var foe := _spawn(9, Enums.UnitFaction.ENEMY)
	InputManager.select_unit(unit)
	InputManager._handle_movement_planning_press(_tile(2))
	InputManager._handle_movement_planning_press(_tile(2))
	ActionMenuManager.hide_action_menu()
	await unit.play_deferred_walk()
	foe.current_hp = 0
	return [unit, foe] as Array[Unit]


## The attack that dropped (or didn't) the foe has just played out.
func _resolve(pair: Array[Unit]) -> void:
	var attack := GameAction.new(GameAction.Kind.USE_MOVE, "", pair[0])
	attack.target = pair[1]
	Actions._settle(attack)


func test_a_kill_reopens_planning_with_the_movement_left() -> void:
	var pair := await _walk_two_and_kill(["Stride"])
	var unit := pair[0]
	_resolve(pair)
	assert_true(unit.striding)
	assert_true(unit.can_act, "the turn waits on the second walk")
	assert_eq(InputManager.get_selected_unit(), unit)
	assert_true(GridManager.is_in_current_movement_range(_tile(5)), "2 walked, 3 left")
	assert_false(GridManager.is_in_current_movement_range(_tile(6)))


func test_the_second_walk_ends_the_turn() -> void:
	var pair := await _walk_two_and_kill(["Stride"])
	var unit := pair[0]
	_resolve(pair)
	InputManager._handle_movement_planning_press(_tile(4))
	await InputManager._execute_movement()
	assert_eq(unit.current_tile, _tile(4))
	assert_false(unit.can_act)
	assert_false(unit.striding)


func test_leaving_the_stride_ends_the_turn_where_it_stands() -> void:
	var pair := await _walk_two_and_kill(["Stride"])
	var unit := pair[0]
	_resolve(pair)
	InputManager._handle_escape()
	assert_false(unit.can_act)
	assert_eq(unit.current_tile, _tile(2), "the walk to the kill is final, no snap back")


func test_pressing_itself_stays_put() -> void:
	var pair := await _walk_two_and_kill(["Stride"])
	var unit := pair[0]
	_resolve(pair)
	InputManager._handle_movement_planning_press(_tile(2))
	assert_false(unit.can_act)
	assert_false(ActionMenuManager._is_visible, "no second action")


func test_without_stride_a_kill_ends_the_turn() -> void:
	var pair := await _walk_two_and_kill([])
	_resolve(pair)
	assert_false(pair[0].can_act)


func test_no_kill_no_stride() -> void:
	var pair := await _walk_two_and_kill(["Stride"])
	pair[1].current_hp = 10
	_resolve(pair)
	assert_false(pair[0].can_act)
	assert_false(pair[0].striding)


func test_an_undone_walk_isnt_spent() -> void:
	_open_row(5)
	var unit := _spawn(0, Enums.UnitFaction.PLAYER)
	assert_true(unit.add_waypoint(_tile(2)))
	await unit.execute_planned_movement()
	assert_gt(unit.movement_spent_this_turn, 0)
	unit.cancel_movement()
	assert_eq(unit.movement_spent_this_turn, 0)
