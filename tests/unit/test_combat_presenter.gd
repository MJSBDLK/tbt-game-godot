## The CombatPresenter seam (Phase 0 of .claude/todo-archive.md ("Battle animations plan")): the
## combat loop in Unit owns every roll and number, and narrates each visual
## moment as a BEAT on a presenter. These tests drive real exchanges with a
## RecordingPresenter — no tweens, no timers, no sprites — and pin the beat
## ORDER for the shapes the exchange can take: a plain hit, a counter, a
## multi-hit chain, a miss, a first-hit kill, a shove-denied counter, a heal.
## The skip test proves request_skip changes timing only, never order.
extends GutTest


const UNIT_SCENE: String = "res://scenes/battle/unit.tscn"
const SPACEMAN_PATH: String = "res://data/characters/spaceman.json"
const GRUNT_PATH: String = "res://data/characters/grunt.json"
const MAAM_PATH: String = "res://data/characters/maam.json"


func before_each() -> void:
	GridManager.clear_grid()


func after_each() -> void:
	Engine.time_scale = 1.0


func after_all() -> void:
	GridManager.clear_grid()


# =============================================================================
# HELPERS
# =============================================================================

func _grid_tile(x: int, y: int) -> void:
	var tile := Tile.new()
	var sprite := Sprite2D.new()
	sprite.name = "Sprite2D"
	tile.add_child(sprite)
	add_child_autofree(tile)
	tile.grid_x = x
	tile.grid_y = y
	tile.terrain_type_name = "Plains"
	GridManager.register_tile(tile)


func _open_grid(min_x: int, max_x: int, min_y: int, max_y: int) -> void:
	for x: int in range(min_x, max_x + 1):
		for y: int in range(min_y, max_y + 1):
			_grid_tile(x, y)


## Real unit.tscn instances so every null guard in the loop is the real one.
## Both sides are ENEMY faction: XP is player-only, and XP feedback is a map
## beat outside the presenter — keeping it out keeps these tests about order.
func _spawn(json_path: String, label: String, x: int, y: int) -> Unit:
	var unit: Unit = (load(UNIT_SCENE) as PackedScene).instantiate() as Unit
	unit.character_json_path = json_path
	unit.faction = Enums.UnitFaction.ENEMY
	add_child_autofree(unit)
	unit.initialize(GridManager.get_tile(x, y))
	unit.unit_name = label
	# Deterministic exchange: equal athleticism (single hits), nobody dies,
	# everything connects unless a test says otherwise. The stat properties
	# are computed getters — only the base_* fields take an assignment.
	unit.character_data.base_athleticism = 4
	unit.character_data.base_agility = 5
	unit.character_data.base_skill = 5
	unit.character_data.base_strength = 3
	unit.character_data.base_max_hp = 50
	unit.current_hp = 50
	assert(unit.character_data.max_hp == 50, "fixture: base_max_hp must be the whole max_hp at level 1")
	return unit


func _strike_move(label: String = "Probe") -> Move:
	var move := Move.new()
	move.move_name = label
	move.base_power = 2
	move.accuracy = 500  # clamps to 100 — always lands
	move.damage_type = Enums.DamageType.PHYSICAL
	move.attack_range = 1
	move.max_uses = 5
	move.current_uses = 5
	return move


func _pair() -> Array:
	_open_grid(0, 3, 0, 0)
	var attacker := _spawn(SPACEMAN_PATH, "Att", 1, 0)
	var defender := _spawn(GRUNT_PATH, "Def", 2, 0)
	return [attacker, defender]


func _names(presenter: RecordingPresenter) -> String:
	return ",".join(presenter.beat_names())


# =============================================================================
# SELECTION + MATH
# =============================================================================

func test_phase_zero_always_presents_on_the_map() -> void:
	var presenter := CombatPresenter.for_exchange(null, null, null)
	assert_true(presenter is MapPresenter, "Phase 0: every exchange is the in-place presentation")


