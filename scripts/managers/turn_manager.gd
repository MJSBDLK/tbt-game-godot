## Orchestrates the battle turn loop: Player Phase → Enemy Phase → repeat.
## Handles phase transitions, status effect processing, victory/defeat detection.
## Registered as Autoload "TurnManager".
extends Node


signal player_phase_started(turn_count: int)
signal enemy_phase_started()
signal battle_ended(is_victory: bool)
## Fires once when initialize_battle wires up the unit lists, before
## start_player_phase. Lets SquadManager snapshot pre-battle levels so the
## post-mission level-up report can detect deltas even when level-ups
## happened mid-battle (i.e. via combat XP, not the post-victory roll).
signal battle_started(player_units: Array[Unit])
## Every player unit has acted but Settings.auto_end_turn is OFF: the phase
## is waiting for a manual End Turn. This is the End Turn CTA's trigger —
## with auto-end on, the state ends the phase before anything could fire.
signal player_phase_spent()

## The enemy plan's callouts (_announce_plan), and the beat each one holds.
const PLAN_CUE_MARKED: String = "MARKED"
const PLAN_CUE_FORM_UP: String = "FORM UP"
const PLAN_CUE_CHARGE: String = "CHARGE"
const PLAN_CUE_SECONDS: float = 0.6

var current_phase: Enums.TurnPhase = Enums.TurnPhase.PLAYER_PHASE
var turn_count: int = 0

var _player_units: Array[Unit] = []
var _enemy_units: Array[Unit] = []
var _is_processing_phase: bool = false
var _battle_ended: bool = false
## The enemy side's plan from its last phase: the next one keeps its mark.
var _enemy_plan: EnemyPlan = null


# =============================================================================
# PUBLIC API
# =============================================================================

func initialize_battle(player_units: Array[Unit], enemy_units: Array[Unit]) -> void:
	_player_units = player_units
	_enemy_units = enemy_units
	_battle_ended = false
	_enemy_plan = null
	turn_count = 0
	DebugConfig.log_turn("TurnManager: Battle initialized — %d players, %d enemies" % [
		_player_units.size(), _enemy_units.size()])

	# Connect defeat signals
	for unit: Unit in _player_units:
		if not unit.unit_defeated.is_connected(_on_unit_defeated):
			unit.unit_defeated.connect(_on_unit_defeated)
	for unit: Unit in _enemy_units:
		if not unit.unit_defeated.is_connected(_on_unit_defeated):
			unit.unit_defeated.connect(_on_unit_defeated)

	PassiveEffectsSystem.notify_battle_started()
	battle_started.emit(_player_units)
	start_player_phase()


## Re-enters a battle mid-flight from a save snapshot. Deliberately NOT
## initialize_battle + start_player_phase:
##   - no battle_started — SquadManager's listener refills PP and re-snapshots
##     pre-battle levels, both of which would stomp the restored state (the
##     saved pre-battle snapshot comes back via restore_pre_battle_snapshots).
##   - no phase upkeep — snapshots are captured AFTER upkeep ran (status
##     ticks, refreshes, control locks), so the restored can_act/can_move
##     latches and status stacks already embody it. Re-ticking would
##     double-charge the player a turn of DoT.
## player_phase_started still fires (UI listeners orient on it); SaveManager
## suppresses its own autosave echo for exactly this emission.
func resume_battle(player_units: Array[Unit], enemy_units: Array[Unit],
		saved_turn_count: int) -> void:
	_player_units = player_units
	_enemy_units = enemy_units
	_battle_ended = false
	_enemy_plan = null
	_is_processing_phase = false
	turn_count = saved_turn_count
	current_phase = Enums.TurnPhase.PLAYER_PHASE

	for unit: Unit in _player_units:
		if not unit.unit_defeated.is_connected(_on_unit_defeated):
			unit.unit_defeated.connect(_on_unit_defeated)
	for unit: Unit in _enemy_units:
		if not unit.unit_defeated.is_connected(_on_unit_defeated):
			unit.unit_defeated.connect(_on_unit_defeated)
	# The player phase: the enemy side stands down (an older save can still
	# carry their acted latch).
	_stand_down(_enemy_units)

	DebugConfig.log_turn("TurnManager: Battle RESUMED at turn %d — %d players, %d enemies" % [
		turn_count, _player_units.size(), _enemy_units.size()])

	var input_manager: Node = get_node_or_null("/root/InputManager")
	if input_manager != null:
		input_manager.enable_input()
		input_manager.deselect_unit()
	var state_manager: Node = get_node_or_null("/root/GameStateManager")
	if state_manager != null:
		state_manager.change_state(Enums.InputState.DEFAULT)

	player_phase_started.emit(turn_count)
	_check_victory_conditions()


