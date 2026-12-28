## A unit that dies to a status tick (poison, bleed, burn) at the start of its
## side's turn falls like any other: off its tile, and the battle ends if it
## was the last. No exchange runs there, so TurnManager plays the fall.
extends GutTest


const SPACEMAN_PATH: String = "res://data/characters/spaceman.json"

var _pristine_campaign: Dictionary = {}
var _banner: Node = null


func before_all() -> void:
	# A phase start autosaves: keep it off the player's own saves.
	_pristine_campaign = CampaignManager.capture_save_state()
	CampaignManager.restore_save_state({})
	SaveManager.save_root = "user://test_saves_turn_start_deaths"
	_banner = UIManager._phase_transition_overlay
	UIManager._phase_transition_overlay = null
	# A battle ends here: its result screen would wait for a Continue into later tests.
	SquadManager.post_mission_report_ready.disconnect(UIManager._battle_result_panel.play_post_mission)


func before_each() -> void:
	Engine.time_scale = 10.0  # the fall fades for a second


func after_each() -> void:
	Engine.time_scale = 1.0
	TurnManager._player_units = ([] as Array[Unit])
	TurnManager._enemy_units = ([] as Array[Unit])
	TurnManager._battle_ended = false
	TurnManager._is_processing_phase = false
	TurnManager.turn_count = 0
	TurnManager.current_phase = Enums.TurnPhase.PLAYER_PHASE
	UIManager._battle_result_panel.release_outcome_hold()
	InputManager.enable_input()


func after_all() -> void:
	UIManager._phase_transition_overlay = _banner
	SquadManager.post_mission_report_ready.connect(UIManager._battle_result_panel.play_post_mission)
	CampaignManager.restore_save_state(_pristine_campaign)
	SaveManager.save_root = SaveManager.DEFAULT_SAVE_ROOT


func _spawn(faction: Enums.UnitFaction, grid_x: int) -> Unit:
	var unit: Unit = (load("res://scenes/battle/unit.tscn") as PackedScene).instantiate() as Unit
	unit.character_json_path = SPACEMAN_PATH
	unit.faction = faction
	add_child_autofree(unit)
	var tile: Tile = autofree(Tile.new())
	tile.grid_x = grid_x
	unit.initialize(tile)
	unit.unit_defeated.connect(TurnManager._on_unit_defeated)  # as initialize_battle does
	return unit


func _poison_to_death(unit: Unit) -> void:
	StatusEffectSystem.apply_status_effect_by_name(unit, unit, "POISON", 3)
	for effect: StatusEffect in unit.active_status_effects:
		effect.dot_damage_per_tick = 99


func test_a_unit_that_dies_of_poison_leaves_its_tile() -> void:
	var victim := _spawn(Enums.UnitFaction.PLAYER, 0)
	var ally := _spawn(Enums.UnitFaction.PLAYER, 1)
	TurnManager._player_units = [victim, ally] as Array[Unit]
	TurnManager._enemy_units = [_spawn(Enums.UnitFaction.ENEMY, 4)] as Array[Unit]
	var tile := victim.current_tile
	_poison_to_death(victim)
	await TurnManager.start_player_phase()
	assert_true(victim.is_defeated())
	assert_null(tile.current_unit, "somebody else can stand there")
	assert_almost_eq(victim.modulate.a, 0.0, 0.01, "and it's gone from the map")
	assert_false(TurnManager.is_battle_ended())
	assert_true(InputManager.input_enabled, "the turn goes on")


func test_poison_taking_the_last_unit_ends_the_battle_there() -> void:
	var victim := _spawn(Enums.UnitFaction.PLAYER, 0)
	TurnManager._player_units = [victim] as Array[Unit]
	TurnManager._enemy_units = [_spawn(Enums.UnitFaction.ENEMY, 4)] as Array[Unit]
	_poison_to_death(victim)
	watch_signals(TurnManager)
	await TurnManager.start_player_phase()
	assert_true(TurnManager.is_battle_ended())
	assert_signal_not_emitted(TurnManager, "player_phase_started")
	assert_false(InputManager.input_enabled, "nothing to press on a finished board")
