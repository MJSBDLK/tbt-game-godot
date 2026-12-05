## MoveChipButton — the border vocabulary translated onto themed move chips.
## Pins the translation rules from the mockup's "Move chips" section: the
## body/border are skin (element colors, usage fill untouchable), cursor =
## snapping brackets, assigned = the border-ramp orbit on the ring (marker
## hunt revival — parked brackets retired), depleted/locked = disabled tier
## with a reason, and the backlight lifts both body colors together so the
## usage boundary keeps its contrast.
extends GutTest


var _saved_hold_ms: int = 200


func before_each() -> void:
	# Deterministic peek threshold regardless of the runner's settings.cfg —
	# direct var write, never the setter (tests must not persist).
	_saved_hold_ms = Settings.tooltip_hold_ms
	Settings.tooltip_hold_ms = 200


func after_each() -> void:
	Settings.ui_motion_enabled = true
	Settings.tooltip_hold_ms = _saved_hold_ms
	MoveTooltip.dismiss()
	DenyTooltip.dismiss()


func _make_move(uses: int = 3, max_uses: int = 5) -> Move:
	var move := Move.new()
	move.move_name = "Ember"
	move.element_type = Enums.ElementalType.FIRE
	move.current_uses = uses
	move.max_uses = max_uses
	return move


func _make_chip_button(move: Move, is_assigned: bool = false, locked: bool = false) -> MoveChipButton:
	var chip_button := MoveChipButton.new()
	add_child_autofree(chip_button)
	chip_button.setup(move, is_assigned, locked)
	return chip_button


func test_setup_reads_the_move() -> void:
	var chip_button := _make_chip_button(_make_move(3, 5))
	assert_eq(chip_button._name_label.text, "Ember")
	assert_eq(chip_button._uses_label.text, "3/5")
	assert_almost_eq(chip_button._chip.fill_percent, 0.6, 0.001, "usage fill = uses/max")
	assert_false(chip_button.disabled)


func test_assigned_orbits_and_brackets_mean_only_you_are_here() -> void:
	var chip_button := _make_chip_button(_make_move(), true)
	assert_false(chip_button._brackets_visible(),
			"parked brackets RETIRED — assignment is the orbit's job now")
	assert_true(chip_button._wants_motion(), "the orbit keeps the redraw loop alive")
	chip_button.selected = true
	assert_true(chip_button._brackets_visible(),
			"the cursor landing here snaps brackets OVER the orbit: 'you are here'")


func test_orbit_rides_the_disabled_tier_but_parks_without_motion() -> void:
	# A depleted assigned move keeps its marker moving: assignment is a fact
	# about the unit, not an affordance of the chip (mockup's grey specimen).
	var chip_button := _make_chip_button(_make_move(0, 4), true)
	assert_true(chip_button.disabled, "0 uses = disabled tier")
	assert_true(chip_button._wants_motion(),
			"the orbit ignores `disabled` — fact, not affordance")
	Settings.ui_motion_enabled = false
	assert_false(chip_button._wants_motion(),
			"reduce-motion parks the highlights (drawn at travel 0, no loop)")


func test_orbit_path_is_a_closed_pixel_ring_with_radius_2_corners() -> void:
	var chip_size := Vector2i(120, 14)
	var path := MoveChipButton.orbit_perimeter_points(chip_size)
	assert_eq(path.size(), 2 * (chip_size.x + chip_size.y) - 12,
			"straight edges + 1 diagonal pixel per corner (2w + 2h - 12)")
	assert_eq(path[0], Vector2(2, 0), "spawn point: top edge, past the corner cut")
	var seen := {}
	for i: int in path.size():
		assert_false(seen.has(path[i]), "no pixel visited twice")
		seen[path[i]] = true
		var step: Vector2 = path[(i + 1) % path.size()] - path[i]
		assert_lt(step.length(), 1.5, "consecutive pixels stay 8-connected (ring closes)")
	for corner: Vector2 in [Vector2(0, 0), Vector2(119, 0), Vector2(0, 13), Vector2(119, 13)]:
		assert_false(seen.has(corner), "square corners are cut — the ring is rounded r=2")


func test_orbit_travel_steps_whole_pixels_at_fixed_speed() -> void:
	assert_eq(MoveChipButton.orbit_travel_at(0.0), 0)
	assert_eq(MoveChipButton.orbit_travel_at(0.019), 0, "sub-pixel time floors — stepped, no glide")
	assert_eq(MoveChipButton.orbit_travel_at(0.02), 1, "1px per 1/50s at the locked 50 px/s")
	assert_eq(MoveChipButton.orbit_travel_at(1.0), 50)