func is_player_phase() -> bool:
	return current_phase == Enums.TurnPhase.PLAYER_PHASE and not _is_processing_phase


func is_battle_ended() -> bool:
	return _battle_ended


func get_player_units() -> Array[Unit]:
	return _player_units


func get_enemy_units() -> Array[Unit]:
	return _enemy_units


func check_end_player_turn() -> void:
	if current_phase != Enums.TurnPhase.PLAYER_PHASE or _is_processing_phase:
		return

	if not all_player_units_acted():
		return

	if Settings != null and not Settings.auto_end_turn:
		# Manual mode (Options toggle): the phase waits for End Turn — the
		# system menu's button wears the call-to-action for this state.
		DebugConfig.log_turn(
				"TurnManager: All player units acted — waiting for End Turn (auto-end off)")
		player_phase_spent.emit()
		return

	DebugConfig.log_turn("TurnManager: All player units acted, starting enemy phase")
	start_enemy_phase()


## True when no living player unit can still act — the phase is spent.
func all_player_units_acted() -> bool:
	return unacted_player_units().is_empty()


## Living player units that can still act — who the End Turn warning names.
func unacted_player_units() -> Array[Unit]:
	var waiting: Array[Unit] = []
	for unit: Unit in _player_units:
		if not unit.is_defeated() and unit.can_act:
			waiting.append(unit)
	return waiting


func force_end_player_turn() -> void:
	if current_phase != Enums.TurnPhase.PLAYER_PHASE or _is_processing_phase:
		return

	# Set all remaining units as acted
	for unit: Unit in _player_units:
		if not unit.is_defeated() and unit.can_act:
			unit.set_acted()

	DebugConfig.log_turn("TurnManager: Player force-ended turn")

	var input_manager: Node = get_node_or_null("/root/InputManager")
	if input_manager != null:
		input_manager.deselect_unit()

	start_enemy_phase()


# =============================================================================
# PHASE TRANSITIONS
# =============================================================================

func start_player_phase() -> void:
	if _battle_ended:
		return
	current_phase = Enums.TurnPhase.PLAYER_PHASE
	_is_processing_phase = true
	turn_count += 1

	var input_manager: Node = get_node_or_null("/root/InputManager")
	if input_manager != null:
		input_manager.disable_input()
	_stand_down(_enemy_units)

	DebugConfig.log_turn("TurnManager: === PLAYER PHASE (Turn %d) ===" % turn_count)

	var ui_manager: Node = UIManager
	if ui_manager != null:
		await ui_manager.show_phase_transition("PLAYER PHASE - Turn %d" % turn_count, GameColors.PLAYER_UNIT)

	await _process_status_effects(_player_units)
	# Scheduled effects tick on the CASTER's faction clock, so this fires
	# strikes queued by PLAYER casts — on victims of EITHER faction (the queue
	# rides on the victim; the clock belongs to the caster's side).
	await ScheduledEffects.tick_faction_phase(Enums.UnitFaction.PLAYER, _all_battle_units())
	if _battle_ended:
		return  # the last unit fell to a tick: leave input off
	_refresh_units(_player_units)
	# Control locks (ROOTED/FREEZE) and injury effects both run AFTER refresh so
	# their can_move/can_act=false latches aren't immediately reset. Control locks
	# gate movement for THIS turn, then consume a stack — "1 stack = 1 turn".
	_process_control_locks(_player_units)
	_process_injury_turn_effects(_player_units)
	_process_passive_turn_start(_player_units)

	if input_manager != null:
		input_manager.enable_input()
		input_manager.deselect_unit()

	var state_manager: Node = get_node_or_null("/root/GameStateManager")
	if state_manager != null:
		state_manager.change_state(Enums.InputState.DEFAULT)

	_is_processing_phase = false
	player_phase_started.emit(turn_count)
	_check_victory_conditions()


