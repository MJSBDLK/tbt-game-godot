## EnemyTactics and ActionValue: every option an enemy has (where it stands,
## which move, at whom), scored in HP and weighed by its personality. These pin
## the choices a player should be able to call at a glance: the kill, the
## swing that draws no answer, the heal, the charge against the hang-back.
extends GutTest


const UNIT_SCENE: String = "res://scenes/battle/unit.tscn"
const GRUNT_PATH: String = "res://data/characters/grunt.json"

var _saved_players: Array[Unit] = []
var _saved_enemies: Array[Unit] = []


func before_each() -> void:
	GridManager.clear_grid()
	_saved_players = TurnManager._player_units
	_saved_enemies = TurnManager._enemy_units
	TurnManager._player_units = [] as Array[Unit]
	TurnManager._enemy_units = [] as Array[Unit]


func after_each() -> void:
	TurnManager._player_units = _saved_players
	TurnManager._enemy_units = _saved_enemies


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


func _wall(x: int, y: int) -> void:
	GridManager.get_tile(x, y).terrain_type_name = "Wall"


## A Grunt with only `moves`, no passives, nothing armed, and HP to spare.
## Movement floors at 1 (CharacterData.get_effective_move_distance).
func _unit(faction: Enums.UnitFaction, x: int, y: int, moves: Array = [], move_distance: int = 3) -> Unit:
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
	unit.character_data.move_distance = move_distance
	unit.assigned_move = null
	unit.character_data.base_max_hp += 80
	unit.current_hp = unit.character_data.max_hp
	if faction == Enums.UnitFaction.PLAYER:
		TurnManager._player_units.append(unit)
	else:
		TurnManager._enemy_units.append(unit)
	return unit


func _attack(move_name: String, power: int, attack_range: int = 1) -> Move:
	var move := Move.new()
	move.move_name = move_name
	move.damage_type = Enums.DamageType.PHYSICAL
	move.base_power = power
	move.accuracy = 500
	move.attack_range = attack_range
	move.max_uses = 5
	move.current_uses = 5
	return move


func _self_buff() -> Move:
	var move := Move.new()
	move.move_name = "Fortify"
	move.damage_type = Enums.DamageType.SUPPORT
	move.target_type = Enums.TargetType.SELF
	move.attack_range = 0
	move.max_uses = 5
	move.current_uses = 5
	return move


func _bank(move_name: String) -> Move:
	var move := MoveData.get_move(move_name)
	assert_not_null(move, "%s is in the move bank" % move_name)
	return move


func _best(unit: Unit, personality: String = "steady") -> EnemyTactics.Option:
	return EnemyTactics.pick(EnemyTactics.options_for(unit, EnemyPersonality.named(personality)), 0.0)


func _cell(tile: Tile) -> Vector2i:
	return Vector2i(tile.grid_x, tile.grid_y)


## The option that walks `unit` to [x, y] (or stays there) and waits, weighed as steady.
func _wait_on(unit: Unit, x: int, y: int) -> EnemyTactics.Option:
	for option: EnemyTactics.Option in EnemyTactics.options_for(unit, EnemyPersonality.named("steady")):
		if option.move == null and _cell(option.stand) == Vector2i(x, y):
			return option
	fail_test("no wait at [%d,%d]" % [x, y])
	return null


func _option(score: float) -> EnemyTactics.Option:
	var option := EnemyTactics.Option.new()
	option.score = score
	return option


# =============================================================================
# WHICH MOVE, AT WHOM
# =============================================================================

func test_a_kill_beats_a_bigger_hit_that_leaves_them_standing() -> void:
	_open_grid(3, 3)
	var enemy := _unit(Enums.UnitFaction.ENEMY, 1, 1, [_attack("Bonk", 10)], 1)
	var wounded := _unit(Enums.UnitFaction.PLAYER, 0, 1)
	_unit(Enums.UnitFaction.PLAYER, 2, 1)
	wounded.current_hp = 1
	var best := _best(enemy)
	assert_eq(best.target, wounded, "one HP of damage that drops them beats a full hit on the healthy one")