func test_orbit_layers_lock_core_equals_step_equals_3() -> void:
	# Layer spans 3/9/15/21 px centered on the highlight (the mockup's locked
	# "core = step" geometry): |d|<=1 core, <=4, <=7, <=10, then past the tail.
	for distance: int in [-1, 0, 1]:
		assert_eq(MoveChipButton.orbit_layer_at_distance(distance), 0, "white core spans 3px")
	assert_eq(MoveChipButton.orbit_layer_at_distance(2), 1)
	assert_eq(MoveChipButton.orbit_layer_at_distance(-4), 1)
	assert_eq(MoveChipButton.orbit_layer_at_distance(7), 2)
	assert_eq(MoveChipButton.orbit_layer_at_distance(10), 3)
	assert_eq(MoveChipButton.orbit_layer_at_distance(-11), -1, "past the tail: nothing drawn")


func test_orbit_ramp_is_border_ramp_increments() -> void:
	# The chip skin's border_color is Gray 7 in code — the orbit runs the
	# border's OWN ramp so the tail lands exactly on the resting frame
	# (RQD 2026-07-29; recolored from the bone cut that matched the mockup's
	# warm border, which the engine's never was).
	var ramp: Array[Color] = GameColors.get_assigned_orbit_ramp()
	assert_eq(ramp.size(), MoveChipButton.ORBIT_LAYER_COUNT)
	assert_eq(ramp[0], GameColorPalette.get_color("Gray", 10), "core: white")
	assert_eq(ramp[1], GameColorPalette.get_color("Gray", 9))
	assert_eq(ramp[2], GameColorPalette.get_color("Gray", 8))
	assert_eq(ramp[3], GameColorPalette.get_color("Gray", 7),
			"tail = the border's code color — the melt-into-the-frame trick")


func test_depleted_is_the_disabled_tier_with_a_reason() -> void:
	var chip_button := _make_chip_button(_make_move(0, 4))
	assert_true(chip_button.disabled, "0 uses = disabled tier")
	assert_eq(chip_button.disabled_reason, "NO USES REMAINING")
	assert_eq(chip_button._chip.border_color, GameColors.INTERACTIVE_BORDER_DISABLED,
			"the chip skin's border drops to the dark tier")
	watch_signals(chip_button)
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	chip_button._gui_input(press)
	assert_signal_emitted(chip_button, "denied")


func test_void_locked_keeps_uses_but_seals_the_move() -> void:
	var chip_button := _make_chip_button(_make_move(2, 2), false, true)
	assert_true(chip_button.disabled)
	assert_eq(chip_button.disabled_reason, "SEALED BY VOID LOCK")
	assert_eq(chip_button._uses_label.text, "2/2",
			"the lock took the move, not the PP — uses stay visible")


func test_backlight_lifts_both_body_colors_together() -> void:
	var chip_button := _make_chip_button(_make_move())
	var base_fill: Color = chip_button._chip.fill_color
	var base_empty: Color = chip_button._chip.empty_color
	var fill_before: float = chip_button._chip.fill_percent
	chip_button._backlight_level = 1.0
	chip_button._redraw_chrome()
	assert_ne(chip_button._chip.fill_color, base_fill, "body lifts on focus")
	assert_ne(chip_button._chip.empty_color, base_empty,
			"empty lifts WITH fill — the usage boundary keeps its contrast")
	assert_eq(chip_button._chip.fill_percent, fill_before,
			"the vocabulary never touches the resource axis")


func test_type_icon_leads_the_row_and_follows_the_tier() -> void:
	var chip_button := _make_chip_button(_make_move())
	assert_not_null(chip_button._icon.texture, "FIRE loads its 10x10 icon")
	assert_null(chip_button._icon.material, "healthy chip: icon in full color")
	var depleted := _make_chip_button(_make_move(0, 4))
	assert_not_null(depleted._icon.material, "dark tier greys the icon too")
	var no_element := _make_chip_button(_make_move())
	var typeless := _make_move()
	typeless.element_type = Enums.ElementalType.NONE
	no_element.setup(typeless)
	assert_null(no_element._icon.texture, "NONE simply shows no icon")


func test_damage_type_icon_sits_beside_the_element_icon() -> void:
	var chip_button := _make_chip_button(_make_move())
	assert_not_null(chip_button._damage_icon.texture,
			"PHYSICAL loads the shared 10x10 move-type icon")
	assert_eq(chip_button._damage_icon.get_index(), chip_button._icon.get_index() + 1,
			"damage type sits immediately after the element — Lawrence trial 2026-07-19"
			+ " ('if it's ugly we'll move it back')")
	assert_null(chip_button._damage_icon.material, "healthy chip: full color")
	var depleted := _make_chip_button(_make_move(0, 4))
	assert_not_null(depleted._damage_icon.material,
			"dark tier greys the damage icon with the rest")


