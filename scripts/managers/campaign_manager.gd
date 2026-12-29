## Autoload singleton holding the active campaign's state across missions.
## A "campaign" is an ordered list of mission scene paths, a start level, and
## a recruit pool the player draws from between missions. Persists for the
## lifetime of the process — quit the game to clear state.
##
## Flow:
##   Actions.new_campaign      -> start_campaign(level, missions, pool)
##   SquadManager's report     -> the result screen, until the player leaves it
##                             -> conclude_mission(is_victory)
##   conclude_mission(true)    -> advance_mission() -> a recruit joins -> the hub
##                              | end_campaign() if no missions remain
##   conclude_mission(false)   -> _restart_current_mission() — replay the same
##                                mission when RESTART_MISSION_ON_LOSS (else advance)
##   Actions.begin_mission     -> deploy_to_current_mission()
##
## Stub-first scope (alpha item #1): mission_index increment + scene routing.
## Auto-leveling (item #2) reads start_level when it lands. Squad roster mutation
## reset between campaigns is a TODO — for now, restart the game to clear.
##
## Registered as "CampaignManager" in project.godot.
extends Node


signal campaign_started(start_level: int, mission_paths: Array)
signal mission_advanced(new_index: int)
signal mission_restarted(index: int)
signal recruit_added(character_data: CharacterData)
## The recruit on offer was picked, and has joined.
signal recruit_taken()
signal campaign_ended()


const START_SCREEN_PATH: String = "res://scenes/ui/start_screen.tscn"
## Every mission boundary lands on the intermission HUB (2026-08-07), not
## straight into the squad editor. The hub is the quiet beat between the battle
## and the spreadsheet, and it owns Save / Options / Begin Mission; Manage Units
## is one entry inside it (the three-column workspace — see
## IntermissionHub.MANAGE_UNITS_PATH).
const INTERMISSION_PATH: String = "res://scenes/ui/intermission_hub.tscn"
const CAMPAIGN_COMPLETE_SCREEN_PATH: String = "res://scenes/ui/campaign_complete_screen.tscn"
const RECRUIT_OFFER_COUNT: int = 3

## TESTING-PHASE behavior: when true, losing a mission replays that same mission
## instead of advancing to the next one. Either way the player's persistent
## roster — levels and any injuries committed during battle_ended — carries over,
## because SquadManager owns that state and doesn't branch on the win/loss
## outcome. So a loss costs you progress on this mission but not your characters'
## growth. Flip to false to restore the old placeholder "advance regardless of
## outcome" behavior. The shipping game will handle defeat differently; this is a
## balance-playtest convenience (todo: "restart the level on loss, keep injuries
## and levels").
const RESTART_MISSION_ON_LOSS: bool = true

# Per-character starting levels. Lookup by character_id. Anyone not listed
# defaults to the squad's current average level at the moment they're recruited
# (see joining_level). Move/passive pools are still shallow — once they
# fill out we can let the player pick start level instead.
const CHARACTER_START_LEVELS: Dictionary = {
	"spaceman": 1,
	"ernesto": 5,
	"maam": 11,
	"elfPirate": 5,
}
const FALLBACK_DEFAULT_LEVEL: int = 5


var _mission_paths: Array[String] = []
# Pool of JSON paths that the player can be offered between missions. Picks
# are drawn at random from paths NOT in _recruited_paths (avoids re-offering
# someone already in the active roster this campaign).
var _recruit_pool: Array[String] = []
var _recruited_paths: Array[String] = []
# Who is asking to join right now; the campaign waits until one is taken.
var _recruit_offer: Array[String] = []
var _current_mission_index: int = -1
var _start_level: int = 5

# Player's deployment choice for the upcoming mission. Subset of character_ids
# from SquadManager's active roster, ALWAYS in roster order (spawn order is
# roster order — intermission.md §4d). Settled on the way to the hub
# (go_to_intermission), changed by Actions' Deploy and Bench (seat).
#
# UNSET vs. EMPTY: `_deployment_chosen` says whether anyone has written a
# selection yet. Unset → "deploy everyone" (a map launched by itself, F6).
# Chosen and EMPTY → the player benched everyone: a real 0/N the hub shows and
# refuses to launch.
var _deployment_selection: Array[String] = []
var _deployment_chosen: bool = false