func test_the_hardest_expected_hit_wins() -> void:
	_open_grid(2, 1)
	var tap := _attack("Tap", 5)
	var wallop := _attack("Wallop", 15)
	var enemy := _unit(Enums.UnitFaction.ENEMY, 0, 0, [tap, wallop], 1)
	_unit(Enums.UnitFaction.PLAYER, 1, 0)
	assert_eq(_best(enemy).move, wallop, "slot order doesn't win over a bigger hit")


func test_a_support_move_on_top_does_not_bench_the_attack() -> void:
	_open_grid(2, 1)
	var bonk := _attack("Bonk", 5)
	var enemy := _unit(Enums.UnitFaction.ENEMY, 0, 0, [_self_buff(), bonk], 1)
	_unit(Enums.UnitFaction.PLAYER, 1, 0)
	assert_eq(_best(enemy).move, bonk, "the damaging move in slot 2 is found and swung")


func test_a_cast_that_does_nothing_is_never_an_option() -> void:
	_open_grid(2, 1)
	var fortify := _self_buff()
	var enemy := _unit(Enums.UnitFaction.ENEMY, 0, 0, [fortify], 1)
	_unit(Enums.UnitFaction.PLAYER, 1, 0)
	for option: EnemyTactics.Option in EnemyTactics.options_for(enemy, EnemyPersonality.named("steady")):
		assert_ne(option.move, fortify, "a buff that lands nothing is a wasted use")


func test_a_spent_move_is_passed_over() -> void:
	_open_grid(2, 1)
	var wallop := _attack("Wallop", 15)
	wallop.current_uses = 0
	var tap := _attack("Tap", 5)
	var enemy := _unit(Enums.UnitFaction.ENEMY, 0, 0, [wallop, tap], 1)
	_unit(Enums.UnitFaction.PLAYER, 1, 0)
	assert_eq(_best(enemy).move, tap, "an empty move doesn't silence the whole kit")


func test_only_moves_that_reach_are_considered() -> void:
	# One step, then a reach of 3: the foe at 4 is in Sling's reach, not Bonk's.
	_open_grid(6, 1)
	var sling := _attack("Sling", 5, 3)
	var enemy := _unit(Enums.UnitFaction.ENEMY, 0, 0, [_attack("Bonk", 15), sling], 1)
	_unit(Enums.UnitFaction.PLAYER, 4, 0)
	assert_eq(_best(enemy).move, sling, "the long move is the one that reaches")
	sling.attack_range = 2
	assert_null(_best(enemy).move, "nothing reaches: it waits")


func test_a_swing_that_draws_an_answer_loses_an_even_trade() -> void:
	# Same hit either way, but the left foe has a swing armed to answer with.
	_open_grid(3, 1)
	var enemy := _unit(Enums.UnitFaction.ENEMY, 1, 0, [_attack("Bonk", 6)], 1)
	var answers := _unit(Enums.UnitFaction.PLAYER, 0, 0, [_attack("Poke", 6)], 1)
	answers.assigned_move = answers.character_data.equipped_moves[0]
	var quiet := _unit(Enums.UnitFaction.PLAYER, 2, 0)
	assert_eq(_best(enemy).target, quiet)


func test_capricious_swings_only_what_it_rolled() -> void:
	_open_grid(2, 1)
	var tap := _attack("Tap", 5)
	var wallop := _attack("Wallop", 15)
	var enemy := _unit(Enums.UnitFaction.ENEMY, 0, 0, [tap, wallop], 1)
	enemy.character_data.equipped_passives = ["Capricious"]
	enemy.assigned_move = tap
	_unit(Enums.UnitFaction.PLAYER, 1, 0)
	for option: EnemyTactics.Option in EnemyTactics.options_for(enemy, EnemyPersonality.named("steady")):
		assert_ne(option.move, wallop, "the bigger hit wasn't rolled")
	assert_eq(_best(enemy).move, tap)


