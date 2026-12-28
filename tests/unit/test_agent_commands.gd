## The agent CLI's orders (AgentCommands): a refused one changes nothing, a good
## one goes through InputManager like a player's presses. Whole games are played
## through tools/play/play.js, not here.
extends GutTest


const UNIT_SCENE: String = "res://scenes/battle/unit.tscn"
const SPACEMAN_PATH: String = "res://data/characters/spaceman.json"  # move 5

var _events: AgentEvents = null
var _commands: AgentCommands = null
var _hero: Unit = null
var _foe: Unit = null


func before_each() -> void:
	GridManager.clear_grid()
	for x: int in 8:
		for y: int in 3:
			_add_tile(x, y)
	_hero = _spawn(0, 1, Enums.UnitFaction.PLAYER)
	# Somebody left to act, so the enemy's turn doesn't start under a test.
	var bystander := _spawn(0, 0, Enums.UnitFaction.PLAYER)
	_foe = _spawn(4, 1, Enums.UnitFaction.ENEMY)
	TurnManager._player_units = [_hero, bystander] as Array[Unit]
	TurnManager._enemy_units = [_foe] as Array[Unit]
	_events = AgentEvents.new()
	_events._meet_everyone()
	_commands = AgentCommands.new(get_tree(), _events)


func after_each() -> void:
	ActionMenuManager.hide_action_menu()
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


func _plan(order: String) -> Dictionary:
	_commands._problem = ""
	return _commands._plan(order.split(" "))


func _give(unit: Unit, move_names: Array[String]) -> void:
	var moves: Array[Move] = []
	for move_name: String in move_names:
		moves.append(MoveData.get_move(move_name))
	unit.character_data.equipped_moves = moves
	unit.assigned_move = moves[0]


# =============================================================================
# READING AN ORDER
# =============================================================================

func test_an_attack_order_reads_into_its_parts() -> void:
	var order := AgentCommands.parse_order("ernesto to 3,-2 Pull Back on grunt2 side 4,-2".split(" "))
	assert_eq(order.problem, "")
	assert_eq(order.unit, "ernesto")
	assert_eq(order.to, Vector2i(3, -2))
	assert_eq(order.move, "Pull Back")
	assert_eq(order.target, "grunt2")
	assert_eq(order.side, Vector2i(4, -2))


func test_a_wait_can_arm_a_counter() -> void:
	var order := AgentCommands.parse_order("maam arm Double Tap wait".split(" "))
	assert_eq(order.problem, "")
	assert_true(order.waits)
	assert_eq(order.arm, "Double Tap")
	assert_null(order.to)


func test_broken_orders_say_why() -> void:
	for words: String in ["maam to", "maam to here wait", "maam Slash on grunt1 side", "maam Slash wait"]:
		assert_ne(AgentCommands.parse_order(words.split(" ")).problem, "", words)


func test_units_sharing_a_name_are_numbered() -> void:
	assert_eq(_events.handle_of(_hero), "max_stellar1")
	assert_eq(_events.handle_of(_foe), "max_stellar3")
	assert_eq(AgentEvents.handle_for_name("Ma'am"), "maam")


func test_a_dropped_recorder_stops_listening() -> void:
	var recorder: WeakRef = weakref(AgentEvents.new())
	assert_null(recorder.get_ref(), "its signals don't keep it alive")


# =============================================================================
# CHECKING IT
# =============================================================================

func test_a_refused_order_changes_nothing() -> void:
	_give(_hero, ["Bonk"])
	for order: String in ["max_stellar1 to 7,2 wait", "max_stellar1 to 4,1 wait", "max_stellar1 Bonk on max_stellar3",
			"max_stellar1 Slash on max_stellar3", "max_stellar3 wait", "max wait", "9,9 wait", "max_stellar1 to 1,1"]:
		_plan(order)
		assert_ne(_commands._problem, "", order)
		assert_eq(_hero.current_tile, GridManager.get_tile(0, 1), order)
		assert_eq(GridManager.get_tile(0, 1).current_unit, _hero, order)
		assert_eq(GameStateManager.current_state, Enums.InputState.DEFAULT, order)


func test_a_refused_walk_says_why_and_where_instead() -> void:
	_plan("max_stellar1 to 4,1 wait")
	assert_string_contains(_commands._problem, "max_stellar3 stands there. The nearest it can: 3,1")
	_plan("max_stellar1 to 7,2 wait")
	assert_string_contains(_commands._problem, "out of its reach")
	_plan("max_stellar1 to 40,2 wait")
	assert_string_contains(_commands._problem, "no such cell")


func test_the_target_is_checked_from_where_the_walk_ends() -> void:
	_give(_hero, ["Bonk"])
	var plan := _plan("max_stellar1 to 3,1 Bonk on max_stellar3")
	assert_eq(_commands._problem, "")
	assert_eq(plan.aim, _foe.current_tile)
	assert_eq(_hero.current_tile, GridManager.get_tile(0, 1), "only asked, not walked")


