## The game in words, for the agent CLI. It tells an agent what a player can
## see and nothing more: an enemy's orders and the AI's plan stay hidden.
## Numbers come from the code the screen asks (DamageCalculator,
## MoveTargeting, ThreatCalculator), never from a copy of the rules.
class_name AgentView
extends RefCounted


## Letters are units, so terrain gets the rest. A terrain not named here takes
## the next spare mark; the key under the map says which.
const TERRAIN_MARKS: Dictionary = {
	"regolith": ".", "sand": ":", "road": "=", "water": "~",
	"rock": "^", "wall": "%", "stoneedifice": "#",
}
const SPARE_MARKS: String = "*+&$!?/|;<>"
const CELL_WIDTH: int = 4
const FIRST_PLAYER_LETTER: int = 65  # A
const FIRST_ENEMY_LETTER: int = 97  # a
## Menu entries that open a screen the CLI has its own commands for, or none.
const SKIPPED_ENTRIES: Array[String] = [
	"Manage Units", "Allocate Bonus EXP", "Load Game", "Save Game", "Options", "Quit", "Quit to Menu",
]

var _events: AgentEvents = null


func _init(events: AgentEvents) -> void:
	_events = events


## What the game is waiting on, in full. `brief` leaves the map out.
func now(brief: bool = false) -> String:
	match AgentPrompt.kind():
		AgentPrompt.Kind.BOARD:
			return _units_text() if brief else _board_text()
		AgentPrompt.Kind.LEVEL_UP:
			return _level_up_text()
		AgentPrompt.Kind.DIALOGUE:
			return _dialogue_text()
		AgentPrompt.Kind.RESULT:
			return "%s\n\n> continue" % UIManager._battle_result_panel._result_label.get_parsed_text()
		AgentPrompt.Kind.RECRUIT:
			return "Choose a recruit:\n%s" % _choices_text()
		AgentPrompt.Kind.MENU:
			return _menu_text()
		AgentPrompt.Kind.CAMPAIGN_OVER:
			return "CAMPAIGN COMPLETE. Survivors:\n  %s\n\n> continue" % "\n  ".join(
					(SceneRouter.get_current_scene() as CampaignCompleteScreen)._build_roster_lines())
	return "The game is busy."


# =============================================================================
# THE BOARD
# =============================================================================

func _board_text() -> String:
	var letters := _letters()
	var marks: Dictionary = {}
	var map := _grid_text(func(tile: Tile) -> String:
		var mark := _mark_of(tile.terrain_type_name, marks)
		return letters.get(tile.current_unit, mark))
	return "%s\n\n%s\n%s\n\n%s" % [_headline(), map, _terrain_key(marks), _units_text()]


func _headline() -> String:
	var path: String = SceneRouter.get_current_scene().scene_file_path
	var mission := MissionCatalog.entry_for(path)
	var goals: PackedStringArray = []
	for objective: Dictionary in MissionCatalog.briefing_objectives(path):
		goals.append(str(objective.get("label", "")))
	var place := "Mission %d of %d, " % [CampaignManager.get_current_mission_index() + 1,
			CampaignManager.get_mission_count()] if CampaignManager.is_active() else ""
	return "%s%s. Turn %d (par %d). Goal: %s." % [place, mission.display_name,
			TurnManager.turn_count, mission.par_turns, ", ".join(goals)]


## The map as rows of cells, north at the top. `draw` gives a tile's mark.
func _grid_text(draw: Callable) -> String:
	var left: int = GridManager.grid_offset_x
	var bottom: int = GridManager.grid_offset_y
	var header := " ".repeat(CELL_WIDTH)
	for x: int in range(left, left + GridManager.grid_width):
		header += str(x).lpad(CELL_WIDTH)
	var rows: PackedStringArray = [header]
	for y: int in range(bottom + GridManager.grid_height - 1, bottom - 1, -1):
		var row := str(y).lpad(CELL_WIDTH)
		for x: int in range(left, left + GridManager.grid_width):
			var tile := GridManager.get_tile(x, y)
			row += ("" if tile == null else str(draw.call(tile))).lpad(CELL_WIDTH)
		rows.append(row)
	return "\n".join(rows)


func _letters() -> Dictionary:
	var letters: Dictionary = {}
	for index: int in TurnManager.get_player_units().size():
		letters[TurnManager.get_player_units()[index]] = char(FIRST_PLAYER_LETTER + index)
	for index: int in TurnManager.get_enemy_units().size():
		letters[TurnManager.get_enemy_units()[index]] = char(FIRST_ENEMY_LETTER + index)
	return letters


