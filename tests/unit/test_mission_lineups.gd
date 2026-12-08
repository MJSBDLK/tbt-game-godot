## Each campaign mission's lineup (mission_manifest.json "enemies", read by
## MissionCatalog.lineup_for) against the enemy spawns painted on its map: one
## entry per painted spawn, none left over, and every guard has someone to guard.
extends GutTest


func _painted_enemy_cells(scene_path: String) -> Array[Vector2i]:
	var root: Node = (load(scene_path) as PackedScene).instantiate()
	var layer := root.get_node("TilemapBuilder/SpawnTileLayer") as TileMapLayer
	var cells: Array[Vector2i] = []
	for spawn: Dictionary in TilemapGridBuilder.spawn_points_in(layer)["Enemy"]:
		cells.append(spawn["position"])
	root.free()
	return cells


func test_every_painted_enemy_spawn_is_listed_and_nothing_else() -> void:
	for scene_path: String in StartScreen.CAMPAIGN_MISSIONS:
		var lineup := MissionCatalog.lineup_for(scene_path)
		var painted := _painted_enemy_cells(scene_path)
		assert_false(painted.is_empty(), "%s paints enemy spawns" % scene_path)
		for cell: Vector2i in painted:
			assert_true(lineup.has(cell), "%s: nobody listed for the spawn at %s" % [scene_path, cell])
		for cell: Vector2i in lineup:
			assert_has(painted, cell, "%s: %s is listed but not painted" % [scene_path, cell])


func test_every_guard_has_someone_to_guard() -> void:
	for scene_path: String in StartScreen.CAMPAIGN_MISSIONS:
		var lineup := MissionCatalog.lineup_for(scene_path)
		var fielded: Array[String] = []
		for cell: Vector2i in lineup:
			fielded.append(str(lineup[cell]["json_path"]).get_file().get_basename())
		for cell: Vector2i in lineup:
			var ward := str(lineup[cell]["ward"])
			if ward != "":
				assert_has(fielded, ward, "%s: the guard at %s guards '%s'" % [scene_path, cell, ward])


func test_order_words_become_orders() -> void:
	var lineup := MissionCatalog.lineup_for("res://scenes/battle/maps/test_map_03.tscn")
	var boss: Dictionary = lineup[Vector2i(-3, 17)]
	assert_eq(boss["json_path"], "res://data/characters/napdawg.json")
	assert_eq(boss["order"], Enums.AIBehaviorType.HOLD)
	var guard: Dictionary = lineup[Vector2i(-3, 13)]
	assert_eq(guard["order"], Enums.AIBehaviorType.GUARD)
	assert_eq(guard["ward"], "napdawg")
	assert_eq(lineup[Vector2i(4, -1)]["order"], Enums.AIBehaviorType.CHARGE)


func test_an_unlisted_map_has_no_lineup() -> void:
	assert_true(MissionCatalog.lineup_for("res://scenes/battle/maps/does_not_exist.tscn").is_empty())
