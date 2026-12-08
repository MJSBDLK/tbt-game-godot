## The pre-alpha demo's cast (.claude/demo.md): the starting roster, the recruit
## pool and the enemy spawn pool. Every one of them fights on its class
## schedule (Learnset.live_schedule), not the JSON's placeholder pools.
extends GutTest


func _cast_paths() -> Array[String]:
	var paths: Array[String] = []
	paths.append_array(SquadManager.DEFAULT_ROSTER_PATHS)
	paths.append_array(StartScreen.RECRUIT_POOL)
	var spawn_pool: Array = load("res://scripts/managers/battle_scene.gd").get_property_default_value("enemy_spawn_pool")
	paths.append_array(spawn_pool)
	return paths


func test_the_cast_lists_are_read() -> void:
	assert_gt(_cast_paths().size(), 10)


func test_every_demo_character_is_live_on_its_schedule() -> void:
	for path: String in _cast_paths():
		var key: String = path.get_file().get_basename()
		assert_false(Learnset.live_schedule(key).is_empty(), "%s is live" % key)
