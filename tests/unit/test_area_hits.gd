## An aimed area move in a fight (CombatExchange's area pass): the rest of its picture takes
## its hits with the first swing, full or splash (half damage, no status), and
## nobody it covers counters.
extends GutTest


const UNIT_SCENE: String = "res://scenes/battle/unit.tscn"
const SPACEMAN_PATH: String = "res://data/characters/spaceman.json"
const GRUNT_PATH: String = "res://data/characters/grunt.json"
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


func _scene_unit(json_path: String, faction: Enums.UnitFaction, x: int, y: int) -> Unit:
	var unit: Unit = (load(UNIT_SCENE) as PackedScene).instantiate() as Unit
	unit.character_json_path = json_path
	unit.faction = faction
	add_child_autofree(unit)
	unit.initialize(GridManager.get_tile(x, y))
	unit.character_data.equipped_passives = []
	return unit


## A user at (0,1) aiming east at a target at (1,1), with a foe beyond it (2,1)
## and one beside it (1,2). Everyone is bulked up so nobody falls by accident.
## The user is on the enemy side: a player user's kill plus area hits would
## level up and wait forever for a press.
func _rig() -> Dictionary:
	_open_grid(3, 3)
	var rig := {
		"user": _scene_unit(GRUNT_PATH, Enums.UnitFaction.ENEMY, 0, 1),
		"target": _scene_unit(SPACEMAN_PATH, Enums.UnitFaction.PLAYER, 1, 1),
		"beyond": _scene_unit(SPACEMAN_PATH, Enums.UnitFaction.PLAYER, 2, 1),
		"flank": _scene_unit(SPACEMAN_PATH, Enums.UnitFaction.PLAYER, 1, 2),
	}
	for label: String in ["user", "target", "beyond", "flank"]:
		var unit: Unit = rig[label]
		unit.character_data.base_max_hp += 80
		unit.current_hp = unit.character_data.max_hp
	(rig.user as Unit).character_data.base_strength += 10
	return rig


func _probe_move() -> Move:
	return MoveData._parse_move_entry("Area Probe", {
		"range": 1, "basePower": 6, "accuracy": 500, "elementType": "Simple",
		"area": PROBE_AREA, "statusEffect": {"effect": "Shocked", "chance": 1.0},
	})


func _has_status(unit: Unit, effect_name: String) -> bool:
	for effect: StatusEffect in unit.active_status_effects:
		if effect.effect_type_name == effect_name and effect.stacks > 0:
			return true
	return false


func test_the_area_lands_full_hits_and_splash() -> void:
	var rig := _rig()
	var beyond: Unit = rig.beyond
	var flank: Unit = rig.flank
	var beyond_hp := beyond.current_hp
	var flank_hp := flank.current_hp

	await (rig.user as Unit).execute_combat_sequence(rig.target, _probe_move(), RecordingPresenter.new())

	var full_damage := beyond_hp - beyond.current_hp
	assert_gt(full_damage, 1, "the cell beyond is a full hit")
	assert_eq(flank_hp - flank.current_hp, AreaShape.splash_damage(full_damage),
			"the cell beside it splashes for half")
	assert_true(_has_status(beyond, "SHOCKED"), "a full hit rolls the status")
	assert_false(_has_status(flank, "SHOCKED"), "a splash rolls none")


func test_nobody_the_area_covers_counters() -> void:
	var rig := _rig()
	var user: Unit = rig.user
	(rig.target as Unit).assigned_move = null
	for label: String in ["beyond", "flank"]:
		(rig[label] as Unit).assigned_move = MoveData.get_move("Sidearm")
	var user_hp := user.current_hp

	await user.execute_combat_sequence(rig.target, _probe_move(), RecordingPresenter.new())

	assert_eq(user.current_hp, user_hp, "the area's victims are in reach, yet nobody answers")


func test_the_area_lands_when_the_target_falls_first() -> void:
	var rig := _rig()
	var target: Unit = rig.target
	var flank: Unit = rig.flank
	target.current_hp = 1
	var flank_hp := flank.current_hp

	await (rig.user as Unit).execute_combat_sequence(target, _probe_move(), RecordingPresenter.new())

	assert_true(target.is_defeated())
	assert_lt(flank.current_hp, flank_hp, "the splash still lands")


func test_an_area_never_opens_the_battle_scene() -> void:
	var rig := _rig()
	assert_false(CombatPresenter.scene_allowed(rig.user, rig.target, _probe_move()),
			"the scene shows two units; the area hits more")
