## EnemyPlan: the enemy side's plan for a phase. These pin what a player
## should be able to call: the pack masses outside your reach and crosses it
## together, the reckless one doesn't wait and the cautious one trails, the
## side collapses on one mark, and the kill goes before the swing and the
## swing before the walk.
extends GutTest


const UNIT_SCENE: String = "res://scenes/battle/unit.tscn"
const GRUNT_PATH: String = "res://data/characters/grunt.json"
const NAPDAWG_PATH: String = "res://data/characters/napdawg.json"

var _saved_players: Array[Unit] = []
var _saved_enemies: Array[Unit] = []
var _saved_plan: EnemyPlan = null


func before_each() -> void:
	GridManager.clear_grid()
	_saved_players = TurnManager._player_units
	_saved_enemies = TurnManager._enemy_units
	_saved_plan = TurnManager._enemy_plan
	TurnManager._player_units = [] as Array[Unit]
	TurnManager._enemy_units = [] as Array[Unit]


func after_each() -> void:
	TurnManager._player_units = _saved_players
	TurnManager._enemy_units = _saved_enemies
	TurnManager._enemy_plan = _saved_plan
	TurnManager._battle_ended = false
	TurnManager._is_processing_phase = false


func after_all() -> void:
	GridManager.clear_grid()


# =============================================================================
# HELPERS
# =============================================================================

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
			tile.position = Vector2(x * 16, y * 16)
			tile.terrain_type_name = "Plains"
			GridManager.register_tile(tile)


## A Grunt with only `moves`, no passives, HP to spare, 3 tiles of movement.
func _unit(faction: Enums.UnitFaction, x: int, y: int, moves: Array = []) -> Unit:
	var unit: Unit = (load(UNIT_SCENE) as PackedScene).instantiate() as Unit
	unit.character_json_path = GRUNT_PATH
	unit.faction = faction
	add_child_autofree(unit)
	unit.initialize(GridManager.get_tile(x, y))
	unit.unit_name = "%s %d,%d" % ["foe" if faction == Enums.UnitFaction.PLAYER else "enemy", x, y]
	unit.character_data.equipped_passives = []
	var typed_moves: Array[Move] = []
	for move: Move in moves:
		typed_moves.append(move)
	unit.character_data.equipped_moves = typed_moves
	unit.character_data.move_distance = 3
	unit.assigned_move = null
	unit.character_data.base_max_hp += 80
	unit.current_hp = unit.character_data.max_hp
	if faction == Enums.UnitFaction.PLAYER:
		TurnManager._player_units.append(unit)
	else:
		TurnManager._enemy_units.append(unit)
	return unit


func _attack(move_name: String, power: int) -> Move:
	var move := Move.new()
	move.move_name = move_name
	move.damage_type = Enums.DamageType.PHYSICAL
	move.base_power = power
	move.accuracy = 500
	move.attack_range = 1
	move.max_uses = 5
	move.current_uses = 5
	return move


## A player unit that hits hard and answers a swing: its reach (3 tiles of
## walking and 1 of arm) is the line the pack masses at.
func _foe(x: int, y: int, power: int = 30) -> Unit:
	var foe := _unit(Enums.UnitFaction.PLAYER, x, y, [_attack("Wallop", power)])
	foe.assigned_move = foe.character_data.equipped_moves[0]
	return foe


## An enemy with its orders and a rolled personality, the way a mission spawns it.
func _enemy(x: int, y: int, personality: String = "steady",
		order: Enums.AIBehaviorType = Enums.AIBehaviorType.CHARGE, moves: Array = []) -> Unit:
	var enemy := _unit(Enums.UnitFaction.ENEMY, x, y, moves if not moves.is_empty() else [_attack("Bonk", 10)])
	var ai := EnemyAI.new()
	ai.name = "EnemyAI"
	ai.behavior_type = order
	ai.personality = EnemyPersonality.named(personality)
	ai.pick_margin = 0.0
	ai.think_delay = 0.0
	ai.move_delay = 0.0
	ai.attack_delay = 0.0
	enemy.add_child(ai)
	return enemy


