## The game's end of the agent CLI (tools/play/play.js): an AI plays by sending
## words and reading words back. GameRoot adds this node only when the game is
## launched with --agent-port=, so a player's game never has it.
##
##   play.js → host.js (listens) ← TCP → AgentLink → AgentCommands
##                                                     acts: Actions, or a press on the panel that waits
##                                                     AgentRoster: the squad between missions
##                                                     AgentPrompt: what the game waits on
##                                                     AgentEvents: what happened meanwhile
##                                                     AgentView: the board in words
##
## The game dials out to the host because the Godot snap may not listen. One
## JSON object per line each way: {"id", "args"} in, {"id", "ok", "text"} out.
## A command answers once the game is waiting on the player again.
class_name AgentLink
extends Node


const PORT_ARGUMENT: String = "--agent-port="
const SEED_ARGUMENT: String = "--agent-seed="
const SPEED_ARGUMENT: String = "--agent-speed="
const TUTOR_ARGUMENT: String = "--agent-tutor="
## Away from the player's own saves.
const SAVE_ROOT: String = "user://agent_saves"
## Between commands a headless game would otherwise spin a whole core.
const IDLE_FPS: int = 30
const NEWLINE: int = 10

var _connection := StreamPeerTCP.new()
var _received := PackedByteArray()
var _greeted: bool = false
var _is_running: bool = false
var _commands: AgentCommands = null


static func is_requested() -> bool:
	return OS.is_debug_build() and not argument(PORT_ARGUMENT).is_empty()


## The value of a `--name=value` argument given after `--`.
static func argument(prefix: String, fallback: String = "") -> String:
	for given: String in OS.get_cmdline_user_args():
		if given.begins_with(prefix):
			return given.substr(prefix.length())
	return fallback


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_set_up_session()
	_commands = AgentCommands.new(get_tree(), AgentEvents.new())
	var error := _connection.connect_to_host("127.0.0.1", int(argument(PORT_ARGUMENT)))
	assert(error == OK, "AgentLink: can't dial the host (%s)" % error_string(error))


## Nothing here reaches the player's files: settings aren't written while
## persistence is off, and saves go to their own folder.
func _set_up_session() -> void:
	Settings.persistence_enabled = false
	SaveManager.save_root = SAVE_ROOT
	# The combat scene draws its own callouts; on the map they come from the unit.
	Settings.battle_animations = Settings.BattleAnimations.MAP
	Settings.battle_pacing = Settings.BattlePacing.FAST
	Settings.end_turn_warning = false
	Settings.auto_end_turn = true
	Settings.tutor_enabled = argument(TUTOR_ARGUMENT, "on") != "off"
	# With VSync a covered window crawls: the desktop stops asking it for frames.
	if DisplayServer.get_name() != "headless":
		Settings.set_vsync_enabled(false)
	Engine.time_scale = float(argument(SPEED_ARGUMENT, "1"))
	if not argument(SEED_ARGUMENT).is_empty():
		GameRng.use_seed(int(argument(SEED_ARGUMENT)))


func _process(_delta: float) -> void:
	_connection.poll()
	match _connection.get_status():
		StreamPeerTCP.STATUS_CONNECTED:
			if not _greeted:
				_greeted = true
				_run({"id": 0, "args": ["look"]})
			_receive()
			_run_next()
		StreamPeerTCP.STATUS_NONE, StreamPeerTCP.STATUS_ERROR:
			get_tree().quit()  # the host is gone, so nobody is playing


func _receive() -> void:
	var waiting := _connection.get_available_bytes()
	if waiting > 0:
		_received.append_array(_connection.get_partial_data(waiting)[1])


func _run_next() -> void:
	var line_end := _received.find(NEWLINE)
	if _is_running or line_end < 0:
		return
	var line := _received.slice(0, line_end).get_string_from_utf8()
	_received = _received.slice(line_end + 1)
	_run(JSON.parse_string(line))


func _run(request: Dictionary) -> void:
	_is_running = true
	_pace(0)
	var reply: Dictionary = await _commands.run(PackedStringArray(request["args"]))
	reply["id"] = request["id"]
	_connection.put_data((JSON.stringify(reply) + "\n").to_utf8_buffer())
	_pace(IDLE_FPS)
	_is_running = false


func _pace(frames_per_second: int) -> void:
	if DisplayServer.get_name() == "headless":
		Engine.max_fps = frames_per_second