## `marks` remembers the ones handed out: {terrain name: mark}.
static func _mark_of(terrain: String, marks: Dictionary) -> String:
	if not marks.has(terrain):
		var spares_used := 0
		for named: String in marks:
			if not TERRAIN_MARKS.has(named.to_lower()):
				spares_used += 1
		marks[terrain] = TERRAIN_MARKS.get(terrain.to_lower(), SPARE_MARKS[spares_used % SPARE_MARKS.length()])
	return marks[terrain]


func _terrain_key(marks: Dictionary) -> String:
	var parts: PackedStringArray = []
	for terrain: String in marks:
		parts.append("%s %s" % [marks[terrain], _terrain_text(terrain, "")])
	return "Terrain: " + "; ".join(parts)


## What `terrain` does to a unit of `unit_type` ("" = most units).
static func _terrain_text(terrain: String, unit_type: String) -> String:
	if not TerrainDataManager.can_unit_walk_on_terrain(terrain, unit_type):
		return "%s impassable" % terrain
	var text := "%s cost %s" % [terrain, _number(TerrainDataManager.get_movement_cost(terrain, unit_type))]
	for effect: Array in [["attack", TerrainDataManager.get_attack_multiplier(terrain, unit_type)],
			["defense", TerrainDataManager.get_defense_multiplier(terrain, unit_type)],
			["avoid", TerrainDataManager.get_avoid_multiplier(terrain, unit_type)]]:
		if not is_equal_approx(effect[1], 1.0):
			text += " %s x%s" % [effect[0], _number(effect[1])]
	return text


static func _number(value: float) -> String:
	return String.num(value, 2).trim_suffix(".0")


func _units_text() -> String:
	var letters := _letters()
	var lines: PackedStringArray = ["Turn %d. Yours:" % TurnManager.turn_count]
	for unit: Unit in TurnManager.get_player_units():
		if not unit.is_defeated():
			lines.append(_unit_line(unit, letters[unit], "ready" if unit.can_act else "done"))
	lines.append("Enemies:")
	for unit: Unit in TurnManager.get_enemy_units():
		if not unit.is_defeated():
			lines.append(_unit_line(unit, letters[unit], ""))
	var striding := InputManager.get_selected_unit()
	if striding != null and striding.striding:
		var handle := _events.handle_of(striding)
		lines.append("%s can walk again (Stride), until you order someone else:\n> act %s to x,y  |  act %s wait" % [
				handle, handle, handle])
	else:
		lines.append("> act <unit> ...  |  options <unit>" + _general_text())
	return "\n".join(lines)


func _unit_line(unit: Unit, letter: String, readiness: String) -> String:
	var line := "  %s %s  %d,%d  L%d  HP %s" % [letter, _events.handle_of(unit),
			unit.current_tile.grid_x, unit.current_tile.grid_y, unit.character_data.level, _hp_text(unit)]
	if not readiness.is_empty():
		line += "  " + readiness
	if unit.assigned_move != null:
		line += "  counters with %s (range %s)" % [unit.assigned_move.move_name,
				UnitWorkbench.range_text(unit.assigned_move)]
	var statuses := _status_names(unit)
	return line if statuses.is_empty() else "%s  [%s]" % [line, ", ".join(statuses)]


## A nerve injury hides a unit's own health from the player (Hypoesthesia).
static func _hp_text(unit: Unit) -> String:
	if unit.character_data.is_health_bar_hidden(unit.current_hp):
		return "?"
	return "%d/%d" % [unit.current_hp, unit.character_data.max_hp]


static func _status_names(unit: Unit) -> PackedStringArray:
	var names: PackedStringArray = []
	for effect: StatusEffect in unit.active_status_effects:
		names.append("%s %d" % [effect.effect_type_name.capitalize(), effect.stacks])
	if unit.pending_crit:
		names.append("next hit crits")
	return names


# =============================================================================
# ONE UNIT
# =============================================================================

func sheet(unit: Unit) -> String:
	var tile := unit.current_tile
	var lines: PackedStringArray = ["%s, %s, at %d,%d on %s. HP %s." % [_events.handle_of(unit),
			"yours" if unit.faction == Enums.UnitFaction.PLAYER else "an enemy", tile.grid_x, tile.grid_y,
			_terrain_text(tile.terrain_type_name, GridManager.get_unit_type(unit)), _hp_text(unit)]]
	lines.append_array(character_lines(unit.character_data, unit))
	var configs := StatusEffectData.get_default_configs()
	for effect: StatusEffect in unit.active_status_effects:
		var config: StatusEffectData = configs.get(effect.effect_type_name)
		lines.append("Status: %s, %d stacks. %s" % [effect.effect_type_name.capitalize(), effect.stacks,
				config.description if config != null else ""])
	return "\n".join(lines)