func _plan(previous: EnemyPlan = null) -> EnemyPlan:
	return EnemyPlan.make(TurnManager._enemy_units, previous)


func _orders(unit: Unit) -> EnemyAI:
	return unit.get_node("EnemyAI") as EnemyAI


func _cell(tile: Tile) -> Vector2i:
	return Vector2i(tile.grid_x, tile.grid_y)


func _names(units: Array[Unit]) -> Array[String]:
	var names: Array[String] = []
	for unit: Unit in units:
		names.append(unit.unit_name)
	return names


func _wait_on(options: Array[EnemyTactics.Option], x: int, y: int) -> EnemyTactics.Option:
	for option: EnemyTactics.Option in options:
		if option.move == null and _cell(option.stand) == Vector2i(x, y):
			return option
	fail_test("no wait at [%d,%d]" % [x, y])
	return null


func _put(unit: Unit, x: int, y: int) -> void:
	unit._claim_tile_keep_position(GridManager.get_tile(x, y))


# =============================================================================
# THE PACK: MASS, THEN CROSS TOGETHER
# =============================================================================

func test_the_pack_masses_until_its_last_member_reaches_the_line() -> void:
	_open_grid(14, 3)
	var foe := _foe(0, 1)
	var front := _enemy(6, 1)
	_enemy(11, 1)
	var plan := _plan()
	assert_eq(plan.stance, EnemyPlan.Stance.FORM_UP)
	assert_eq(_names(plan.pack), ["enemy 6,1", "enemy 11,1"] as Array[String], "nearest the foe first")
	assert_true(plan.is_massing(), "the front is at the line, waiting for the rear")
	assert_false(plan.commits(front))
	assert_null(plan.mark, "nobody can swing yet, and nobody is going in")
	var alone := _orders(front).choose()
	var planned := _orders(front).choose(plan)
	assert_eq(_cell(planned.stand), _cell(alone.stand), "forming up changes nothing in what a unit does")
	assert_false(ThreatCalculator.threatened_cells(foe).has(_cell(planned.stand)),
			"it waits outside the foe's reach")


func test_the_pack_crosses_together_once_all_are_at_the_line() -> void:
	_open_grid(14, 3)
	var foe := _foe(0, 1)
	var front := _enemy(6, 1)
	var rear := _enemy(7, 1)
	var plan := _plan()
	assert_eq(plan.stance, EnemyPlan.Stance.STRIKE)
	assert_false(plan.is_massing())
	assert_eq(plan.mark, foe, "with nobody in swinging range yet, the pack heads for the nearest foe")
	var reach := ThreatCalculator.threatened_cells(foe)
	for unit: Unit in [front, rear]:
		assert_true(plan.commits(unit))
		assert_false(reach.has(_cell(_orders(unit).choose().stand)), "alone, %s stops short of the foe's reach" % unit.unit_name)
		assert_true(reach.has(_cell(_orders(unit).choose(plan).stand)), "with the pack, it crosses")


func test_a_strike_shares_the_danger_with_those_still_to_come() -> void:
	_open_grid(14, 3)
	_foe(0, 1)
	var front := _enemy(6, 1)
	var rear := _enemy(7, 1)
	var steady := EnemyPersonality.named("steady")
	var alone: float = _wait_on(EnemyTactics.options_for(front, steady), 3, 1).parts.risk
	var plan := _plan()
	var shared: float = _wait_on(EnemyTactics.options_for(front, steady, plan), 3, 1).parts.risk
	assert_gt(alone, 0.0)
	assert_almost_eq(shared, alone / 2.0, 0.01, "the rear will stand in that reach too, and the foe swings once")
	rear.can_act = false
	var left_alone: float = _wait_on(EnemyTactics.options_for(front, steady, plan), 3, 1).parts.risk
	assert_almost_eq(left_alone, alone, 0.01, "a unit that had its turn counts where it stands, not where it could have gone")


