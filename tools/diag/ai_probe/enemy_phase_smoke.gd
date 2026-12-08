## Smoke run of the real enemy phase: boot the game into a mission, end the
## player phase without moving anyone, and let the enemy side play it out a
## few times. Prints each phase's plan (DebugConfig.ai), where every unit
## ended up, and the longest frames while the side was making its plan and
## over the whole phase (without a display, script time is the only cost).
## Run from the project root:
##
##   godot-4 --headless --path . -s tools/diag/ai_probe/enemy_phase_smoke.gd \
##       -- --map=test_map_03 --phases=3 2>&1 | tee <log>
##
##   --map     a SceneRouter dev-launch token (the three missions are test_map_01..03)
##   --phases  how many enemy phases to watch
##   --speed   Engine.time_scale while it runs (default 10: delays and walks fly by)
##
## Nobody presses anything: a level-up for one of yours waits on CONTINUE, and
## the run gives up with "the phase never handed back". A map launched this
## way has no campaign, so nothing is saved.
##
## -s gotcha: autoload names are not identifiers at main-script compile time,
## so everything is fetched by path and called by name.
extends SceneTree

const SETTLE_FRAMES: int = 30
const BATTLE_FRAMES: int = 120
const PHASE_TIMEOUT_FRAMES: int = 60 * 60 * 4

var _frame_started_usec: int = 0
var _longest_frames_msec: Array[float] = []
var _planning_frames_msec: Array[float] = []
var _timing: bool = false
## The plan TurnManager held when the phase was started: a new one means the
## side is planning, until that plan has its order.
var _plan_before: RefCounted = null


func _auto(autoload_name: String) -> Node:
	return get_root().get_node_or_null(NodePath(autoload_name))


func _arg(key: String, fallback: String) -> String:
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--" + key + "="):
			return argument.substr(key.length() + 3)
	return fallback


func _initialize() -> void:
	var game_root: Node = (load("res://scenes/game_root.tscn") as PackedScene).instantiate()
	get_root().add_child(game_root)
	process_frame.connect(_on_frame)
	_run()


func _on_frame() -> void:
	var now := Time.get_ticks_usec()
	if _timing and _frame_started_usec > 0:
		var frame_msec: float = (now - _frame_started_usec) / 1000.0
		_longest_frames_msec.append(frame_msec)
		var plan: RefCounted = _auto("TurnManager").get("_enemy_plan")
		if plan != null and plan != _plan_before and (plan.get("order") as Array).size() <= 1:
			_planning_frames_msec.append(frame_msec)
	_frame_started_usec = now


func _run() -> void:
	for _frame: int in SETTLE_FRAMES:
		await process_frame
	var router: Node = _auto("SceneRouter")
	router.call("change_scene_to", router.call("resolve_scene_path", _arg("map", "test_map_03")))
	for _frame: int in BATTLE_FRAMES:
		await process_frame
	var turn_manager: Node = _auto("TurnManager")
	var debug_config: Node = _auto("DebugConfig")
	debug_config.set("ai", true)
	var players: Array = turn_manager.call("get_player_units")
	var enemies: Array = turn_manager.call("get_enemy_units")
	print("SMOKE: %d of yours, %d of theirs" % [players.size(), enemies.size()])
	if players.is_empty() or enemies.is_empty():
		print("SMOKE: no battle came up")
		quit(1)
		return
	Engine.time_scale = float(_arg("speed", "10"))
	for phase: int in range(int(_arg("phases", "3"))):
		if bool(turn_manager.get("_battle_ended")):
			print("SMOKE: the battle ended")
			break
		print("SMOKE: === enemy phase %d ===" % (phase + 1))
		_longest_frames_msec.clear()
		_planning_frames_msec.clear()
		_plan_before = turn_manager.get("_enemy_plan")
		_timing = true
		turn_manager.call("start_enemy_phase")
		var waited := 0
		while int(turn_manager.get("current_phase")) != 0 or bool(turn_manager.get("_is_processing_phase")):
			await process_frame
			waited += 1
			if waited > PHASE_TIMEOUT_FRAMES:
				print("SMOKE: the phase never handed back")
				quit(1)
				return
		_timing = false
		for frames: Array[float] in [_planning_frames_msec, _longest_frames_msec]:
			frames.sort()
			frames.reverse()
		print("SMOKE: longest frames while planning (ms): %s over %d frames" % [_planning_frames_msec.slice(0, 4), _planning_frames_msec.size()])
		print("SMOKE: longest frames of the phase (ms): %s over %d frames" % [_longest_frames_msec.slice(0, 5), _longest_frames_msec.size()])
		for unit: Node in turn_manager.call("get_enemy_units"):
			if is_instance_valid(unit) and not bool(unit.call("is_defeated")):
				var tile: Node = unit.get("current_tile")
				print("SMOKE:   %s at [%d,%d] hp %d" % [unit.get("unit_name"), tile.get("grid_x"), tile.get("grid_y"), unit.get("current_hp")])
		for unit: Node in turn_manager.call("get_player_units"):
			if is_instance_valid(unit) and not bool(unit.call("is_defeated")):
				var tile: Node = unit.get("current_tile")
				print("SMOKE:   (yours) %s at [%d,%d] hp %d" % [unit.get("unit_name"), tile.get("grid_x"), tile.get("grid_y"), unit.get("current_hp")])
	print("SMOKE: done")
	quit(0)