## Who a character is and what they can do. `unit` (null between missions)
## adds what the battle has done to their moves.
static func character_lines(character: CharacterData, unit: Unit = null) -> PackedStringArray:
	var types: PackedStringArray = []
	for type: Enums.ElementalType in [character.effective_primary_type(), character.effective_secondary_type()]:
		if type != Enums.ElementalType.NONE:
			types.append(_type_name(type))
	var lines: PackedStringArray = ["%s: %s %s, level %d (%d XP), moves %d tiles." % [character.character_name,
			"/".join(types), Enums.get_class_display_name(character.current_class), character.level,
			character.experience, character.get_effective_move_distance()]]
	var stats: PackedStringArray = []
	for row: Array in UnitSheet.STAT_ROWS:
		stats.append("%s %d" % [row[1], int(character.get(row[0]))])
	lines.append("Stats: " + ", ".join(stats))
	for index: int in character.equipped_moves.size():
		var move: Move = character.equipped_moves[index]
		if not UnitSheet.is_empty_move(move):
			lines.append("Move %d: %s" % [index + 1, move_text(move, unit, index)])
	for passive: Variant in character.equipped_passives:
		if passive != null:
			lines.append("Passive: %s. %s" % [passive, PassiveData.get_description(str(passive))])
	for injury: Injury in character.current_injuries:
		var data := injury.get_data()
		lines.append("Injury: %s, %d battles left" % [
				data.display_name if data != null else injury.injury_id, injury.battles_remaining])
	return lines


static func move_text(move: Move, unit: Unit = null, index: int = -1) -> String:
	var facts: PackedStringArray = []
	if move.element_type != Enums.ElementalType.NONE:
		facts.append(_type_name(move.element_type))
	facts.append(str(Enums.DamageType.keys()[move.damage_type]).to_lower())
	if move.base_power > 0:
		facts.append("power %d" % move.base_power)
	facts.append("range %s" % UnitWorkbench.range_text(move))
	if move.damage_type != Enums.DamageType.SUPPORT:
		facts.append("accuracy %d" % move.accuracy)
	facts.append("uses %d/%d" % [move.current_uses, move.max_uses])
	if unit != null and unit.assigned_move == move:
		facts.append("armed")
	if unit != null and unit.is_move_index_locked(index):
		facts.append("LOCKED")
	return "%s (%s). %s" % [move.move_name, ", ".join(facts), move.description]


static func _type_name(type: Enums.ElementalType) -> String:
	return Enums.elemental_type_to_string(type).capitalize()


# =============================================================================
# WHAT IT COULD DO
# =============================================================================

## Every action on the list, by whom it's aimed at and where from.
func options(unit: Unit) -> String:
	var handle := _events.handle_of(unit)
	if not unit.can_act:
		return "%s has already acted this turn." % handle
	var stands := Actions.stands_for(unit)
	var chances: Dictionary = {}  # target, or null for none → {label: [stands]}
	var blocked: Dictionary = {}  # label → why
	var free: PackedStringArray = []
	for stand: Tile in stands:
		for action: GameAction in Actions.for_unit(unit, stand):
			if action.is_free():
				if stand == unit.current_tile and action.blocked.is_empty():
					free.append(action.label)
				continue
			if not action.blocked.is_empty():
				if action.blocked != GameAction.REACHES_NOBODY:
					blocked[action.label] = action.blocked
				continue
			for target: Unit in (action.targets if action.needs_target() else [null]):
				var by_label: Dictionary = chances.get_or_add(target, {})
				(by_label.get_or_add(action.label, []) as Array).append(stand)
	var lines: PackedStringArray = ["%s can end its walk at: %s" % [handle, cells_text(stands)]]
	var unaimed: Dictionary = chances.get(null, {})
	chances.erase(null)
	if chances.is_empty() and not unit.striding:
		lines.append("Nobody in reach of a move this turn.")
	for target: Unit in chances:
		lines.append("On %s:" % ("itself" if target == unit else _events.handle_of(target)))
		for label: String in chances[target]:
			lines.append("  %s from %s" % [label, _from_text(chances[target][label], stands)])
	for label: String in blocked:
		lines.append("Not %s: %s." % [label, blocked[label]])
	if unit.faction == Enums.UnitFaction.PLAYER:
		for label: String in unaimed:
			lines.append("%s from %s" % [label, _from_text(unaimed[label], stands)])
		if not free.is_empty():
			lines.append("Free, before its turn: %s" % ", ".join(free))
	return "\n".join(lines)


