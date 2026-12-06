## Scamper: the owner steps diagonally too, even between two units standing
## corner to corner. GridManager's movement range, remaining range and A* all
## read steps_diagonally, so the preview and the walk agree.
extends GutTest


func before_each() -> void:
	GridManager.clear_grid()


func after_all() -> void:
	GridManager.clear_grid()


func _open_grid(width: int = 5, height: int = 5) -> void:
	for x: int in range(width):
		for y: int in range(height):
			var tile := Tile.new()
			var sprite := Sprite2D.new()
			sprite.name = "Sprite2D"
			tile.add_child(sprite)
			add_child_autofree(tile)
			tile.grid_x = x
			tile.grid_y = y
			tile.terrain_type_name = "Plains"
			GridManager.register_tile(tile)


func _unit(label: String, faction: Enums.UnitFaction, cell: Vector2i, passives: Array = [],
		move_distance: int = 1) -> Unit:
	var unit := Unit.new()
	autofree(unit)
	unit.unit_name = label
	unit.faction = faction
	unit.current_hp = 20
	var data := CharacterData.new()
	data.equipped_passives = passives.duplicate()
	data.move_distance = move_distance
	unit.character_data = data
	var tile := GridManager.get_tile(cell.x, cell.y)
	unit.current_tile = tile
	tile.current_unit = unit
	return unit


func _cells(tiles: Array[Tile]) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for tile: Tile in tiles:
		cells.append(Vector2i(tile.grid_x, tile.grid_y))
	return cells


func _tile(cell: Vector2i) -> Tile:
	return GridManager.get_tile(cell.x, cell.y)


func test_registry_resolves_scamper() -> void:
	assert_true(PassiveRegistry.get_handler("Scamper") is ScamperPassive)


func test_one_step_reaches_a_diagonal() -> void:
	_open_grid()
	var goblin := _unit("goblin", Enums.UnitFaction.PLAYER, Vector2i(2, 2), ["Scamper"])
	var reach := _cells(GridManager.get_movement_range(goblin))
	for cell: Vector2i in [Vector2i(3, 3), Vector2i(1, 1), Vector2i(3, 1), Vector2i(1, 3)]:
		assert_has(reach, cell)
	assert_does_not_have(reach, Vector2i(4, 2), "a diagonal costs 1, so 2 straight is still out")


func test_without_scamper_the_diagonal_is_two_steps() -> void:
	_open_grid()
	var walker := _unit("walker", Enums.UnitFaction.PLAYER, Vector2i(2, 2))
	assert_does_not_have(_cells(GridManager.get_movement_range(walker)), Vector2i(3, 3))


func test_he_slips_between_two_foes_corner_to_corner() -> void:
	_open_grid()
	var goblin := _unit("goblin", Enums.UnitFaction.PLAYER, Vector2i(0, 0), ["Scamper"], 3)
	_unit("foe_east", Enums.UnitFaction.ENEMY, Vector2i(1, 0))
	_unit("foe_north", Enums.UnitFaction.ENEMY, Vector2i(0, 1))
	var reach := _cells(GridManager.get_movement_range(goblin))
	assert_has(reach, Vector2i(1, 1), "through the gap")
	assert_has(reach, Vector2i(2, 2))
	var path := GridManager.find_path(_tile(Vector2i(0, 0)), _tile(Vector2i(2, 2)), goblin)
	assert_eq(_cells(path), [Vector2i(1, 1), Vector2i(2, 2)] as Array[Vector2i])


func test_a_boxed_in_walker_stays_boxed_in() -> void:
	_open_grid()
	var walker := _unit("walker", Enums.UnitFaction.PLAYER, Vector2i(0, 0), [], 3)
	_unit("foe_east", Enums.UnitFaction.ENEMY, Vector2i(1, 0))
	_unit("foe_north", Enums.UnitFaction.ENEMY, Vector2i(0, 1))
	assert_true(GridManager.get_movement_range(walker).is_empty())


func test_the_path_runs_the_diagonal_within_his_movement() -> void:
	_open_grid()
	var goblin := _unit("goblin", Enums.UnitFaction.PLAYER, Vector2i(0, 0), ["Scamper"], 3)
	var path := GridManager.find_path(_tile(Vector2i(0, 0)), _tile(Vector2i(3, 3)), goblin)
	assert_eq(path.size(), 3)
	assert_lte(GridManager.calculate_path_cost(path, goblin), goblin.max_movement_range)


func test_past_a_waypoint_too() -> void:
	_open_grid()
	var goblin := _unit("goblin", Enums.UnitFaction.PLAYER, Vector2i(2, 2), ["Scamper"])
	assert_has(_cells(GridManager.get_remaining_movement_range(goblin)), Vector2i(3, 3))


func test_zones_of_control_stay_orthogonal() -> void:
	_open_grid()
	_unit("wall", Enums.UnitFaction.ENEMY, Vector2i(2, 2), ["Stonewall"])
	var goblin := _unit("goblin", Enums.UnitFaction.PLAYER, Vector2i(0, 0), ["Scamper"], 3)
	var zone := GridManager.get_zone_of_control(goblin)
	assert_false(zone.has(_tile(Vector2i(3, 3))), "a diagonal neighbour of the wall isn't zoned")
	assert_true(zone.has(_tile(Vector2i(2, 1))))