func start_enemy_phase() -> void:
	if _battle_ended:
		return
	current_phase = Enums.TurnPhase.ENEMY_PHASE
	_is_processing_phase = true
	# Fired at the flip, not after the banner: listeners that stand down for the
	# enemy's turn (the threat overlay) must be gone before the banner shows.
	enemy_phase_started.emit()

	var input_manager: Node = get_node_or_null("/root/InputManager")
	if input_manager != null:
		input_manager.disable_input()
		input_manager.deselect_unit()
	_process_passive_turn_end(_player_units)
	_stand_down(_player_units)

	GridManager.clear_movement_range()
	GridManager.clear_attack_range()
	GridManager.clear_selected_tile()

	await get_tree().create_timer(0.25).timeout

	DebugConfig.log_turn("TurnManager: === ENEMY PHASE ===")

	var ui_manager: Node = UIManager
	if ui_manager != null:
		await ui_manager.show_phase_transition("ENEMY PHASE", GameColors.ENEMY_UNIT)

	await _process_status_effects(_enemy_units)
	# Enemy-cast scheduled strikes (an enemy Shriek from last turn) land here —
	# the player had exactly one full turn to scatter or cleanse the marks.
	await ScheduledEffects.tick_faction_phase(Enums.UnitFaction.ENEMY, _all_battle_units())
	if _battle_ended:
		return
	_refresh_units(_enemy_units)
	_process_control_locks(_enemy_units)
	_process_injury_turn_effects(_enemy_units)
	_process_passive_turn_start(_enemy_units)

	await _process_enemy_phase()

	if not _battle_ended:
		_process_passive_turn_end(_enemy_units)
		await get_tree().create_timer(1.0).timeout
		start_player_phase()


# =============================================================================
# ENEMY AI EXECUTION
# =============================================================================

## The side plans once (EnemyPlan), then each unit takes its whole turn in the
## plan's order, on the real board: later units see what the earlier ones did.
## The plan reads one unit a frame, so a big side thinks without a hitch.
func _process_enemy_phase() -> void:
	var last_plan := _enemy_plan
	_enemy_plan = EnemyPlan.new()
	for unit: Unit in _enemy_units:
		_enemy_plan.observe(unit)
		await get_tree().process_frame
	_enemy_plan.decide(last_plan, EnemyTactics.NORMAL_MARGIN)
	DebugConfig.log_ai("AI plan: %s" % _enemy_plan.describe())
	await _announce_plan(_enemy_plan, last_plan)
	for unit: Unit in _enemy_plan.order:
		if unit.is_defeated() or not unit.can_act:
			continue

		var enemy_ai_node: Node = unit.get_node_or_null("EnemyAI")
		if enemy_ai_node != null and enemy_ai_node.has_method("execute_turn"):
			await enemy_ai_node.execute_turn(_enemy_plan)
		else:
			unit.set_acted()

		await get_tree().create_timer(0.5).timeout
		_check_victory_conditions()
		if _battle_ended:
			return

	_is_processing_phase = false


## The plan's cues, so its choices read on the board: a new mark is called
## over the unit it falls on, a pack that starts massing outside your reach
## says so, and it calls the charge when it goes.
func _announce_plan(plan: EnemyPlan, last_plan: EnemyPlan) -> void:
	for cue: Array in plan_cues(plan, last_plan):
		var camera := SceneRouter.get_world_camera() as CameraController
		if camera != null:
			camera.center_on((cue[0] as Unit).global_position)
		(cue[0] as Unit).spawn_text_callout(cue[1], GameColors.ENEMY_UNIT)
		await get_tree().create_timer(PLAN_CUE_SECONDS).timeout


## What this phase's plan has to say that last phase's didn't: [[unit, text]].
static func plan_cues(plan: EnemyPlan, last_plan: EnemyPlan) -> Array:
	var cues: Array = []
	if plan.mark != null and (last_plan == null or last_plan.mark != plan.mark):
		cues.append([plan.mark, PLAN_CUE_MARKED])
	var was_massing: bool = last_plan != null and last_plan.is_massing()
	if plan.is_massing() and not was_massing:
		cues.append([plan.pack[0], PLAN_CUE_FORM_UP])
	elif plan.stance == EnemyPlan.Stance.STRIKE and was_massing:
		cues.append([plan.pack[0], PLAN_CUE_CHARGE])
	return cues


# =============================================================================
# VICTORY / DEFEAT
# =============================================================================

func _check_victory_conditions() -> void:
	if _battle_ended:
		return

	var all_enemies_defeated := true
	for unit: Unit in _enemy_units:
		if not unit.is_defeated():
			all_enemies_defeated = false
			break

	var all_players_defeated := true
	for unit: Unit in _player_units:
		if not unit.is_defeated():
			all_players_defeated = false
			break

	if all_enemies_defeated:
		_end_battle(true)
	elif all_players_defeated:
		_end_battle(false)


