## EnemyAI arms its first damaging move at spawn, so it can counter from
## turn one even with a support move in slot 1. What it chooses to do with its
## turn is EnemyTactics (test_enemy_tactics.gd).
extends GutTest


func before_each() -> void:
	GridManager.clear_grid()


func after_all() -> void:
	GridManager.clear_grid()


func _open_grid(max_x: int, max_y: int) -> void:
	for x: int in range(max_x + 1):
		for y: int in range(max_y + 1):
			var tile := Tile.new()
			var sprite := Sprite2D.new()
			sprite.name = "Sprite2D"
			tile.add_child(sprite)
			add_child_autofree(tile)
			tile.grid_x = x
			tile.grid_y = y
			tile.terrain_type_name = "Plains"
			GridManager.register_tile(tile)


func _attack(move_name: String, power: int, attack_range: int = 1) -> Move:
	var move := Move.new()
	move.move_name = move_name
	move.damage_type = Enums.DamageType.PHYSICAL
	move.base_power = power
	move.attack_range = attack_range
	return move


func _self_buff() -> Move:
	var move := Move.new()
	move.move_name = "Fortify"
	move.damage_type = Enums.DamageType.SUPPORT
	move.target_type = Enums.TargetType.SELF
	move.attack_range = 0
	return move


func _unit(faction: Enums.UnitFaction, x: int, y: int, moves: Array = []) -> Unit:
	var unit := Unit.new()
	autofree(unit)
	unit.unit_name = "unit %d,%d" % [x, y]
	unit.faction = faction
	var data := CharacterData.new()
	var typed_moves: Array[Move] = []
	for move: Move in moves:
		typed_moves.append(move)
	data.equipped_moves = typed_moves
	unit.character_data = data
	unit.current_hp = data.max_hp
	var tile: Tile = GridManager.get_tile(x, y)
	unit.current_tile = tile
	tile.current_unit = unit
	return unit


func _ai_for(unit: Unit) -> EnemyAI:
	# Its _ready binds to the test (not a Unit) and no-ops: bind the unit here.
	var ai := EnemyAI.new()
	add_child_autofree(ai)
	ai._unit = unit
	return ai


func test_the_swung_move_stays_armed_for_the_counter() -> void:
	# Spawn arms the first usable move; with a support move on top the unit
	# couldn't counter at all until it first attacked.
	_open_grid(0, 0)
	var bonk := _attack("Bonk", 5)
	var enemy := _unit(Enums.UnitFaction.ENEMY, 0, 0, [_self_buff(), bonk])
	enemy.auto_assign_first_usable_move()
	assert_eq(enemy.assigned_move.move_name, "Fortify", "precondition: spawn armed the buff")
	_ai_for(enemy)._prefer_damaging_counter_move()
	assert_eq(enemy.assigned_move, bonk, "an AI unit arms its first damaging move")
	assert_true(DamageCalculator.is_counter_eligible(enemy), "so it can counter from turn one")


func test_a_support_only_kit_keeps_its_arming() -> void:
	_open_grid(0, 0)
	var buff := _self_buff()
	var enemy := _unit(Enums.UnitFaction.ENEMY, 0, 0, [buff])
	enemy.assigned_move = buff
	_ai_for(enemy)._prefer_damaging_counter_move()
	assert_eq(enemy.assigned_move, buff, "nothing damaging to arm — leave it be")