func test_scheme_and_digits_read_from_the_move() -> void:
	var move := _make_move()
	move.attack_range = 2
	var chip_button := _make_chip_button(move)
	assert_eq(chip_button._range_label.text, "1-2",
			"targeting is dist <= attack_range with implied min 1 — the band is honest")
	assert_true(chip_button._scheme_glyph.area.is_empty(), "one target: the crosshair")
	assert_eq(chip_button._scheme_glyph.glyph_color, GameColors.SCHEME_HOSTILE,
			"single-enemy is the quiet bone default — mark the unusual, not the usual")
	var melee := _make_move()
	assert_eq(MoveChipButton.range_text(melee), "1")
	melee.attack_range = 0
	assert_eq(MoveChipButton.range_text(melee), "", "no reach, no digits")


func test_glyph_ink_bleaches_uniformly_over_light_fills() -> void:
	# RQD 2026-07-26 ("borderline invisible over Robo" → "all the way to
	# white" = element ramp index 10): the glyph ink renders in the chip
	# shader as ONE color. Per-side split was tried twice and retired —
	# dark cut (Lawrence: mid-glyph seam weird), then per-side bleach (RQD:
	# "center of the target brighter than the edges" — banding across the
	# crosshair's disjoint cells). Legibility over light fills rides the
	# dark ramp shadow behind the ink.
	var fire_chip := _make_chip_button(_make_move())
	assert_true(fire_chip._scheme_glyph.ink_in_chip_shader,
			"in a chip the node is layout + mask only — the shader draws the ink")
	var fire_material := fire_chip._chip.material as ShaderMaterial
	assert_true(fire_material.get_shader_parameter("scheme_ink_enabled"))
	assert_eq(fire_material.get_shader_parameter("fill_ink_color"),
			GameColors.SCHEME_HOSTILE,
			"standard bone on FIRE — most elements look exactly as before")
	assert_eq(fire_material.get_shader_parameter("empty_ink_color"),
			GameColors.SCHEME_HOSTILE, "one ink, both uniforms agree")

	var robo_move := _make_move()
	robo_move.element_type = Enums.ElementalType.ROBO
	var robo_chip := _make_chip_button(robo_move)
	var robo_material := robo_chip._chip.material as ShaderMaterial
	assert_eq(robo_material.get_shader_parameter("fill_ink_color"),
			GameColorPalette.get_color("Gray", 10),
			"bone on Gray 8 was 1.02:1 — the WHOLE glyph bleaches to the"
			+ " element ramp's top")
	assert_eq(robo_material.get_shader_parameter("empty_ink_color"),
			GameColorPalette.get_color("Gray", 10),
			"empty side too — uniform ink, no center-vs-edge banding; ramp-10"
			+ " clears every dark empty by >=2.9:1 so nothing is lost")
	# The helper itself: bleach when EITHER resting body is too close.
	assert_eq(GameColors.get_scheme_glyph_ink(Enums.ElementalType.FIRE,
			GameColorPalette.get_color("PoppyRed", 5),
			GameColorPalette.get_color("PoppyRed", 2), false),
			GameColors.SCHEME_HOSTILE)
	assert_eq(GameColors.get_scheme_glyph_ink(Enums.ElementalType.ROBO,
			GameColorPalette.get_color("Gray", 8),
			GameColorPalette.get_color("Gray", 3), true),
			GameColors.SCHEME_FRIENDLY,
			"teal on Gray 8 is 1.8:1 — above the floor, so friendly keeps standard")
	assert_eq(GameColors.get_scheme_glyph_ink(Enums.ElementalType.CHIVALRIC,
			GameColorPalette.get_color("Orange", 6),
			GameColorPalette.get_color("Orange", 2), true),
			GameColorPalette.get_color("Orange", 10),
			"teal dies on Chivalric's Orange 6 (1.02:1) — bleaches to Orange 10")


func test_blast_and_friendly_schemes_are_the_loud_exceptions() -> void:
	var fireball := _make_move()
	fireball.attack_range = 3
	fireball.area = AreaShape.picture_from("diamond(1)")
	var blast_chip := _make_chip_button(fireball)
	assert_eq(blast_chip._scheme_glyph.area, fireball.area, "the glyph draws the move's picture")
	assert_eq(blast_chip._range_label.text, "1-3")
	var heal := _make_move()
	heal.target_type = Enums.TargetType.ALLY
	var heal_chip := _make_chip_button(heal)
	assert_eq(heal_chip._scheme_glyph.glyph_color, GameColors.SCHEME_FRIENDLY,
			"ally/self targets recolor the glyph — faction is the color axis")
	assert_eq((heal_chip._chip.material as ShaderMaterial)
			.get_shader_parameter("empty_ink_color"), GameColors.SCHEME_FRIENDLY,
			"the shader ink keeps the teal family — faction survives the contrast cut")