func _end_battle(is_victory: bool) -> void:
	_battle_ended = true
	current_phase = Enums.TurnPhase.BATTLE_END
	_is_processing_phase = false

	var input_manager: Node = get_node_or_null("/root/InputManager")
	if input_manager != null:
		input_manager.disable_input()

	var result_text := "VICTORY!" if is_victory else "DEFEAT!"
	DebugConfig.log_turn("TurnManager: Battle ended — %s (Turn %d)" % [result_text, turn_count])

	# Calculate battle stats
	var player_units_lost: int = 0
	for unit: Unit in _player_units:
		if unit.is_defeated():
			player_units_lost += 1

	var enemies_defeated: int = 0
	for unit: Unit in _enemy_units:
		if unit.is_defeated():
			enemies_defeated += 1

	UIManager.hold_battle_outcome({
		"is_victory": is_victory,
		"turn_count": turn_count,
		"player_units_lost": player_units_lost,
		"enemies_defeated": enemies_defeated,
		"total_players": _player_units.size(),
		"total_enemies": _enemy_units.size(),
	})

	battle_ended.emit(is_victory)


func _on_unit_defeated(_unit: Unit) -> void:
	_check_victory_conditions()


# =============================================================================
# UNIT MANAGEMENT
# =============================================================================

func _refresh_units(units: Array[Unit]) -> void:
	for unit: Unit in units:
		if not unit.is_defeated():
			unit.refresh_unit()
	_audit_tile_occupancy(units, "refresh")


## The flip: the side that just moved stands down, ready again and in full
## color, so the acted gray only shows on the side whose phase it is. can_move
## keeps its latch (threat zones read it) until that side's own phase start.
func _stand_down(units: Array[Unit]) -> void:
	for unit: Unit in units:
		if not unit.is_defeated():
			unit.can_act = true
			unit._apply_active_look()


## Diagnostic: verify every alive unit's current_tile registers the unit back.
## Logs a loud warning on mismatch so we can catch occupancy desyncs as they happen.
func _audit_tile_occupancy(units: Array[Unit], phase: String) -> void:
	for unit: Unit in units:
		if unit.is_defeated():
			continue
		if unit.current_tile == null:
			push_warning("OCCUPANCY AUDIT [%s] %s has null current_tile" % [phase, unit.unit_name])
			continue
		if unit.current_tile.current_unit != unit:
			var occupant_name: String = "null"
			if unit.current_tile.current_unit != null:
				occupant_name = unit.current_tile.current_unit.unit_name
			push_warning("OCCUPANCY AUDIT [%s] %s thinks it's on tile [%d,%d] but tile.current_unit=%s" % [
				phase, unit.unit_name, unit.current_tile.grid_x, unit.current_tile.grid_y, occupant_name])


## Every live unit on the board, both factions — scheduled-effect ticks span
## the whole board because a caster's delayed strikes ride on its VICTIMS.
func _all_battle_units() -> Array[Unit]:
	var all: Array[Unit] = []
	for unit: Unit in _player_units:
		if is_instance_valid(unit):
			all.append(unit)
	for unit: Unit in _enemy_units:
		if is_instance_valid(unit):
			all.append(unit)
	return all


func _process_status_effects(units: Array[Unit]) -> void:
	var status_system: Node = get_node_or_null("/root/StatusEffectSystem")
	if status_system == null:
		return
	for unit: Unit in units:
		if unit.is_defeated():
			continue
		status_system.process_turn_start_effects(unit)
		if unit.is_defeated():
			await unit.handle_defeat()  # no exchange runs here to clear its tile


func _process_control_locks(units: Array[Unit]) -> void:
	var status_system: Node = get_node_or_null("/root/StatusEffectSystem")
	if status_system == null:
		return
	for unit: Unit in units:
		if not unit.is_defeated():
			status_system.process_control_locks(unit)


## Run each live unit's passive on_turn_start hooks (heals, debuff-clears, ...).
## Runs after status/control/injury so passives react to the settled turn-start
## state. `units` is the faction list, passed through so ally-targeting passives
## (Jury Rig) can find neighbours.
func _process_passive_turn_start(units: Array[Unit]) -> void:
	for unit: Unit in units:
		if unit.is_defeated() or unit.character_data == null:
			continue
		for handler: CombatEffect in PassiveRegistry.get_handlers_for(unit.character_data, unit):
			handler.on_turn_start(unit, units)


## The side's phase just closed: its on_turn_end passives fire (Hang Back).
func _process_passive_turn_end(units: Array[Unit]) -> void:
	for unit: Unit in units:
		if unit.is_defeated() or unit.character_data == null:
			continue
		for handler: CombatEffect in PassiveRegistry.get_handlers_for(unit.character_data, unit):
			handler.on_turn_end(unit)


func _process_injury_turn_effects(units: Array[Unit]) -> void:
	var injury_system: Node = get_node_or_null("/root/InjurySystem")
	if injury_system == null:
		return
	for unit: Unit in units:
		if not unit.is_defeated():
			injury_system.process_turn_start(unit, turn_count)
