## Tests for the Settings autoload's persistence + change-notification logic.
## Instances the script directly (not the live `Settings` singleton) pointed at a
## throwaway file, so tests never touch the player's real user://settings.cfg.
## _ready() doesn't fire on a bare .new() (node isn't in the tree), so the
## instance starts from in-code defaults until we call load_settings() ourselves.
extends GutTest

const _TEST_PATH: String = "user://__settings_test.cfg"
const _TEST_FILE: String = "__settings_test.cfg"

var _SettingsScript: GDScript = preload("res://scripts/core/settings.gd")


func before_each() -> void:
	_remove_test_file()


func after_each() -> void:
	_remove_test_file()


func _remove_test_file() -> void:
	var dir := DirAccess.open("user://")
	if dir != null and dir.file_exists(_TEST_FILE):
		dir.remove(_TEST_FILE)


func _make_settings() -> Object:
	var settings: Object = _SettingsScript.new()
	autofree(settings)
	settings.settings_path = _TEST_PATH
	settings.persistence_enabled = true
	return settings


func test_defaults() -> void:
	var settings := _make_settings()
	assert_true(settings.portrait_effects_enabled, "Portrait effects default on (intended look)")
	assert_false(settings.integer_zoom_mode, "Zoom mode defaults to smooth")
	assert_false(settings.click_to_attack_enabled,
			"Click-to-attack shortcut defaults OFF (new players kept misfiring attacks)")
	assert_false(settings.unit_type_icons_enabled,
			"On-map type icons default OFF (playtest verdict: too noisy)")
	assert_true(settings.ui_motion_enabled,
			"UI motion defaults on — the border vocabulary's animations are the intended look")
	assert_true(settings.auto_end_turn,
			"Auto end turn defaults ON — matches the long-standing hand-off behavior")


func test_persists_and_reloads_across_instances() -> void:
	var writer := _make_settings()
	writer.set_portrait_effects_enabled(false)
	writer.set_integer_zoom_mode(true)
	writer.set_click_to_attack_enabled(true)
	writer.set_unit_type_icons_enabled(true)
	writer.set_ui_motion_enabled(false)
	writer.set_auto_end_turn(false)
	# A fresh instance reading the same file sees the saved values — this is the
	# "survives restart" guarantee.
	var reader := _make_settings()
	reader.load_settings()
	assert_false(reader.portrait_effects_enabled, "portrait_effects_enabled persisted to disk")
	assert_true(reader.integer_zoom_mode, "integer_zoom_mode persisted to disk")
	assert_true(reader.click_to_attack_enabled, "click_to_attack_enabled persisted to disk")
	assert_true(reader.unit_type_icons_enabled, "unit_type_icons_enabled persisted to disk")
	assert_false(reader.ui_motion_enabled, "ui_motion_enabled persisted to disk")
	assert_false(reader.auto_end_turn, "auto_end_turn persisted to disk")


func test_setter_noop_when_value_unchanged() -> void:
	var settings := _make_settings()
	watch_signals(settings)
	settings.set_portrait_effects_enabled(true)  # already the default
	assert_signal_emit_count(settings, "changed", 0,
			"Setting a value to what it already is doesn't emit changed or hit disk")


func test_setter_emits_changed_on_real_change() -> void:
	var settings := _make_settings()
	watch_signals(settings)
	settings.set_portrait_effects_enabled(false)
	assert_signal_emit_count(settings, "changed", 1, "A real change emits changed exactly once")


func test_missing_file_keeps_defaults() -> void:
	# before_each removed the file — loading a nonexistent file is a clean no-op.
	var settings := _make_settings()
	settings.load_settings()
	assert_true(settings.portrait_effects_enabled, "Missing file → in-code default")
	assert_false(settings.integer_zoom_mode, "Missing file → in-code default")


func test_save_preserves_unknown_keys() -> void:
	# Pre-seed the file with a section Settings doesn't manage. Saving a known
	# setting must load-then-write so the unrelated key survives (forward-compat
	# for future settings written by other systems or newer builds).
	var seed_config := ConfigFile.new()
	seed_config.set_value("mods", "example_flag", 0.5)
	assert_eq(seed_config.save(_TEST_PATH), OK, "seed write succeeds")

	var settings := _make_settings()
	settings.set_integer_zoom_mode(true)  # triggers a _save()

	var reread := ConfigFile.new()
	assert_eq(reread.load(_TEST_PATH), OK, "file still loads after Settings saved over it")
	assert_almost_eq(float(reread.get_value("mods", "example_flag", -1.0)), 0.5, 0.001,
			"Saving known settings preserves unrelated keys")
	assert_true(bool(reread.get_value("display", "integer_zoom_mode", false)),
			"…and still writes its own keys")


