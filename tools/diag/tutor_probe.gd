## Probe: boot the game, start a campaign, and walk the tutor through the hub
## and the first steps of mission 1, printing what she says at each. With a
## display it also saves a PNG of each stop. Run from the project root:
##
##   godot-4 --headless --path . -s tools/diag/tutor_probe.gd -- --voice=plain
##   DISPLAY=:0 godot-4 --path . --resolution 1920x1080 -s tools/diag/tutor_probe.gd -- --shots=res://.godot/tutor
##
## --voice is the option picked when Max is asked how she should talk
## (plain, corpo or off; default corpo). --shots also saves each beat of the
## hub's opening scene. --motion=on lets static crackle. --slides=on saves the
## hub's stage with each kind of slide stopped partway, and nothing else.
## --statups=on gives a unit a StatUp after the hub's scene, opens Manage
## Units, and walks her StatUp lesson (each pointed-at spot, with --shots).
## It turns settings saving off and points saves at .godot/, so the player's
## own settings and save slots are not touched.
## -s gotchas: autoloads are fetched by path, and no class_name is named here.
extends SceneTree

const SETTLE_FRAMES: int = 30
const WAIT_FRAMES: int = 600
## --slides: how far along each slide is stopped, as a share of its time.
const SLIDE_STOP: float = 0.3


func _auto(autoload_name: String) -> Node:
	return get_root().get_node_or_null(NodePath(autoload_name))


func _arg(key: String, fallback: String) -> String:
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--" + key + "="):
			return argument.substr(key.length() + 3)
	return fallback


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		get_root().size = Vector2i(1920, 1080)
	var game_root: Node = (load("res://scenes/game_root.tscn") as PackedScene).instantiate()
	get_root().add_child(game_root)
	_run()


func _frames(count: int) -> void:
	for i: int in count:
		await process_frame


## Waits until she is speaking, or a prompt is up, or the frames run out.
func _wait_for_her(tutor: Node) -> void:
	for i: int in WAIT_FRAMES:
		if tutor.panel() != null:
			# Let the box lay out and the portrait's mirror land.
			await _frames(6)
			return
		await process_frame


func _report(stop: String, tutor: Node) -> void:
	var box: Control = tutor.panel()
	if box == null:
		print("[tutor] %s: silent" % stop)
	else:
		print("[tutor] %s: %s \"%s\" hud=%s state=%s hub menu=%s" % [stop,
				"SPEAKS" if tutor.is_speaking() else "prompts", box.line_on_screen(), box.size,
				_auto("GameStateManager").current_state, _hub_menu()])
		_settle(box)
	await _shoot(stop)


## Presses through her speech with real input, a click and the accept key by
## turns, so the route from the window to her box is part of what is probed.
## A choice is answered with the keys: down to the option, then accept.
## "shown" / "hidden" on the hub, "-" anywhere else.
func _hub_menu() -> String:
	var scene: Node = _auto("SceneRouter").get_current_scene()
	if scene.get("_menu") == null:
		return "-"
	return "shown" if scene._menu.visible else "hidden"


func _name_of(box: Control) -> String:
	return box.speaker_on_screen().character_name


func _press_through(tutor: Node, shots_stop: String = "") -> void:
	var said: Array[String] = []
	var scene_before: Node = _auto("SceneRouter").get_current_scene()
	while tutor.is_speaking() and tutor.panel() != null and said.size() < 16:
		var box: Control = tutor.panel()
		_settle(box)
		if not shots_stop.is_empty():
			await _shoot("%s_beat%d" % [shots_stop, said.size() + 1], 20)
		if box.is_offering():
			var options: Array = box.options_on_screen().keys()
			var wanted := _arg("voice", "corpo")
			said.append("%s CHOOSES %s -> %s" % [_name_of(box), box.options_on_screen(), wanted])
			for step: int in maxi(options.find(wanted), 0):
				await _tap_action(&"ui_down")
			await _tap_action(&"ui_accept")
			continue
		said.append("%s: %s" % [_name_of(box), box.line_on_screen()])
		if said.size() % 2 == 1:
			for pressed: bool in [true, false]:
				var click := InputEventMouseButton.new()
				click.button_index = MOUSE_BUTTON_LEFT
				click.position = Vector2(get_root().size) * 0.5
				click.global_position = click.position
				click.pressed = pressed
				Input.parse_input_event(click)
				await _frames(3)
		else:
			await _tap_action(&"ui_accept")
	for beat: String in said:
		print("[tutor]     %s" % beat)
	print("[tutor]   still speaking=%s, scene unchanged=%s, voice=%s, hub menu=%s" % [tutor.is_speaking(),
			_auto("SceneRouter").get_current_scene() == scene_before, _auto("Settings").tutor_voice,
			_hub_menu()])


## --statups: one StatUp to spend, then Manage Units and her lesson on it.
## Prints where each line points, and the spot's rect on the stage.
func _walk_the_statups(tutor: Node) -> void:
	var roster: Array = _auto("SquadManager").get_active_roster()
	var unit: Object = roster[mini(1, roster.size() - 1)]
	unit.available_stat_ups = unit.allocated_total() + 1
	_auto("SceneRouter").change_scene_to("res://scenes/ui/manage_units_screen.tscn")
	await _wait_for_her(tutor)
	var screen: Node = _auto("SceneRouter").get_current_scene()
	print("[tutor] 6_statups: sheet shows %s (the unit with one: %s)" % [
			screen._rail.get_selected_id(), unit.character_id])
	var beat: int = 0
	while tutor.is_speaking() and tutor.panel() != null and beat < 8:
		beat += 1
		var box: Control = tutor.panel()
		await _frames(20)
		_settle(box)
		print("[tutor]     \"%s\" spot=%s" % [box.line_on_screen(), box.spot_on_screen()])
		await _shoot("6_statups_beat%d" % beat, 0)
		await _tap_action(&"ui_accept")
	print("[tutor]   heard: %s" % [_auto("CampaignManager").lessons_heard()])


