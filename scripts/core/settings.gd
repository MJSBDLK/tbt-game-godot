## User-facing, persisted game settings. Saved to `user://settings.cfg` via
## ConfigFile and reloaded on launch — the home for player preferences.
##
## Distinct from DebugConfig: that holds dev-only, non-persisted flags (logging,
## cheats, the portrait-effects *bypass*). This holds settings a player sets in
## the Options menu and expects to stick across sessions.
##
## Registered as Autoload "Settings". Has no dependency on other autoloads, so
## its position in the autoload order doesn't matter — it just loads its own
## config file on _ready.
extends Node


## Emitted after any setting changes AND has been persisted, so live consumers
## (e.g. HDPortraitSlot) can re-read and re-apply. One generic signal keeps
## listeners simple; re-applying an unrelated setting is an idempotent no-op.
signal changed


const DEFAULT_SETTINGS_PATH: String = "user://settings.cfg"

## When false, the HD line-art portrait distortion/glass shaders are skipped and
## portraits render as clean line art. Accessibility setting (motion / flicker /
## migraine sensitivity). Default on — the effect is the intended look.
var portrait_effects_enabled: bool = true

## When true, camera zoom snaps to integer levels (1x, 2x, 3x…) instead of
## smooth 0.25 steps. Applied by CameraController on spawn; mirrors the Options
## menu's Zoom Mode toggle.
var integer_zoom_mode: bool = false

## Off: nothing loops and nothing shakes. Selection brackets park, call-to-
## action rings vanish (the border stays bright), the focus backlight snaps,
## the sky holds still. What plays once because something happened (a hit, a
## fall, a gain, a line being said) plays either way: don't gate it on this.
## Accessibility setting, same spirit as portrait_effects_enabled. Default on.
var ui_motion_enabled: bool = true

## When true, clicking an enemy while your unit is selected immediately attacks
## with the assigned move (power-user shortcut). Default OFF: new players kept
## triggering attacks while trying to inspect enemies. Disabled, that click
## shows the enemy's info panel instead; attacks go through the action menu.
var click_to_attack_enabled: bool = false

## When true, units render their elemental type icon(s) beside the in-world
## health bar (primary + secondary, right of the bar). Default OFF — playtest
## verdict was "too noisy"; kept as an opt-in until on-map typing display gets
## a real design pass.
var unit_type_icons_enabled: bool = false

## Audio volumes, linear 0.0–1.0, applied to the AudioServer buses. SFX and
## Music buses are minted at load if missing (the project ships no bus layout
## yet), so future AudioStreamPlayers can route by bus name from day one.
## Defaults per design: 0.8.
var master_volume: float = 0.8
var sfx_volume: float = 0.8
var music_volume: float = 0.8

## Framerate cap, applied to Engine.max_fps. 0 = the display's own rate: VSync
## holds frames there by itself, and without it the engine is capped there.
var max_fps: int = 0
const FPS_CAP_MIN: int = 30
const FPS_CAP_MAX: int = 1000
## The Options FPS Cap slider's stops: the rates screens actually run, plus
## halves (45 = the Deck OLED's 90 halved, 72 = 144's). fps_cap_stops adds
## the display's own rate when it isn't one of these.
const FPS_CAP_STOPS: Array[int] = [30, 40, 45, 50, 60, 72, 75, 90, 100, 120, 144,
		165, 180, 200, 240, 280, 300, 360, 480, 500, 600, 750, 1000]
## Assumed when the OS won't report the display's rate (headless, some compositors).
const FALLBACK_REFRESH_RATE: int = 60

## When true (default), no tearing (vsync_mode picks how). Off, frames show
## as soon as they're drawn.
var vsync_enabled: bool = true
## The mode last handed to the DisplayServer. Not read back from it: a system
## without the mode reports its fallback, and every apply would re-request.
var _requested_vsync_mode: int = -1

## How long a touch must hold a move chip before its detail card (MoveTooltip)
## opens. CORE input decision (ui-style-guide.md §14): long press = right click
## = Back/R3, all hold-to-peek. The 200ms FLOOR is a softlock guard — a
## threshold shorter than a player can reliably release would turn every tap
## into a tooltip (RQD 2026-07-19). Options slider: 200–800ms in 50ms steps (ceiling 1000 → 800, RQD 2026-09-10).
var tooltip_hold_ms: int = 200