func test_hitlag_scales_with_impact_and_clamps() -> void:
	assert_almost_eq(CombatPresenter.hitlag_seconds(0.0), CombatPresenter.HITLAG_MIN, 0.0001)
	assert_almost_eq(CombatPresenter.hitlag_seconds(1.0), CombatPresenter.HITLAG_MAX, 0.0001)
	assert_almost_eq(CombatPresenter.hitlag_seconds(5.0), CombatPresenter.HITLAG_MAX, 0.0001, "over 1 clamps")
	assert_true(CombatPresenter.hitlag_seconds(0.5) > CombatPresenter.HITLAG_MIN)


func test_open_and_close_balance() -> void:
	var presenter := RecordingPresenter.new()
	assert_false(presenter.is_open())
	presenter.open(null, null, null)
	assert_true(presenter.is_open())
	presenter.close()
	assert_false(presenter.is_open())


# =============================================================================
# BEAT ORDER
# =============================================================================

func test_a_plain_hit_is_strike_hold_release_impact_damage() -> void:
	var pair := _pair()
	var attacker: Unit = pair[0]
	var defender: Unit = pair[1]
	var presenter := RecordingPresenter.new()
	await attacker.execute_combat_sequence(defender, _strike_move(), presenter)
	assert_eq(_names(presenter), "open,strike,hold,release,impact,damage,close")
	assert_false(presenter.is_open(), "closed when the exchange ends")
	var strike: Dictionary = presenter.beats_named("strike")[0]
	assert_eq(strike["actor"], "Att")
	assert_eq(strike["target"], "Def")
	var hold: Dictionary = presenter.beats_named("hold")[0]
	assert_almost_eq(float(hold["seconds"]), CombatPresenter.hitlag_seconds(
			DamageCalculator.calculate_impact_weight(int(presenter.beats_named("damage")[0]["damage"]),
					defender.character_data.max_hp)),
			0.0001, "the hold is the hitlag for that damage")
	assert_eq(defender.current_hp, 50 - int(presenter.beats_named("damage")[0]["damage"]),
			"the number shown is the number that landed")


func test_a_counter_follows_hit_one_after_the_hit_delay() -> void:
	var pair := _pair()
	var attacker: Unit = pair[0]
	var defender: Unit = pair[1]
	defender.assigned_move = _strike_move("Riposte")
	var presenter := RecordingPresenter.new()
	await attacker.execute_combat_sequence(defender, _strike_move(), presenter)
	assert_eq(_names(presenter),
			"open,strike,hold,release,impact,damage,hold,strike,hold,release,impact,damage,close")
	var strikes := presenter.beats_named("strike")
	assert_eq(strikes[1]["actor"], "Def", "the second strike is the counter")
	assert_eq(strikes[1]["target"], "Att")
	assert_eq(strikes[1]["move"], "Riposte")
	assert_almost_eq(float(presenter.beats_named("hold")[1]["seconds"]), CombatExchange.HIT_DELAY, 0.0001,
			"the pause before the counter is the inter-hit delay")


func test_multi_hit_chains_strikes_with_pauses() -> void:
	var pair := _pair()
	var attacker: Unit = pair[0]
	var defender: Unit = pair[1]
	attacker.character_data.base_athleticism = 8  # 2x the defender's 4 → two hits
	var presenter := RecordingPresenter.new()
	await attacker.execute_combat_sequence(defender, _strike_move(), presenter)
	assert_eq(_names(presenter),
			"open,strike,hold,release,impact,damage,hold,strike,hold,release,impact,damage,close")
	for strike: Dictionary in presenter.beats_named("strike"):
		assert_eq(strike["actor"], "Att", "both strikes are the attacker's")