func test_range_never_sits_beside_uses() -> void:
	var chip_button := _make_chip_button(_make_move())
	# Labels ride margin seats, so row order is the seats' order.
	assert_true(chip_button._uses_label.get_parent().get_index()
			- chip_button._range_label.get_parent().get_index() >= 2,
			"the spacer between range and uses is a DECISION (Lawrence 2026-07-19):"
			+ " two number pairs side by side misread")


func test_labels_sit_on_the_prefab_optical_margin() -> void:
	var chip_button := _make_chip_button(_make_move())
	for label: Label in [chip_button._name_label, chip_button._range_label,
			chip_button._uses_label]:
		var seat := label.get_parent() as MarginContainer
		assert_not_null(seat, "every chip text label rides a margin seat")
		assert_eq(seat.get_theme_constant("margin_top"),
				MoveChipButton.TEXT_TOP_MARGIN,
				"same 2px optical top margin as the GlowLabel prefab (ui_text.tscn)")


func test_name_column_is_fixed_so_data_columns_align() -> void:
	var move := _make_move()
	move.move_name = "An Extremely Long Move Name"
	var chip_button := _make_chip_button(move)
	chip_button.custom_minimum_size = Vector2(120, 14)
	assert_eq(chip_button._name_label.text_overrun_behavior,
			TextServer.OVERRUN_TRIM_CHAR,
			"trim, not clip_text — scissor clipping also cut the glow halo")
	assert_eq(chip_button._name_label.custom_minimum_size.x,
			MoveChipButton.NAME_COLUMN_WIDTH)
	await wait_process_frames(2)
	assert_eq(chip_button._name_label.size.x, MoveChipButton.NAME_COLUMN_WIDTH,
			"long names must not push the scheme/range columns")


func test_numbers_wear_the_names_font_scheme() -> void:
	var chip_button := _make_chip_button(_make_move())
	var uses_glow := chip_button._uses_label.material as ShaderMaterial
	assert_not_null(uses_glow, "uses carries the glyph halo, same as the name")
	assert_not_null(chip_button._range_label.material as ShaderMaterial,
			"range carries it too — one font family across the chip")
	# Text wears the ELEMENT's designed pairing — default white was unreadable
	# on some bodies (RQD 2026-07-19); numbers take the same pair as the name.
	assert_eq(uses_glow.get_shader_parameter("glow_color"),
			GameColors.get_move_chip_glow_color(Enums.ElementalType.FIRE))
	assert_eq(chip_button._uses_label.get_theme_color("font_color"),
			GameColors.get_move_chip_font_color(Enums.ElementalType.FIRE))
	assert_eq(chip_button._name_label.get_theme_color("font_color"),
			GameColors.get_move_chip_font_color(Enums.ElementalType.FIRE),
			"name and numbers share one per-element scheme")
	var depleted := _make_chip_button(_make_move(0, 4))
	assert_null(depleted._uses_label.material, "the dark tier kills the halo")
	assert_eq(depleted._uses_label.get_theme_color("font_color"),
			GameColors.INTERACTIVE_TEXT_DISABLED)


func test_range_wears_the_mini_font() -> void:
	var chip_button := _make_chip_button(_make_move())
	assert_true(chip_button._range_label.has_theme_font_override("font"),
			"range digits in the 5px annotation font (trial 2026-07-19)")
	assert_eq(chip_button._range_label.get_theme_font_size("font_size"), 5)
	assert_eq(chip_button._range_label.vertical_alignment,
			VERTICAL_ALIGNMENT_BOTTOM,
			"5-in-8 centering lands on half-pixels — bottom edge is the integer seat")


func test_disabled_tier_greys_the_scheme_glyph() -> void:
	var chip_button := _make_chip_button(_make_move(0, 4))
	assert_eq(chip_button._scheme_glyph.glyph_color,
			GameColors.INTERACTIVE_TEXT_DISABLED,
			"the disabled tier owns ALL of the grey-out, scheme glyph included")
	var chip_material := chip_button._chip.material as ShaderMaterial
	assert_eq(chip_material.get_shader_parameter("fill_ink_color"),
			GameColors.INTERACTIVE_TEXT_DISABLED,
			"the shader ink follows the tier — no contrast cut for dead moves")
	assert_eq(chip_material.get_shader_parameter("empty_ink_color"),
			GameColors.INTERACTIVE_TEXT_DISABLED)