func test_a_forecast_counts_who_stands_near_the_new_spot() -> void:
	_give(_foe, ["Bonk"])
	_foe.character_data.base_strength = 30
	_hero.character_data.base_defense = 12
	_hero.character_data.equipped_passives = ["Close Ranks"]  # tougher next to an ally
	PassiveEffectsSystem.recompute_all()
	var damage := func() -> int:
		return DamageCalculator.forecast_damage(_foe, _hero, _foe.assigned_move, true)
	var beside_an_ally: int = damage.call()
	var staged: int = AgentView.standing_at(_hero, GridManager.get_tile(3, 1), damage)
	assert_eq(damage.call(), beside_an_ally, "asking leaves no trace")
	_hero.move_to_tile(GridManager.get_tile(3, 1))
	PassiveEffectsSystem.recompute_all()
	assert_eq(staged, damage.call())
	assert_ne(staged, beside_an_ally)


func test_a_spent_move_is_refused() -> void:
	_give(_hero, ["Bonk"])
	_hero.character_data.equipped_moves[0].current_uses = 0
	_plan("max_stellar1 to 3,1 Bonk on max_stellar3")
	assert_string_contains(_commands._problem, "no uses left")


func test_a_sideways_push_asks_for_the_side() -> void:
	_give(_hero, ["Gust"])
	_plan("max_stellar1 to 3,1 Gust on max_stellar3")
	assert_string_contains(_commands._problem, "4,2")
	assert_string_contains(_commands._problem, "4,0")
	var plan := _plan("max_stellar1 to 3,1 Gust on max_stellar3 side 4,0")
	assert_eq(_commands._problem, "")
	assert_eq(plan.side, GridManager.get_tile(4, 0))


# =============================================================================
# PRESSING IT
# =============================================================================

func test_walk_arm_and_wait() -> void:
	_give(_hero, ["Bonk", "Sidearm"])
	_commands._press(_plan("max_stellar1 to 2,1 arm Sidearm wait"))
	await wait_until(func() -> bool: return not _hero.can_act, 3.0)
	assert_false(_hero.can_act)
	assert_eq(_hero.current_tile, GridManager.get_tile(2, 1))
	assert_eq(_hero.assigned_move.move_name, "Sidearm")
	assert_has(Array(_events.take()), "max_stellar1 walks to 2,1")


func test_an_attack_is_aimed_at_the_target() -> void:
	_give(_hero, ["Bonk"])
	watch_signals(_hero)
	_commands._press(_plan("max_stellar1 to 3,1 Bonk on max_stellar3"))
	await wait_until(func() -> bool: return not _hero.can_act, 10.0)
	assert_signal_emitted(_hero, "combat_started")
	assert_eq(_hero.current_tile, GridManager.get_tile(3, 1))
	assert_eq(_hero.character_data.equipped_moves[0].current_uses,
			_hero.character_data.equipped_moves[0].max_uses - 1)


func test_a_sideways_push_goes_to_the_side_named() -> void:
	_give(_hero, ["Gust"])
	_hero.character_data.equipped_moves[0].accuracy = 500
	_hero.character_data.base_special = 30  # wins the push
	_foe.character_data.constitution = 1
	_foe.current_hp = 100
	_commands._press(_plan("max_stellar1 to 3,1 Gust on max_stellar3 side 4,0"))
	await wait_until(func() -> bool: return not _hero.can_act, 10.0)
	assert_eq(_foe.current_tile, GridManager.get_tile(4, 0))


func _open_a_stride() -> void:
	InputManager.select_unit(_hero)
	_hero.striding = true


func test_a_striding_unit_only_walks_or_waits() -> void:
	_give(_hero, ["Bonk"])
	_open_a_stride()
	_plan("max_stellar1 to 3,1 Bonk on max_stellar3")
	assert_string_contains(_commands._problem, "only walk or wait")
	_commands._press(_plan("max_stellar1 to 2,1"))
	await wait_until(func() -> bool: return not _hero.can_act, 3.0)
	assert_eq(_hero.current_tile, GridManager.get_tile(2, 1))
	assert_false(_hero.can_act)


func test_a_striding_unit_can_stay_put() -> void:
	_open_a_stride()
	_commands._press(_plan("max_stellar1 wait"))
	assert_false(_hero.can_act)
	assert_eq(_hero.current_tile, GridManager.get_tile(0, 1))


# =============================================================================
# TELLING WHAT HAPPENED
# =============================================================================

func test_a_hit_reads_before_the_health_it_took() -> void:
	_events.take()
	_foe.take_damage(3)
	_hero.combat_hit.emit(_hero, _foe, 3)
	var lines := _events.take()
	assert_eq(lines[0], "max_stellar1 hits max_stellar3 for 3")
	assert_string_contains(lines[1], "max_stellar3 HP")


func test_a_shove_is_told_as_where_it_ends_up() -> void:
	_events.take()
	_foe.move_to_tile(GridManager.get_tile(5, 1))
	assert_eq(_events.take(), PackedStringArray(["max_stellar3 ends up at 5,1"]))