# =============================================================================
# Audio volumes + framerate cap (engine-level prefs)
# =============================================================================

func test_audio_and_fps_defaults() -> void:
	var settings := _make_settings()
	assert_almost_eq(settings.master_volume, 0.8, 0.001, "master volume defaults to 0.8")
	assert_almost_eq(settings.sfx_volume, 0.8, 0.001, "sfx volume defaults to 0.8")
	assert_almost_eq(settings.music_volume, 0.8, 0.001, "music volume defaults to 0.8")
	assert_eq(settings.max_fps, 0, "framerate cap defaults to 0 (the display's rate)")
	assert_true(settings.vsync_enabled, "VSync defaults on: no tearing out of the box")


func test_audio_and_fps_persist_across_instances() -> void:
	var writer := _make_settings()
	writer.set_master_volume(0.5)
	writer.set_sfx_volume(0.25)
	writer.set_music_volume(0.0)
	writer.set_max_fps(144)
	writer.set_vsync_enabled(false)
	var reader := _make_settings()
	reader.load_settings()
	assert_almost_eq(reader.master_volume, 0.5, 0.001, "master volume persisted")
	assert_almost_eq(reader.sfx_volume, 0.25, 0.001, "sfx volume persisted")
	assert_almost_eq(reader.music_volume, 0.0, 0.001, "music volume persisted")
	assert_eq(reader.max_fps, 144, "framerate cap persisted")
	assert_false(reader.vsync_enabled, "VSync persisted")
	writer.set_vsync_enabled(true)  # Engine.max_fps is global; hand it back


func test_volume_setter_clamps() -> void:
	var settings := _make_settings()
	settings.set_master_volume(1.5)
	assert_almost_eq(settings.master_volume, 1.0, 0.001, "volume clamps to 1.0")
	settings.set_master_volume(-0.5)
	assert_almost_eq(settings.master_volume, 0.0, 0.001, "volume clamps to 0.0")


func test_max_fps_setter_clamps() -> void:
	var settings := _make_settings()
	settings.set_max_fps(9999)
	assert_eq(settings.max_fps, 1000, "cap clamps to the 1000 Hz ceiling")
	settings.set_max_fps(10)
	assert_eq(settings.max_fps, 30, "sub-30 positive values clamp up to 30")
	settings.set_max_fps(0)
	assert_eq(settings.max_fps, 0, "0 = the display's rate is always allowed")


func test_volume_setter_noop_when_unchanged() -> void:
	var settings := _make_settings()
	watch_signals(settings)
	settings.set_sfx_volume(0.8)  # already the default
	assert_signal_emit_count(settings, "changed", 0,
			"setting a volume to its current value doesn't emit changed")


func test_load_mints_audio_buses_and_applies_engine_prefs() -> void:
	var settings := _make_settings()
	settings.set_max_fps(120)  # runs _apply_engine_settings
	assert_true(AudioServer.get_bus_index("SFX") != -1, "SFX bus minted")
	assert_true(AudioServer.get_bus_index("Music") != -1, "Music bus minted")
	assert_eq(Engine.max_fps, 120, "Engine.max_fps mirrors the setting")
	settings.set_max_fps(0)  # hand the rate back so the test leaves no residue
	assert_eq(Engine.max_fps, 0, "0 under VSync: the display holds the rate itself")


func test_without_vsync_the_display_rate_becomes_a_real_cap() -> void:
	# 0 means "the display's rate" either way; VSync off, only a number can say it.
	var settings := _make_settings()
	settings.set_vsync_enabled(false)
	assert_eq(Engine.max_fps, settings.display_refresh_rate(),
			"no VSync to hold 0 at the display's rate, so the engine gets the number")
	settings.set_max_fps(240)
	assert_eq(Engine.max_fps, 240, "a cap past the display goes through without VSync")
	settings.set_vsync_enabled(true)
	assert_eq(Engine.max_fps, 240, "…and with it: mailbox carries it")
	settings.set_max_fps(0)
	assert_eq(Engine.max_fps, 0)


func test_vsync_turns_mailbox_only_past_the_display() -> void:
	# Plain VSync paces evenly at the display's rate; mailbox near it would
	# drift against the refresh and drop a frame now and then.
	var settings := _make_settings()
	var display: int = settings.display_refresh_rate()
	assert_eq(settings.vsync_mode(), DisplayServer.VSYNC_ENABLED, "0 = the display's rate")
	settings.set_max_fps(display)
	assert_eq(settings.vsync_mode(), DisplayServer.VSYNC_ENABLED, "at the display: plain VSync")
	settings.set_max_fps(display + 1)
	assert_eq(settings.vsync_mode(), DisplayServer.VSYNC_MAILBOX,
			"past it: mailbox, the extra frames cut lag and never tear")
	settings.set_vsync_enabled(false)
	assert_eq(settings.vsync_mode(), DisplayServer.VSYNC_DISABLED)
	assert_eq(settings.max_fps, display + 1, "switching VSync never moves the cap")
	settings.set_vsync_enabled(true)
	assert_eq(settings.max_fps, display + 1)
	settings.set_max_fps(0)


