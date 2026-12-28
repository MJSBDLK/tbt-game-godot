## A battle small enough for a test: 8x3 plains, the player's Max (_hero) with a
## bystander beside him, and a foe (_foe) four tiles off. Extend it by path.
extends GutTest


const UNIT_SCENE: String = "res://scenes/battle/unit.tscn"
const SPACEMAN_PATH: String = "res://data/characters/spaceman.json"  # move 5

var _hero: Unit = null
## Somebody left to act, so the enemy's turn doesn't start under a test.
var _bystander: Unit = null
var _foe: Unit = null


func before_each() -> void:
	GridManager.clear_grid()
	for x: int in 8:
		for y: int in 3:
			_add_tile(x, y)
	_hero = _spawn(0, 1, Enums.UnitFaction.PLAYER)
	_bystander = _spawn(0, 0, Enums.UnitFaction.PLAYER)
	_foe = _spawn(4, 1, Enums.UnitFaction.ENEMY)
	TurnManager._is_processing_phase = false
	TurnManager.current_phase = Enums.TurnPhase.PLAYER_PHASE
	TurnManager._player_units = [_hero, _bystander] as Array[Unit]
	TurnManager._enemy_units = [_foe] as Array[Unit]


func after_each() -> void:
	ActionMenuManager.hide_action_menu()
	_hero.striding = false
	InputManager._cancel_and_deselect()
	InputManager.enable_input()
	GameStateManager.clear_state_stack()
	GameStateManager.change_state(Enums.InputState.DEFAULT)
	TurnManager._player_units = [] as Array[Unit]
	TurnManager._enemy_units = [] as Array[Unit]


func after_all() -> void:
	GridManager.clear_grid()


func _add_tile(x: int, y: int) -> void:
	var tile := Tile.new()
	var sprite := Sprite2D.new()
	sprite.name = "Sprite2D"
	tile.add_child(sprite)
	add_child_autofree(tile)
	tile.grid_x = x
	tile.grid_y = y
	tile.terrain_type_name = "Plains"
	GridManager.register_tile(tile)


func _spawn(x: int, y: int, faction: Enums.UnitFaction) -> Unit:
	var unit: Unit = (load(UNIT_SCENE) as PackedScene).instantiate() as Unit
	unit.character_json_path = SPACEMAN_PATH
	unit.faction = faction
	add_child_autofree(unit)
	unit.initialize(GridManager.get_tile(x, y))
	unit.character_data.equipped_passives = []
	return unit


func _give(unit: Unit, move_names: Array[String]) -> void:
	var moves: Array[Move] = []
	for move_name: String in move_names:
		moves.append(MoveData.get_move(move_name))
	unit.character_data.equipped_moves = moves
	unit.assigned_move = moves[0]


## The action called `label` on `unit`'s list, or null.
func _find_action(unit: Unit, label: String, stand: Tile = null) -> GameAction:
	for action: GameAction in Actions.for_unit(unit, stand):
		if action.label == label:
			return action
	return null


func _tile(x: int, y: int) -> Tile:
	return GridManager.get_tile(x, y)


func _open_a_stride() -> void:
	InputManager.select_unit(_hero)
	_hero.striding = true