static func _from_text(from: Array, stands: Array[Tile]) -> String:
	return "anywhere" if from.size() == stands.size() else cells_text(from)


static func cells_text(tiles: Array) -> String:
	var cells: PackedStringArray = []
	for tile: Tile in tiles:
		cells.append("%d,%d" % [tile.grid_x, tile.grid_y])
	return " ".join(cells)


## The forecast panel's numbers for `move` at `aimed_at`, from where `attacker`
## stands (see Actions.as_if_standing).
func forecast(attacker: Unit, move: Move, aimed_at: Unit) -> String:
	var user := _events.handle_of(attacker)
	if move.heals:
		return "%s heals %s for %d." % [move.move_name, _events.handle_of(aimed_at),
				DamageCalculator.calculate_heal_amount(attacker, aimed_at, move)]
	if move.targets_allies() or move.damage_type == Enums.DamageType.SUPPORT:
		return "%s deals no damage and draws no counter. %s" % [move.move_name, move.description]
	var target := MoveTargeting.resolve_actual_target(attacker, aimed_at, move)
	var lines: PackedStringArray = []
	if target != aimed_at:
		lines.append("%s steps in and takes the hit." % _events.handle_of(target))
	lines.append(_blow_text(attacker, target, move, false))
	if CombatPreviewPanel._predicts_counter(attacker, target, move):
		lines.append("Counter: " + _blow_text(target, attacker, target.assigned_move, true))
	else:
		lines.append("No counter.")
	var also_hit: PackedStringArray = []
	for victim: Unit in MoveTargeting.get_area_victims(attacker, aimed_at.current_tile, move):
		if victim != target:
			also_hit.append(_events.handle_of(victim))
	if not also_hit.is_empty():
		lines.append("Also in the area: %s." % ", ".join(also_hit))
	return "%s from %s:\n  %s" % [user, cells_text([attacker.current_tile]), "\n  ".join(lines)]


func _blow_text(striker: Unit, target: Unit, move: Move, is_counter: bool) -> String:
	var damage := DamageCalculator.forecast_damage(striker, target, move, is_counter)
	var hits := DamageCalculator.hits_in_exchange(striker, target, move)
	var text := "%s's %s on %s: %d damage" % [_events.handle_of(striker), move.move_name,
			_events.handle_of(target), damage]
	if hits > 1:
		text += " x%d hits" % hits
	text += ", %d%% to hit" % DamageCalculator.hit_chance_pct(striker, target, move, is_counter)
	var effectiveness := DamageCalculator.get_type_effectiveness(striker, target, move)
	if not is_equal_approx(effectiveness, 1.0):
		text += ", type x%s" % _number(effectiveness)
	if target.character_data.is_health_bar_hidden(target.current_hp):
		return text + "."
	return text + ". HP %d -> %d if it all lands." % [target.current_hp, maxi(0, target.current_hp - damage * hits)]


## How many enemies could strike each cell next turn, and who reaches yours.
func danger() -> String:
	var zone := ThreatCalculator.compute_danger_zone(TurnManager.get_enemy_units())
	var letters := _letters()
	var map := _grid_text(func(tile: Tile) -> String:
		var count: int = zone.get(EnemyTactics.cell_of(tile), 0)
		var letter: String = letters.get(tile.current_unit, "")
		return letter + (str(count) if count > 0 else "." if letter.is_empty() else ""))
	var lines: PackedStringArray = [
			"How many enemies could strike each cell next turn. A letter is the unit there: B2 = two reach B.", map]
	for unit: Unit in TurnManager.get_player_units():
		if not unit.is_defeated():
			lines.append("%s: %s" % [_events.handle_of(unit), danger_at(unit.current_tile)])
	return "\n".join(lines)


func danger_at(tile: Tile) -> String:
	var strikers: PackedStringArray = []
	for enemy: Unit in TurnManager.get_enemy_units():
		if not enemy.is_defeated() and ThreatCalculator.threatened_cells(enemy).has(EnemyTactics.cell_of(tile)):
			strikers.append(_events.handle_of(enemy))
	return "in reach of nobody" if strikers.is_empty() else "in reach of %s" % ", ".join(strikers)


