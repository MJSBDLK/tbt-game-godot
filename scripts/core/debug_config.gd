## Centralized debug logging configuration.
## Toggle flags to enable/disable debug output per system.
## Registered as Autoload "DebugConfig".
extends Node

# ===== SYSTEM FLAGS =====
# Set these to true to enable debug logs for that system

# Grid & Tilemap
var tilemap_sync: bool = false
var grid_manager: bool = false
var z_index: bool = false

# Units
var unit_movement: bool = false
var unit_health: bool = false
var unit_init: bool = false

# Combat
var combat: bool = false
var combat_scene_step_pauses: bool = false  # CombatScene: the 250 ms settles at open/close become indefinite pauses — the stage waits for a press (which ADVANCES, not skips) so it can be examined. RQD 2026-09-08.
var battle_animations: bool = false  # Clip resolution per swing (UnitAnimationResolver: intent → clip or PROCEDURAL, override fall-throughs) — see .claude/todo-archive.md ("Battle animations plan")
var ai: bool = false
var status_effects: bool = false
var testing_status_effects: bool = false  # Assign random status effects on unit spawn
var testing_void_lock_debuff: bool = false  # Apply 1-4 stacks of VOID (random move/passive lock) to EVERY unit on spawn — for eyeballing the void-lock FX
var testing_passives: bool = false  # Randomly equip passives from base pool on unit spawn
var testing_injuries: bool = false  # Run InjurySystem self-test at SquadManager bootstrap
var testing_random_injuries_on_spawn: bool = false  # Apply 0-4 random injuries to each player unit on spawn
var testing_enemy_ghost: bool = false  # Grant every enemy the Ghost passive (pathfind through allies)
# note: enable unit_health debug (below) for randomized health values
var testing_hypoesthesia: bool = false  # Give every player unit a Minor Hypoesthesia injury on spawn (censors HP bar above 50%)
var testing_hypoesthesia_major: bool = false  # Use Major severity instead of Minor (censor always on unless HP=0)
var testing_random_hp_on_spawn: bool = false  # Spawn every player unit at 15-100% HP — useful for testing heals
var testing_displacement_moves: bool = false  # Fill every player unit's moves with the displacement test kit (Unit.DEBUG_DISPLACEMENT_KIT, rotating 4-move windows) — eyeball Phase 3 shoves/pulls/spins/swaps
var testing_phase4_moves: bool = false  # Fill every player unit's moves with the Phase 4 kit (Unit.DEBUG_PHASE4_KIT: Roar/Shriek/Steady/First Aid + the revived self-buffs) — eyeball conditional afflictions, delayed strikes, self-casts. Wins over the displacement kit if both are on.
var debug_menu_badges: bool = true  # Etch each menu's class initials into its border (top-right, PanelBorderOverlay) — themed serial-tag so bug reports can name the misbehaving menu; looks intentional in screenshots. Flip false to hide. (RQD 2026-07-31)
var debug_dialogue_line_ids: bool = true  # Each line in a DialoguePanel shows its ID small in the box's corner (TutorLessons.line_id: "hub_welcome.5.corpo"), so a playtester can name the line that confused them. Flip false to hide.
var debug_force_touch_hints: bool = false  # Force the hint/command bar into its TOUCH rendering (real buttons) on a desktop — eyeball the phone control surface without a phone. Alternative: project setting input_devices/pointing/emulate_touch_from_mouse, which also exercises InputSource's touch detection. (RQD 2026-08-20)
var unit_cast_shadows: bool = true  # Generated ground shadows under units (UnitShadow, sheared live frame). Flip false to eyeball the board without them. (RQD 2026-07-31)
var terrain_generated_shadows: bool = true  # Generated cast shadows under terrain sprites (modifiers + decorations) that ship NO authored _shadow.png (TerrainSpriteRenderer.generate_cast_shadow, same sun as UnitShadow). Authored shadows always render. Flip false to eyeball authored-only. (RQD 2026-09-07)

# Input & State
var input: bool = false
var game_state: bool = false

# UI
var action_menu: bool = false
var icons: bool = false
var combat_preview: bool = false
var pixel_perfect_ui: bool = false

# Turn Management
var turn_manager: bool = false

# Cheats (dev-only keybinds — Ctrl+W instawin, Ctrl+L instalose, Ctrl+R refresh hovered unit)
var cheats_enabled: bool = true

# ===== DEV: BOOT STRAIGHT INTO A TEST MAP =====
# Normally the game boots to the start screen. To skip that and load one
# specific scene on launch (handy for iterating on a single map), type its name
# between the quotes below, then run the game (F5):
#
#     var dev_launch_scene: String = "empty_test_map"
#         -> boots res://scenes/battle/maps/empty_test_map.tscn
#
# Set it back to "" to restore the normal start-screen boot.
#
# What goes in the quotes:
#   - a bare map name          -> "empty_test_map"  (found in scenes/battle/maps/)
#   - a full path to any scene -> "res://scenes/ui/start_screen.tscn"
#
# Don't want to edit this file (e.g. so it can't get committed by accident)?
# Pass the same value on the command line instead — it overrides this field and
# changes no files:
#     godot --path . -- --map=empty_test_map
var dev_launch_scene: String = ""
# Uncomment the next line (and comment out the one above) to boot empty_test_map:
#var dev_launch_scene: String = "empty_test_map"