func test_backlight_lift_stays_on_the_element_ramp() -> void:
	var chip_button := _make_chip_button(_make_move())
	chip_button._backlight_level = 1.0
	chip_button._redraw_chrome()
	assert_eq(chip_button._chip.fill_color, GameColorPalette.get_color("PoppyRed", 6),
			"full lift = exactly one step up the artist's ramp — lerp-toward-white read as 'off'")
	assert_eq(chip_button._chip.empty_color, GameColorPalette.get_color("PoppyRed", 3),
			"empty climbs its own step of the same ramp")


func test_ramp_table_refactor_preserved_the_shipped_colors() -> void:
	assert_eq(GameColors.get_move_chip_foreground(Enums.ElementalType.FIRE),
			GameColorPalette.get_color("PoppyRed", 5))
	assert_eq(GameColors.get_move_chip_background(Enums.ElementalType.COLD),
			GameColorPalette.get_color("Azure", 1))
	assert_eq(GameColors.get_move_chip_foreground(Enums.ElementalType.NONE),
			GameColorPalette.get_color("Gray", 5), "fallback row survived too")


func test_setup_is_rerunnable_the_disabled_tier_resets() -> void:
	# Panels (unit preview) reuse chips across units/refreshes.
	var chip_button := _make_chip_button(_make_move(0, 4))
	assert_true(chip_button.disabled, "starts depleted")
	chip_button.setup(_make_move(3, 5))
	assert_false(chip_button.disabled, "healthy re-setup lifts the tier")
	assert_eq(chip_button.disabled_reason, "")
	assert_not_null(chip_button._name_label.material, "the name glow returns")
	assert_eq(chip_button._chip.fill_color,
			GameColors.get_move_chip_foreground(Enums.ElementalType.FIRE),
			"element skin restored from the grey pair")


func test_field_set_knobs_hide_data_columns() -> void:
	# "Field sets per venue" (RQD 2026-07-19): identity-only selectors for
	# the detail panel, identity + uses for the preview readout.
	var chip_button := MoveChipButton.new()
	chip_button.show_scheme_and_range = false
	chip_button.show_uses = false
	add_child_autofree(chip_button)
	# Outside a container, min size alone never sizes the chip — set it.
	chip_button.size = Vector2(120, 14)
	var long_named := _make_move()
	long_named.move_name = "Uppercut"
	chip_button.prefer_full_name = true
	chip_button.setup(long_named)
	assert_false(chip_button._scheme_glyph.visible)
	assert_false(chip_button._range_label.visible)
	assert_false(chip_button._uses_label.visible)
	assert_true(chip_button._name_label.visible, "identity always shows")
	await wait_process_frames(2)
	assert_gt(chip_button._name_label.size.x, MoveChipButton.NAME_COLUMN_WIDTH,
			"identity-only: the name takes the row instead of truncating"
			+ " (RQD 2026-07-19, 'Uppercut')")
	assert_false((chip_button._chip.material as ShaderMaterial)
			.get_shader_parameter("scheme_shadow_enabled"),
			"no glyph, no shadow")


func test_scheme_shadow_is_the_body_pushed_down_its_ramp() -> void:
	# Lawrence 2026-07-20: the glyph's shadow is never a black overlay — it's
	# whatever body color it occludes, pushed down its own ramp, split per
	# pixel across the usage boundary by the chip shader itself. Depth matched
	# to the HTML mockup's pop (~x0.3 luminance) 2026-07-26: ramp steps aren't
	# perceptually uniform, so the bright fill drops TWO steps while the dark
	# empty drops ONE — both land at ~30% of their body.
	var chip_button := _make_chip_button(_make_move())
	assert_null(chip_button._scheme_glyph.material,
			"the outline experiment retired — the shader shadow replaces it")
	var chip_material := chip_button._chip.material as ShaderMaterial
	assert_true(chip_material.get_shader_parameter("scheme_shadow_enabled"))
	assert_eq(chip_material.get_shader_parameter("fill_shadow_color"),
			GameColorPalette.get_color("PoppyRed", 3),
			"fill shadow = two steps below the fill (PoppyRed 5 -> 3, ~x0.24)")
	assert_eq(chip_material.get_shader_parameter("empty_shadow_color"),
			GameColorPalette.get_color("PoppyRed", 1),
			"empty shadow = one step below the empty (PoppyRed 2 -> 1, ~x0.30)")
	chip_button._backlight_level = 1.0
	chip_button._redraw_chrome()
	assert_eq(chip_material.get_shader_parameter("fill_shadow_color"),
			GameColorPalette.get_color("PoppyRed", 4),
			"the shadow rides the backlight lift with the body")
	assert_eq(TargetSchemeGlyph.shape_texture(PackedStringArray()).get_size(), Vector2(12, 12),
			"shadow mask = the glyph's own shape texture (1px pad)")