# =============================================================================
# EVERYTHING THAT ISN'T THE BOARD
# =============================================================================

static func _level_up_text() -> String:
	var panel := UIManager._level_up_celebration
	var character := panel._character
	var lines: PackedStringArray = ["%s reached level %d." % [character.character_name, character.level]]
	var grown: PackedStringArray = []
	for stat_name: String in LevelUpStatPanel.grown_stats(panel._before, character):
		grown.append("%s +%d" % [UnitSheet.stat_label(stat_name),
				character.get_base_plus_growth(stat_name) - int(panel._before.stats[stat_name])])
	lines.append("Grew: %s." % ", ".join(grown))
	for learned: String in LevelUpStatPanel.learned_names(panel._before, character):
		lines.append("Learned " + (move_text(MoveData.get_move(learned)) if MoveData.has_move(learned) \
				else "%s (passive). %s" % [learned, PassiveData.get_description(learned)]))
	var stat_ups := LevelUpStatPanel.stat_ups_gained(panel._before, character)
	if stat_ups > 0:
		lines.append("Earned %d StatUp (spend it between missions)." % stat_ups)
	return "\n".join(lines) + "\n\n> continue"


func _dialogue_text() -> String:
	var box := UIManager.tutor.panel()
	if box.is_offering():
		return "%s can answer:\n%s" % [box.speaker_on_screen().character_name, _choices_text()]
	return "%s\n\n> continue" % spoken_line()


static func spoken_line() -> String:
	var box := UIManager.tutor.panel()
	return "%s: \"%s\"" % [box.speaker_on_screen().character_name, box.line_on_screen()]


func _menu_text() -> String:
	var list := _choices_text() + _general_text()
	if SceneRouter.get_current_scene() is IntermissionHub:
		return "%s. Before it starts: roster, deploy, bench, statup, equip, bexp.\n%s" % [
				IntermissionHub.eyebrow_text(CampaignManager.get_current_mission_index(),
						CampaignManager.get_mission_count()), list]
	return "Main menu:\n%s" % list


func _choices_text() -> String:
	var labels: PackedStringArray = []
	for choice: Dictionary in choices():
		labels.append(choice.label)
	return numbered(labels) + "\n\n> choose <number>"


static func numbered(labels: PackedStringArray) -> String:
	var lines: PackedStringArray = []
	for label: String in labels:
		lines.append("  %d. %s" % [lines.size() + 1, label])
	return "\n".join(lines)


## The end of a prompt: what can be done now that belongs to no unit.
static func _general_text() -> String:
	var text := ""
	for action: GameAction in Actions.general():
		if action.blocked.is_empty():
			text += "  |  " + verb_of(action)
	return text


## What an order calls an action that belongs to no unit.
static func verb_of(action: GameAction) -> String:
	return action.label.get_slice(" ", 0).to_lower()


## A save as SaveManager lists it, in the save browser's words.
static func save_text(entry: Dictionary) -> String:
	if entry.get("empty", false):
		return "Slot %d (empty)" % (int(entry.slot_index) + 1)
	if entry.get("unreadable", false):
		return "Slot %d (unreadable)" % (int(entry.slot_index) + 1)
	return "%s, %s, %s" % [entry.label, SaveManager.kind_name(entry.kind).to_lower(),
			SaveManager.local_time(entry.created_unix)]


## What the list on screen offers: [{label, press}].
func choices() -> Array[Dictionary]:
	var offered: Array[Dictionary] = []
	match AgentPrompt.kind():
		AgentPrompt.Kind.DIALOGUE:
			var box := UIManager.tutor.panel()
			var answers := box.options_on_screen()
			for option: String in answers:
				offered.append({"label": answers[option], "press": box.choose.bind(option)})
		AgentPrompt.Kind.RECRUIT:
			var picker := UIManager._recruit_picker_panel as RecruitPickerPanel
			for path: String in picker._candidates:
				var character: CharacterData = CharacterDataLoader.load_character(path)
				offered.append({"label": "%s\n     Joins at level %d." % ["\n     ".join(character_lines(character)),
								CampaignManager.joining_level(character)],
						"press": picker._on_card_pressed.bind(path)})
		AgentPrompt.Kind.MENU:
			for entry: MainMenuEntry in SceneRouter.get_current_scene()._menu_entries:
				if not entry.inert and not SKIPPED_ENTRIES.has(entry.text):
					var note := "" if entry.sub_text.is_empty() else " (%s)" % entry.sub_text
					offered.append({"label": entry.text + note, "press": entry.pressed.emit})
	return offered
