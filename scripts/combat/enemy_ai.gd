## One enemy's turn. EnemyTactics scores every option it has (where to stand,
## which move, at whom) by its personality and the side's plan (EnemyPlan);
## this applies the map's order, picks one and acts it out: the walk, a
## watcher's swing (Vigil), then the move. Added as a child of the enemy Unit;
## TurnManager calls execute_turn during the enemy phase.
class_name EnemyAI
extends Node


## How far a GUARD strays from the ally it guards, in tiles.
const GUARD_REACH: int = 2

## The map's order for this unit (MissionCatalog.lineup_for); choose applies it.
@export var behavior_type: Enums.AIBehaviorType = Enums.AIBehaviorType.CHARGE
@export var think_delay: float = 0.3
@export var move_delay: float = 0.5
@export var attack_delay: float = 0.5

## Rolled at spawn from the character's pool; a restored save sets it back.
var personality: EnemyPersonality = null
## EnemyTactics.pick's margin: 0 always takes the best option.
var pick_margin: float = EnemyTactics.NORMAL_MARGIN
## GUARD: the character it keeps close to, by its JSON's name ("napdawg").
var ward_key: String = ""

var _unit: Unit = null


func _ready() -> void:
	_unit = get_parent() as Unit
	if personality == null:
		personality = EnemyPersonality.roll_for(_unit.character_json_path if _unit != null else "")
	_prefer_damaging_counter_move()


## Spawn arms the first usable move, and the armed move is what this unit
## counters with — a support move there means no counter until the AI first
## swings. Arm the first DAMAGING move instead, when there is one.
func _prefer_damaging_counter_move() -> void:
	if _unit == null or (_unit.assigned_move != null
			and _unit.assigned_move.damage_type != Enums.DamageType.SUPPORT):
		return
	for move: Move in _unit.get_usable_moves():
		if move.damage_type != Enums.DamageType.SUPPORT:
			_unit.assigned_move = move
			return


## Execute this enemy's full turn, under the side's `plan` for the phase
## (null: on its own). Async — caller must await.
func execute_turn(plan: EnemyPlan = null) -> void:
	if _unit == null or _unit.is_defeated() or not _unit.can_act:
		return

	DebugConfig.log_ai("AI '%s' (%s) thinking..." % [_unit.unit_name, personality.key])
	# The camera brings an off-screen enemy into view before it pulses, then
	# trails its walk.
	_camera_follow(true)
	# Quick scale pulse on the sprite so the player can tell which enemy is
	# acting when there are several on screen. Fits inside think_delay so the
	# AI doesn't visibly stall waiting for it to finish.
	_pulse_active_indicator()
	await get_tree().create_timer(think_delay).timeout

	await _act(plan)

	_camera_follow(false)
	_unit.set_acted()
	DebugConfig.log_ai("AI '%s' turn complete" % _unit.unit_name)


## Choose, walk, act. Every way out returns to execute_turn, which releases the
## camera and marks the unit acted.
func _act(plan: EnemyPlan) -> void:
	if _randomizes_move():
		_roll_capricious_move()
	var choice := choose(plan)
	if choice.stand != _unit.current_tile:
		await _walk_to(choice.stand)
		await VigilWatch.answer_approach(_unit)
		if _unit.is_defeated():
			return
	if choice.move == null:
		return
	# A swing on the walk in (Vigil) can move or drop the target.
	if not MoveTargeting.can_target(_unit, choice.target, choice.move):
		DebugConfig.log_ai("AI '%s': %s is no longer possible" % [_unit.unit_name, choice.describe()])
		return
	await _execute_action(choice.target, choice.move)


## The option this unit takes from where it stands, by its personality, the
## map's order and the side's `plan`. Waiting where it stands is always an option.
func choose(plan: EnemyPlan = null) -> EnemyTactics.Option:
	var options := within_orders(EnemyTactics.options_for(_unit, personality, plan))
	if plan != null:
		options = plan.narrow(_unit, options)
	var choice := EnemyTactics.pick(options, pick_margin)
	if DebugConfig.ai:
		options.sort_custom(func(a: EnemyTactics.Option, b: EnemyTactics.Option) -> bool: return a.score > b.score)
		for index: int in range(mini(3, options.size())):
			DebugConfig.log_ai("  option: %s" % options[index].describe())
		DebugConfig.log_ai("  chose: %s" % choice.describe())
	return choice


## The options the map's order allows. HOLD: where it stands, until a foe is
## inside its danger zone (the red the threat overlay shows). GUARD: within
## GUARD_REACH of its ward, or as close as it can get; with no ward, it charges.
func within_orders(options: Array[EnemyTactics.Option]) -> Array[EnemyTactics.Option]:
	match behavior_type:
		Enums.AIBehaviorType.HOLD:
			if not _a_foe_is_in_its_danger_zone():
				return _standing_near(options, _unit.current_tile, 0)
		Enums.AIBehaviorType.GUARD:
			var ward := _ward()
			if ward != null:
				return _standing_near(options, ward.current_tile, GUARD_REACH)
	return options


## Is it free to fight where it likes this turn: charging, roused from its
## hold, or a guard with nobody left to guard? EnemyPlan's pack is these.
func fights_freely() -> bool:
	match behavior_type:
		Enums.AIBehaviorType.HOLD:
			return _a_foe_is_in_its_danger_zone()
		Enums.AIBehaviorType.GUARD:
			return _ward() == null
	return true