func test_a_straggler_past_the_horizon_is_not_waited_for() -> void:
	_open_grid(14, 3)
	_foe(0, 1)
	_enemy(6, 1)
	var straggler := _enemy(13, 1)
	var plan := _plan()
	assert_eq(_names(plan.pack), ["enemy 6,1"] as Array[String])
	assert_eq(plan.stance, EnemyPlan.Stance.STRIKE, "the pack that is here goes")
	assert_true(plan.commits(straggler), "and the straggler hurries after it: in a strike nobody dawdles")


func test_a_committed_walker_closes_at_pace() -> void:
	_open_grid(14, 3)
	_foe(0, 1)
	_enemy(6, 1)
	var straggler := _enemy(13, 1)
	var plan := _plan()
	var options := plan.narrow(straggler, EnemyTactics.options_for(straggler, EnemyPersonality.named("steady"), plan))
	assert_false(options.is_empty())
	for option: EnemyTactics.Option in options:
		assert_gte(option.stand.grid_x, 10, "%s: no backing off" % option.describe())
		assert_lte(option.stand.grid_x, 11, "%s: three tiles of walking, give or take a step" % option.describe())


func test_a_committed_unit_with_nowhere_to_go_still_has_its_turn() -> void:
	_open_grid(3, 1)
	GridManager.get_tile(1, 0).terrain_type_name = "Wall"
	_foe(2, 0)
	var boxed_in := _enemy(0, 0, "reckless")
	var plan := _plan()
	assert_true(plan.commits(boxed_in))
	var options := plan.narrow(boxed_in, EnemyTactics.options_for(boxed_in, EnemyPersonality.named("reckless"), plan))
	assert_eq(options.size(), 1, "staying put is always left")
	assert_eq(_cell(options[0].stand), Vector2i(0, 0))


# =============================================================================
# PERSONALITY AND ORDERS BEND IT
# =============================================================================

func test_a_reckless_unit_never_waits_and_never_calls_the_strike() -> void:
	_open_grid(14, 3)
	var foe := _foe(0, 1)
	var hothead := _enemy(7, 1, "reckless")
	var patient := _enemy(11, 1)
	var plan := _plan()
	assert_eq(_names(plan.pack), ["enemy 11,1"] as Array[String], "the pack is those that wait for each other")
	assert_eq(plan.stance, EnemyPlan.Stance.FORM_UP, "one hothead at the line isn't the pack arriving")
	assert_false(plan.is_massing())
	assert_true(plan.commits(hothead))
	assert_false(plan.commits(patient))
	assert_true(ThreatCalculator.threatened_cells(foe).has(_cell(_orders(hothead).choose(plan).stand)),
			"it goes in alone")


func test_a_cautious_unit_trails_the_charge_by_a_phase() -> void:
	_open_grid(14, 3)
	_foe(0, 1)
	var bold := _enemy(6, 1)
	var wary := _enemy(7, 1, "cautious")
	var first := _plan()
	assert_eq(first.stance, EnemyPlan.Stance.STRIKE)
	assert_true(first.commits(bold))
	assert_false(first.commits(wary), "it lets the others open the fight")
	var second := _plan(first)
	assert_true(second.commits(wary), "then follows them in")


func test_only_reckless_skips_the_pack_and_only_cautious_trails() -> void:
	for key: String in ["steady", "reckless", "cautious", "ruthless", "loyal"]:
		var personality := EnemyPersonality.named(key)
		assert_eq(personality.waits_for_pack, key != "reckless", key)
		assert_eq(personality.trails_charge, key == "cautious", key)


func test_units_kept_by_their_orders_are_not_in_the_pack() -> void:
	_open_grid(14, 3)
	_foe(0, 1)
	var holder := _enemy(6, 1, "steady", Enums.AIBehaviorType.HOLD)
	var ward := _enemy(9, 1, "steady", Enums.AIBehaviorType.HOLD)
	ward.character_json_path = NAPDAWG_PATH
	var guard := _enemy(8, 1, "steady", Enums.AIBehaviorType.GUARD)
	_orders(guard).ward_key = "napdawg"
	var plan := _plan()
	assert_true(plan.pack.is_empty(), "a holder nobody has roused and a guard with its ward alive stay out")
	assert_eq(plan.stance, EnemyPlan.Stance.FORM_UP)
	for unit: Unit in [holder, ward, guard]:
		assert_false(plan.commits(unit))
	assert_eq(plan.order.size(), 3, "they still get their turns")