## The tutor's lessons this campaign has heard, by id (Tutor). Saved, so a
## loaded game doesn't hear them twice.
var _lessons_heard: Array[String] = []
## Max powered the tutor off in this campaign. It is this campaign's answer,
## not the player's setting: saved with it, and a new campaign has her back.
var _tutor_powered_off: bool = false


# Mission path -> its map's player spawns: counting them builds the whole map.
var _player_spawns: Dictionary = {}


func _ready() -> void:
	SquadManager.post_mission_report_ready.connect(_on_mission_report)


# =============================================================================
# PUBLIC API
# =============================================================================

func start_campaign(start_level: int, mission_paths: Array[String],
		recruit_pool: Array[String] = []) -> void:
	if mission_paths.is_empty():
		push_error("CampaignManager: Cannot start campaign with empty mission list")
		return
	_start_level = start_level
	_mission_paths = mission_paths.duplicate()
	_recruit_pool = recruit_pool.duplicate()
	_recruited_paths.clear()
	_lessons_heard.clear()
	_tutor_powered_off = false
	_current_mission_index = 0
	# A selection carried from a previous campaign in this session names a
	# different roster's people.
	clear_deployment()

	# Auto-level the player's bootstrapped roster up to the campaign start level.
	# SquadManager's _bootstrap_default_roster has already loaded these from JSON
	# at level 1; we now simulate growth rolls for them.
	for character: CharacterData in SquadManager.get_active_roster():
		_auto_level_to_start(character)

	campaign_started.emit(_start_level, _mission_paths)
	DebugConfig.log_unit_init("CampaignManager: Started campaign — level %d, %d missions, %d in recruit pool" % [
		_start_level, _mission_paths.size(), _recruit_pool.size()])
	go_to_intermission()


## Between missions, with the deployment settled on the way: whoever died is off
## it, and it fits the next map. The hub, Manage Units and the spawns all read
## that one list.
func go_to_intermission() -> void:
	_settle_deployment()
	SceneRouter.change_scene_to(INTERMISSION_PATH)


func _settle_deployment() -> void:
	var settled := resolved_deployment(SquadManager.get_active_roster(), _deployment_selection,
			get_squad_cap(), _deployment_chosen)
	# Nobody settled from no choice is a map that couldn't be read: writing it
	# down would bench everyone on a mission that loads later.
	if _deployment_chosen or not settled.is_empty():
		set_deployment(settled)


func _on_mission_report(report: Array) -> void:
	conclude_mission(await UIManager.show_battle_result_and_wait(report))


## The player has left the result screen. A victory advances to the next
## mission; a defeat replays the current one (RESTART_MISSION_ON_LOSS) with the
## levels and injuries they finished it holding. With the toggle off, a defeat
## advances like a victory.
func conclude_mission(is_victory: bool) -> void:
	if not is_active():  # a map launched by itself
		_return_to_start_screen()
		return
	if _should_advance_after(is_victory, RESTART_MISSION_ON_LOSS):
		advance_mission()
	else:
		_restart_current_mission()


## Pure decision behind conclude_mission, factored out so the advance-vs-replay
## logic is unit-testable without triggering scene routing. Returns true to
## advance to the next mission, false to replay the current one.
static func _should_advance_after(is_victory: bool, restart_on_loss: bool) -> bool:
	return is_victory or not restart_on_loss