func test_a_miss_is_a_single_beat_with_no_impact() -> void:
	var pair := _pair()
	var attacker: Unit = pair[0]
	var defender: Unit = pair[1]
	var whiff := _strike_move("Whiff")
	whiff.accuracy = -1000  # clamps to 0 — never lands
	var presenter := RecordingPresenter.new()
	await attacker.execute_combat_sequence(defender, whiff, presenter)
	assert_eq(_names(presenter), "open,miss,close")
	assert_eq(defender.current_hp, 50, "no damage on a miss")


func test_a_first_hit_kill_plays_death_and_ends_the_exchange() -> void:
	var pair := _pair()
	var attacker: Unit = pair[0]
	var defender: Unit = pair[1]
	defender.assigned_move = _strike_move("Never")  # would counter if alive
	defender.current_hp = 1
	var presenter := RecordingPresenter.new()
	await attacker.execute_combat_sequence(defender, _strike_move(), presenter)
	assert_eq(_names(presenter), "open,strike,hold,release,impact,damage,death,close")
	assert_eq(presenter.beats_named("death")[0]["unit"], "Def")
	assert_true(defender.is_defeated())
	assert_null(defender.current_tile, "the logic half of defeat still cleared the tile")
	assert_eq(presenter.count("strike"), 1, "a dead defender never counters")


func test_a_shove_out_of_reach_announces_the_denied_counter() -> void:
	_open_grid(0, 7, 0, 2)
	var attacker := _spawn(SPACEMAN_PATH, "Att", 2, 1)
	var defender := _spawn(GRUNT_PATH, "Def", 3, 1)
	defender.assigned_move = _strike_move("Riposte")
	var shove := _strike_move("Shove")
	shove.displace_distance = 2
	shove.displace_vector = "away_from_attacker"
	shove.displace_subject = "target"
	shove.displace_shape = AreaShape.picture_from("single")
	shove.displace_on_blocked = "stop"
	var presenter := RecordingPresenter.new()
	await attacker.execute_combat_sequence(defender, shove, presenter)
	assert_eq(_names(presenter), "open,strike,hold,release,impact,damage,displace,out_of_range,close")
	assert_eq(presenter.beats_named("out_of_range")[0]["unit"], "Def")
	assert_eq(defender.current_tile, GridManager.get_tile(5, 1), "the shove itself still happened")


func test_a_heal_nudges_and_never_swings() -> void:
	var pair := _pair()
	var healer: Unit = pair[0]
	var ally: Unit = pair[1]
	ally.current_hp = 20
	var mend := Move.new()
	mend.move_name = "Mend"
	mend.heals = true
	mend.base_power = 3
	mend.target_type = Enums.TargetType.ALLY
	mend.damage_type = Enums.DamageType.SUPPORT
	mend.attack_range = 1
	mend.max_uses = 5
	mend.current_uses = 5
	var presenter := RecordingPresenter.new()
	await healer.execute_combat_sequence(ally, mend, presenter)
	assert_eq(_names(presenter), "open,nudge,hold,release,heal,close")
	assert_eq(presenter.count("strike"), 0, "a heal is a friendly contact, not a strike")
	assert_true(ally.current_hp > 20, "the heal landed")
	assert_eq(int(presenter.beats_named("heal")[0]["amount"]), ally.current_hp - 20)


func test_skip_changes_timing_only_never_order() -> void:
	var pair := _pair()
	var attacker: Unit = pair[0]
	var defender: Unit = pair[1]
	defender.assigned_move = _strike_move("Riposte")
	var presenter := RecordingPresenter.new()
	presenter.request_skip()
	await attacker.execute_combat_sequence(defender, _strike_move(), presenter)
	assert_eq(_names(presenter),
			"open,strike,hold,release,impact,damage,hold,strike,hold,release,impact,damage,close",
			"identical beat order to the unskipped counter exchange")
	for hold: Dictionary in presenter.beats_named("hold"):
		assert_true(hold["skipped"], "every hold saw the skip flag")


# =============================================================================
# CLIP PLAYER — the strip contract survived the extraction
# =============================================================================

