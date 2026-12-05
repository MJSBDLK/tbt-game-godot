## Grounding: allies on the four tiles next to the owner can't be Shocked. The
## check lives in StatusEffectSystem.apply_status_effect_by_name, so every
## source of Shocked is covered.
extends GutTest


func before_each() -> void:
	GridManager.clear_grid()
	for x: int in range(6):
		for y: int in range(2):
			var tile := Tile.new()
			var sprite := Sprite2D.new()
			sprite.name = "Sprite2D"
			tile.add_child(sprite)
			add_child_autofree(tile)
			tile.grid_x = x
			tile.grid_y = y
			tile.terrain_type_name = "Plains"
			GridManager.register_tile(tile)


func after_all() -> void:
	GridManager.clear_grid()


func _unit(x: int, y: int = 0, passives: Array = [],
		faction: Enums.UnitFaction = Enums.UnitFaction.PLAYER) -> Unit:
	var unit := Unit.new()
	autofree(unit)
	unit.unit_name = "Unit %d,%d" % [x, y]
	unit.faction = faction
	unit.current_hp = 20
	var data := CharacterData.new()
	data.equipped_passives = passives.duplicate()
	unit.character_data = data
	var tile := GridManager.get_tile(x, y) as Tile
	unit.current_tile = tile
	tile.current_unit = unit
	return unit


func _shocked(unit: Unit) -> int:
	return StatusEffectSystem.get_effect_stacks(unit, "SHOCKED")


func test_an_ally_beside_him_cant_be_shocked() -> void:
	_unit(1, 0, ["Grounding"])
	var ally := _unit(2)
	assert_false(StatusEffectSystem.apply_status_effect_by_name(null, ally, "SHOCKED", 1))
	assert_eq(_shocked(ally), 0)


func test_above_or_below_counts_too() -> void:
	_unit(1, 0, ["Grounding"])
	var ally := _unit(1, 1)
	StatusEffectSystem.apply_status_effect_by_name(null, ally, "SHOCKED", 1)
	assert_eq(_shocked(ally), 0)


func test_a_diagonal_ally_isnt_beside_him() -> void:
	_unit(1, 0, ["Grounding"])
	var ally := _unit(2, 1)
	StatusEffectSystem.apply_status_effect_by_name(null, ally, "SHOCKED", 1)
	assert_eq(_shocked(ally), 1)


func test_an_ally_two_tiles_off_can_be_shocked() -> void:
	_unit(1, 0, ["Grounding"])
	var ally := _unit(3)
	StatusEffectSystem.apply_status_effect_by_name(null, ally, "SHOCKED", 1)
	assert_eq(_shocked(ally), 1)


func test_he_isnt_covered_himself() -> void:
	var ernesto := _unit(1, 0, ["Grounding"])
	_unit(2)
	StatusEffectSystem.apply_status_effect_by_name(null, ernesto, "SHOCKED", 1)
	assert_eq(_shocked(ernesto), 1)


func test_other_statuses_still_land() -> void:
	_unit(1, 0, ["Grounding"])
	var ally := _unit(2)
	StatusEffectSystem.apply_status_effect_by_name(null, ally, "ROOTED", 1)
	assert_eq(StatusEffectSystem.get_effect_stacks(ally, "ROOTED"), 1)


func test_a_foe_beside_him_gets_no_cover() -> void:
	_unit(1, 0, ["Grounding"])
	var foe := _unit(2, 0, [], Enums.UnitFaction.ENEMY)
	StatusEffectSystem.apply_status_effect_by_name(null, foe, "SHOCKED", 1)
	assert_eq(_shocked(foe), 1)


func test_a_fallen_grounder_shields_nothing() -> void:
	var ernesto := _unit(1, 0, ["Grounding"])
	ernesto.current_hp = 0
	var ally := _unit(2)
	StatusEffectSystem.apply_status_effect_by_name(null, ally, "SHOCKED", 1)
	assert_eq(_shocked(ally), 1)