func _tap_action(action: StringName) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventAction.new()
		event.action = action
		event.pressed = pressed
		Input.parse_input_event(event)
		await _frames(3)


## --slides: the hub's stage with each kind of slide stopped partway, saved
## for looking at. A slide runs on the clock, so each is paused as it starts
## and stepped by hand: a frame that came late would have skipped it.
func _shoot_the_slides(tutor: Node) -> void:
	var box: Control = tutor.panel()
	var robot: Resource = tutor._speaker("robot")
	var maam: Resource = tutor._speaker("maam")
	var max_stellar: Resource = tutor._speaker("max")
	var part: float = box.SLIDE_SECONDS * SLIDE_STOP
	_finish(box.figure_of(robot))

	box.enter(maam, box.StageSide.RIGHT)
	var maam_figure: Control = box.figure_of(maam)
	_stop_partway(maam_figure, part)
	await _shoot("slide_on_from_the_right")
	_finish(maam_figure)

	# Max waits one slide for Ma'am to clear the side, so his is stepped past the wait.
	box.enter(max_stellar, box.StageSide.RIGHT, box.StageEdge.BOTTOM)
	var max_figure: Control = box.figure_of(max_stellar)
	_stop_partway(maam_figure, part)
	_stop_partway(max_figure, 0.0)
	await _shoot("slide_off_to_the_right")
	_finish(maam_figure)
	_stop_partway(max_figure, box.SLIDE_SECONDS + part)
	await _shoot("slide_up_from_the_bottom")
	_finish(max_figure)

	var robot_figure: Control = box.figure_of(robot)
	box.leave(robot, box.StageEdge.BOTTOM)
	_stop_partway(robot_figure, part)
	await _shoot("slide_down_to_the_bottom")
	_finish(robot_figure)

	box.enter(robot, box.StageSide.LEFT)
	_stop_partway(box.figure_of(robot), part)
	box.face(max_stellar, box.Facing.RIGHT)
	await _shoot("slide_on_from_the_left")


func _stop_partway(figure: Control, seconds: float) -> void:
	figure.slide.pause()
	figure.slide.custom_step(seconds)


func _finish(figure: Control) -> void:
	if figure.slide != null and figure.slide.is_valid():
		figure.slide.custom_step(1.0)


## The line whole and everyone on their mark: one press moves on, and no shot
## catches her mid-word.
func _settle(box: Control) -> void:
	if box.is_typing():
		box._show_whole_line()
	for figure: Control in box._standing.values():
		_finish(figure)


func _shoot(stop: String, wait_frames: int = 4) -> void:
	var shots := _arg("shots", "")
	if shots.is_empty() or DisplayServer.get_name() == "headless":
		return
	await _frames(wait_frames)
	var path := "%s_%s.png" % [shots, stop]
	get_root().get_texture().get_image().save_png(path)
	print("[tutor] saved %s" % path)


func _run() -> void:
	await _frames(SETTLE_FRAMES)
	var settings: Node = _auto("Settings")
	settings.persistence_enabled = false
	settings.tutor_enabled = true
	settings.tutor_voice = "corpo"
	settings.ui_motion_enabled = _arg("motion", "off") == "on"
	_auto("SaveManager").save_root = ProjectSettings.globalize_path("res://.godot/probe_saves")
	var router: Node = _auto("SceneRouter")
	var tutor: Node = get_root().find_child("UIManager", true, false).tutor
	var campaign: Node = _auto("CampaignManager")

	router.get_current_scene()._on_begin_pressed()
	await _wait_for_her(tutor)
	if _arg("slides", "off") == "on":
		await _shoot_the_slides(tutor)
		quit()
		return
	await _report("1_hub", tutor)
	await _press_through(tutor, "1_hub")
	print("[tutor]   heard: %s" % [campaign.lessons_heard()])
	if _arg("statups", "off") == "on":
		await _walk_the_statups(tutor)
		quit()
		return

	router.get_current_scene()._on_begin_pressed()
	await _frames(SETTLE_FRAMES)
	await _wait_for_her(tutor)
	await _report("2_turn_one", tutor)
	await _press_through(tutor)

	var turns: Node = _auto("TurnManager")
	var input: Node = _auto("InputManager")
	var states: Node = _auto("GameStateManager")
	print("[tutor]   at rest=%s state=%s input=%s players=%d enemies=%d" % [tutor.is_at_rest(),
			states.current_state, input.input_enabled, turns.get_player_units().size(),
			turns.get_enemy_units().size()])
	input.select_unit(turns.get_player_units()[0])
	await _frames(8)
	await _report("3_unit_selected", tutor)
	# What a cancel does: the unit is let go and the board is at rest again.
	input.deselect_unit()
	states.change_state(0)
	await _frames(8)
	await _report("4_deselected", tutor)
	print("[tutor]   heard: %s" % [campaign.lessons_heard()])

	# A second new campaign, started as the player starts one. Whatever Max
	# answered in the first (--voice=off powers her off), she is back.
	router.change_scene_to("res://scenes/ui/start_screen.tscn")
	await _frames(SETTLE_FRAMES)
	router.get_current_scene()._on_begin_pressed()
	await _wait_for_her(tutor)
	await _report("5_new_campaign", tutor)
	quit()
