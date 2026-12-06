## Slippery: after the first foe swings at the owner each turn, hit or miss, the
## owner gets the SLIPPERY boost until its side's next turn: every later swing
## at it loses 25 accuracy, in DamageCalculator.hit_chance_pct, so the combat
## scene's hit % shows it. The boost replaces whatever boost the owner held,
## and the penalty is the boost's, so whoever holds it is the slippery one.
##
## The Slippery owner fields on the ENEMY side: a player-side kill could level
## it up, and the level-up panel waits for a press that never comes.
extends GutTest


const UNIT_SCENE: String = "res://scenes/battle/unit.tscn"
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


func _scene_unit(faction: Enums.UnitFaction, x: int) -> Unit:
	var unit: Unit = (load(UNIT_SCENE) as PackedScene).instantiate() as Unit
	unit.character_json_path = GRUNT_PATH
	unit.faction = faction
	add_child_autofree(unit)
	unit.initialize(GridManager.get_tile(x, 0))
	unit.character_data.equipped_passives = []
	unit.assigned_move = null
	unit.character_data.base_max_hp += 80
	unit.current_hp = unit.character_data.max_hp
	return unit


func _poke(accuracy: int) -> Move:
	var move := Move.new()
	move.move_name = "Test Poke"
	move.base_power = 1
	move.accuracy = accuracy
	move.attack_range = 1
	move.max_uses = 5
	move.current_uses = 5
	return move


func _stacks(unit: Unit, effect_type_name: String) -> int:
	return StatusEffectSystem.get_effect_stacks(unit, effect_type_name)


## An owner with Slippery at x=1, a foe either side.
func _setup() -> Dictionary:
	_open_row(4)
	var owner := _scene_unit(Enums.UnitFaction.ENEMY, 1)
	owner.character_data.equipped_passives = ["Slippery"]
	var first := _scene_unit(Enums.UnitFaction.PLAYER, 0)
	var second := _scene_unit(Enums.UnitFaction.PLAYER, 2)
	TurnManager._player_units = [first, second] as Array[Unit]
	TurnManager._enemy_units = [owner] as Array[Unit]
	return {"owner": owner, "first": first, "second": second}


func test_registry_resolves_slippery() -> void:
	assert_true(PassiveRegistry.get_handler("Slippery") is SlipperyPassive)


func test_the_first_swing_makes_her_slippery_even_a_miss() -> void:
	var units := _setup()
	var owner: Unit = units.owner
	var first: Unit = units.first
	await first.execute_combat_sequence(owner, _poke(-500), RecordingPresenter.new())
	assert_eq(owner.current_hp, owner.character_data.max_hp, "the swing missed")
	assert_eq(_stacks(owner, "SLIPPERY"), 1)


func test_later_swings_lose_25_to_hit() -> void:
	var units := _setup()
	var owner: Unit = units.owner
	var second: Unit = units.second
	var aim := _poke(60)
	var before := DamageCalculator.hit_chance_pct(second, owner, aim)
	await (units.first as Unit).execute_combat_sequence(owner, _poke(-500), RecordingPresenter.new())
	assert_eq(DamageCalculator.hit_chance_pct(second, owner, aim), before + DamageCalculator.SLIPPERY_ACCURACY)


func test_only_the_first_foe_counts() -> void:
	var units := _setup()
	var owner: Unit = units.owner
	owner.attacked_this_turn_by.append(units.first)
	PassiveEffectsSystem.notify_engaged(owner, units.second)
	assert_eq(_stacks(owner, "SLIPPERY"), 0, "a second foe's swing doesn't set it off")


func test_without_the_passive_nothing_happens() -> void:
	var units := _setup()
	var owner: Unit = units.owner
	owner.character_data.equipped_passives = []
	PassiveEffectsSystem.notify_engaged(owner, units.first)
	assert_eq(_stacks(owner, "SLIPPERY"), 0)


func test_slipping_away_costs_the_boost_she_held() -> void:
	var units := _setup()
	var owner: Unit = units.owner
	assert_true(StatusEffectSystem.apply_status_effect_by_name(owner, owner, "FORTIFIED"))
	PassiveEffectsSystem.notify_engaged(owner, units.first)
	assert_eq(_stacks(owner, "SLIPPERY"), 1)
	assert_eq(_stacks(owner, "FORTIFIED"), 0)


func test_whoever_holds_the_boost_is_slippery() -> void:
	# A thief who steals it gets the penalty without the passive.
	var units := _setup()
	var thief: Unit = units.second
	var aim := _poke(60)
	var before := DamageCalculator.hit_chance_pct(units.owner, thief, aim)
	assert_true(StatusEffectSystem.apply_status_effect_by_name(thief, thief, "SLIPPERY"))
	assert_eq(DamageCalculator.hit_chance_pct(units.owner, thief, aim), before + DamageCalculator.SLIPPERY_ACCURACY)


func test_it_ends_when_her_side_starts_a_turn() -> void:
	var units := _setup()
	var owner: Unit = units.owner
	PassiveEffectsSystem.notify_engaged(owner, units.first)
	StatusEffectSystem.process_turn_start_effects(owner)
	assert_eq(_stacks(owner, "SLIPPERY"), 0)