## When true (the default = today's behavior), the player phase hands off to
## the enemy the moment every player unit has acted. When false, the phase
## WAITS — the player ends it via End Turn, whose call-to-action finally has
## a reachable trigger (with auto-end on, "all acted" ends the phase before
## anything could invite the press). Meeting ask 2026-06-28; built 2026-07-29.
var auto_end_turn: bool = true

## When true (default), loading a save restores the gameplay dice (GameRng)
## exactly where they were — repeating the same actions after a reload repeats
## the same outcomes (Fire-Emblem-fair). When false, every load re-rolls fate:
## the save-scummer's option. Saves always RECORD the dice state; this only
## branches the load path, so flipping it never invalidates a save.
var seeded_reload: bool = true

## When true (default), the battle HUD shows the hint / command bar: per-state
## [glyph] verb hints under controller/keyboard, real buttons under touch.
## Experienced players can turn it off — but note that under touch the bar is
## the ONLY way to End turn / open the Menu / toggle Threat zones, so the
## Options toggle should warn (or hide) there. Built 2026-08-20.
var show_control_hints: bool = true

## The robot who talks a new player through the game (Tutor). Off = she says
## nothing. Each lesson is said once a campaign either way.
var tutor_enabled: bool = true

## How she talks: a voice id from data/tutor/lessons.json. She ships talking
## corporate; the campaign's opening scene and Options both change it.
var tutor_voice: String = "corpo"

## How a planned move is confirmed once a marker is on the board — the
## playtest toggle (RQD 2026-08-21). MARKER: press the marker again (the
## fluent path; the hint bar's step line wears the NOTICE border and stays a
## label). BUTTON: the hint bar's step cluster becomes a pressable "Confirm path"
## (parked-gold CTA) — clearer the first three times, clunkier the next three
## hundred. AUTO (default): BUTTON under touch (the corner cluster is already
## under the thumb and double-tapping a tile is the error-prone gesture),
## MARKER everywhere else. Marker presses always work in every mode.
enum MoveConfirmMode { AUTO, MARKER, BUTTON }
var move_confirm_mode: int = MoveConfirmMode.AUTO

## RETIRED 2026-09-10: `move_commit_mode`, the todo-4A Walk | Ghost playtest
## toggle. Ghost — game LOGIC commits on plan-confirm while the sprite waits
## at the origin behind the staged UnitGhost and walks when the action
## commits (Unit.execute_planned_movement / play_deferred_walk) — is the only
## commit model now; Walk was deleted (RQD: "works great", plus an
## un-reproducible "both modes ghost" report). An older settings.cfg may
## still carry `controls/move_commit_mode`; the key is ignored.

## HOW an offensive exchange is shown (plan .claude/todo-archive.md ("Battle animations plan"),
## D4 + D5). ALWAYS: the FE7-style combat scene for every exchange.
## PLAYER_PHASE_ONLY: the scene when the player initiates, the in-place map
## beats when the enemy does. MAP: the in-place presentation for everything
## (boop nudge or side clip on the map unit — today's look). Friendly casts,
## AoE and support never use the scene regardless (D3). Read once per
## exchange by CombatPresenter.for_exchange. Default ALWAYS: the scene is
## the intended look; the sandbox and the suite flip this explicitly.
enum BattleAnimations { ALWAYS, PLAYER_PHASE_ONLY, MAP }
var battle_animations: int = BattleAnimations.ALWAYS

## How long an exchange lets each result sit. RELAXED (default, for a new
## player): every seam of an exchange breathes for
## CombatPresenter.RELAXED_BREATH_SECONDS, and any press ends that one breath.
## FAST: the tuned snap. Read per breath, so a change lands mid-battle.
enum BattlePacing { RELAXED, FAST }
var battle_pacing: int = BattlePacing.RELAXED

## When true (default), End Turn with units that can still act asks first,
## and those units light up (UIManager.request_end_turn). Off = End Turn
## always ends the turn at once.
var end_turn_warning: bool = true

## The Options menu's Preset row: one press sets the whole group, and every
## setting stays editable afterwards (it's a shortcut, not a mode). NEWCOMER
## is the in-code defaults; VETERAN speeds the game up and drops the
## confirmations. Keys are property names — apply_preset asserts each exists,
## because set() on a misspelled one is silent.
const PRESETS: Dictionary = {
	"newcomer": {
		"battle_pacing": BattlePacing.RELAXED,
		"end_turn_warning": true,
		"click_to_attack_enabled": false,
		"move_confirm_mode": MoveConfirmMode.AUTO,
	},
	"veteran": {
		"battle_pacing": BattlePacing.FAST,
		"end_turn_warning": false,
		"click_to_attack_enabled": true,
		"move_confirm_mode": MoveConfirmMode.MARKER,
	},
}