func test_a_roused_holder_joins_the_fight() -> void:
	_open_grid(14, 3)
	_foe(3, 1)
	var holder := _enemy(6, 1, "steady", Enums.AIBehaviorType.HOLD)
	var plan := _plan()
	assert_eq(_names(plan.pack), ["enemy 6,1"] as Array[String])
	assert_eq(plan.stance, EnemyPlan.Stance.STRIKE)
	assert_true(plan.commits(holder))


# =============================================================================
# THE MARK
# =============================================================================

func test_the_side_collapses_on_the_foe_it_can_drop_together() -> void:
	_open_grid(7, 5)
	var wounded := _foe(3, 2, 5)
	var healthy := _unit(Enums.UnitFaction.PLAYER, 3, 4)
	var west := _enemy(1, 2)
	var east := _enemy(5, 2)
	var north := _enemy(3, 0)
	var one_swing: int = DamageCalculator.calculate_damage(west, wounded, west.character_data.equipped_moves[0])
	wounded.current_hp = 2 * one_swing + 1
	assert_eq(_orders(west).choose().target, healthy, "alone, each takes the swing that draws no answer")
	var plan := _plan()
	assert_eq(plan.mark, wounded, "three swings drop it, where two only dent the other")
	assert_almost_eq(float(plan.tally[wounded]), 3.0 * one_swing, 0.01)
	assert_almost_eq(float(plan.tally[healthy]), 2.0 * one_swing, 0.01, "one unit a stand, one swing a unit")
	for unit: Unit in [west, east, north]:
		var choice := _orders(unit).choose(plan)
		assert_eq(choice.target, wounded, "%s swings at the mark" % unit.unit_name)
		assert_gt(float(choice.parts.assist), 0.0)


func test_the_mark_lands_where_the_swings_were_already_going() -> void:
	_open_grid(7, 5)
	var guarded := _foe(3, 2, 5)
	var open := _unit(Enums.UnitFaction.PLAYER, 3, 4)
	var west := _enemy(1, 2)
	var east := _enemy(5, 2)
	_enemy(3, 0)
	var one_swing: int = DamageCalculator.calculate_damage(west, guarded, west.character_data.equipped_moves[0])
	guarded.current_hp = 2 * one_swing
	open.current_hp = int(1.5 * one_swing)
	var plan := _plan()
	assert_gte(float(plan.tally[guarded]), float(guarded.current_hp), "together they could drop either one")
	assert_gte(float(plan.tally[open]), float(open.current_hp))
	assert_almost_eq(float(plan.lean[open]), 2.0 * one_swing, 0.01, "two of the three were swinging at this one anyway")
	assert_eq(plan.mark, open, "so that's the call: what it announces is what you then watch happen")
	for unit: Unit in [west, east]:
		assert_eq(_orders(unit).choose(plan).target, open)


func test_nobody_is_marked_while_nobody_means_to_swing() -> void:
	_open_grid(14, 3)
	var foe := _foe(0, 1)
	_enemy(4, 1)
	_enemy(9, 1)
	var plan := _plan()
	assert_eq(plan.stance, EnemyPlan.Stance.FORM_UP)
	assert_gt(float(plan.tally.get(foe, 0.0)), 0.0, "the front could walk up and swing")
	assert_true(plan.lean.is_empty(), "but by its own sums it won't, into that counter")
	assert_null(plan.mark, "so nothing is called over anyone")