func test_the_display_rate_is_a_whole_hz_inside_the_caps_range() -> void:
	var settings := _make_settings()
	var rate: int = settings.display_refresh_rate()
	assert_between(rate, settings.FPS_CAP_MIN, settings.FPS_CAP_MAX)
	if DisplayServer.screen_get_refresh_rate() <= 0.0:
		assert_eq(rate, settings.FALLBACK_REFRESH_RATE, "an OS that won't say reads as 60")


# =============================================================================
# FPS Cap stops — what the Options slider walks
# =============================================================================

func test_locked_stops_end_on_the_display_rate() -> void:
	var settings := _make_settings()
	var stops: Array[int] = settings.fps_cap_stops(144, false)
	assert_eq(stops.front(), settings.FPS_CAP_MIN)
	assert_eq(stops.back(), 144, "the slider tops out at the display")
	assert_true(stops.has(60) and stops.has(72) and stops.has(120), "the common rates under it are stops")


func test_unlocked_stops_run_to_1000_and_extend_the_locked_ones() -> void:
	var settings := _make_settings()
	var locked: Array[int] = settings.fps_cap_stops(144, false)
	var unlocked: Array[int] = settings.fps_cap_stops(144, true)
	assert_eq(unlocked.back(), settings.FPS_CAP_MAX)
	assert_eq(unlocked.slice(0, locked.size()), locked,
			"locked is a prefix: opening Higher? never moves the knob's stop")


func test_an_uncommon_display_rate_becomes_its_own_stop_once() -> void:
	var settings := _make_settings()
	assert_eq(settings.fps_cap_stops(170, false).slice(-2), [165, 170] as Array[int],
			"a 170 Hz display tops out at 170, not 165")
	for rate: int in [60, 170, 1000]:
		var stops: Array[int] = settings.fps_cap_stops(rate, true)
		assert_eq(stops.count(rate), 1, "%d Hz: its stop appears once" % rate)
		for index: int in range(1, stops.size()):
			assert_gt(stops[index], stops[index - 1], "%d Hz: stops run low to high" % rate)


func test_tooltip_hold_defaults_snaps_and_clamps() -> void:
	var settings := _make_settings()
	assert_eq(settings.tooltip_hold_ms, 200, "default 200ms — the fastest allowed peek")
	settings.set_tooltip_hold_ms(437)
	assert_eq(settings.tooltip_hold_ms, 450, "values snap to the 50ms slider grid")
	settings.set_tooltip_hold_ms(100)
	assert_eq(settings.tooltip_hold_ms, 200,
			"the 200ms floor is a softlock guard — below it, ordinary taps"
			+ " start reading as long-presses and pressing becomes impossible")
	settings.set_tooltip_hold_ms(4000)
	assert_eq(settings.tooltip_hold_ms, 800, "0.8s ceiling (was 1s; RQD 2026-09-10)")


func test_cursor_speed_defaults_snaps_and_clamps() -> void:
	var settings := _make_settings()
	assert_eq(settings.cursor_speed, 12.5, "default 12.5 tiles/s — the tuned 80 ms d-pad step")
	assert_almost_eq(settings.cursor_repeat_interval_seconds(), 0.08, 0.0001)
	settings.set_cursor_speed(9.3)
	assert_eq(settings.cursor_speed, 9.5, "values snap to the 0.5 slider grid")
	settings.set_cursor_speed(1.0)
	assert_eq(settings.cursor_speed, Settings.CURSOR_SPEED_MIN, "floor")
	settings.set_cursor_speed(99.0)
	assert_eq(settings.cursor_speed, Settings.CURSOR_SPEED_MAX, "ceiling")


func test_cursor_speed_persists_across_instances() -> void:
	var writer := _make_settings()
	writer.set_cursor_speed(20.0)
	var reader := _make_settings()
	reader.load_settings()
	assert_eq(reader.cursor_speed, 20.0, "cursor speed persisted")


func test_tooltip_hold_persists_across_instances() -> void:
	var writer := _make_settings()
	writer.set_tooltip_hold_ms(550)
	var reader := _make_settings()
	reader.load_settings()
	assert_eq(reader.tooltip_hold_ms, 550, "hold delay persisted")