const TOOLTIP_HOLD_MIN_MS: int = 200
const TOOLTIP_HOLD_MAX_MS: int = 800
const TOOLTIP_HOLD_STEP_MS: int = 50

## Board-cursor hold-to-repeat rate in tiles per second: once a held D-pad,
## stick or arrow key has waited out the initial delay, this is how fast the
## cursor travels. The Options slider offers CURSOR_SPEED_MIN–MAX in
## CURSOR_SPEED_STEP steps; 12.5 is the tuned D-pad feel (an 80 ms step).
var cursor_speed: float = 12.5
const CURSOR_SPEED_MIN: float = 4.0
const CURSOR_SPEED_MAX: float = 25.0
const CURSOR_SPEED_STEP: float = 0.5

## The file settings load from / save to. Overridable so tests can point at a
## throwaway path instead of clobbering the player's real settings file.
var settings_path: String = DEFAULT_SETTINGS_PATH

## False = setters still apply in memory but _save() never touches disk. A test
## run starts that way: tests switch motion and the combat scene off, and any
## one persisting setter would write it all into the player's own file.
var persistence_enabled: bool = not is_test_run()


## Read off the command line, not set by GUT's pre-run hook: a run without
## .gutconfig.json (`-gconfig=`) has no hook.
static func is_test_run() -> bool:
	for argument: String in OS.get_cmdline_args():
		if argument.contains("addons/gut/"):
			return true
	return false


func _ready() -> void:
	load_settings()


## Reads every persisted setting from disk into memory. A missing file or a
## missing key falls back to the in-code default, so a fresh install or a
## newly-added setting just uses its default until the player changes it.
func load_settings() -> void:
	var config := ConfigFile.new()
	if config.load(settings_path) == OK:
		portrait_effects_enabled = bool(config.get_value(
				"visuals", "portrait_effects_enabled", portrait_effects_enabled))
		integer_zoom_mode = bool(config.get_value(
				"display", "integer_zoom_mode", integer_zoom_mode))
		ui_motion_enabled = bool(config.get_value(
				"visuals", "ui_motion_enabled", ui_motion_enabled))
		click_to_attack_enabled = bool(config.get_value(
				"controls", "click_to_attack_enabled", click_to_attack_enabled))
		unit_type_icons_enabled = bool(config.get_value(
				"display", "unit_type_icons_enabled", unit_type_icons_enabled))
		master_volume = clampf(float(config.get_value(
				"audio", "master_volume", master_volume)), 0.0, 1.0)
		sfx_volume = clampf(float(config.get_value(
				"audio", "sfx_volume", sfx_volume)), 0.0, 1.0)
		music_volume = clampf(float(config.get_value(
				"audio", "music_volume", music_volume)), 0.0, 1.0)
		max_fps = clampi(int(config.get_value(
				"display", "max_fps", max_fps)), 0, FPS_CAP_MAX)
		vsync_enabled = bool(config.get_value(
				"display", "vsync_enabled", vsync_enabled))
		tooltip_hold_ms = _snap_tooltip_hold(int(config.get_value(
				"controls", "tooltip_hold_ms", tooltip_hold_ms)))
		cursor_speed = _snap_cursor_speed(float(config.get_value(
				"controls", "cursor_speed", cursor_speed)))
		auto_end_turn = bool(config.get_value(
				"gameplay", "auto_end_turn", auto_end_turn))
		seeded_reload = bool(config.get_value(
				"gameplay", "seeded_reload", seeded_reload))
		show_control_hints = bool(config.get_value(
				"controls", "show_control_hints", show_control_hints))
		tutor_enabled = bool(config.get_value("gameplay", "tutor_enabled", tutor_enabled))
		tutor_voice = str(config.get_value("gameplay", "tutor_voice", tutor_voice))
		move_confirm_mode = clampi(int(config.get_value(
				"controls", "move_confirm_mode", move_confirm_mode)),
				MoveConfirmMode.AUTO, MoveConfirmMode.BUTTON)
		battle_animations = clampi(int(config.get_value(
				"visuals", "battle_animations", battle_animations)),
				BattleAnimations.ALWAYS, BattleAnimations.MAP)
		battle_pacing = clampi(int(config.get_value(
				"gameplay", "battle_pacing", battle_pacing)),
				BattlePacing.RELAXED, BattlePacing.FAST)
		end_turn_warning = bool(config.get_value(
				"gameplay", "end_turn_warning", end_turn_warning))
	# Engine-level prefs (fps cap, bus volumes) must apply even with no file —
	# a fresh install still needs the buses minted and defaults pushed.
	_apply_engine_settings()


