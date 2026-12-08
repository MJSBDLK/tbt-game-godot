## Dry-run probe for the enemy AI: real demo characters on an open field, the
## enemy phase run as choices only (each enemy is staged where it chose to
## stand, nothing swings). Prints what every unit picked, phase by phase, and
## what one unit's thinking costs. A diagnostic, not a suite test:
##   godot-4 --headless --path . -s addons/gut/gut_cmdln.gd \
##       -gdir=res://tools/diag/ai_probe -gexit 2>&1 | tee <log>
extends GutTest


const UNIT_SCENE: String = "res://scenes/battle/unit.tscn"
const CHARACTER_PATH: String = "res://data/characters/%s.json"

var _saved_players: Array[Unit] = []
var _saved_enemies: Array[Unit] = []
var _verbose_dry_run: bool = false
## Run the phases under an EnemyPlan (the acting order too), or unit by unit.
var _planned: bool = true
var _last_plan: EnemyPlan = null


func before_each() -> void:
	_last_plan = null
	GridManager.clear_grid()
	_saved_players = TurnManager._player_units
	_saved_enemies = TurnManager._enemy_units
	TurnManager._player_units = [] as Array[Unit]
	TurnManager._enemy_units = [] as Array[Unit]


func after_each() -> void:
	TurnManager._player_units = _saved_players
	TurnManager._enemy_units = _saved_enemies
	GridManager.clear_grid()


func _open_grid(width: int, height: int) -> void:
	for x: int in range(width):
		for y: int in range(height):
			var tile := Tile.new()
			var sprite := Sprite2D.new()
			sprite.name = "Sprite2D"
			tile.add_child(sprite)
			add_child_autofree(tile)
			tile.grid_x = x
			tile.grid_y = y
			tile.position = Vector2(x * 16, y * 16)
			tile.terrain_type_name = "Plains"
			GridManager.register_tile(tile)


func _spawn(character: String, faction: Enums.UnitFaction, x: int, y: int, level: int,
		personality: String = "") -> Unit:
	var unit: Unit = (load(UNIT_SCENE) as PackedScene).instantiate() as Unit
	unit.character_json_path = CHARACTER_PATH % character
	unit.faction = faction
	add_child_autofree(unit)
	unit.initialize(GridManager.get_tile(x, y))
	unit.character_data.simulate_levels_up_to(level)
	unit.current_hp = unit.character_data.max_hp
	if faction == Enums.UnitFaction.ENEMY:
		Learnset.roll_enemy_loadout(unit.character_data)
	unit.auto_assign_first_usable_move()
	if faction == Enums.UnitFaction.ENEMY:
		var enemy_ai := EnemyAI.new()
		enemy_ai.name = "EnemyAI"
		if personality != "":
			enemy_ai.personality = EnemyPersonality.named(personality)
		enemy_ai.pick_margin = 0.0
		unit.add_child(enemy_ai)
		TurnManager._enemy_units.append(unit)
	else:
		TurnManager._player_units.append(unit)
	return unit


func _describe(unit: Unit) -> String:
	var data: CharacterData = unit.character_data
	var moves: Array[String] = []
	for move: Move in data.equipped_moves:
		moves.append("%s(p%d r%d)" % [move.move_name, move.base_power, move.attack_range])
	return "%s L%d hp%d str%d spc%d def%d res%d mov%d  %s" % [unit.unit_name, data.level, data.max_hp,
			data.strength, data.special, data.defense, data.resistance,
			data.get_effective_move_distance(), ", ".join(moves)]


func _board(width: int, height: int) -> String:
	var lines: Array[String] = []
	for y: int in range(height - 1, -1, -1):
		var line := ""
		for x: int in range(width):
			var occupant: Unit = GridManager.get_tile(x, y).current_unit as Unit
			if occupant == null:
				line += "."
			elif occupant.faction == Enums.UnitFaction.PLAYER:
				line += "P"
			else:
				line += str(TurnManager._enemy_units.find(occupant) % 10)
		lines.append(line)
	return "\n".join(lines)


func _dry_run_phase(label: String, width: int, height: int) -> void:
	print("\n--- %s ---" % label)
	for enemy: Unit in TurnManager._enemy_units:
		enemy.can_act = true
	var plan: EnemyPlan = null
	var acting: Array[Unit] = TurnManager._enemy_units
	if _planned:
		var started_plan := Time.get_ticks_usec()
		plan = EnemyPlan.make(TurnManager._enemy_units, _last_plan, 0.0)
		print("  PLAN (%.1f ms): %s" % [(Time.get_ticks_usec() - started_plan) / 1000.0, plan.describe()])
		_last_plan = plan
		acting = plan.order
	for enemy: Unit in acting:
		var enemy_ai: EnemyAI = enemy.get_node("EnemyAI")
		var started := Time.get_ticks_usec()
		var choice := enemy_ai.choose(plan)
		var cost_ms := (Time.get_ticks_usec() - started) / 1000.0
		print("  [%d] %-10s %-9s %s  (%.1f ms)" % [TurnManager._enemy_units.find(enemy), enemy.unit_name,
				enemy_ai.personality.key, choice.describe(), cost_ms])
		if _verbose_dry_run:
			_top_options(enemy, 3)
		enemy._claim_tile_keep_position(choice.stand)
		enemy.can_act = false
	print(_board(width, height))


