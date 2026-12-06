## The chip's target-scheme glyph draws an area move's picture: an X per full
## cell, a dot per splash cell, 3x3 px each; the seat widens for a wide
## picture, and one too big draws as its solid silhouette.
extends GutTest


const PAD := TargetSchemeGlyph.PAD


func _alpha(texture: ImageTexture, seat_pixel: Vector2i) -> float:
	return texture.get_image().get_pixelv(seat_pixel + Vector2i(PAD, PAD)).a


func test_the_seat_widens_with_the_picture() -> void:
	assert_eq(TargetSchemeGlyph.seat_size(PackedStringArray()), Vector2i(10, 10), "crosshair")
	assert_eq(TargetSchemeGlyph.seat_size(AreaShape.picture_from("row(3)")), Vector2i(11, 10))
	assert_eq(TargetSchemeGlyph.seat_size(AreaShape.picture_from("row(5)")), Vector2i(19, 10))
	assert_eq(TargetSchemeGlyph.seat_size(AreaShape.picture_from("diamond(2)")),
			Vector2i(10, 10), "five rows: a silhouette in 2 px blocks")
	assert_eq(TargetSchemeGlyph.seat_size(AreaShape.picture_from("diamond(5)")),
			Vector2i(11, 10), "eleven rows: a silhouette in 1 px blocks")


func test_full_cells_are_an_x_and_splash_cells_a_dot() -> void:
	var texture := TargetSchemeGlyph.shape_texture(PackedStringArray(["2 1 2"]))
	# One 3 px row, centred in the 10 px seat: it starts at y 3.
	var splash_corner := Vector2i(0, 3)
	var full_corner := Vector2i(4, 3)
	assert_eq(_alpha(texture, splash_corner + Vector2i(1, 1)), 1.0, "splash: the dot")
	assert_eq(_alpha(texture, splash_corner), 0.0, "splash: no corners")
	assert_eq(_alpha(texture, full_corner), 1.0, "full: a corner of the X")
	assert_eq(_alpha(texture, full_corner + Vector2i(1, 1)), 1.0, "full: the X's middle")
	assert_eq(_alpha(texture, full_corner + Vector2i(1, 0)), 0.0, "full: the X's gap")


func test_a_big_picture_draws_as_a_solid_silhouette() -> void:
	# diamond(2): 5x5 cells in 2 px blocks fill the 10 px seat exactly.
	var texture := TargetSchemeGlyph.shape_texture(AreaShape.picture_from("diamond(2)"))
	assert_eq(_alpha(texture, Vector2i(4, 4)), 1.0, "the middle cell")
	assert_eq(_alpha(texture, Vector2i(3, 4)), 1.0, "solid: no gap beside it, unlike an X")
	assert_eq(_alpha(texture, Vector2i(4, 0)), 1.0, "the top tip")
	assert_eq(_alpha(texture, Vector2i(0, 0)), 0.0, "a diamond's corner is empty")


func test_blank_edges_are_trimmed() -> void:
	assert_eq(TargetSchemeGlyph.seat_size(AreaShape.picture_from("line(3)")), Vector2i(10, 10),
			"line(3)'s empty half isn't drawn, so its three cells fit")
	assert_eq(TargetSchemeGlyph.shape_texture(AreaShape.picture_from("line(3)")).get_image().get_data(),
			TargetSchemeGlyph.shape_texture(PackedStringArray(["1", "1", "1"])).get_image().get_data())