## The victory branch of conclude_mission (also the no-restart defeat branch).
## At each mission boundary, up to RECRUIT_OFFER_COUNT from the recruit pool ask
## to join, and the campaign waits until one is taken. Skipped once the pool has
## nobody left.
func advance_mission() -> void:
	if not is_active():
		push_warning("CampaignManager: advance_mission() called with no active campaign")
		_return_to_start_screen()
		return

	_current_mission_index += 1
	if _current_mission_index >= _mission_paths.size():
		end_campaign()
		return

	_recruit_offer = _pick_recruit_candidates(RECRUIT_OFFER_COUNT)
	if not _recruit_offer.is_empty():
		await UIManager.show_recruit_picker_and_wait(_recruit_offer)

	mission_advanced.emit(_current_mission_index)
	DebugConfig.log_unit_init("CampaignManager: Advancing to mission %d/%d (via prep screen)" % [
		_current_mission_index + 1, _mission_paths.size()])
	go_to_intermission()


func get_recruit_offer() -> Array[String]:
	return _recruit_offer


## One of get_recruit_offer() joins, and the campaign goes on.
func take_recruit(json_path: String) -> void:
	_recruit_offer = []
	_register_recruit(json_path)
	recruit_taken.emit()


## The defeat branch of conclude_mission. Replays the current mission without
## advancing the index and without offering a recruit (a loss isn't progress, so
## no between-mission reward). The persistent roster already carried over via
## SquadManager's battle_ended processing, so the player retries with whatever
## levels/injuries they finished the defeat holding. Routes back through the prep
## screen so they can re-pick their deployment.
func _restart_current_mission() -> void:
	assert(is_active(), "_restart_current_mission requires an active campaign")
	mission_restarted.emit(_current_mission_index)
	DebugConfig.log_unit_init("CampaignManager: Replaying mission %d/%d after defeat" % [
		_current_mission_index + 1, _mission_paths.size()])
	go_to_intermission()


## Records who goes on the next mission, ids in roster order. An empty array is
## a real choice — nobody — and marks the selection chosen; see
## has_deployment().
func set_deployment(character_ids: Array[String]) -> void:
	_deployment_selection = character_ids.duplicate()
	_deployment_chosen = true


## Back to UNSET: no selection on record, spawn logic falls back to everyone.
func clear_deployment() -> void:
	_deployment_selection.clear()
	_deployment_chosen = false


## Whether a deployment has been written at all. False = unset = "deploy
## everyone" (get_deployed_roster) / "seed the first cap" (go_to_intermission).
## True with an empty get_deployment() = the player benched everyone.
func has_deployment() -> bool:
	return _deployment_chosen


## Returns the player's deployment selection. Only meaningful when
## has_deployment() — an unset selection reads empty too, and means everyone.
func get_deployment() -> Array[String]:
	return _deployment_selection.duplicate()


func is_deployed(character_id: String) -> bool:
	return not _deployment_chosen or _deployment_selection.has(character_id)


## Who spawns on the next mission, in roster order whatever order they were
## seated in: that is also who stands where.
func get_deployed_roster() -> Array[CharacterData]:
	var deployed: Array[CharacterData] = []
	for character: CharacterData in SquadManager.get_active_roster():
		if is_deployed(character.character_id):
			deployed.append(character)
	return deployed


## Puts a member on the next mission, or on the bench. Room for them is Actions'
## question (seating_of).
func seat(character_id: String, on_the_mission: bool) -> void:
	var seated: Array[String] = []
	for character: CharacterData in SquadManager.get_active_roster():
		var goes := on_the_mission if character.character_id == character_id \
				else is_deployed(character.character_id)
		if goes:
			seated.append(character.character_id)
	set_deployment(seated)


## How many the next mission has room for: its map's player spawns. 0 when
## there's no map to count them on.
func get_squad_cap() -> int:
	var mission_path := get_current_mission_path()
	if not _player_spawns.has(mission_path):
		_player_spawns[mission_path] = TilemapGridBuilder.count_player_spawns(mission_path)
	return _player_spawns[mission_path]


