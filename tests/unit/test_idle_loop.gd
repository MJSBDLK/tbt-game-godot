## IdleLoop: the map plays each unit's idle strip on its authored timings,
## lets a clip take the sprite, holds for the End Turn rings and when the
## unit has acted. Uses the Grunt's real idle0 (4 frames: 500/100/500/100 ms).
extends GutTest


const GRUNT_IDLE: String = "res://art/sprites/characters/grunt/idle0.png"
const GRUNT_PATH: String = "res://data/characters/grunt.json"
const UNIT_SCENE: String = "res://scenes/battle/unit.tscn"


func _looping_sprite(start_seconds: float = 0.0) -> IdleLoop:
	var sprite := Sprite2D.new()
	add_child_autofree(sprite)
	var loop := IdleLoop.new(sprite)
	sprite.add_child(loop)
	loop.set_process(false)  # the test steps the clock
	loop.play(load(GRUNT_IDLE) as Texture2D, GRUNT_IDLE, start_seconds)
	return loop


func test_the_strip_loops_on_its_authored_timings() -> void:
	var loop := _looping_sprite()
	assert_eq(loop.current_frame(), 0)
	assert_true(loop.sprite.region_enabled)
	assert_eq(loop.sprite.region_rect.size.x, loop.sprite.region_rect.size.y, "one square frame")
	loop._process(0.49)
	assert_eq(loop.current_frame(), 0, "frame 0 holds for 500 ms")
	loop._process(0.02)
	assert_eq(loop.current_frame(), 1)
	loop._process(0.1)
	assert_eq(loop.current_frame(), 2, "frame 1 is a 100 ms beat")
	loop._process(0.6)
	assert_eq(loop.current_frame(), 0, "and round again")
	assert_eq(loop.sprite.region_rect.position.x, 0.0)


func test_each_sprite_starts_where_it_is_told() -> void:
	assert_eq(_looping_sprite(0.55).current_frame(), 1)
	assert_eq(_looping_sprite(0.65).current_frame(), 2)


func test_a_one_frame_idle_just_stands() -> void:
	var sprite := Sprite2D.new()
	add_child_autofree(sprite)
	var loop := IdleLoop.new(sprite)
	sprite.add_child(loop)
	var single := ImageTexture.create_from_image(Image.create(16, 16, false, Image.FORMAT_RGBA8))
	loop.play(single, "res://nowhere.png", 0.0)
	assert_eq(sprite.texture, single)
	assert_false(sprite.region_enabled)
	loop._process(5.0)
	assert_false(sprite.region_enabled)


func test_a_clip_takes_the_sprite_and_the_loop_lets_go() -> void:
	var loop := _looping_sprite()
	var clip_strip := ImageTexture.create_from_image(Image.create(64, 16, false, Image.FORMAT_RGBA8))
	loop.sprite.texture = clip_strip
	loop.sprite.region_rect = Rect2(16, 0, 16, 16)
	loop._process(0.6)
	assert_eq(loop.sprite.texture, clip_strip)
	assert_eq(loop.sprite.region_rect, Rect2(16, 0, 16, 16), "the clip's frame is left alone")


func test_still_stands_on_the_stance() -> void:
	var loop := _looping_sprite(0.55)
	loop.still = true
	assert_eq(loop.current_frame(), 0)
	loop._process(2.0)
	assert_eq(loop.current_frame(), 0)
	loop.still = false
	loop._process(0.51)
	assert_eq(loop.current_frame(), 1, "and picks up again")


func test_the_end_turn_rings_hold_the_frame() -> void:
	var loop := _looping_sprite(0.55)
	var rings := Node2D.new()
	rings.name = SilhouetteCallToAction.NODE_NAME
	loop.sprite.add_child(rings)
	loop._process(2.0)
	assert_eq(loop.current_frame(), 1, "the outline traces the frame it started on")
	rings.free()
	loop._process(0.1)
	assert_eq(loop.current_frame(), 2)


# =============================================================================
# ON A UNIT
# =============================================================================

func _grunt() -> Unit:
	var tile := Tile.new()
	var tile_sprite := Sprite2D.new()
	tile_sprite.name = "Sprite2D"
	tile.add_child(tile_sprite)
	add_child_autofree(tile)
	var unit: Unit = (load(UNIT_SCENE) as PackedScene).instantiate() as Unit
	unit.character_json_path = GRUNT_PATH
	add_child_autofree(unit)
	unit.initialize(tile)
	return unit


func test_a_unit_on_the_map_plays_its_idle() -> void:
	var unit := _grunt()
	var sprite: Sprite2D = unit.get_node("Sprite2D")
	assert_eq(sprite.texture, load(GRUNT_IDLE), "the whole strip, shown a frame at a time")
	assert_true(sprite.region_enabled)


func test_a_unit_that_has_acted_holds_still() -> void:
	var unit := _grunt()
	unit.set_acted()
	assert_true(unit.idle_loop.still)
	assert_eq(unit.idle_loop.current_frame(), 0)


func test_the_idle_comes_back_after_a_clip() -> void:
	var unit := _grunt()
	var sprite: Sprite2D = unit.get_node("Sprite2D")
	var clip: Dictionary = unit.character_data.attack_animations.get("melee", {})
	assert_false(clip.is_empty(), "precondition: the Grunt has a melee clip")
	assert_true(unit.clip_player.begin(clip, false))
	assert_ne(sprite.texture, load(GRUNT_IDLE), "the clip has the sprite")
	await unit.clip_player.play_after_hit(true)
	assert_eq(sprite.texture, load(GRUNT_IDLE), "the tail hands it back to the loop")
	assert_true(sprite.region_enabled)


func test_the_shadow_blob_measures_the_stance_not_the_strip() -> void:
	var unit := _grunt()
	var stance := SpriteSidecar.idle_frame(load(GRUNT_IDLE) as Texture2D)
	var shadow: UnitShadow = unit.get_node("CastShadow")
	if unit.character_data.shadow_blob_radius >= 0.0:
		pass_test("the Grunt's JSON sets its blob radius")
		return
	assert_eq(shadow.blob_radius, UnitShadow.measure_stance_radius(stance))