# Visual debug — HD portrait pipeline. When true, HDPortraitSlot bypasses
# its overlay (glass shader) and mirror material (tracking shader), so the
# raw line art renders clean. Toggled by left-clicking on a portrait while
# cheats_enabled. Useful for comparing the raw line art's brightness /
# saturation against the post-shader composite when tuning effects.
var debug_portrait_effects_disabled: bool = false
signal debug_portrait_effects_changed


# ===== ART KNOBS, LIVE =====
# ArtVariables (Lawrence's file) is plain data; this is the one write path
# for changing a knob while the game runs. Consumers read the knob at use
# and re-render on the signal, so a console, a test or a panel can all
# drive it the same way.
signal art_knobs_changed

# The class name can't take get()/set() by name (the analyzer refuses
# instance calls on a class); the script resource can, and static vars live
# on it.
const _ART_KNOBS: GDScript = preload("res://scripts/core/art_variables.gd")

# What the file said at boot — the values `reset` goes back to and `dump`
# diffs against.
var _art_knob_defaults: Dictionary = {}


func _ready() -> void:
	for name in art_knob_names():
		_art_knob_defaults[name] = _ART_KNOBS.get(name)


## Every knob in ArtVariables, by name.
func art_knob_names() -> PackedStringArray:
	var names := PackedStringArray()
	for property in _ART_KNOBS.get_property_list():
		var name: String = property.name
		if name == name.to_upper() and not name.begins_with("_"):
			names.append(name)
	return names


func get_art_knob(name: String) -> Variant:
	return _ART_KNOBS.get(name)


## The value the file carried at boot.
func art_knob_default(name: String) -> Variant:
	return _art_knob_defaults.get(name)


## Every knob back to the file's value, one announcement.
func reset_art_knobs() -> void:
	for name in _art_knob_defaults:
		_ART_KNOBS.set(name, _art_knob_defaults[name])
	art_knobs_changed.emit()


## Set one knob and tell the board. Refuses an unknown name or a value of the
## wrong type (a float for a bool, a string for a Color) so a typo in a
## console line can't poison the file's contract.
func set_art_knob(name: String, value: Variant) -> bool:
	if not art_knob_names().has(name):
		push_warning("ArtVariables has no knob '%s'" % name)
		return false
	var current: Variant = _ART_KNOBS.get(name)
	if typeof(value) != typeof(current):
		if typeof(current) == TYPE_FLOAT and typeof(value) == TYPE_INT:
			value = float(value)
		else:
			push_warning("%s takes a %s, got %s" % [name,
					type_string(typeof(current)), type_string(typeof(value))])
			return false
	_ART_KNOBS.set(name, value)
	art_knobs_changed.emit()
	return true


# ===== HELPER METHODS =====

## Log only if the specified flag is enabled.
func log_if(flag: bool, message: String) -> void:
	if flag:
		print(message)


## LogWarning only if the specified flag is enabled.
func log_warning(flag: bool, message: String) -> void:
	if flag:
		push_warning(message)


## LogError always logs (errors should never be suppressed).
func log_error(message: String) -> void:
	push_error(message)


# ===== CONVENIENCE METHODS =====

func log_tilemap(message: String) -> void:
	log_if(tilemap_sync, message)

func log_grid(message: String) -> void:
	log_if(grid_manager, message)

func log_z_index(message: String) -> void:
	log_if(z_index, message)

func log_unit_move(message: String) -> void:
	log_if(unit_movement, message)

func log_unit_health(message: String) -> void:
	log_if(unit_health, message)

func log_unit_init(message: String) -> void:
	log_if(unit_init, message)

func log_combat(message: String) -> void:
	log_if(combat, message)

func log_battle_animations(message: String) -> void:
	log_if(battle_animations, message)

func log_ai(message: String) -> void:
	log_if(ai, message)

func log_status(message: String) -> void:
	log_if(status_effects, message)

func log_input(message: String) -> void:
	log_if(input, message)

func log_state(message: String) -> void:
	log_if(game_state, message)

func log_action_menu(message: String) -> void:
	log_if(action_menu, message)

func log_icons(message: String) -> void:
	log_if(icons, message)

func log_turn(message: String) -> void:
	log_if(turn_manager, message)

func log_combat_preview(message: String) -> void:
	log_if(combat_preview, message)

func log_pixel_perfect_ui(message: String) -> void:
	log_if(pixel_perfect_ui, message)

# Warning variants
func warn_tilemap(message: String) -> void:
	log_warning(tilemap_sync, message)

func warn_grid(message: String) -> void:
	log_warning(grid_manager, message)
