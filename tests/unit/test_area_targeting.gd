## Area moves on the board (MoveTargeting): who an aimed area covers and at
## which tier, uneven shapes aiming straight only, the footprint the board
## paints, and MoveData reading "area".
extends GutTest


# Aimed east from (0,1) at (1,1): the cell beyond is a full hit, the two
# beside the target splash.
const PROBE_AREA: Array[String] = [". 1 .", "2 1 2", ". . ."]


func before_each() -> void:
	GridManager.clear_grid()


func after_all() -> void:
	GridManager.clear_grid()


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
			tile.terrain_type_name = "Plains"
			GridManager.register_tile(tile)


func _board_unit(label: String, faction: Enums.UnitFaction, x: int, y: int) -> Unit:
	var unit := Unit.new()
	autofree(unit)
	unit.unit_name = label
	unit.faction = faction
	unit.current_hp = 20
	unit.character_data = CharacterData.new()
	var tile := GridManager.get_tile(x, y)
	unit.current_tile = tile
	tile.current_unit = unit
	return unit


func _area_move(area: Variant, attack_range: int = 1) -> Move:
	return MoveData._parse_move_entry("Area Probe", {
		"range": attack_range, "basePower": 5, "area": area,
	})


func test_area_victims_carry_their_tier_turned_to_the_aim() -> void:
	_open_grid(3, 3)
	var user := _board_unit("user", Enums.UnitFaction.PLAYER, 0, 1)
	var target := _board_unit("target", Enums.UnitFaction.ENEMY, 1, 1)
	var beyond := _board_unit("beyond", Enums.UnitFaction.ENEMY, 2, 1)
	var flank := _board_unit("flank", Enums.UnitFaction.ENEMY, 1, 2)
	_board_unit("friend", Enums.UnitFaction.PLAYER, 1, 0)
	var victims := MoveTargeting.get_area_victims(user, target.current_tile, _area_move(PROBE_AREA))
	assert_eq_deep(victims, {beyond: AreaShape.FULL, flank: AreaShape.SPLASH,
			target: AreaShape.FULL})


func test_an_uneven_shape_reaches_along_a_plus() -> void:
	_open_grid(5, 5)
	var user := _board_unit("user", Enums.UnitFaction.PLAYER, 2, 2)
	var cells: Array[Vector2i] = []
	for tile: Tile in MoveTargeting.get_reach_tiles(user, _area_move("row(3)", 2)):
		cells.append(Vector2i(tile.grid_x, tile.grid_y))
	cells.sort()
	assert_eq(cells, [Vector2i(0, 2), Vector2i(1, 2), Vector2i(2, 0), Vector2i(2, 1),
			Vector2i(2, 3), Vector2i(2, 4), Vector2i(3, 2), Vector2i(4, 2)] as Array[Vector2i])


func test_only_an_even_shape_aims_at_a_diagonal() -> void:
	_open_grid(3, 3)
	var user := _board_unit("user", Enums.UnitFaction.PLAYER, 0, 0)
	var diagonal_foe := _board_unit("foe", Enums.UnitFaction.ENEMY, 1, 1)
	assert_false(MoveTargeting.can_target(user, diagonal_foe, _area_move("row(3)", 2)))
	assert_true(MoveTargeting.can_target(user, diagonal_foe, _area_move("diamond(1)", 2)))


func test_a_shaped_shove_aims_straight_too() -> void:
	assert_true(MoveTargeting.aims_straight_only(MoveData.get_move("Shockwave")),
			"a row(3) shove turns with the attack")
	assert_false(MoveTargeting.aims_straight_only(MoveData.get_move("Orbit")), "a ring is even")
	assert_false(MoveTargeting.aims_straight_only(MoveData.get_move("Elbows")))


func test_the_footprint_covers_a_shaped_shove() -> void:
	_open_grid(3, 3)
	var user := _board_unit("user", Enums.UnitFaction.PLAYER, 1, 0)
	var target := _board_unit("target", Enums.UnitFaction.ENEMY, 1, 1)
	var footprint := MoveTargeting.get_footprint(user, target.current_tile,
			MoveData.get_move("Shockwave"))
	# The target takes the hit; the cells beside it are only shoved.
	assert_eq_deep(footprint, {Vector2i(0, 1): MoveTargeting.SHOVED_ONLY,
			Vector2i(1, 1): AreaShape.FULL, Vector2i(2, 1): MoveTargeting.SHOVED_ONLY})
	assert_true(MoveTargeting.get_footprint(user, target.current_tile,
			MoveData.get_move("Sidearm")).is_empty(), "one target: nothing to paint")


func test_the_board_paints_the_aimed_footprint() -> void:
	_open_grid(3, 3)
	var user := _board_unit("user", Enums.UnitFaction.PLAYER, 0, 1)
	var target := _board_unit("target", Enums.UnitFaction.ENEMY, 1, 1)
	GridManager.preview_area(user, target.current_tile, _area_move(PROBE_AREA))
	assert_true(GridManager._area_preview_renderer.has_footprint())
	GridManager.preview_area(user, target.current_tile, MoveData.get_move("Sidearm"))
	assert_false(GridManager._area_preview_renderer.has_footprint(), "a one-target move clears it")
	GridManager.preview_area(user, target.current_tile, _area_move(PROBE_AREA))
	GridManager.clear_area_preview()
	assert_false(GridManager._area_preview_renderer.has_footprint())


func _plain_attack(attack_range: int = 1) -> Move:
	var move := Move.new()
	move.move_name = "Plain Hit"
	move.base_power = 5
	move.attack_range = attack_range
	return move


func test_an_area_lands_where_it_was_aimed_despite_cover() -> void:
	_open_grid(3, 2)
	var user := _board_unit("user", Enums.UnitFaction.PLAYER, 0, 0)
	var target := _board_unit("target", Enums.UnitFaction.ENEMY, 1, 0)
	var bodyguard := _board_unit("bodyguard", Enums.UnitFaction.ENEMY, 1, 1)
	StatusEffectSystem.apply_status_effect(bodyguard, target, MoveData.get_move("Cover"))
	assert_eq(MoveTargeting.resolve_actual_target(user, target, _plain_attack()), bodyguard,
			"control: Cover takes a one-target hit")
	assert_eq(MoveTargeting.resolve_actual_target(user, target, _area_move("row(3)")), target)


func test_an_area_ignores_the_challenged_lock() -> void:
	_open_grid(4, 1)
	var user := _board_unit("user", Enums.UnitFaction.PLAYER, 0, 0)
	var challenger := _board_unit("challenger", Enums.UnitFaction.ENEMY, 1, 0)
	var other := _board_unit("other", Enums.UnitFaction.ENEMY, 2, 0)
	StatusEffectSystem.apply_status_effect_by_name(challenger, user, "CHALLENGED")
	assert_false(MoveTargeting.can_target(user, other, _plain_attack(3)),
			"control: a one-target move only goes to the challenger")
	assert_true(MoveTargeting.can_target(user, other, _area_move("diamond(1)", 3)))


func test_move_data_reads_pictures_and_shorthand() -> void:
	assert_eq(_area_move(PROBE_AREA).area, PackedStringArray(PROBE_AREA))
	assert_eq(_area_move("row(3)").area, PackedStringArray(["1 1 1"]))
	assert_false(MoveData.get_move("Sidearm").has_area())
