## Orchestrates the action menu: opening and closing it, and what a press in it
## leads to. ActionMenuPanel draws the list, Actions does what's picked.
## Registered as Autoload "ActionMenuManager".
extends Node


signal action_menu_opened(unit: Unit)
signal action_menu_closed()

var _active_unit: Unit = null
var _is_visible: bool = false
var _panel_connected: bool = false


func _ready() -> void:
	var state_manager := get_node_or_null("/root/GameStateManager")
	if state_manager != null:
		state_manager.state_changed.connect(_on_game_state_changed)


# =============================================================================
# PUBLIC API
# =============================================================================

func show_action_menu(unit: Unit) -> void:
	if unit == null:
		return
	_active_unit = unit

	var input_manager: Node = get_node_or_null("/root/InputManager")
	if input_manager != null:
		input_manager.disable_input()

	var state_manager: Node = get_node("/root/GameStateManager")
	state_manager.change_state(Enums.InputState.ACTION_MENU_OPEN, unit)

	var ui_manager: Node = UIManager
	if ui_manager != null:
		_connect_panel_signals(ui_manager)
		ui_manager.show_action_menu(unit)

	_is_visible = true
	action_menu_opened.emit(unit)
	DebugConfig.log_action_menu("ActionMenu: Opened for '%s'" % unit.unit_name)


func hide_action_menu() -> void:
	var ui_manager: Node = UIManager
	if ui_manager != null:
		ui_manager.hide_action_menu()

	_is_visible = false
	action_menu_closed.emit()


# =============================================================================
# INPUT HANDLING (escape while menu is open)
# =============================================================================

func _unhandled_input(event: InputEvent) -> void:
	if not _is_visible:
		return

	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("back"):
		_on_cancel()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("unit_info"):
		_on_unit_info_requested()
		get_viewport().set_input_as_handled()


# =============================================================================
# PANEL SIGNAL CONNECTIONS
# =============================================================================

func _connect_panel_signals(ui_manager: Node) -> void:
	if _panel_connected:
		return
	var panel: Node = ui_manager.get_action_menu_panel()
	if panel == null:
		return

	panel.action_selected.connect(_on_action_selected)
	panel.cancel_selected.connect(_on_cancel)
	panel.assign_submenu_requested.connect(_on_assign_submenu)
	panel.unit_info_requested.connect(_on_unit_info_requested)
	_panel_connected = true


# =============================================================================
# CALLBACKS
# =============================================================================

func _on_action_selected(action: GameAction) -> void:
	if _active_unit == null:
		return
	DebugConfig.log_action_menu("ActionMenu: '%s' chose '%s'" % [_active_unit.unit_name, action.label])
	if action.needs_target():
		# Armed at the pick, not the swing: backing out of the aim keeps it.
		Actions.arm_by_use(_active_unit, action.move)
		hide_action_menu()
		InputManager.enable_input()
		InputManager.start_attack_targeting(_active_unit, action.move)
	elif action.is_free():
		Actions.perform(action)
		UIManager.refresh()
		UIManager.get_action_menu_panel().show_main_menu()
	else:
		hide_action_menu()
		Actions.perform(action)


func _on_assign_submenu() -> void:
	if _active_unit == null:
		return
	var ui_manager: Node = UIManager
	if ui_manager != null:
		var panel: Node = ui_manager.get_action_menu_panel()
		if panel != null and panel.has_method("show_assign_submenu"):
			panel.show_assign_submenu()


func _on_unit_info_requested() -> void:
	if _active_unit == null:
		return
	# Hide the menu visually but preserve _active_unit for re-entry
	hide_action_menu()
	# Push state so "back" returns to ACTION_MENU_OPEN
	var state_manager: Node = get_node("/root/GameStateManager")
	state_manager.push_state(Enums.InputState.UNIT_DETAIL, _active_unit)
	var ui_manager: Node = UIManager
	if ui_manager != null:
		ui_manager.show_unit_detail(_active_unit)
	DebugConfig.log_action_menu("ActionMenu: Unit Info requested for '%s'" % _active_unit.unit_name)


func _on_cancel() -> void:
	if _active_unit == null:
		return
	var unit := _active_unit

	# If in assign submenu, go back to main menu
	var ui_manager: Node = UIManager
	if ui_manager != null:
		var panel: Node = ui_manager.get_action_menu_panel()
		if panel != null and panel.has_method("is_assign_submenu") and panel.is_assign_submenu():
			panel.show_main_menu()
			return

	hide_action_menu()

	# Snap back to pre-movement position
	unit.cancel_movement()

	var state_manager: Node = get_node("/root/GameStateManager")
	state_manager.clear_state_stack()

	var input_manager: Node = get_node("/root/InputManager")
	input_manager.enable_input()
	input_manager.select_unit(unit)

	DebugConfig.log_action_menu("ActionMenu: '%s' cancelled, snapping back" % unit.unit_name)


# =============================================================================
# STATE MACHINE LISTENER
# =============================================================================

func _on_game_state_changed(old_state: Enums.InputState, new_state: Enums.InputState) -> void:
	# Re-entering ACTION_MENU_OPEN from an overlay (e.g., returning from unit detail)
	if new_state == Enums.InputState.ACTION_MENU_OPEN \
			and old_state == Enums.InputState.UNIT_DETAIL \
			and _active_unit != null:
		var ui_manager: Node = UIManager
		if ui_manager != null:
			_connect_panel_signals(ui_manager)
			ui_manager.show_action_menu(_active_unit)
		_is_visible = true
		DebugConfig.log_action_menu("ActionMenu: Restored for '%s'" % _active_unit.unit_name)