## Turns a saved/carried selection into a valid one for THIS roster and THIS
## map: prunes ids the roster no longer has (permadeath), truncates over the
## cap in roster order (a selection carried from a 6-spawn map onto a 4-spawn
## map keeps the first 4), and — when nothing survives — seeds the first
## `cap` units in roster order, the same set the hub sub-line advertises.
## Cap 0 means the mission is unknown/unloadable: seed nobody, so a broken
## map path can't write "deploy everyone onto no spawn tiles".
##
## `chosen` = the selection was written by the player (has_deployment). A chosen
## EMPTY one is "bench everyone" and stays empty: seeding it would silently undo
## the choice on the next hub arrival. An unset one seeds, and so does a chosen
## one that permadeath pruned to nothing: the player never asked for zero there.
static func resolved_deployment(roster: Array[CharacterData],
		selection: Array[String], cap: int, chosen: bool = false) -> Array[String]:
	if chosen and selection.is_empty():
		return []
	var picked: Array[String] = []
	for character: CharacterData in roster:
		if cap > 0 and picked.size() >= cap:
			break
		if selection.has(character.character_id):
			picked.append(character.character_id)
	if not picked.is_empty():
		return picked
	for character: CharacterData in roster:
		if cap <= 0 or picked.size() >= cap:
			break
		picked.append(character.character_id)
	return picked


## Loads the actual mission scene for the current mission_index.
func deploy_to_current_mission() -> void:
	if not is_active():
		push_warning("CampaignManager: deploy_to_current_mission() called with no active campaign")
		_return_to_start_screen()
		return
	DebugConfig.log_unit_init("CampaignManager: Deploying to mission %d/%d" % [
		_current_mission_index + 1, _mission_paths.size()])
	SceneRouter.change_scene_to(_mission_paths[_current_mission_index])


## Returns up to `count` randomly-shuffled paths from _recruit_pool, excluding
## any that have already been recruited this campaign. May return fewer than
## `count` (or empty) if the pool is exhausted.
func _pick_recruit_candidates(count: int) -> Array[String]:
	var available: Array[String] = []
	for path: String in _recruit_pool:
		if not _recruited_paths.has(path):
			available.append(path)
	GameRng.shuffle(available)
	var picked: Array[String] = []
	for i: int in range(mini(count, available.size())):
		picked.append(available[i])
	return picked


## Adds a character to SquadManager's active roster and tracks the path so we
## don't re-offer them. New recruits are auto-leveled to the campaign start level
## so they don't drag down the already-leveled team.
func _register_recruit(json_path: String) -> void:
	var character: CharacterData = SquadManager.get_character_by_path(json_path)
	if character == null:
		push_warning("CampaignManager: Failed to recruit '%s' (load failed or permadead)" % json_path)
		return
	if not _recruited_paths.has(json_path):
		_recruited_paths.append(json_path)
	_auto_level_to_start(character)
	_seat_recruit(character.character_id)
	recruit_added.emit(character)
	DebugConfig.log_unit_init("CampaignManager: Recruited %s (level %d)" % [character.character_name, character.level])


## A recruit joins the chosen deployment. go_to_intermission trims it to the
## map's spawn count in roster order and recruits register last, so a full squad
## keeps its lineup and the recruit waits on the bench. An unset deployment needs
## nothing: the first `cap` units are seeded anyway.
func _seat_recruit(character_id: String) -> void:
	if not has_deployment():
		return
	var selection: Array[String] = get_deployment()
	if selection.has(character_id):
		return
	selection.append(character_id)
	set_deployment(selection)


## Simulates growth rolls on a character until they reach their target level.
## Target comes from CHARACTER_START_LEVELS for known IDs; recruits without an
## entry get the squad's current average level (so a new joiner isn't a
## level-1 weakling on a level-10 team). Mutates in place.
func _auto_level_to_start(character: CharacterData) -> void:
	if character == null:
		return
	character.simulate_levels_up_to(joining_level(character))


## The level `character` would join the squad at now; never below their own.
func joining_level(character: CharacterData) -> int:
	return maxi(character.level, int(CHARACTER_START_LEVELS.get(character.character_id, _squad_average_level())))


