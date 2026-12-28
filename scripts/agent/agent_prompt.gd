## What the game is waiting on the player for, if anything. The agent CLI acts
## only when there is something to answer, and answers a command only once
## there is again (settle).
class_name AgentPrompt
extends RefCounted


enum Kind { BUSY, BOARD, LEVEL_UP, DIALOGUE, RESULT, RECRUIT, MENU, CAMPAIGN_OVER }

## A scene change, or the tutor taking the floor, lands a frame or two after
## the press that caused it: a prompt counts once it has stood this long.
const SETTLED_FRAMES: int = 5
const SETTLE_TIMEOUT_MSEC: int = 120000


static func kind() -> Kind:
	if UIManager.tutor.is_speaking():
		return Kind.DIALOGUE if UIManager.tutor.panel() != null else Kind.BUSY
	if UIManager._level_up_celebration != null:
		return Kind.LEVEL_UP
	if UIManager._battle_result_panel.visible:
		return Kind.RESULT
	if UIManager._recruit_picker_panel.visible:
		return Kind.RECRUIT
	var scene: Node = SceneRouter.get_current_scene()
	if scene is StartScreen or scene is IntermissionHub:
		return Kind.MENU
	if scene is CampaignCompleteScreen:
		return Kind.CAMPAIGN_OVER
	if scene is BattleScene and _board_is_ready():
		return Kind.BOARD
	return Kind.BUSY


## Waits for the next prompt. False when none came in SETTLE_TIMEOUT_MSEC: the
## game is stuck, which is worth reporting as a bug.
static func settle(tree: SceneTree) -> bool:
	var deadline := Time.get_ticks_msec() + SETTLE_TIMEOUT_MSEC
	var standing := Kind.BUSY
	var frames := 0
	while frames < SETTLED_FRAMES:
		await tree.process_frame
		var now := kind()
		frames = frames + 1 if now == standing and now != Kind.BUSY else 0
		standing = now
		if Time.get_ticks_msec() > deadline:
			return false
	return true


## The player's turn, with nothing mid-flight. A unit still selected is one in
## the middle of a Stride.
static func _board_is_ready() -> bool:
	if not GridManager.is_grid_ready() or TurnManager.turn_count == 0 \
			or not TurnManager.is_player_phase() or TurnManager.is_battle_ended() \
			or CombatExchange.is_fight_running() or not InputManager.input_enabled:
		return false
	for unit: Unit in TurnManager.get_player_units():
		if is_instance_valid(unit) and unit.is_moving:
			return false
	return GameStateManager.current_state == Enums.InputState.DEFAULT \
			or GameStateManager.current_state == Enums.InputState.UNIT_SELECTED