## Persists + notifies. No-ops when the value is unchanged so we don't thrash
## the disk or emit redundant `changed` signals.
func set_portrait_effects_enabled(value: bool) -> void:
	if value == portrait_effects_enabled:
		return
	portrait_effects_enabled = value
	_save()
	changed.emit()


## Persists + notifies. No-ops when unchanged (see set_portrait_effects_enabled).
func set_ui_motion_enabled(value: bool) -> void:
	if value == ui_motion_enabled:
		return
	ui_motion_enabled = value
	_save()
	changed.emit()


## Persists + notifies. No-ops when unchanged (see set_portrait_effects_enabled).
func set_integer_zoom_mode(value: bool) -> void:
	if value == integer_zoom_mode:
		return
	integer_zoom_mode = value
	_save()
	changed.emit()


## Persists + notifies. No-ops when unchanged (see set_portrait_effects_enabled).
func set_click_to_attack_enabled(value: bool) -> void:
	if value == click_to_attack_enabled:
		return
	click_to_attack_enabled = value
	_save()
	changed.emit()


## Persists + notifies. No-ops when unchanged (see set_portrait_effects_enabled).
func set_unit_type_icons_enabled(value: bool) -> void:
	if value == unit_type_icons_enabled:
		return
	unit_type_icons_enabled = value
	_save()
	changed.emit()


## Persists + applies to the Master bus + notifies. Clamped to 0–1.
func set_master_volume(value: float) -> void:
	value = clampf(value, 0.0, 1.0)
	if is_equal_approx(value, master_volume):
		return
	master_volume = value
	_apply_engine_settings()
	_save()
	changed.emit()


## Persists + applies to the SFX bus + notifies. Clamped to 0–1.
func set_sfx_volume(value: float) -> void:
	value = clampf(value, 0.0, 1.0)
	if is_equal_approx(value, sfx_volume):
		return
	sfx_volume = value
	_apply_engine_settings()
	_save()
	changed.emit()


## Persists + applies to the Music bus + notifies. Clamped to 0–1.
func set_music_volume(value: float) -> void:
	value = clampf(value, 0.0, 1.0)
	if is_equal_approx(value, music_volume):
		return
	music_volume = value
	_apply_engine_settings()
	_save()
	changed.emit()


## Persists + applies Engine.max_fps + notifies. 0 = the display's rate; else
## FPS_CAP_MIN–FPS_CAP_MAX.
func set_max_fps(value: int) -> void:
	value = 0 if value <= 0 else clampi(value, FPS_CAP_MIN, FPS_CAP_MAX)
	if value == max_fps:
		return
	max_fps = value
	_apply_engine_settings()
	_save()
	changed.emit()


## Persists + applies + notifies.
func set_vsync_enabled(value: bool) -> void:
	if value == vsync_enabled:
		return
	vsync_enabled = value
	_apply_engine_settings()
	_save()
	changed.emit()


## VSync on: plain VSync paces frames evenly at the display's rate; a cap past
## it takes mailbox (the newest frame shown at each refresh: less lag, no
## tearing). A system without mailbox falls back to plain VSync, where the cap
## past the display does nothing (Godot through XWayland); one that forbids
## tearing refuses DISABLED the same way (native Wayland).
func vsync_mode() -> DisplayServer.VSyncMode:
	if not vsync_enabled:
		return DisplayServer.VSYNC_DISABLED
	if max_fps > display_refresh_rate():
		return DisplayServer.VSYNC_MAILBOX
	return DisplayServer.VSYNC_ENABLED


## The display's refresh rate in whole Hz, inside the cap's range.
func display_refresh_rate() -> int:
	var refresh_rate: float = DisplayServer.screen_get_refresh_rate()
	if refresh_rate <= 0.0:
		return FALLBACK_REFRESH_RATE
	return clampi(roundi(refresh_rate), FPS_CAP_MIN, FPS_CAP_MAX)