func _squad_average_level() -> int:
	var roster: Array[CharacterData] = SquadManager.get_active_roster()
	if roster.is_empty():
		return FALLBACK_DEFAULT_LEVEL
	var total: int = 0
	for character: CharacterData in roster:
		total += character.level
	return maxi(1, int(roundf(float(total) / roster.size())))


## How far an enemy's level sits from the squad's middle, either way. Fixed,
## never the squad's own spread: a draw as wide as the squad sends its top
## level against its lowest member.
const ENEMY_LEVEL_REACH: int = 2


## Picks a level for an enemy spawn given its difficulty bucket from the
## spawn tile. Every level comes from one band: ENEMY_LEVEL_REACH either side
## of the roster's median level, benched members included
## (class-and-promotion.md, "Enemy levels scale to the whole roster").
##
## Each call rerolls — call once per enemy spawn for tile-level variance.
func pick_enemy_level(difficulty: Enums.EnemyDifficulty = Enums.EnemyDifficulty.DEFAULT) -> int:
	var roster: Array[CharacterData] = SquadManager.get_active_roster()
	if roster.is_empty():
		return FALLBACK_DEFAULT_LEVEL
	var levels: Array[int] = []
	for character: CharacterData in roster:
		levels.append(character.level)
	return enemy_level_for(levels, difficulty)


## The middle of a squad: its median level, so one veteran or one rookie
## doesn't move it. Two middle members meet halfway (6 and 7 give 6.5).
static func median_level(squad_levels: Array[int]) -> float:
	assert(not squad_levels.is_empty(), "median_level: a squad of nobody has no middle")
	var sorted_levels: Array[int] = squad_levels.duplicate()
	sorted_levels.sort()
	@warning_ignore("integer_division")
	var upper: int = sorted_levels.size() / 2
	@warning_ignore("integer_division")
	var lower: int = (sorted_levels.size() - 1) / 2
	return (sorted_levels[lower] + sorted_levels[upper]) / 2.0


## One enemy's level against a squad of `squad_levels`:
##  - DEFAULT: Gaussian on the median, about two in three within a level of
##    it, never outside the band.
##  - VERY_LOW..VERY_HIGH: the band's fifths, bottom to top, uniform within one.
##  - MINIBOSS / BOSS: the next two fifths above the band.
## Floored at level 1.
static func enemy_level_for(squad_levels: Array[int], difficulty: Enums.EnemyDifficulty) -> int:
	var middle: float = median_level(squad_levels)
	var band_low: float = middle - ENEMY_LEVEL_REACH
	var band_high: float = middle + ENEMY_LEVEL_REACH

	if difficulty == Enums.EnemyDifficulty.DEFAULT:
		var u1: float = maxf(GameRng.randf(), 1e-9)  # avoid log(0)
		var u2: float = GameRng.randf()
		var z: float = sqrt(-2.0 * log(u1)) * cos(TAU * u2)
		var sample: float = middle + z * ENEMY_LEVEL_REACH / 2.0
		# Whole levels inside the band: a half-level middle has none at its edges.
		return maxi(1, clampi(roundi(sample), ceili(band_low), floori(band_high)))

	var slice: Array[float] = _bucket_band(difficulty, band_low, band_high)
	var pick: float = slice[0] + GameRng.randf() * (slice[1] - slice[0])
	return maxi(1, roundi(pick))


## A named bucket's slice of the band, as [low, high].
static func _bucket_band(difficulty: Enums.EnemyDifficulty, band_low: float, band_high: float) -> Array[float]:
	var fifth: float = (band_high - band_low) / 5.0
	match difficulty:
		Enums.EnemyDifficulty.VERY_LOW:
			return [band_low, band_low + fifth]
		Enums.EnemyDifficulty.LOW:
			return [band_low + fifth, band_low + 2.0 * fifth]
		Enums.EnemyDifficulty.NORMAL:
			return [band_low + 2.0 * fifth, band_low + 3.0 * fifth]
		Enums.EnemyDifficulty.HIGH:
			return [band_low + 3.0 * fifth, band_low + 4.0 * fifth]
		Enums.EnemyDifficulty.VERY_HIGH:
			return [band_low + 4.0 * fifth, band_high]
		Enums.EnemyDifficulty.MINIBOSS:
			return [band_high, band_high + fifth]
		Enums.EnemyDifficulty.BOSS:
			return [band_high + fifth, band_high + 2.0 * fifth]
	return [band_low, band_high]