func test_first_aid_goes_to_the_wounded_ally() -> void:
	_open_grid(4, 1)
	var enemy := _unit(Enums.UnitFaction.ENEMY, 1, 0, [_bank("First Aid")], 1)
	var wounded := _unit(Enums.UnitFaction.ENEMY, 0, 0)
	_unit(Enums.UnitFaction.ENEMY, 2, 0)
	wounded.current_hp = 10
	var best := _best(enemy)
	assert_eq(best.move.move_name, "First Aid")
	assert_eq(best.target, wounded)


func test_elbows_is_worth_each_foe_it_hits() -> void:
	_open_grid(3, 1)
	var elbows := _bank("Elbows")
	var enemy := _unit(Enums.UnitFaction.ENEMY, 1, 0, [elbows], 1)
	_unit(Enums.UnitFaction.PLAYER, 0, 0)
	var one := float(ActionValue.of(enemy, elbows, enemy).damage)
	_unit(Enums.UnitFaction.PLAYER, 2, 0)
	var two := float(ActionValue.of(enemy, elbows, enemy).damage)
	assert_gt(one, 0.0)
	assert_almost_eq(two, 2.0 * one, 0.01)


func test_upheaval_is_cast_with_foes_within_two() -> void:
	_open_grid(5, 1)
	var enemy := _unit(Enums.UnitFaction.ENEMY, 2, 0, [_bank("Upheaval")], 1)
	_unit(Enums.UnitFaction.PLAYER, 0, 0)
	_unit(Enums.UnitFaction.PLAYER, 4, 0)
	var best := _best(enemy)
	assert_not_null(best.move)
	assert_eq(best.move.move_name, "Upheaval")
	assert_gt(float(best.parts.support), 0.0, "two foes rooted")


func test_decimate_counts_the_man_it_might_drop() -> void:
	_open_grid(3, 1)
	var decimate := _bank("Decimate")
	var napdawg := _unit(Enums.UnitFaction.ENEMY, 0, 0, [decimate], 1)
	_unit(Enums.UnitFaction.ENEMY, 1, 0)
	assert_eq(float(ActionValue.of(napdawg, decimate, napdawg).kill), 0.0, "a quarter of his HP drops nobody")
	var frail := _unit(Enums.UnitFaction.ENEMY, 2, 0)
	frail.current_hp = 1
	assert_lt(float(ActionValue.of(napdawg, decimate, napdawg).kill), 0.0, "a man it might drop is a cost")


func test_an_entourage_hit_is_valued_against_the_man_who_takes_it() -> void:
	_open_grid(4, 1)
	var enemy := _unit(Enums.UnitFaction.ENEMY, 0, 0, [_attack("Shot", 6, 2)], 1)
	var lord := _unit(Enums.UnitFaction.PLAYER, 2, 0)
	lord.character_data.equipped_passives = ["Entourage"]
	var man := _unit(Enums.UnitFaction.PLAYER, 3, 0)
	man.current_hp = 1
	var worth := ActionValue.of(enemy, enemy.character_data.equipped_moves[0], lord)
	assert_true(worth.kills.has(man), "the man beside him takes it, and can drop")
	assert_false(worth.kills.has(lord))
	assert_almost_eq(float(worth.damage), 1.0, 0.01, "capped at the man's 1 HP, not the lord's")


# =============================================================================
# DANGER AND PERSONALITY
# =============================================================================

func test_cautious_hangs_back_where_reckless_charges() -> void:
	# The foe at 4 hits as hard as the enemy does, and answers back. Its reach
	# (walk 2, swing 1) covers cells 1-7, so only the enemy's start is safe.
	_open_grid(10, 1)
	var enemy := _unit(Enums.UnitFaction.ENEMY, 0, 0, [_attack("Bonk", 6)])
	var foe := _unit(Enums.UnitFaction.PLAYER, 4, 0, [_attack("Poke", 6)], 2)
	foe.assigned_move = foe.character_data.equipped_moves[0]
	var reckless := _best(enemy, "reckless")
	assert_eq(reckless.target, foe, "reckless walks up and swings")
	var cautious := _best(enemy, "cautious")
	assert_null(cautious.move, "cautious won't trade even")
	assert_eq(_cell(cautious.stand), Vector2i(0, 0), "and ends its turn out of reach")


