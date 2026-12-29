## What happened since the last command, as lines: walks, hits, the words
## floated over units, falls, turns. It listens to the signals the screen
## draws from, so an agent hears what a player would see.
class_name AgentEvents
extends RefCounted


var _lines: PackedStringArray = PackedStringArray()
var _handles: Dictionary = {}  # Unit → handle
var _last_hp: Dictionary = {}  # Unit → int
var _last_cell: Dictionary = {}  # Unit → Vector2i
var _asides_heard: Dictionary = {}  # line → true
## The last health line and whose it is: a hit is announced after the health
## it took, and reads better before it.
var _health_line: int = -1
var _health_unit: Unit = null


## No lambdas on these: one would hold a reference to us, and we'd never be freed.
func _init() -> void:
	TurnManager.battle_started.connect(_meet_everyone.unbind(1))
	TurnManager.player_phase_started.connect(_on_player_phase_started)
	TurnManager.enemy_phase_started.connect(note.bind("-- Enemy turn --"))
	# Deferred: the battle ends inside the last unit's fall, before we hear of it.
	TurnManager.battle_ended.connect(_on_battle_ended, CONNECT_DEFERRED)
	SaveManager.save_written.connect(_on_save_written)
	SaveManager.save_loaded.connect(note.bind("-- Loaded --").unbind(1))


## The lines so far, and a clean slate.
func take() -> PackedStringArray:
	_note_shoves()
	var taken := _lines
	_lines = PackedStringArray()
	_health_unit = null
	return taken


func note(line: String) -> void:
	_lines.append(line)


## The tutor's prompts sit beside a step and leave with it, so they are caught
## at the step. Once each: she repeats one a player hadn't time to read.
func note_aside() -> void:
	var box := UIManager.tutor.panel()
	if box == null or UIManager.tutor.is_speaking():
		return
	var line := AgentView.spoken_line()
	if not _asides_heard.has(line):
		_asides_heard[line] = true
		_lines.append(line)


## What the CLI calls `unit`: its name in lower case, numbered when several
## share it ("grunt2"). It keeps the handle all battle.
func handle_of(unit: Unit) -> String:
	return _handles.get(unit, handle_for_name(unit.unit_name))


static func handle_for_name(unit_name: String) -> String:
	var handle := ""
	for letter: String in unit_name.to_lower():
		if letter == " " or letter == "-":
			handle += "_"
		elif letter.is_valid_ascii_identifier() or letter.is_valid_int():
			handle += letter
	return handle


## Handles for `units`, in order: {Unit: String}.
static func name_all(units: Array[Unit]) -> Dictionary:
	var sharing: Dictionary = {}
	for unit: Unit in units:
		var handle := handle_for_name(unit.unit_name)
		sharing[handle] = int(sharing.get(handle, 0)) + 1
	var seen: Dictionary = {}
	var handles: Dictionary = {}
	for unit: Unit in units:
		var handle := handle_for_name(unit.unit_name)
		seen[handle] = int(seen.get(handle, 0)) + 1
		handles[unit] = handle if sharing[handle] == 1 else "%s%d" % [handle, seen[handle]]
	return handles


func _meet_everyone() -> void:
	var units: Array[Unit] = []
	units.append_array(TurnManager.get_player_units())
	units.append_array(TurnManager.get_enemy_units())
	_handles = name_all(units)
	_last_hp.clear()
	_last_cell.clear()
	for unit: Unit in units:
		_last_hp[unit] = unit.current_hp
		_last_cell[unit] = EnemyTactics.cell_of(unit.current_tile)
		unit.movement_completed.connect(_on_movement_completed)
		unit.combat_hit.connect(_on_combat_hit)
		unit.health_changed.connect(_on_health_changed)
		unit.callout_shown.connect(_on_callout_shown)
		unit.unit_defeated.connect(_on_unit_defeated)


func _on_player_phase_started(turn_count: int) -> void:
	if not _handles.has(TurnManager.get_player_units().front()):
		_meet_everyone()  # a battle loaded from a save never "starts"
	_lines.append("-- Your turn %d --" % turn_count)


func _on_save_written(kind: String, _path: String) -> void:
	if kind == SaveManager.KIND_MANUAL:
		_lines.append("-- Saved --")


func _on_battle_ended(is_victory: bool) -> void:
	_lines.append("-- %s --" % ("Victory" if is_victory else "Defeat"))


func _on_movement_completed(unit: Unit) -> void:
	var cell := EnemyTactics.cell_of(unit.current_tile)
	if _last_cell.get(unit) == cell:
		return
	_last_cell[unit] = cell
	_lines.append("%s walks to %d,%d" % [handle_of(unit), cell.x, cell.y])


func _on_combat_hit(striker: Unit, target: Unit, damage: int) -> void:
	var line := "%s heals %s for %d" % [handle_of(striker), handle_of(target), -damage] if damage < 0 \
			else "%s hits %s for %d" % [handle_of(striker), handle_of(target), damage]
	if _health_unit == target:
		_lines.insert(_health_line, line)
		_health_unit = null
	else:
		_lines.append(line)


func _on_health_changed(unit: Unit, new_hp: int, max_hp: int) -> void:
	var before: int = _last_hp.get(unit, new_hp)
	_last_hp[unit] = new_hp
	if before != new_hp:
		_health_line = _lines.size()
		_health_unit = unit
		_lines.append("%s HP %d -> %d/%d" % [handle_of(unit), before, new_hp, max_hp])


func _on_callout_shown(unit: Unit, text: String) -> void:
	_lines.append("%s: %s" % [handle_of(unit), text])


func _on_unit_defeated(unit: Unit) -> void:
	_lines.append("%s falls" % handle_of(unit))


## Pushes, pulls and swaps move a unit without a walk.
func _note_shoves() -> void:
	for unit: Variant in _last_cell:
		if not is_instance_valid(unit) or unit.is_defeated() or unit.current_tile == null:
			continue
		var cell := EnemyTactics.cell_of(unit.current_tile)
		if _last_cell[unit] != cell:
			_last_cell[unit] = cell
			_lines.append("%s ends up at %d,%d" % [handle_of(unit), cell.x, cell.y])