## The FPS Cap slider's stops, low to high. Locked: up to the display's rate,
## which is always a stop and always the last. Unlocked (Higher?): on to
## FPS_CAP_MAX. Locked is a prefix of unlocked, so a stop keeps its index.
func fps_cap_stops(display_rate: int, unlocked: bool) -> Array[int]:
	assert(display_rate >= FPS_CAP_MIN and display_rate <= FPS_CAP_MAX,
			"Settings: a display rate outside the cap's range has no stop")
	var stops: Array[int] = []
	for stop: int in FPS_CAP_STOPS:
		if stop < display_rate or (unlocked and stop > display_rate):
			stops.append(stop)
	stops.insert(stops.bsearch(display_rate), display_rate)
	return stops


## Persists + notifies. Snapped to the 50ms slider grid and clamped 200–800
## (the 200 floor is the softlock guard — see the var doc).
func set_tooltip_hold_ms(value: int) -> void:
	value = _snap_tooltip_hold(value)
	if value == tooltip_hold_ms:
		return
	tooltip_hold_ms = value
	_save()
	changed.emit()


## Persists + notifies. Snapped to the slider grid and clamped to the range.
func set_cursor_speed(value: float) -> void:
	value = _snap_cursor_speed(value)
	if is_equal_approx(value, cursor_speed):
		return
	cursor_speed = value
	_save()
	changed.emit()


## The repeat engine's step, derived: seconds between cursor steps while a
## direction is held (InputManager._tick_nav_repeat reads this every tick).
func cursor_repeat_interval_seconds() -> float:
	return 1.0 / cursor_speed


## Persists + notifies. No-ops when unchanged (see set_portrait_effects_enabled).
func set_show_control_hints(value: bool) -> void:
	if value == show_control_hints:
		return
	show_control_hints = value
	_save()
	changed.emit()


func set_tutor_enabled(value: bool) -> void:
	if value == tutor_enabled:
		return
	tutor_enabled = value
	_save()
	changed.emit()


func set_tutor_voice(value: String) -> void:
	if value == tutor_voice:
		return
	tutor_voice = value
	_save()
	changed.emit()


func set_move_confirm_mode(value: int) -> void:
	value = clampi(value, MoveConfirmMode.AUTO, MoveConfirmMode.BUTTON)
	if value == move_confirm_mode:
		return
	move_confirm_mode = value
	_save()
	changed.emit()


func set_battle_animations(value: int) -> void:
	value = clampi(value, BattleAnimations.ALWAYS, BattleAnimations.MAP)
	if value == battle_animations:
		return
	battle_animations = value
	_save()
	changed.emit()


func set_battle_pacing(value: int) -> void:
	value = clampi(value, BattlePacing.RELAXED, BattlePacing.FAST)
	if value == battle_pacing:
		return
	battle_pacing = value
	_save()
	changed.emit()


func set_end_turn_warning(value: bool) -> void:
	if value == end_turn_warning:
		return
	end_turn_warning = value
	_save()
	changed.emit()


## Sets every value in PRESETS[preset_name] at once: one save, one `changed`.
func apply_preset(preset_name: String) -> void:
	assert(PRESETS.has(preset_name), "Settings: no preset '%s'" % preset_name)
	var values: Dictionary = PRESETS.get(preset_name, {})
	for key: String in values:
		assert(key in self, "Settings.PRESETS names '%s', which isn't a setting" % key)
		set(key, values[key])
	_save()
	changed.emit()


## The preset the current values match exactly, or "" once any of its
## settings has been changed by hand. The Options row lights this one.
func matching_preset() -> String:
	for preset_name: String in PRESETS:
		var values: Dictionary = PRESETS[preset_name]
		var matches: bool = true
		for key: String in values:
			if get(key) != values[key]:
				matches = false
		if matches:
			return preset_name
	return ""


func set_auto_end_turn(value: bool) -> void:
	if value == auto_end_turn:
		return
	auto_end_turn = value
	_save()
	changed.emit()


## Persists + notifies. No-ops when unchanged (see set_portrait_effects_enabled).
func set_seeded_reload(value: bool) -> void:
	if value == seeded_reload:
		return
	seeded_reload = value
	_save()
	changed.emit()


