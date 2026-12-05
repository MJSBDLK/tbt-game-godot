## The Technician kit's moves (Ernesto), read from the real move bank: Zap, the
## cheap near-sure rattle in his day-one kit; Bulldoze, the shove nothing
## resists; and Sledge, his reliable heavy hit.
extends GutTest


func test_zap_is_the_cheap_near_sure_rattle() -> void:
	var zap := MoveData.get_move("Zap")
	assert_eq([zap.element_type, zap.damage_type, zap.attack_range],
			[Enums.ElementalType.ELECTRIC, Enums.DamageType.SPECIAL, 2])
	assert_eq(zap.base_power, 3, "weak on purpose")
	assert_eq(zap.max_uses, 30, "power 3 is the 30-use tier")
	assert_eq(zap.status_effect_type, Enums.StatusEffectType.SHOCKED)
	assert_almost_eq(zap.status_effect_chance, 0.9, 0.001)


func test_zap_is_not_a_downgrade_of_shock() -> void:
	var zap := MoveData.get_move("Zap")
	var shock := MoveData.get_move("Shock")
	assert_gt(zap.status_effect_chance, shock.status_effect_chance, "the surer rattle")
	assert_gt(zap.max_uses, shock.max_uses, "and it lasts longer")


func test_sledge_is_a_reliable_simple_heavy() -> void:
	var sledge := MoveData.get_move("Sledge")
	assert_eq([sledge.element_type, sledge.damage_type, sledge.attack_range],
			[Enums.ElementalType.SIMPLE, Enums.DamageType.PHYSICAL, 1])
	assert_eq([sledge.base_power, sledge.accuracy], [10, 85])
	assert_eq(sledge.max_uses, 8)
	assert_eq(sledge.status_effect_type, Enums.StatusEffectType.NONE, "no rider: it just lands")


func test_sledge_is_haymakers_opposite() -> void:
	var sledge := MoveData.get_move("Sledge")
	var haymaker := MoveData.get_move("Haymaker")
	assert_gt(sledge.accuracy, haymaker.accuracy, "Ernesto lands it")
	assert_lt(sledge.base_power, haymaker.base_power, "Max's gamble hits harder when it lands")


func test_bulldoze_is_a_robo_shove_of_two() -> void:
	var bulldoze := MoveData.get_move("Bulldoze")
	assert_eq([bulldoze.element_type, bulldoze.damage_type, bulldoze.attack_range],
			[Enums.ElementalType.ROBO, Enums.DamageType.PHYSICAL, 1])
	assert_eq([bulldoze.base_power, bulldoze.accuracy], [4, 90])
	assert_eq([bulldoze.displace_distance, bulldoze.displace_vector],
			[2, "away_from_attacker"])
	assert_eq(bulldoze.displace_contest_stat, "", "no save: nothing is too heavy to move")


func test_bulldoze_moves_a_foe_too_stout_for_bounce_out() -> void:
	GridManager.clear_grid()
	for x: int in range(5):
		var tile := Tile.new()
		var sprite := Sprite2D.new()
		sprite.name = "Sprite2D"
		tile.add_child(sprite)
		add_child_autofree(tile)
		tile.grid_x = x
		tile.grid_y = 0
		tile.terrain_type_name = "Plains"
		GridManager.register_tile(tile)
	var ernesto := _placed_unit("Ernesto", 7, 0)
	var ogre := _placed_unit("Ogre", 10, 1)
	var bounced := DisplacementSystem.build_plan(ernesto, ogre, MoveData.get_move("Bounce Out"))
	assert_true(bounced.mover_for(ogre).is_empty(), "precondition: the ogre holds against Bounce Out")
	var bulldozed := DisplacementSystem.build_plan(ernesto, ogre, MoveData.get_move("Bulldoze"))
	var path: Array[Tile] = bulldozed.mover_for(ogre).path
	assert_eq(path.back().grid_x, 3, "two tiles back")
	GridManager.clear_grid()


func _placed_unit(label: String, constitution: int, x: int) -> Unit:
	var unit := Unit.new()
	autofree(unit)
	unit.unit_name = label
	unit.current_hp = 20
	var data := CharacterData.new()
	data.constitution = constitution
	unit.character_data = data
	var tile: Tile = GridManager.get_tile(x, 0)
	unit.current_tile = tile
	tile.current_unit = unit
	return unit