## Three of yours standing together, six of theirs walking in from the far
## side. Does anyone attack, and do they arrive together?
func test_approach_a_clumped_squad() -> void:
	_open_grid(22, 14)
	var players: Array[Unit] = [
		_spawn("maam", Enums.UnitFaction.PLAYER, 3, 7, 11),
		_spawn("ernesto", Enums.UnitFaction.PLAYER, 3, 6, 5),
		_spawn("spaceman", Enums.UnitFaction.PLAYER, 2, 6, 5),
	]
	var enemies: Array[Unit] = [
		_spawn("bandit", Enums.UnitFaction.ENEMY, 14, 7, 6, "reckless"),
		_spawn("grunt", Enums.UnitFaction.ENEMY, 16, 6, 6, "steady"),
		_spawn("grunt", Enums.UnitFaction.ENEMY, 18, 4, 6, "loyal"),
		_spawn("bandit", Enums.UnitFaction.ENEMY, 17, 9, 6, "ruthless"),
		_spawn("squash", Enums.UnitFaction.ENEMY, 20, 7, 6, "steady"),
		_spawn("traveller", Enums.UnitFaction.ENEMY, 19, 10, 6, "cautious"),
	]
	print("\n===== APPROACH: 6 chargers vs 3 standing together =====")
	for unit: Unit in players + enemies:
		print("  ", _describe(unit))
	for foe: Unit in players:
		print("  %s threatens %d cells" % [foe.unit_name, ThreatCalculator.threatened_cells(foe).size()])
	print(_board(22, 14))
	for phase: int in range(1, 8):
		_dry_run_phase("enemy phase %d (yours never move)" % phase, 22, 14)
	pass_test("probe")


## The same six, with yours spread so each enemy meets one foe's reach at a time.
func test_approach_a_spread_squad() -> void:
	_open_grid(22, 14)
	_spawn("maam", Enums.UnitFaction.PLAYER, 3, 11, 11)
	_spawn("ernesto", Enums.UnitFaction.PLAYER, 3, 6, 5)
	_spawn("spaceman", Enums.UnitFaction.PLAYER, 3, 1, 5)
	_spawn("bandit", Enums.UnitFaction.ENEMY, 14, 7, 6, "reckless")
	_spawn("grunt", Enums.UnitFaction.ENEMY, 16, 6, 6, "steady")
	_spawn("grunt", Enums.UnitFaction.ENEMY, 18, 4, 6, "loyal")
	_spawn("bandit", Enums.UnitFaction.ENEMY, 17, 9, 6, "ruthless")
	_spawn("squash", Enums.UnitFaction.ENEMY, 20, 7, 6, "steady")
	_spawn("traveller", Enums.UnitFaction.ENEMY, 19, 10, 6, "cautious")
	print("\n===== APPROACH: 6 chargers vs 3 spread out =====")
	print(_board(22, 14))
	for phase: int in range(1, 8):
		_dry_run_phase("enemy phase %d (yours never move)" % phase, 22, 14)
	pass_test("probe")


## Mission 3's scale: 14 of theirs, 5 of yours, everyone within a walk of a fight.
func test_thinking_cost_at_mission_three_scale() -> void:
	_open_grid(24, 29)
	var yours: Array[String] = ["maam", "ernesto", "spaceman", "ogre_squire", "elf_pirate"]
	for index: int in range(yours.size()):
		_spawn(yours[index], Enums.UnitFaction.PLAYER, 10 + index, 12, 6)
	var theirs: Array[String] = ["bandit", "bandit", "grunt", "traveller", "thumps", "grunt", "bandit",
			"squash", "grunt", "bandit", "napdawg", "thumps", "squash", "grunt"]
	for index: int in range(theirs.size()):
		_spawn(theirs[index], Enums.UnitFaction.ENEMY, 5 + index, 16 + (index % 2), 6)
	print("\n===== COST: 14 enemies, 5 foes, all near contact =====")
	var started_reads := Time.get_ticks_usec()
	var zones: Dictionary = {}
	for enemy: Unit in TurnManager._enemy_units:
		EnemyTactics.read(enemy, zones)
	print("  14 reads sharing zones: %.1f ms" % [(Time.get_ticks_usec() - started_reads) / 1000.0])
	var started_zones := Time.get_ticks_usec()
	for foe: Unit in TurnManager._player_units:
		ThreatCalculator.threatened_cells(foe)
	print("  5 foes' zones: %.1f ms" % [(Time.get_ticks_usec() - started_zones) / 1000.0])
	var started_routes := Time.get_ticks_usec()
	for foe: Unit in TurnManager._player_units:
		GridManager.get_approach_cost_field_to_nearest([foe.current_tile] as Array[Tile],
				TurnManager._enemy_units[0])
	print("  5 route fields: %.1f ms" % [(Time.get_ticks_usec() - started_routes) / 1000.0])
	var plan := EnemyPlan.new()
	var worst_read_ms := 0.0
	var started_plan := Time.get_ticks_usec()
	for enemy: Unit in TurnManager._enemy_units:
		var started_read := Time.get_ticks_usec()
		plan.observe(enemy)
		worst_read_ms = maxf(worst_read_ms, (Time.get_ticks_usec() - started_read) / 1000.0)
	var started_decide := Time.get_ticks_usec()
	plan.decide(null, 0.0)
	var finished_plan := Time.get_ticks_usec()
	print("  the plan, once a phase: %.1f ms; its worst frame as TurnManager spreads it: a read %.1f ms, the deciding %.1f ms" % [
			(finished_plan - started_plan) / 1000.0, worst_read_ms, (finished_plan - started_decide) / 1000.0])
	print("  %s" % plan.describe())
	var total_ms := 0.0
	var worst_ms := 0.0
	for enemy: Unit in plan.order:
		var enemy_ai: EnemyAI = enemy.get_node("EnemyAI")
		var started := Time.get_ticks_usec()
		var choice := enemy_ai.choose(plan)
		var cost_ms := (Time.get_ticks_usec() - started) / 1000.0
		total_ms += cost_ms
		worst_ms = maxf(worst_ms, cost_ms)
		print("  %-10s %.1f ms  %s" % [enemy.unit_name, cost_ms, choice.describe()])
	print("  units total %.1f ms, worst %.1f ms (this machine; a Steam Deck is roughly 2-3x slower)" % [total_ms, worst_ms])
	pass_test("probe")