func test_retreat_is_taken_to_get_out_of_danger() -> void:
	# The foe's reach of 2 covers both tiles the enemy can walk to (2 and 3);
	# the man at 0 stands clear of it.
	_open_grid(5, 1)
	var enemy := _unit(Enums.UnitFaction.ENEMY, 3, 0, [_bank("Retreat")], 1)
	var safe_man := _unit(Enums.UnitFaction.ENEMY, 0, 0)
	_unit(Enums.UnitFaction.PLAYER, 4, 0, [_attack("Wallop", 30, 2)], 1)
	var best := _best(enemy, "cautious")
	assert_not_null(best.move)
	assert_eq(best.move.move_name, "Retreat")
	assert_eq(best.target, safe_man)


func test_a_foe_swings_once_so_company_in_its_reach_halves_the_danger() -> void:
	_open_grid(8, 3)
	_unit(Enums.UnitFaction.PLAYER, 0, 1, [_attack("Poke", 10)])
	var enemy := _unit(Enums.UnitFaction.ENEMY, 3, 1)
	var alone: float = _wait_on(enemy, 3, 1).parts.risk
	assert_gt(alone, 0.0)
	_unit(Enums.UnitFaction.ENEMY, 7, 1)
	assert_almost_eq(float(_wait_on(enemy, 3, 1).parts.risk), alone, 0.01, "an ally out of the foe's reach is no cover")
	_unit(Enums.UnitFaction.ENEMY, 3, 0)
	assert_almost_eq(float(_wait_on(enemy, 3, 1).parts.risk), alone / 2.0, 0.01, "one in its reach is as likely to be picked")


func test_the_danger_of_a_tile_counts_its_terrain() -> void:
	_open_grid(5, 2)
	GridManager.get_tile(3, 0).terrain_type_name = "Castle"
	_unit(Enums.UnitFaction.PLAYER, 0, 0, [_attack("Wallop", 30)])
	var enemy := _unit(Enums.UnitFaction.ENEMY, 3, 1, [], 1)
	enemy.character_data.base_defense += 20
	var in_the_open: float = _wait_on(enemy, 3, 1).parts.risk
	assert_gt(in_the_open, 0.0)
	assert_lt(float(_wait_on(enemy, 3, 0).parts.risk), in_the_open, "behind walls the same foe hurts less")


func test_the_danger_of_a_tile_counts_who_stands_beside_it() -> void:
	_open_grid(8, 3)
	var enemy := _unit(Enums.UnitFaction.ENEMY, 1, 1)
	_unit(Enums.UnitFaction.ENEMY, 3, 2)
	_unit(Enums.UnitFaction.PLAYER, 5, 1, [_attack("Swing", 30)], 5)
	enemy.character_data.base_defense = 20
	enemy.character_data.equipped_passives = ["Close Ranks"]  # tougher next to an ally
	PassiveEffectsSystem.recompute_all()
	var alone: float = _wait_on(enemy, 2, 1).threats[0].damage
	var beside_an_ally: float = _wait_on(enemy, 3, 1).threats[0].damage
	assert_almost_eq(alone - beside_an_ally, float(CloseRanksPassive.bonus_for(enemy.character_data)), 0.01)
	assert_eq(enemy.character_data.passive_bonus_defense, 0, "it still stands alone")


func test_dying_takes_enough_of_them_to_pick_it() -> void:
	var coin_flips := func() -> Array: return [[0.5, 10.0], [0.5, 10.0]]
	assert_almost_eq(EnemyTactics._fatal_odds(coin_flips.call(), 0.0, 25), 0.0, 0.001, "both together fall short")
	assert_almost_eq(EnemyTactics._fatal_odds(coin_flips.call(), 0.0, 15), 0.25, 0.001, "it takes both")
	assert_almost_eq(EnemyTactics._fatal_odds(coin_flips.call(), 0.0, 10), 0.75, 0.001, "either one does it")
	assert_almost_eq(EnemyTactics._fatal_odds(coin_flips.call(), 5.0, 15), 0.75, 0.001, "the counter it drew is damage already taken")
	assert_almost_eq(EnemyTactics._fatal_odds(coin_flips.call(), 15.0, 15), 1.0, 0.001)