func end_campaign() -> void:
	DebugConfig.log_unit_init("CampaignManager: Campaign complete — showing completion screen")
	_mission_paths.clear()
	_current_mission_index = -1
	campaign_ended.emit()
	SceneRouter.change_scene_to(CAMPAIGN_COMPLETE_SCREEN_PATH)


func is_active() -> bool:
	return _current_mission_index >= 0 and _current_mission_index < _mission_paths.size()


func get_start_level() -> int:
	return _start_level


func get_current_mission_index() -> int:
	return _current_mission_index


func get_current_mission_path() -> String:
	if not is_active():
		return ""
	return _mission_paths[_current_mission_index]


func get_mission_count() -> int:
	return _mission_paths.size()


func is_final_mission() -> bool:
	return _current_mission_index == _mission_paths.size() - 1


# =============================================================================
# SAVE / LOAD — orchestrated by SaveManager
# =============================================================================

func lessons_heard() -> Array[String]:
	return _lessons_heard


func mark_lesson_heard(lesson_id: String) -> void:
	if not _lessons_heard.has(lesson_id):
		_lessons_heard.append(lesson_id)


## True in a campaign whose tutor Max powered off.
func is_tutor_powered_off() -> bool:
	return _tutor_powered_off and is_active()


func set_tutor_powered_off(powered_off: bool) -> void:
	_tutor_powered_off = powered_off


## Serializes campaign progress: mission list + index, recruit bookkeeping,
## start level, the player's deployment pick, and the tutor's lessons heard
## and whether she was powered off.
## All paths/ids — no object state.
func capture_save_state() -> Dictionary:
	return {
		"mission_paths": _mission_paths.duplicate(),
		"recruit_pool": _recruit_pool.duplicate(),
		"recruited_paths": _recruited_paths.duplicate(),
		"current_mission_index": _current_mission_index,
		"start_level": _start_level,
		"deployment_selection": _deployment_selection.duplicate(),
		"deployment_chosen": _deployment_chosen,
		"lessons_heard": _lessons_heard.duplicate(),
		"tutor_powered_off": _tutor_powered_off,
	}


## Restores a capture_save_state() snapshot. Does NOT route scenes — the
## caller (SaveManager) decides where the player lands after a load.
func restore_save_state(state: Dictionary) -> void:
	_mission_paths.assign(_to_string_array(state.get("mission_paths", [])))
	_recruit_pool.assign(_to_string_array(state.get("recruit_pool", [])))
	_recruited_paths.assign(_to_string_array(state.get("recruited_paths", [])))
	_deployment_selection.assign(_to_string_array(state.get("deployment_selection", [])))
	# Saves from before the unset/empty split (2026-08-16) carry no flag: an
	# empty list there was the everyone-sentinel, so it reads as unset.
	_deployment_chosen = bool(state.get("deployment_chosen", not _deployment_selection.is_empty()))
	_current_mission_index = int(state.get("current_mission_index", -1))
	_start_level = int(state.get("start_level", FALLBACK_DEFAULT_LEVEL))
	_lessons_heard.assign(_to_string_array(state.get("lessons_heard", [])))
	_tutor_powered_off = bool(state.get("tutor_powered_off", false))


## JSON arrays parse untyped — coerce elementwise before assigning to the
## typed Array[String] fields.
static func _to_string_array(values: Variant) -> Array[String]:
	var out: Array[String] = []
	if values is Array:
		for value: Variant in values:
			out.append(str(value))
	return out


# =============================================================================
# INTERNAL
# =============================================================================

func _return_to_start_screen() -> void:
	SceneRouter.change_scene_to(START_SCREEN_PATH)