func _top_options(enemy: Unit, count: int) -> void:
	var enemy_ai: EnemyAI = enemy.get_node("EnemyAI")
	var options := EnemyTactics.options_for(enemy, enemy_ai.personality)
	options.sort_custom(func(a: EnemyTactics.Option, b: EnemyTactics.Option) -> bool: return a.score > b.score)
	print("  [%d] %s (%s) hp %d" % [TurnManager._enemy_units.find(enemy), enemy.unit_name, enemy_ai.personality.key, enemy.current_hp])
	var shown := 0
	var shown_attack := false
	for option: EnemyTactics.Option in options:
		if shown < count or (option.move != null and not shown_attack):
			print("       %s" % option.describe())
			shown += 1
			shown_attack = shown_attack or option.move != null


## The line has formed outside your reach; now one of yours steps up and
## stands next to it (as after attacking). Do they swing, sit, or back off?
func test_contact_one_steps_up() -> void:
	_open_grid(22, 14)
	_spawn("ernesto", Enums.UnitFaction.PLAYER, 10, 6, 5)
	_spawn("maam", Enums.UnitFaction.PLAYER, 6, 7, 11)
	_spawn("spaceman", Enums.UnitFaction.PLAYER, 6, 5, 5)
	_spawn("bandit", Enums.UnitFaction.ENEMY, 12, 6, 6, "reckless")
	_spawn("grunt", Enums.UnitFaction.ENEMY, 11, 5, 6, "steady")
	_spawn("grunt", Enums.UnitFaction.ENEMY, 12, 4, 6, "loyal")
	_spawn("bandit", Enums.UnitFaction.ENEMY, 13, 7, 6, "ruthless")
	_spawn("squash", Enums.UnitFaction.ENEMY, 13, 6, 6, "steady")
	_spawn("traveller", Enums.UnitFaction.ENEMY, 12, 8, 6, "cautious")
	print("\n===== CONTACT: Ernesto steps up to the line, the other two 4 behind =====")
	print(_board(22, 14))
	for enemy: Unit in TurnManager._enemy_units:
		_top_options(enemy, 3)
	_dry_run_phase("the enemy phase that follows", 22, 14)
	pass_test("probe")


## All three of yours walk into the line together.
func test_contact_all_step_up() -> void:
	_open_grid(22, 14)
	_spawn("ernesto", Enums.UnitFaction.PLAYER, 10, 6, 5)
	_spawn("maam", Enums.UnitFaction.PLAYER, 9, 7, 11)
	_spawn("spaceman", Enums.UnitFaction.PLAYER, 10, 5, 5)
	_spawn("bandit", Enums.UnitFaction.ENEMY, 12, 6, 6, "reckless")
	_spawn("grunt", Enums.UnitFaction.ENEMY, 11, 5, 6, "steady")
	_spawn("grunt", Enums.UnitFaction.ENEMY, 12, 4, 6, "loyal")
	_spawn("bandit", Enums.UnitFaction.ENEMY, 13, 7, 6, "ruthless")
	_spawn("squash", Enums.UnitFaction.ENEMY, 13, 6, 6, "steady")
	_spawn("traveller", Enums.UnitFaction.ENEMY, 12, 8, 6, "cautious")
	print("\n===== CONTACT: all three of yours at the line =====")
	print(_board(22, 14))
	_verbose_dry_run = true
	_dry_run_phase("the enemy phase that follows", 22, 14)
	_verbose_dry_run = false
	pass_test("probe")