# =============================================================================
# THE PICK
# =============================================================================

func test_margin_zero_takes_the_best() -> void:
	var options: Array[EnemyTactics.Option] = [_option(5.0), _option(10.0), _option(9.0)]
	for _attempt: int in range(10):
		assert_eq(EnemyTactics.pick(options, 0.0).score, 10.0)


func test_the_margin_picks_among_close_options_only() -> void:
	var options: Array[EnemyTactics.Option] = [_option(10.0), _option(9.0), _option(5.0), _option(-1.0)]
	var seen: Dictionary = {}
	for _attempt: int in range(60):
		var picked := EnemyTactics.pick(options, EnemyTactics.NORMAL_MARGIN)
		assert_true(picked.score >= 8.5, "within 15%% of the best: got %.1f" % picked.score)
		seen[picked.score] = true
	assert_eq(seen.size(), 2, "both close options come up")


func test_the_margin_measures_from_a_negative_best_too() -> void:
	var options: Array[EnemyTactics.Option] = [_option(-2.0), _option(-2.2), _option(-5.0)]
	for _attempt: int in range(30):
		assert_true(EnemyTactics.pick(options, EnemyTactics.NORMAL_MARGIN).score >= -2.3)


# =============================================================================
# THE WALK
# =============================================================================

func test_routes_around_a_wall_instead_of_parking_against_it() -> void:
	# Wall column at x=2 (rows 0-2), doorway at (2,3). The straight-line
	# closest tile is (1,1), a dead end against the wall; (1,3) heads for the door.
	#   y0:  .  .  W  .
	#   y1:  E  .  W  F
	#   y2:  .  .  W  .
	#   y3:  .  .  .  .
	_open_grid(4, 4)
	for y: int in range(3):
		_wall(2, y)
	var enemy := _unit(Enums.UnitFaction.ENEMY, 0, 1)
	_unit(Enums.UnitFaction.PLAYER, 3, 1)
	assert_eq(_cell(_best(enemy).stand), Vector2i(1, 3))


func test_open_ground_beelines() -> void:
	_open_grid(7, 2)
	var enemy := _unit(Enums.UnitFaction.ENEMY, 0, 0)
	_unit(Enums.UnitFaction.PLAYER, 6, 0)
	assert_eq(_cell(_best(enemy).stand), Vector2i(3, 0))


func test_an_island_foe_still_draws_it_closer() -> void:
	# A full wall column: no route at all. It still closes the straight line.
	_open_grid(7, 3)
	for y: int in range(3):
		_wall(4, y)
	var enemy := _unit(Enums.UnitFaction.ENEMY, 0, 1)
	_unit(Enums.UnitFaction.PLAYER, 6, 1)
	assert_eq(_cell(_best(enemy).stand), Vector2i(3, 1))


func test_approach_cost_field_ignores_unit_occupancy() -> void:
	# A unit in the doorway must not poison the field: units move between
	# turns, terrain doesn't.
	_open_grid(4, 4)
	for y: int in range(3):
		_wall(2, y)
	var enemy := _unit(Enums.UnitFaction.ENEMY, 0, 1)
	var player := _unit(Enums.UnitFaction.PLAYER, 3, 1)
	_unit(Enums.UnitFaction.PLAYER, 2, 3)
	var field: Dictionary = GridManager.get_approach_cost_field_to_nearest(
			[player.current_tile] as Array[Tile], enemy)
	assert_true(field.has(GridManager.get_tile(0, 1)),
			"a route to the target exists through the occupied doorway")


