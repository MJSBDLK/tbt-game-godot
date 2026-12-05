## AreaShape, the one shape resolver, as pure functions: shorthand to picture,
## picture to cells for each facing, even vs uneven, splash damage. Plus the
## direction rule every facing reads (GridGeometry.direction_toward).
extends GutTest


# A cone: the landing cell, and a splash row beyond it.
const CONE: Array[String] = ["2 2 2", ". 1 .", ". . ."]
const LANDING := Vector2i(5, 5)


func _cone() -> PackedStringArray:
	return AreaShape.picture_from(CONE)


func test_shorthand_expands_to_pictures() -> void:
	assert_eq(AreaShape.picture_from("single"), PackedStringArray(["1"]))
	assert_eq(AreaShape.picture_from("diamond(1)"),
			PackedStringArray([". 1 .", "1 1 1", ". 1 ."]))
	assert_eq(AreaShape.picture_from("row(3)"), PackedStringArray(["1 1 1"]))
	assert_eq(AreaShape.picture_from("line(3)"),
			PackedStringArray(["1", "1", "1", ".", "."]), "the landing cell is the middle one")
	assert_eq(AreaShape.picture_from("ring(1)"),
			PackedStringArray(["1 1 1", "1 . 1", "1 1 1"]))


func test_unreadable_shorthand_is_empty() -> void:
	assert_true(AreaShape.picture_from("row(2)").is_empty(), "an even row has no middle")
	assert_true(AreaShape.picture_from("blob(2)").is_empty())


func test_picture_problems_are_named() -> void:
	assert_eq(AreaShape.picture_problem(_cone()), "")
	assert_ne(AreaShape.picture_problem(PackedStringArray(["1 1"])), "", "even width")
	assert_ne(AreaShape.picture_problem(PackedStringArray(["1", "1"])), "", "even height")
	assert_ne(AreaShape.picture_problem(PackedStringArray(["1 1 1", "1"])), "", "ragged rows")
	assert_ne(AreaShape.picture_problem(PackedStringArray(["x"])), "", "not a cell mark")


func test_the_picture_turns_with_the_facing() -> void:
	var beyond := {
		Vector2i(0, 1): [Vector2i(4, 6), Vector2i(5, 6), Vector2i(6, 6)],
		Vector2i(1, 0): [Vector2i(6, 6), Vector2i(6, 5), Vector2i(6, 4)],
		Vector2i(0, -1): [Vector2i(6, 4), Vector2i(5, 4), Vector2i(4, 4)],
		Vector2i(-1, 0): [Vector2i(4, 4), Vector2i(4, 5), Vector2i(4, 6)],
	}
	for facing: Vector2i in beyond:
		var expected := {LANDING: AreaShape.FULL}
		for cell: Vector2i in beyond[facing]:
			expected[cell] = AreaShape.SPLASH
		assert_eq_deep(AreaShape.cells(_cone(), LANDING, facing), expected)


func test_left_and_right_follow_the_user() -> void:
	var left_mark := PackedStringArray(["2 1 ."])
	assert_eq(AreaShape.cells(left_mark, LANDING, Vector2i(0, 1)).get(Vector2i(4, 5)),
			AreaShape.SPLASH, "facing north, the left is west")
	assert_eq(AreaShape.cells(left_mark, LANDING, Vector2i(1, 0)).get(Vector2i(5, 6)),
			AreaShape.SPLASH, "facing east, the left is north")


func test_a_self_cast_reads_the_picture_north_up() -> void:
	assert_eq_deep(AreaShape.cells(_cone(), LANDING, Vector2i.ZERO),
			AreaShape.cells(_cone(), LANDING, Vector2i(0, 1)))


func test_even_shapes_look_the_same_every_way_round() -> void:
	for even: String in ["single", "diamond(2)", "ring(1)"]:
		assert_true(AreaShape.is_even(AreaShape.picture_from(even)), even)
	assert_true(AreaShape.is_even(PackedStringArray([". 2 .", "2 1 2", ". 2 ."])),
			"a cross with splash")
	for uneven: String in ["row(3)", "line(2)"]:
		assert_false(AreaShape.is_even(AreaShape.picture_from(uneven)), uneven)
	assert_false(AreaShape.is_even(_cone()), "a cone")


func test_landing_tier_reads_the_middle_cell() -> void:
	assert_eq(AreaShape.landing_tier(_cone()), AreaShape.FULL)
	assert_eq(AreaShape.landing_tier(AreaShape.picture_from("ring(1)")), 0)


func test_splash_is_half_damage_rounded_down() -> void:
	assert_eq(AreaShape.splash_damage(7), 3)
	assert_eq(AreaShape.splash_damage(2), 1)
	assert_eq(AreaShape.splash_damage(1), 1, "a hit that lands never splashes for 0")
	assert_eq(AreaShape.splash_damage(0), 0)


func test_direction_follows_the_longer_axis() -> void:
	assert_eq(GridGeometry.direction_toward(Vector2i.ZERO, Vector2i(2, 1)), Vector2i(1, 0))
	assert_eq(GridGeometry.direction_toward(Vector2i.ZERO, Vector2i(1, -3)), Vector2i(0, -1))
	assert_eq(GridGeometry.direction_toward(Vector2i.ZERO, Vector2i(-2, 2)), Vector2i(-1, 0),
			"an exact diagonal goes sideways")
	assert_eq(GridGeometry.direction_toward(Vector2i(3, 3), Vector2i(3, 3)), Vector2i.ZERO)