func test_clip_playback_reads_sidecar_durations_and_clip_hit_frame() -> void:
	var clip := { "frames": 8, "fps": 5, "hit_frame": 4 }
	var playback := ClipPlayer.resolve_playback(
			"res://art/sprites/characters/spaceman/melee.png", clip, 8)
	var durations: Array[float] = playback["durations_s"]
	assert_eq(durations.size(), 8)
	assert_almost_eq(durations[0], 0.2, 0.0001, "sidecar says 200 ms per frame")
	assert_eq(int(playback["hit_frame"]), 4, "sidecar has no hit_frame → the clip's wins")


func test_clip_playback_falls_back_to_fps_without_a_sidecar() -> void:
	var clip := { "frames": 4, "fps": 8 }
	var playback := ClipPlayer.resolve_playback("res://nope/missing.png", clip, 4)
	var durations: Array[float] = playback["durations_s"]
	assert_almost_eq(durations[2], 0.125, 0.0001)
	assert_eq(int(playback["hit_frame"]), 2, "no hit_frame anywhere → frames / 2")


## Writes down what a clip shows and how long it holds, without the clock.
class TimedClipPlayer extends ClipPlayer:
	var timeline: Array[String] = []

	func _show_frame(frame_index: int) -> void:
		super(frame_index)
		timeline.append("frame %d" % frame_index)

	func _wait(seconds: float) -> void:
		timeline.append("hold %d ms" % roundi(seconds * 1000.0))


func test_every_frame_of_a_clip_holds_for_its_own_time() -> void:
	var sprite := Sprite2D.new()
	add_child_autofree(sprite)
	var player := TimedClipPlayer.new(sprite)
	var clip := { "path": "res://art/sprites/ui/white_pixel.png", "frames": 4, "hit_frame": 1 }
	assert_true(player.begin(clip, false), "precondition: the strip loads")
	var holds: Array[float] = [0.1, 0.2, 0.3, 0.4]
	player._durations_s = holds
	await player.play_to_hit()
	assert_eq(player.timeline, ["frame 0", "hold 100 ms", "frame 1"] as Array[String],
			"contact is the hit frame arriving")
	await player.play_after_hit()
	assert_eq(player.timeline.slice(3), [
		"hold 200 ms", "frame 2", "hold 300 ms", "frame 3", "hold 400 ms",
	] as Array[String], "the hit frame holds for its own time, and so does each one after")
	assert_false(player.is_playing(), "and the clip is over")


## Ma'am's strip: one playback draws both shots.
const WHOLE_ATTACK_CLIP: Dictionary = {
	"path": "res://art/sprites/characters/maam/ranged.png", "frames": 19, "hit_frame": 5,
	"plays_once_per_attack": true,
}


## A player on a live sprite, stopped on the hit frame with its tail running.
func _player_in_its_tail(clip: Dictionary) -> ClipPlayer:
	var sprite := Sprite2D.new()
	add_child_autofree(sprite)
	var player := ClipPlayer.new(sprite)
	assert_true(player.begin(clip, false), "precondition: the strip loads")
	await player.play_to_hit(true)
	player.play_after_hit()
	return player


func _shown_frame(player: ClipPlayer) -> int:
	return roundi(player.sprite.region_rect.position.x / player.sprite.region_rect.size.x)


func test_a_whole_attack_clip_is_not_started_over_by_the_volleys_next_hit() -> void:
	var player: ClipPlayer = await _player_in_its_tail(WHOLE_ATTACK_CLIP)
	assert_true(player.begin(WHOLE_ATTACK_CLIP, false, true), "the second hit still has its clip")
	await player.play_to_hit()
	assert_eq(_shown_frame(player), 5, "at contact at once, and the strip was not rewound")
	await player.play_after_hit()
	assert_true(player.is_playing(), "the first hit's tail carries on to the end")
	player.begin(WHOLE_ATTACK_CLIP, false)
	player.play_after_hit(true)