func test_the_route_field_to_several_goals_is_the_nearest_of_each() -> void:
	_open_grid(7, 3)
	_wall(3, 1)
	var walker := _unit(Enums.UnitFaction.ENEMY, 3, 0)
	var west: Tile = GridManager.get_tile(0, 1)
	var east: Tile = GridManager.get_tile(6, 1)
	var to_west: Dictionary = GridManager.get_approach_cost_field_to_nearest([west] as Array[Tile], walker)
	var to_east: Dictionary = GridManager.get_approach_cost_field_to_nearest([east] as Array[Tile], walker)
	var to_either: Dictionary = GridManager.get_approach_cost_field_to_nearest([west, east] as Array[Tile], walker)
	assert_eq(to_either.size(), to_west.size())
	var wrong: Array[Vector2i] = []
	for tile: Tile in to_west:
		if to_either[tile] != mini(to_west[tile], to_east[tile]):
			wrong.append(_cell(tile))
	assert_eq(wrong, [] as Array[Vector2i], "one flood from both goals agrees with a flood from each")


func test_staging_puts_the_unit_back() -> void:
	_open_grid(5, 1)
	var enemy := _unit(Enums.UnitFaction.ENEMY, 0, 0, [_attack("Bonk", 5)])
	_unit(Enums.UnitFaction.PLAYER, 4, 0)
	var origin := enemy.current_tile
	EnemyTactics.options_for(enemy, EnemyPersonality.named("steady"))
	assert_eq(enemy.current_tile, origin)
	assert_eq(origin.current_unit, enemy)
	for x: int in range(1, 5):
		var tile := GridManager.get_tile(x, 0)
		assert_ne(tile.current_unit, enemy, "no stand keeps a claim on [%d,0]" % x)


# =============================================================================
# ORDERS (EnemyAI.choose)
# =============================================================================

func test_a_challenged_enemy_goes_only_for_the_challenger() -> void:
	# The bait is adjacent and nearly dead, the obvious pick; the challenge
	# overrides it.
	_open_grid(5, 2)
	var knight := _unit(Enums.UnitFaction.ENEMY, 0, 0, [_attack("Bonk", 5)], 5)
	var bait := _unit(Enums.UnitFaction.PLAYER, 1, 0)
	bait.current_hp = 3
	var challenger := _unit(Enums.UnitFaction.PLAYER, 4, 0)
	StatusEffectSystem.apply_status_effect_by_name(challenger, knight, "CHALLENGED")
	var options := EnemyTactics.options_for(knight, EnemyPersonality.named("ruthless"))
	for option: EnemyTactics.Option in options:
		assert_ne(option.target, bait, "nothing aims at the bait")
	assert_eq(EnemyTactics.pick(options, 0.0).target, challenger)


func _ai(unit: Unit, order: Enums.AIBehaviorType, ward_key: String = "") -> EnemyAI:
	var ai := EnemyAI.new()
	ai.name = "EnemyAI"
	ai.behavior_type = order
	ai.ward_key = ward_key
	ai.personality = EnemyPersonality.named("steady")
	ai.pick_margin = 0.0
	unit.add_child(ai)
	return ai


func _napdawg_at(x: int, y: int) -> Unit:
	var ward := _unit(Enums.UnitFaction.ENEMY, x, y)
	ward.character_json_path = "res://data/characters/napdawg.json"
	return ward


func test_hold_waits_until_a_foe_steps_into_its_danger_zone() -> void:
	# Walk 3, swing 1: its danger zone reaches 4 tiles.
	_open_grid(8, 1)
	var enemy := _unit(Enums.UnitFaction.ENEMY, 0, 0, [_attack("Bonk", 5)])
	var ai := _ai(enemy, Enums.AIBehaviorType.HOLD)
	_unit(Enums.UnitFaction.PLAYER, 7, 0)
	assert_eq(_cell(ai.choose().stand), Vector2i(0, 0), "nobody in its zone: it holds")
	var near := _unit(Enums.UnitFaction.PLAYER, 4, 0)
	var choice := ai.choose()
	assert_eq(choice.target, near, "a foe in its zone: it moves up and swings")