func test_zero_volume_mutes_the_bus() -> void:
	var settings := _make_settings()
	settings.set_music_volume(0.0)
	var music_index: int = AudioServer.get_bus_index("Music")
	assert_true(AudioServer.is_bus_mute(music_index),
			"a 0% slider is true silence (mute), not just very quiet")
	settings.set_music_volume(0.8)
	assert_false(AudioServer.is_bus_mute(music_index), "raising the volume unmutes")


func test_show_control_hints_defaults_on_and_roundtrips() -> void:
	var settings := _make_settings()
	assert_true(settings.show_control_hints, "Hint/command bar on by default — it is the touch control surface")
	watch_signals(settings)
	settings.set_show_control_hints(false)
	assert_signal_emitted(settings, "changed")
	var reloaded := _make_settings()
	reloaded.load_settings()
	assert_false(reloaded.show_control_hints, "persisted under [controls]")
	settings.set_show_control_hints(false)
	assert_signal_emit_count(settings, "changed", 1, "unchanged value is a no-op")


func test_the_tutor_defaults_on_and_roundtrips() -> void:
	var settings := _make_settings()
	assert_true(settings.tutor_enabled, "a new player gets her without asking")
	assert_eq(settings.tutor_voice, "corpo", "and she ships talking corporate")
	settings.set_tutor_enabled(false)
	settings.set_tutor_voice("plain")
	var reloaded := _make_settings()
	reloaded.load_settings()
	assert_false(reloaded.tutor_enabled, "persisted under [gameplay]")
	assert_eq(reloaded.tutor_voice, "plain")


func test_move_confirm_mode_defaults_auto_and_roundtrips() -> void:
	var settings := _make_settings()
	assert_eq(settings.move_confirm_mode, settings.MoveConfirmMode.AUTO)
	settings.set_move_confirm_mode(settings.MoveConfirmMode.BUTTON)
	var reloaded := _make_settings()
	reloaded.load_settings()
	assert_eq(reloaded.move_confirm_mode, settings.MoveConfirmMode.BUTTON, "persisted under [controls]")
	settings.set_move_confirm_mode(99)
	assert_eq(settings.move_confirm_mode, settings.MoveConfirmMode.BUTTON, "out-of-range clamps")


func test_battle_pacing_defaults_relaxed_and_roundtrips() -> void:
	var settings := _make_settings()
	assert_eq(settings.battle_pacing, settings.BattlePacing.RELAXED,
			"a new player gets the breathing room")
	settings.set_battle_pacing(settings.BattlePacing.FAST)
	var reloaded := _make_settings()
	reloaded.load_settings()
	assert_eq(reloaded.battle_pacing, settings.BattlePacing.FAST, "persisted under [gameplay]")
	settings.set_battle_pacing(99)
	assert_eq(settings.battle_pacing, settings.BattlePacing.FAST, "out-of-range clamps")


func test_end_turn_warning_defaults_on_and_roundtrips() -> void:
	var settings := _make_settings()
	assert_true(settings.end_turn_warning)
	watch_signals(settings)
	settings.set_end_turn_warning(false)
	assert_signal_emitted(settings, "changed")
	var reloaded := _make_settings()
	reloaded.load_settings()
	assert_false(reloaded.end_turn_warning, "persisted under [gameplay]")


func test_every_preset_key_is_a_real_setting() -> void:
	# set() on a misspelled name is silent (the HP-injury bug); this is the net.
	var settings := _make_settings()
	for preset_name: String in settings.PRESETS:
		for key: String in settings.PRESETS[preset_name]:
			assert_true(key in settings, "%s names '%s'" % [preset_name, key])


func test_the_newcomer_preset_is_the_defaults() -> void:
	var settings := _make_settings()
	assert_eq(settings.matching_preset(), "newcomer",
			"a fresh install already reads as Newcomer on the Preset row")


func test_a_preset_sets_its_group_in_one_save_and_persists() -> void:
	var settings := _make_settings()
	watch_signals(settings)
	settings.apply_preset("veteran")
	assert_signal_emit_count(settings, "changed", 1, "one notification for the whole group")
	assert_eq(settings.battle_pacing, settings.BattlePacing.FAST)
	assert_false(settings.end_turn_warning)
	assert_true(settings.click_to_attack_enabled)
	assert_eq(settings.move_confirm_mode, settings.MoveConfirmMode.MARKER)
	assert_eq(settings.matching_preset(), "veteran")
	var reloaded := _make_settings()
	reloaded.load_settings()
	assert_eq(reloaded.matching_preset(), "veteran", "the whole group reached the disk")


func test_a_hand_change_leaves_every_preset() -> void:
	var settings := _make_settings()
	settings.apply_preset("veteran")
	settings.set_end_turn_warning(true)
	assert_eq(settings.matching_preset(), "", "custom — neither preset lights")
	settings.apply_preset("newcomer")
	assert_eq(settings.matching_preset(), "newcomer", "and a preset brings it back")