func test_a_new_attack_starts_a_whole_attack_clip_over() -> void:
	var player: ClipPlayer = await _player_in_its_tail(WHOLE_ATTACK_CLIP)
	assert_true(player.begin(WHOLE_ATTACK_CLIP, false), "a bonus swing, a counter: another attack")
	assert_eq(_shown_frame(player), 0)
	player.play_after_hit(true)


func test_an_ordinary_clip_swings_again_for_every_hit() -> void:
	var clip := WHOLE_ATTACK_CLIP.duplicate()
	clip.erase("plays_once_per_attack")
	var player: ClipPlayer = await _player_in_its_tail(clip)
	assert_true(player.begin(clip, false, true))
	assert_eq(_shown_frame(player), 0, "one swing per hit, as drawn")
	player.play_after_hit(true)


func test_a_skip_on_the_riding_hit_ends_the_clip() -> void:
	var player: ClipPlayer = await _player_in_its_tail(WHOLE_ATTACK_CLIP)
	player.begin(WHOLE_ATTACK_CLIP, false, true)
	await player.play_after_hit(true)
	assert_false(player.is_playing())
	assert_false(player.sprite.region_enabled, "the sprite is handed back")


func test_maams_ranged_clip_plays_once_per_attack() -> void:
	var maam := CharacterDataLoader.load_character("res://data/characters/maam.json")
	assert_true(bool(maam.attack_animations["ranged"].get("plays_once_per_attack", false)),
			"her strip draws both shots: a second playback is a third shot")


## Ma'am on the map, sped up, stopped at the hit of her ranged clip with the
## tail let go, the way the exchange leaves her.
func _maam_in_her_tail(presenter: MapPresenter) -> Unit:
	_open_grid(0, 2, 0, 0)
	var maam := _spawn(MAAM_PATH, "maam", 0, 0)
	var foe := _spawn(SPACEMAN_PATH, "foe", 2, 0)
	Engine.time_scale = 10.0
	await presenter.strike_to_contact(maam, foe, MoveData.get_move("Double Tap"))
	assert_true(maam.clip_player.is_playing(), "precondition: her clip is the swing, not the nudge")
	assert_eq(maam._attack_raise_count, 1, "precondition: the swing raised her over her row")
	presenter.release_contact(maam)
	return maam


func _wait_for_the_tail(player: ClipPlayer) -> void:
	var deadline: int = Time.get_ticks_msec() + 3000
	while player.is_playing() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	await get_tree().process_frame


## The exchange moves on while a tail plays, and its presenter goes with it.
func test_a_unit_is_lowered_after_its_tail_though_the_presenter_is_gone() -> void:
	var presenter := MapPresenter.new()
	var maam: Unit = await _maam_in_her_tail(presenter)
	var slot_before: int = maam._attack_raised_original_index
	presenter = null

	await _wait_for_the_tail(maam.clip_player)

	assert_false(maam.clip_player.is_playing(), "precondition: the tail ran to its end")
	assert_eq(maam._attack_raise_count, 0, "the raise was handed back")
	assert_eq(maam.get_index(), slot_before, "and she is back in her own slot among the units")


func test_a_tail_that_outlives_its_unit_ends_quietly() -> void:
	var maam: Unit = await _maam_in_her_tail(MapPresenter.new())
	var player: ClipPlayer = maam.clip_player
	maam.free()

	await _wait_for_the_tail(player)

	assert_false(is_instance_valid(maam), "nothing was asked of the unit that left")


func test_clip_player_begin_refuses_a_missing_strip() -> void:
	var sprite := Sprite2D.new()
	autofree(sprite)
	var player := ClipPlayer.new(sprite)
	assert_false(player.begin({ "path": "res://nope/missing.png", "frames": 3 }, false))
	assert_false(player.is_playing())
	assert_false(sprite.region_enabled, "an unloadable strip touches nothing")