func test_a_guard_stays_near_its_ward() -> void:
	_open_grid(10, 3)
	_napdawg_at(0, 1)
	var guard := _unit(Enums.UnitFaction.ENEMY, 1, 1, [_attack("Bonk", 5)])
	_unit(Enums.UnitFaction.PLAYER, 9, 1)
	assert_eq(_cell(_ai(guard, Enums.AIBehaviorType.CHARGE).choose().stand), Vector2i(4, 1),
			"precondition: a charger walks its full 3")
	guard.get_node("EnemyAI").free()
	assert_eq(_cell(_ai(guard, Enums.AIBehaviorType.GUARD, "napdawg").choose().stand), Vector2i(2, 1),
			"a guard goes as far as 2 from him")


func test_a_guard_far_from_its_ward_heads_back() -> void:
	_open_grid(10, 3)
	_napdawg_at(0, 1)
	var guard := _unit(Enums.UnitFaction.ENEMY, 8, 1, [_attack("Bonk", 5)])
	_unit(Enums.UnitFaction.PLAYER, 9, 0)
	assert_eq(_cell(_ai(guard, Enums.AIBehaviorType.GUARD, "napdawg").choose().stand), Vector2i(5, 1),
			"as close to him as its walk gets it")


func test_with_its_ward_fallen_a_guard_charges() -> void:
	_open_grid(10, 3)
	var ward := _napdawg_at(0, 1)
	ward.current_hp = 0
	ward.is_defeated_flag = true
	var guard := _unit(Enums.UnitFaction.ENEMY, 1, 1, [_attack("Bonk", 5)])
	_unit(Enums.UnitFaction.PLAYER, 9, 1)
	assert_eq(_cell(_ai(guard, Enums.AIBehaviorType.GUARD, "napdawg").choose().stand), Vector2i(4, 1))


# =============================================================================
# PERSONALITY
# =============================================================================

func test_roll_for_draws_from_the_characters_pool() -> void:
	for _attempt: int in range(20):
		assert_has(["steady", "loyal"], EnemyPersonality.roll_for(GRUNT_PATH).key)
	assert_eq(EnemyPersonality.roll_for("").key, EnemyPersonality.DEFAULT_KEY)


func test_every_pool_names_a_real_preset() -> void:
	var presets := EnemyPersonality._load_presets()
	for file_name: String in DirAccess.get_files_at("res://data/characters"):
		if not file_name.ends_with(".json"):
			continue
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/characters/" + file_name))
		if not parsed is Dictionary:
			continue
		for key: Variant in (parsed as Dictionary).get("personalities", []):
			assert_true(presets.has(str(key)), "%s names personality '%s'" % [file_name, key])


func test_the_personality_and_ward_survive_the_save() -> void:
	_open_grid(2, 1)
	var enemy := _unit(Enums.UnitFaction.ENEMY, 0, 0, [_attack("Bonk", 5)])
	var ai := EnemyAI.new()
	ai.name = "EnemyAI"
	ai.personality = EnemyPersonality.named("ruthless")
	enemy.add_child(ai)
	ai.ward_key = "napdawg"
	var entry: Dictionary = SaveManager._unit_to_save_dict(enemy)
	assert_eq(str(entry["ai_personality"]), "ruthless")
	assert_eq(str(entry["ai_ward"]), "napdawg", "a guard remembers whom it guards")
	var restored := EnemyPersonality.named(str(entry["ai_personality"]))
	assert_eq(restored.finisher, ai.personality.finisher)


func test_a_turn_walks_up_and_swings() -> void:
	_open_grid(5, 1)
	var enemy := _unit(Enums.UnitFaction.ENEMY, 0, 0, [_attack("Bonk", 5)])
	var foe := _unit(Enums.UnitFaction.PLAYER, 3, 0)
	var ai := EnemyAI.new()
	ai.personality = EnemyPersonality.named("steady")
	ai.pick_margin = 0.0
	ai.think_delay = 0.0
	ai.move_delay = 0.0
	ai.attack_delay = 0.0
	enemy.add_child(ai)
	await ai.execute_turn()
	assert_eq(_cell(enemy.current_tile), Vector2i(2, 0), "walked up beside the foe")
	assert_lt(foe.current_hp, foe.character_data.max_hp, "and hit it")
	assert_false(enemy.can_act, "its turn is spent")
