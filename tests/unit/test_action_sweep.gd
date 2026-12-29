## Every kind of action there is, taken through the CLI in a real campaign: the
## main menu, the hub, a battle, and a recruit at the end of it. A new
## GameAction.Kind fails here until the sweep takes it too. Every move, one by
## one, is test_move_sweep.
extends GutTest


const TEST_SAVE_ROOT: String = "user://test_saves_action_sweep"

## What the answer says once the action has been done.
const ANSWERS: Dictionary = {
	GameAction.Kind.NEW_CAMPAIGN: "Mission 1 of 3",
	GameAction.Kind.BENCH: "is benched",
	GameAction.Kind.DEPLOY: "is deployed",
	GameAction.Kind.STAT_UP: "spent on",
	GameAction.Kind.TAKE_BACK_STAT_UP: "to spend",
	GameAction.Kind.EQUIP: "Move 1: ",
	GameAction.Kind.GIVE_BONUS_XP: "Bonus XP to give: 9.",
	GameAction.Kind.SAVE: "-- Saved --",
	GameAction.Kind.LOAD: "-- Loaded --",
	GameAction.Kind.BEGIN_MISSION: "Turn 1.",
	GameAction.Kind.ARM_MOVE: "Turn 1.",
	GameAction.Kind.USE_MOVE: "hits",
	GameAction.Kind.WAIT: "done",
	GameAction.Kind.END_TURN: "-- Your turn 2 --",
	GameAction.Kind.RECRUIT: "Mission 2 of 3",
}

var _commands: AgentCommands = null
var _taken: Array[GameAction.Kind] = []
var _put_back: Array[Callable] = []


## The game's own places to put a scene, without its window.
func before_each() -> void:
	for owner_and_name: Array in [[SceneRouter, "_world_root"], [SceneRouter, "_hud_viewport"],
			[SceneRouter, "_current_scene"], [SaveManager, "save_root"], [Engine, "time_scale"]]:
		_put_back.append((owner_and_name[0] as Object).set.bind(owner_and_name[1],
				(owner_and_name[0] as Object).get(owner_and_name[1])))
	_put_back.append(CampaignManager.restore_save_state.bind(CampaignManager.capture_save_state()))
	_put_back.append(SquadManager.restore_save_state.bind(SquadManager.capture_save_state()))
	_put_back.append(GameRng.restore_state.bind(GameRng.capture_state()))
	SceneRouter._world_root = add_child_autofree(Node2D.new())
	SceneRouter._hud_viewport = add_child_autofree(SubViewport.new())
	SceneRouter._current_scene = null
	SaveManager.save_root = TEST_SAVE_ROOT
	Engine.time_scale = 100.0
	GameRng.use_seed(7)
	_commands = AgentCommands.new(get_tree(), AgentEvents.new())


func after_each() -> void:
	var last_scene := SceneRouter.get_current_scene()
	if last_scene != null:
		last_scene.free()
	for put_back: Callable in _put_back:
		put_back.call()
	TurnManager._player_units = [] as Array[Unit]
	TurnManager._enemy_units = [] as Array[Unit]
	TurnManager.turn_count = 0
	GameStateManager.clear_state_stack()
	GameStateManager.change_state(Enums.InputState.DEFAULT)
	for kind: String in DirAccess.get_directories_at(TEST_SAVE_ROOT):
		for file: String in DirAccess.get_files_at(TEST_SAVE_ROOT.path_join(kind)):
			DirAccess.remove_absolute(TEST_SAVE_ROOT.path_join(kind).path_join(file))
		DirAccess.remove_absolute(TEST_SAVE_ROOT.path_join(kind))
	DirAccess.remove_absolute(TEST_SAVE_ROOT)


func _take(kind: GameAction.Kind, order: String) -> void:
	var reply: Dictionary = await _commands.run(order.split(" "))
	assert_true(reply.ok, "%s: %s" % [order, reply.text])
	assert_string_contains(reply.text, ANSWERS[kind])
	_taken.append(kind)


## The first open action of `kind` anybody in the squad has, in words.
func _order_for_a_member(kind: GameAction.Kind) -> String:
	for member: CharacterData in SquadManager.get_active_roster():
		for action: GameAction in Actions.for_member(member):
			if action.kind == kind and action.blocked.is_empty():
				return "act %s %s%s" % [AgentEvents.handle_for_name(member.character_name), action.label,
						" 1" if action.most > 0 else ""]
	return "nobody has one"


func test_every_kind_of_action_can_be_taken_from_the_cli() -> void:
	SceneRouter._swap_scene(CampaignManager.START_SCREEN_PATH)
	await _take(GameAction.Kind.NEW_CAMPAIGN, "new")
	SquadManager.bonus_xp_pool = 10
	for kind: GameAction.Kind in [GameAction.Kind.BENCH, GameAction.Kind.DEPLOY, GameAction.Kind.STAT_UP,
			GameAction.Kind.TAKE_BACK_STAT_UP, GameAction.Kind.EQUIP, GameAction.Kind.GIVE_BONUS_XP]:
		await _take(kind, _order_for_a_member(kind))
	await _take(GameAction.Kind.SAVE, "save")
	await _take(GameAction.Kind.LOAD, "load 1")
	await _take(GameAction.Kind.BEGIN_MISSION, "begin")
	await _fight_a_turn()
	CampaignManager.advance_mission()  # the battle is won
	await _take(GameAction.Kind.RECRUIT, "recruit 1")
	for kind: GameAction.Kind in GameAction.Kind.values():
		assert_has(_taken, kind, "%s was never taken" % GameAction.Kind.keys()[kind])


func _fight_a_turn() -> void:
	await _take(GameAction.Kind.SAVE, "save")
	await _take(GameAction.Kind.LOAD, "load 1")
	var fighter := TurnManager.get_player_units()[0]
	var user := _commands._events.handle_of(fighter)
	var foe := TurnManager.get_enemy_units()[0]
	fighter.character_data.base_skill = 900  # can't miss
	for beside: Tile in GridManager.get_tiles_within_range(fighter.current_tile, 1):
		if beside.current_unit == null and beside.can_unit_move_to(GridManager.get_unit_type(foe)):
			foe.move_to_tile(beside)
			break
	var swing: Move = fighter.assigned_move
	await _take(GameAction.Kind.ARM_MOVE, "act %s arm %s" % [user, swing.move_name])
	await _take(GameAction.Kind.USE_MOVE, "act %s %s on %s" % [user, swing.move_name, _commands._events.handle_of(foe)])
	await _take(GameAction.Kind.WAIT, "act %s wait" % _commands._events.handle_of(TurnManager.get_player_units()[1]))
	await _take(GameAction.Kind.END_TURN, "end")