func _snap_cursor_speed(value: float) -> float:
	var snapped_value: float = roundf(value / CURSOR_SPEED_STEP) * CURSOR_SPEED_STEP
	return clampf(snapped_value, CURSOR_SPEED_MIN, CURSOR_SPEED_MAX)


func _snap_tooltip_hold(value: int) -> int:
	var snapped_value: int = roundi(float(value) / float(TOOLTIP_HOLD_STEP_MS)) \
			* TOOLTIP_HOLD_STEP_MS
	return clampi(snapped_value, TOOLTIP_HOLD_MIN_MS, TOOLTIP_HOLD_MAX_MS)


## Push engine-level prefs into the engine singletons. Engine and AudioServer
## are core singletons, not autoloads, so the "no autoload dependencies" rule
## in the header still holds.
func _apply_engine_settings() -> void:
	# Only on a change: this runs on every volume tick, and a VSync write can
	# rebuild the swap chain.
	var mode: DisplayServer.VSyncMode = vsync_mode()
	if mode != _requested_vsync_mode:
		_requested_vsync_mode = mode
		DisplayServer.window_set_vsync_mode(mode)
	Engine.max_fps = max_fps if max_fps > 0 or vsync_enabled else display_refresh_rate()
	_ensure_audio_buses()
	_apply_bus_volume("Master", master_volume)
	_apply_bus_volume("SFX", sfx_volume)
	_apply_bus_volume("Music", music_volume)


## The project ships no default_bus_layout.tres yet — mint the SFX/Music buses
## at load so the volume settings have somewhere to land and future
## AudioStreamPlayers can route by bus name from day one.
func _ensure_audio_buses() -> void:
	for bus_name: String in ["SFX", "Music"]:
		if AudioServer.get_bus_index(bus_name) == -1:
			AudioServer.add_bus()
			var index: int = AudioServer.bus_count - 1
			AudioServer.set_bus_name(index, bus_name)
			AudioServer.set_bus_send(index, &"Master")


func _apply_bus_volume(bus_name: String, linear: float) -> void:
	var index: int = AudioServer.get_bus_index(bus_name)
	if index == -1:
		return
	# linear_to_db(0) is -inf; mute instead so the slider's bottom is true silence.
	AudioServer.set_bus_mute(index, linear <= 0.001)
	AudioServer.set_bus_volume_db(index, linear_to_db(maxf(linear, 0.001)))


## Writes the full settings set to disk. Loads the existing file first so any
## keys other systems may have written survive the round-trip (forward-
## compatible — we never blow away sections we don't know about).
func _save() -> void:
	if not persistence_enabled:
		return
	var config := ConfigFile.new()
	config.load(settings_path)  # ignore error — a fresh file is fine
	config.set_value("visuals", "portrait_effects_enabled", portrait_effects_enabled)
	config.set_value("visuals", "ui_motion_enabled", ui_motion_enabled)
	config.set_value("display", "integer_zoom_mode", integer_zoom_mode)
	config.set_value("controls", "click_to_attack_enabled", click_to_attack_enabled)
	config.set_value("display", "unit_type_icons_enabled", unit_type_icons_enabled)
	config.set_value("audio", "master_volume", master_volume)
	config.set_value("audio", "sfx_volume", sfx_volume)
	config.set_value("audio", "music_volume", music_volume)
	config.set_value("display", "max_fps", max_fps)
	config.set_value("display", "vsync_enabled", vsync_enabled)
	config.set_value("controls", "tooltip_hold_ms", tooltip_hold_ms)
	config.set_value("controls", "cursor_speed", cursor_speed)
	config.set_value("gameplay", "auto_end_turn", auto_end_turn)
	config.set_value("gameplay", "seeded_reload", seeded_reload)
	config.set_value("controls", "show_control_hints", show_control_hints)
	config.set_value("gameplay", "tutor_enabled", tutor_enabled)
	config.set_value("gameplay", "tutor_voice", tutor_voice)
	config.set_value("controls", "move_confirm_mode", move_confirm_mode)
	config.set_value("visuals", "battle_animations", battle_animations)
	config.set_value("gameplay", "battle_pacing", battle_pacing)
	config.set_value("gameplay", "end_turn_warning", end_turn_warning)
	var err: int = config.save(settings_path)
	if err != OK:
		push_warning("Settings: failed to save %s (error %d)" % [settings_path, err])