## The options standing within `reach` tiles of `center`; when none does,
## those standing closest to it.
static func _standing_near(options: Array[EnemyTactics.Option], center: Tile,
		reach: int) -> Array[EnemyTactics.Option]:
	var closest: int = -1
	for option: EnemyTactics.Option in options:
		var distance := _tiles_between(option.stand, center)
		if closest < 0 or distance < closest:
			closest = distance
	var limit: int = maxi(reach, closest)
	var near: Array[EnemyTactics.Option] = []
	for option: EnemyTactics.Option in options:
		if _tiles_between(option.stand, center) <= limit:
			near.append(option)
	return near


static func _tiles_between(a: Tile, b: Tile) -> int:
	return absi(a.grid_x - b.grid_x) + absi(a.grid_y - b.grid_y)


func _a_foe_is_in_its_danger_zone() -> bool:
	var zone: Dictionary = ThreatCalculator.threatened_cells(_unit)
	for foe: Unit in EnemyTactics.live_side(_unit, false):
		if zone.has(Vector2i(foe.current_tile.grid_x, foe.current_tile.grid_y)):
			return true
	return false


## The live ally it guards: the nearest whose character is `ward_key`.
func _ward() -> Unit:
	var ward: Unit = null
	for ally: Unit in EnemyTactics.live_side(_unit, true):
		if ally == _unit or ally.character_json_path.get_file().get_basename() != ward_key:
			continue
		if ward == null or _tiles_between(ally.current_tile, _unit.current_tile) \
				< _tiles_between(ward.current_tile, _unit.current_tile):
			ward = ally
	return ward


func _walk_to(tile: Tile) -> void:
	_unit.clear_waypoints()
	if not _unit.add_waypoint(tile):
		DebugConfig.log_ai("AI '%s' failed to add waypoint" % _unit.unit_name)
		return
	await get_tree().create_timer(move_delay).timeout
	await _unit.execute_planned_movement()


# =============================================================================
# THE MOVE
# =============================================================================

func _execute_action(target: Unit, move: Move) -> void:
	DebugConfig.log_ai("AI '%s' uses '%s' on '%s'" % [_unit.unit_name, move.move_name, target.unit_name])
	# A move that can answer a swing stays armed: it's what this unit counters
	# with next phase, and what its preview panel marks. A support cast or a
	# range-0 swing can't counter, so the current arming stays.
	if move.damage_type != Enums.DamageType.SUPPORT and move.attack_range > 0:
		_unit.assigned_move = move
	# Record which move we're about to use so Capricious can avoid picking it again next turn.
	var data: CharacterData = _unit.character_data
	if data != null:
		_unit.last_used_move_index = data.equipped_moves.find(move)
	# Frame the exchange the way the player's own attacks are framed.
	_camera_follow(false)
	var camera := _camera()
	if camera != null:
		camera.center_on((_unit.global_position + target.global_position) / 2.0)
	# Float the move name above the user BEFORE it acts so the player has a beat
	# to read it. The attack_delay timer is what gives them the time.
	_unit.spawn_text_callout(move.move_name.to_upper(), _move_callout_color(move))
	await get_tree().create_timer(attack_delay).timeout
	await _unit.execute_combat_sequence(target, move)


## Color for the move-name callout: the move's elemental-type foreground, so
## the player also gets a hint about the matchup. Typeless moves use the
## enemy-faction red.
func _move_callout_color(move: Move) -> Color:
	if move.element_type != Enums.ElementalType.NONE:
		return GameColors.get_move_chip_foreground(move.element_type)
	return GameColors.ENEMY_UNIT


## One-shot scale pulse on the sprite — 1.0 → 1.15 → 1.0 over ~0.3s. Tells the
## player "this enemy is up next." Uses sprite scale (not modulate) so it
## doesn't fight with hit-flash or the acted/active modulate state.
func _pulse_active_indicator() -> void:
	if _unit == null:
		return
	var sprite: Sprite2D = _unit.get_node_or_null("Sprite2D")
	if sprite == null:
		return
	var tween := _unit.create_tween()
	tween.tween_property(sprite, "scale", Vector2(1.15, 1.15), 0.15).set_ease(Tween.EASE_OUT)
	tween.tween_property(sprite, "scale", Vector2(1.0, 1.0), 0.15).set_ease(Tween.EASE_IN)


## Move-randomizer passives (Capricious) re-roll each turn and swing what they
## rolled (EnemyTactics offers only that move). Capability is read from the
## passive handlers, not a name string.
func _randomizes_move() -> bool:
	for handler: CombatEffect in PassiveRegistry.get_handlers_for(_unit.character_data, _unit):
		if handler.randomizes_move():
			return true
	return false


## Capricious: a random usable move, excluding the last one used.
func _roll_capricious_move() -> void:
	var data: CharacterData = _unit.character_data
	var usable_indices: Array[int] = []
	for index: int in range(data.equipped_moves.size()):
		var move: Move = data.equipped_moves[index]
		if move.has_uses_remaining() and not _unit.is_move_index_locked(index):
			usable_indices.append(index)

	if usable_indices.is_empty():
		_unit.assigned_move = null
		return

	var filtered: Array[int] = []
	for idx: int in usable_indices:
		if idx != _unit.last_used_move_index:
			filtered.append(idx)
	var pool: Array[int] = filtered if not filtered.is_empty() else usable_indices
	var chosen: int = pool[GameRng.randi() % pool.size()]
	_unit.assigned_move = data.equipped_moves[chosen]


# =============================================================================
# CAMERA
# =============================================================================

## Null outside a battle scene (and in tests) — every caller tolerates that.
func _camera() -> CameraController:
	return SceneRouter.get_world_camera() as CameraController


## Hand the camera this unit to keep on screen, or take it back. Only releases
## a follow this unit holds.
func _camera_follow(enabled: bool) -> void:
	var camera := _camera()
	if camera == null:
		return
	if enabled:
		camera.follow_target = _unit
	elif camera.follow_target == _unit:
		camera.follow_target = null