func test_a_swing_that_drops_the_mark_alone_earns_no_assist_on_top() -> void:
	_open_grid(3, 1)
	var foe := _foe(0, 0)
	foe.current_hp = 1
	var enemy := _enemy(1, 0)
	var plan := _plan()
	assert_eq(plan.mark, foe)
	var choice := _orders(enemy).choose(plan)
	assert_eq(choice.target, foe)
	assert_gt(float(choice.parts.kill), 0.0)
	assert_eq(float(choice.parts.assist), 0.0, "the kill is already its own")


func test_last_phases_mark_is_kept_while_it_stands() -> void:
	_open_grid(7, 1)
	var left := _unit(Enums.UnitFaction.PLAYER, 1, 0)
	var right := _unit(Enums.UnitFaction.PLAYER, 5, 0)
	_enemy(3, 0)
	var first_pick: Unit = _plan().mark
	assert_not_null(first_pick)
	var other: Unit = right if first_pick == left else left
	var last := EnemyPlan.new()
	last.mark = other
	assert_eq(_plan(last).mark, other, "an even choice stays with last phase's mark: the hunt doesn't flit")
	other.current_hp = 0
	other.is_defeated_flag = true
	assert_eq(_plan(last).mark, first_pick, "a fallen mark is let go")


# =============================================================================
# WHO ACTS WHEN
# =============================================================================

func test_the_kill_goes_first_then_the_softener_then_the_swing_then_the_walk() -> void:
	_open_grid(12, 5)
	var dying := _unit(Enums.UnitFaction.PLAYER, 1, 2)
	dying.current_hp = 1
	_unit(Enums.UnitFaction.PLAYER, 5, 2)
	_enemy(11, 2)
	_enemy(6, 2)
	var shiv := MoveData.get_move("Shiv")
	assert_not_null(shiv, "Shiv is in the move bank")
	_enemy(5, 3, "steady", Enums.AIBehaviorType.CHARGE, [shiv])
	_enemy(1, 3)
	var plan := _plan()
	assert_eq(_names(plan.order), ["enemy 1,3", "enemy 5,3", "enemy 6,2", "enemy 11,2"] as Array[String],
			"spawned walker, swinger, softener, killer: it acts the other way round")


func test_the_phase_runs_in_the_plans_order() -> void:
	_open_grid(12, 3)
	var foe := _unit(Enums.UnitFaction.PLAYER, 5, 1)
	var walker := _enemy(11, 1)
	var swinger := _enemy(6, 1)
	var acted: Array[String] = []
	walker.movement_started.connect(func(unit: Unit) -> void: acted.append(unit.unit_name))
	swinger.combat_started.connect(func(attacker: Unit, _defender: Unit) -> void: acted.append(attacker.unit_name))
	TurnManager._enemy_plan = null
	await TurnManager._process_enemy_phase()
	assert_eq(acted, ["enemy 6,1", "enemy 11,1"] as Array[String], "the swing lands before the walker sets off")
	assert_eq(TurnManager._enemy_plan.mark, foe, "and the plan is kept for the next phase")
	assert_false(walker.can_act or swinger.can_act, "everyone had a turn")
	assert_lt(foe.current_hp, foe.character_data.max_hp)


# =============================================================================
# HOW IT READS
# =============================================================================

func test_the_plan_says_what_changed() -> void:
	_open_grid(14, 3)
	var foe := _foe(0, 1)
	var front := _enemy(6, 1)
	var rear := _enemy(11, 1)
	var massing := _plan()
	assert_eq(TurnManager.plan_cues(massing, null), [[front, TurnManager.PLAN_CUE_FORM_UP]],
			"called once, over the unit at the line")
	var still_massing := _plan(massing)
	assert_eq(TurnManager.plan_cues(still_massing, massing), [], "nothing new, nothing said")
	_put(rear, 7, 1)
	var going := _plan(still_massing)
	assert_eq(TurnManager.plan_cues(going, still_massing),
			[[foe, TurnManager.PLAN_CUE_MARKED], [front, TurnManager.PLAN_CUE_CHARGE]],
			"the mark is called over the unit it falls on, then the charge")
	assert_eq(TurnManager.plan_cues(_plan(going), going), [], "the same hunt next phase needs no telling")