func test_shadow_depth_column_and_the_ramp_bottom_clamp() -> void:
	# The per-ramp depth column: Gray's top end is denser than every other
	# ramp (one step from index 8 is only x0.75), so ROBO carries depth 3 to
	# reach the same ~30% luminance everyone else gets from 2.
	assert_eq(GameColors.get_move_chip_foreground_shadow(Enums.ElementalType.ROBO, 0.0),
			GameColorPalette.get_color("Gray", 5),
			"Robo fill shadow drops THREE (Gray 8 -> 5)")
	# OBSIDIAN's empty is already the ramp bottom (Blue 0, near-black): the
	# clamp makes its shadow equal its body — an invisible shadow on black is
	# correct, not a bug. You can't darken the void.
	assert_eq(GameColors.get_move_chip_background_shadow(Enums.ElementalType.OBSIDIAN, 0.0),
			GameColorPalette.get_color("Blue", 0),
			"off-the-bottom clamps to the ramp floor")
	assert_eq(GameColors.get_move_chip_background_shadow(Enums.ElementalType.OBSIDIAN, 0.0),
			GameColors.get_move_chip_background(Enums.ElementalType.OBSIDIAN),
			"...which IS Obsidian's empty body: the shadow vanishes into it")


func test_display_only_mode_removes_all_interactivity() -> void:
	var chip_button := _make_chip_button(_make_move())
	chip_button.make_display_only()
	assert_eq(chip_button.mouse_filter, Control.MOUSE_FILTER_IGNORE,
			"an unpressable chip must not hover — the lit contract stays honest")
	assert_eq(chip_button.focus_mode, Control.FOCUS_NONE)


func test_element_colors_come_from_the_palette_not_the_vocabulary() -> void:
	var chip_button := _make_chip_button(_make_move())
	assert_eq(chip_button._base_fill,
			GameColors.get_move_chip_foreground(Enums.ElementalType.FIRE),
			"body = element skin")
	assert_eq(chip_button.base_background, Color.TRANSPARENT,
			"no flat vocabulary background behind the chip")


# =============================================================================
# Hold-to-peek (ui-style-guide.md §14 "Detail tooltips", built 2026-07-21):
# one gesture verb on every input — HOLD to inspect, release to dismiss.
# =============================================================================

func _mouse_button(button: int, pressed: bool, emulated: bool = false) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = pressed
	if emulated:
		event.device = InputEvent.DEVICE_ID_EMULATION
	return event


func test_right_click_is_hold_to_peek() -> void:
	var chip_button := _make_chip_button(_make_move())
	assert_true(chip_button._handle_peek_input(_mouse_button(MOUSE_BUTTON_RIGHT, true)),
			"the peek consumes the right press")
	assert_true(MoveTooltip.is_open_for(chip_button), "hold right click = inspect")
	assert_true(chip_button._handle_peek_input(_mouse_button(MOUSE_BUTTON_RIGHT, false)))
	assert_false(MoveTooltip.is_open_for(chip_button),
			"release dismisses — hold is the verb, on every input")


func test_a_quick_right_click_never_opens_the_unit_sheet() -> void:
	var chip_button := _make_chip_button(_make_move())
	var recorder := UnitInfoRecorder.new()
	add_child_autofree(recorder)
	chip_button._handle_peek_input(_mouse_button(MOUSE_BUTTON_RIGHT, true))
	chip_button._handle_peek_input(_mouse_button(MOUSE_BUTTON_RIGHT, false))
	await get_tree().process_frame
	assert_eq(recorder.presses, 0, "a mouse has no tap meaning to pass on, unlike Y")


func test_the_mouse_peek_follows_its_binding() -> void:
	var bindings := InputMap.action_get_events(&"tooltip_peek")
	InputMap.action_erase_events(&"tooltip_peek")
	var middle := InputEventMouseButton.new()
	middle.button_index = MOUSE_BUTTON_MIDDLE
	InputMap.action_add_event(&"tooltip_peek", middle)
	var chip_button := _make_chip_button(_make_move())
	assert_false(chip_button._handle_peek_input(_mouse_button(MOUSE_BUTTON_RIGHT, true)),
			"right click rebound away: no longer the peek")
	chip_button._handle_peek_input(_mouse_button(MOUSE_BUTTON_MIDDLE, true))
	assert_true(MoveTooltip.is_open_for(chip_button), "the rebound button peeks")
	chip_button._handle_peek_input(_mouse_button(MOUSE_BUTTON_MIDDLE, false))
	InputMap.action_erase_events(&"tooltip_peek")
	for binding: InputEvent in bindings:
		InputMap.action_add_event(&"tooltip_peek", binding)


