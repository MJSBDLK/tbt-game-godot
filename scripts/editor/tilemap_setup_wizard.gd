## @tool EditorScript to create a new map scene with the correct node hierarchy.
## Run from Editor → Script → Run in Godot.
##
## Creates a new map scene in res://scenes/battle/maps/<map_name>.tscn. After
## running, open the scene and paint tiles on the TileMapLayers; who stands on
## each enemy spawn goes in data/missions/mission_manifest.json ("enemies").
@tool
extends EditorScript


func _run() -> void:
	var map_name := "new_map"  # Change this before running

	var scene_dir := "res://scenes/battle/maps/"
	var scene_path := scene_dir + map_name + ".tscn"

	# Verify directories exist
	if not DirAccess.dir_exists_absolute(scene_dir):
		DirAccess.make_dir_recursive_absolute(scene_dir)

	# Check for existing files
	if FileAccess.file_exists(scene_path):
		printerr("TilemapSetupWizard: Scene already exists at '%s'" % scene_path)
		return

	# Build the scene tree
	var root := Node2D.new()
	root.name = map_name.to_pascal_case()

	var battle_scene_script := load("res://scripts/managers/battle_scene.gd")
	if battle_scene_script != null:
		root.set_script(battle_scene_script)

	# TilemapBuilder
	var tilemap_builder := Node2D.new()
	tilemap_builder.name = "TilemapBuilder"
	var builder_script := load("res://scripts/grid/tilemap_grid_builder.gd")
	if builder_script != null:
		tilemap_builder.set_script(builder_script)
	root.add_child(tilemap_builder)
	tilemap_builder.owner = root

	# TileSet
	var tileset := load("res://resources/battle_tileset.tres") as TileSet

	# TerrainTileLayer
	var terrain_layer := TileMapLayer.new()
	terrain_layer.name = "TerrainTileLayer"
	if tileset != null:
		terrain_layer.tile_set = tileset
	tilemap_builder.add_child(terrain_layer)
	terrain_layer.owner = root

	# ModifierTileLayer
	var modifier_layer := TileMapLayer.new()
	modifier_layer.name = "ModifierTileLayer"
	if tileset != null:
		modifier_layer.tile_set = tileset
	tilemap_builder.add_child(modifier_layer)
	modifier_layer.owner = root

	# DecorationTileLayer
	var decoration_layer := TileMapLayer.new()
	decoration_layer.name = "DecorationTileLayer"
	if tileset != null:
		decoration_layer.tile_set = tileset
	tilemap_builder.add_child(decoration_layer)
	decoration_layer.owner = root

	# SpawnTileLayer
	var spawn_layer := TileMapLayer.new()
	spawn_layer.name = "SpawnTileLayer"
	if tileset != null:
		spawn_layer.tile_set = tileset
	tilemap_builder.add_child(spawn_layer)
	spawn_layer.owner = root

	# Camera2D
	var camera := Camera2D.new()
	camera.name = "Camera2D"
	var camera_script := load("res://scripts/managers/camera_controller.gd")
	if camera_script != null:
		camera.set_script(camera_script)
	root.add_child(camera)
	camera.owner = root

	# Save scene
	var packed_scene := PackedScene.new()
	packed_scene.pack(root)
	var save_result := ResourceSaver.save(packed_scene, scene_path)
	if save_result != OK:
		printerr("TilemapSetupWizard: Failed to save scene (error %d)" % save_result)
		root.queue_free()
		return

	root.queue_free()

	print("=== TilemapSetupWizard: Map created! ===")
	print("Scene: %s" % scene_path)
	print("")
	print("Next steps:")
	print("  1. Open the scene in the editor")
	print("  2. Paint terrain on TerrainTileLayer (Tier 1 floor)")
	print("  3. Paint modifiers on ModifierTileLayer (Tier 2, replaces floor)")
	print("  4. Paint decorations on DecorationTileLayer (Tier 3, visual-only)")
	print("  5. Paint spawn points on SpawnTileLayer (blue P = player, red E = enemy)")
	print("  6. List who stands on each E in data/missions/mission_manifest.json (\"enemies\")")
	print("  7. Run the scene to test")