func test_touch_hold_matures_into_a_peek_and_swallows_the_release() -> void:
	var chip_button := _make_chip_button(_make_move())
	assert_false(chip_button._handle_peek_input(_mouse_button(MOUSE_BUTTON_LEFT, true, true)),
			"the touch press still presses — the chip gives feedback DURING the hold")
	assert_gte(chip_button._peek_hold_start_ms, 0, "the hold armed")
	await wait_seconds(0.3)
	assert_true(MoveTooltip.is_open_for(chip_button),
			"the hold matured past Settings.tooltip_hold_ms")
	assert_true(chip_button._handle_peek_input(_mouse_button(MOUSE_BUTTON_LEFT, false, true)),
			"the release is swallowed — peeking must never cast (the"
			+ " not-confuse-the-player rule)")
	assert_false(MoveTooltip.is_open_for(chip_button))


func test_real_mouse_left_hold_never_peeks() -> void:
	var chip_button := _make_chip_button(_make_move())
	chip_button._handle_peek_input(_mouse_button(MOUSE_BUTTON_LEFT, true))
	assert_eq(chip_button._peek_hold_start_ms, -1,
			"a desktop click has no tap/hold ambiguity — slow clicks stay clicks;"
			+ " right click is the mouse's peek verb")
	await wait_seconds(0.3)
	assert_false(MoveTooltip.is_open_for(chip_button))


func test_quick_tap_disarms_without_a_card() -> void:
	var chip_button := _make_chip_button(_make_move())
	chip_button._handle_peek_input(_mouse_button(MOUSE_BUTTON_LEFT, true, true))
	assert_false(chip_button._handle_peek_input(_mouse_button(MOUSE_BUTTON_LEFT, false, true)),
			"a release before the threshold isn't the peek's business — the tap taps")
	assert_eq(chip_button._peek_hold_start_ms, -1)
	await wait_seconds(0.3)
	assert_false(MoveTooltip.is_open_for(chip_button), "no card from a tap")


func _pad_y(pressed: bool) -> InputEventJoypadButton:
	var event := InputEventJoypadButton.new()
	event.button_index = JOY_BUTTON_Y
	event.pressed = pressed
	return event


## Counts unit_info presses that reach the tree: a tap's pass-on.
class UnitInfoRecorder extends Node:
	var presses: int = 0

	func _input(event: InputEvent) -> void:
		if event.is_action_pressed("unit_info"):
			presses += 1


func test_controller_hold_on_y_holds_the_card() -> void:
	var chip_button := _make_chip_button(_make_move())
	assert_true(chip_button._handle_peek_input(_pad_y(true)),
			"tooltip_peek (Y) reaches the focused chip through gui_input")
	assert_false(MoveTooltip.is_open_for(chip_button), "a press alone may still be a tap")
	await wait_seconds(0.3)
	assert_true(MoveTooltip.is_open_for(chip_button),
			"the hold matured past Settings.tooltip_hold_ms, the touch hold's length")
	assert_true(chip_button._handle_peek_input(_pad_y(false)))
	assert_false(MoveTooltip.is_open_for(chip_button), "release dismisses")


func test_controller_tap_on_y_stays_unit_info() -> void:
	var chip_button := _make_chip_button(_make_move())
	var recorder := UnitInfoRecorder.new()
	add_child_autofree(recorder)
	chip_button._handle_peek_input(_pad_y(true))
	assert_true(chip_button._handle_peek_input(_pad_y(false)), "the tap is the chip's to pass on")
	await get_tree().process_frame
	assert_false(MoveTooltip.is_open_for(chip_button), "no card from a tap")
	assert_eq(recorder.presses, 1, "Y's other meaning went back out as unit_info")


func test_peek_disabled_venue_is_inert() -> void:
	var chip_button := MoveChipButton.new()
	chip_button.peek_enabled = false
	add_child_autofree(chip_button)
	chip_button.setup(_make_move())
	assert_false(chip_button._handle_peek_input(_mouse_button(MOUSE_BUTTON_RIGHT, true)),
			"no-op venue (unit detail): the pane beside the chip IS the card")
	assert_false(MoveTooltip.is_open_for(chip_button))


func test_depleted_chip_still_peeks() -> void:
	var chip_button := _make_chip_button(_make_move(0, 4))
	assert_true(chip_button.disabled)
	chip_button._handle_peek_input(_mouse_button(MOUSE_BUTTON_RIGHT, true))
	assert_true(MoveTooltip.is_open_for(chip_button),
			"a depleted move's spec sheet is exactly what a player wants to read;"
			+ " the quick tap still denies")


func test_hiding_the_chip_takes_the_card_down() -> void:
	var chip_button := _make_chip_button(_make_move())
	chip_button._handle_peek_input(_mouse_button(MOUSE_BUTTON_RIGHT, true))
	assert_true(MoveTooltip.is_open_for(chip_button))
	chip_button.hide()
	assert_false(MoveTooltip.is_open_for(chip_button),
			"a menu closing via visible=false must not leave a floating card")


func test_resetup_closes_a_stale_card() -> void:
	var chip_button := _make_chip_button(_make_move())
	chip_button._handle_peek_input(_mouse_button(MOUSE_BUTTON_RIGHT, true))
	chip_button.setup(_make_move(1, 5))
	assert_false(MoveTooltip.is_open_for(chip_button),
			"re-setup means new data — an open card would show stale numbers")


func test_chip_clips_content_never_chrome() -> void:
	# RQD bug 2026-07-31 ("no brackets on the move chips" — the badge said
	# AMP): clip_contents on the BUTTON swallowed the §14 brackets, which
	# draw 2-3px outside the rect. Backlight and orbit sit inside the rect,
	# so only the cursor vanished — on every chip, in every menu, since the
	# chip was born. The no-spill contract (2026-07-19) now lives on a
	# content wrapper; the button's own canvas must stay unclipped.
	var chip_button := _make_chip_button(_make_move())
	assert_false(chip_button.clip_contents,
			"the button never clips — its chrome draws outside the rect")
	assert_not_null(chip_button._content_clipper, "the no-spill contract still holds...")
	assert_true(chip_button._content_clipper.clip_contents,
			"...on the wrapper that owns the body and data row")
	assert_eq(chip_button._chip.get_parent(), chip_button._content_clipper,
			"chip body is clipped content")
	assert_true(chip_button._chrome_front.get_parent() == chip_button,
			"front chrome (brackets/rings/flash) stays a direct, unclipped child")


# =============================================================================
# DISPLAY MODE — the washed tier (RQD 2026-08-11)
# =============================================================================

func test_display_chips_wear_the_washed_tier() -> void:
	# Playtest: display chips were pixel-identical to clickable ones, so new
	# players clicked them. Washed = fill one step DOWN the element's own ramp
	# (the backlight mechanism in reverse — always an artist-picked color) and
	# the border at the STATIC tier.
	var chip_button := MoveChipButton.new()
	add_child_autofree(chip_button)
	chip_button.make_display_only()
	chip_button.setup(_make_move())
	assert_eq(chip_button._chip.fill_color,
			GameColors.get_move_chip_foreground_washed(Enums.ElementalType.FIRE),
			"washed fill — visibly below the pressable body")
	assert_eq(chip_button._chip.border_color, GameColors.STATIC_BORDER,
			"static border — furniture, not a promise")


func test_interactive_chips_keep_the_lit_body() -> void:
	var chip_button := _make_chip_button(_make_move())
	assert_eq(chip_button._chip.fill_color,
			GameColors.get_move_chip_foreground(Enums.ElementalType.FIRE),
			"a pressable chip keeps the full-brightness body")
	assert_ne(chip_button._chip.border_color, GameColors.STATIC_BORDER)


func test_disabled_outranks_display() -> void:
	# A depleted chip in a display venue keeps the darker disabled tier —
	# two inert tiers, and the darker one carries the stronger message.
	var chip_button := MoveChipButton.new()
	add_child_autofree(chip_button)
	chip_button.make_display_only()
	chip_button.setup(_make_move(0, 5))
	assert_eq(chip_button._chip.border_color, GameColors.INTERACTIVE_BORDER_DISABLED)
	assert_ne(chip_button._chip.fill_color,
			GameColors.get_move_chip_foreground_washed(Enums.ElementalType.FIRE))


func test_make_display_only_washes_live_when_called_after_setup() -> void:
	var chip_button := _make_chip_button(_make_move())
	chip_button.make_display_only()
	assert_eq(chip_button._chip.fill_color,
			GameColors.get_move_chip_foreground_washed(Enums.ElementalType.FIRE),
			"call order can't leave a display chip lit")
	assert_eq(chip_button._chip.border_color, GameColors.STATIC_BORDER)


func test_the_washed_color_is_on_the_element_ramp() -> void:
	# One step down PoppyRed's chip foreground (index 5 -> 4) — never a lerp
	# toward gray, so the element identity stays palette-authored.
	assert_eq(GameColors.get_move_chip_foreground_washed(Enums.ElementalType.FIRE),
			GameColorPalette.get_color("PoppyRed", 4))
	assert_eq(GameColors.STATIC_BORDER, GameColorPalette.get_color("Gray", 5),
			"static tier: above disabled (Gray 4), below the chip rest border (Gray 7)")
