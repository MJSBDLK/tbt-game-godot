## A Control that reserves space inside a pixel-art UI panel for an HD texture
## (typically a character line-art portrait) rendered at native window
## resolution by the HD overlay layer.
##
## How it works:
##   - This slot lives in HUDViewport (640×360 design canvas). It contributes
##     to layout exactly like an empty Control of its size.
##   - On _ready, it asks SceneRouter for the root-level HDLayer CanvasLayer
##     and spawns a mirror TextureRect there.
##   - Every time this slot moves or resizes (or its texture changes, or the
##     window is resized), the mirror is updated to overlay the art's rect
##     inside the slot's on-screen rectangle: fitted to the art's own aspect,
##     standing on the slot's bottom edge (`art_rect_in`). HUD lives at
##     640×360; HDLayer renders in native pixels — so
##     we project through HUDDisplay's on-screen rect (position + integer
##     scale) to compute the mirror's native-pixel rect. See `_native_rect_for_slot()`.
##   - The pixel-side slot stays invisible by default; only the HD mirror is
##     rendered. The slot reappears as a magenta debug rect when
##     `show_debug_rect` is enabled in the inspector.
##
## While a dialogue stage holds the screen (stage_up), only the stage's own
## figures show: any other HD art would draw over the stage's box, since HDLayer
## sits above the whole HUD.
##
## Why a mirror instead of just putting the TextureRect in HDLayer directly:
## by tracking a pixel-UI slot, the HD portrait participates in normal Container
## layout, theme spacing, panel scrolling, animations, and tween transforms —
## so authors compose UI as they always have and the HD asset "just follows."
class_name HDPortraitSlot
extends Control


## Every slot, so a stage going up or down reaches them all.
const GROUP: StringName = &"hd_portrait_slots"

## A dialogue stage holds the screen: only slots `on_stage` show.
static var stage_up: bool = false


## The HD texture (e.g. a line-art portrait) to render at native resolution
## above this slot's rectangle. Setting null hides the mirror.
@export var hd_texture: Texture2D = null:
	set(value):
		hd_texture = value
		_refresh_mirror_texture()

## Bilinear with mipmaps is the right default for HD art being downscaled
## from a much larger source. The mirror's filter is what determines whether
## the texture rasterises crisply or fuzzily at native res.
@export var texture_filter_override: CanvasItem.TextureFilter = \
		CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS:
	set(value):
		texture_filter_override = value
		if _mirror != null:
			_mirror.texture_filter = value

## When true, the slot draws a translucent magenta rectangle in its own pixel-UI
## space so you can confirm placement during layout work. The HD mirror is
## unaffected.
@export var show_debug_rect: bool = false:
	set(value):
		show_debug_rect = value
		queue_redraw()

## Optional ShaderMaterial applied to the HD mirror itself — directly tints
## the line art's pixels. When null, the mirror renders the line art with no
## shader. Use this only when you want the shader to be clipped to the line
## art's silhouette (it will).
@export var projection_material: ShaderMaterial = null:
	set(value):
		projection_material = value
		# Route through _apply_effects_state so a reassignment (e.g. a portrait
		# rebinding via character_portrait) can't smuggle the tracking shader
		# back onto the mirror while effects are toggled off.
		if _mirror != null and is_instance_valid(_mirror):
			_apply_effects_state()

## Optional ShaderMaterial applied to a SEPARATE overlay ColorRect drawn in
## HDLayer above the mirror — covers the full slot rect uniformly, so the
## shader runs on every pixel of the portrait area (both opaque and
## transparent line-art regions). This is the right slot for "glass surface
## over the portrait" effects. The overlay's base color is `overlay_color`.
@export var overlay_material: ShaderMaterial = null:
	set(value):
		overlay_material = value
		if _overlay != null:
			_overlay.material = value
		elif value != null:
			_ensure_overlay()

## Base color of the overlay ColorRect. The shader sees this as `COLOR`, so
## use a semi-transparent dark tone (alpha ≲ 0.3) — the alpha lets the line
## art behind show through, and the shader can mix/tint from there.
@export var overlay_color: Color = Color(0.1, 0.1, 0.1, 0.3):
	set(value):
		overlay_color = value
		if _overlay != null:
			_overlay.color = value


## A tint on the art itself: the dialogue stage dims whoever is listening.
@export var art_modulate: Color = Color.WHITE:
	set(value):
		art_modulate = value
		if _mirror != null and is_instance_valid(_mirror):
			_mirror.modulate = value

## Draws the art mirrored left to right: the dialogue stage turns a figure to
## face the other way.
@export var flip_h: bool = false:
	set(value):
		flip_h = value
		if _mirror != null and is_instance_valid(_mirror):
			_mirror.flip_h = value

## The art is cut off at this control's rect. Set before the slot enters the
## tree. The dialogue stage's figures slide up from behind its box this way:
## HD art draws over the pixel UI, so nothing else can hide them.
var clip_to: Control = null

## A dialogue stage's own figure: it shows while the stage is up.
var on_stage: bool = false


var _mirror: TextureRect = null
# The mirror's parent in HDLayer when `clip_to` is set: it does the cutting.
var _clipper: Control = null
# Cached so we know to free the right mirror on scene change even if SceneRouter's
# hd_layer reference somehow shifts mid-session.
var _mirror_parent: CanvasLayer = null
# Overlay ColorRect drawn above the mirror in HDLayer. Created on demand
# when `overlay_material` is set so slots that don't need an overlay don't
# pay for an extra node.
var _overlay: ColorRect = null


func _ready() -> void:
	# Receive left-clicks to toggle the debug portrait-effects bypass
	# (gated by DebugConfig.cheats_enabled). MOUSE_FILTER_PASS lets the
	# click also propagate to the portrait's parent in case other UI
	# wants it (e.g. opening unit detail panel) — we don't consume it.
	mouse_filter = Control.MOUSE_FILTER_PASS
	gui_input.connect(_on_gui_input)
	# Live-react to either input that gates the effects: the dev bypass flag
	# (left-click cheat) and the player-facing Settings toggle (Options → Portrait
	# FX). Both re-apply through the same path, keeping every slot in sync.
	DebugConfig.debug_portrait_effects_changed.connect(_apply_effects_state)
	Settings.changed.connect(_apply_effects_state)

	# `item_rect_changed` covers position/size changes on this slot itself
	# (theme reflow, anchor recalculation, container layout, etc.).
	item_rect_changed.connect(_sync_mirror_geometry)
	# But it does NOT fire when an ancestor's transform changes (e.g. when
	# UIManager flips _left_panel's anchors to slide the preview panel to
	# the other side of the screen). The slot's `global_position` shifts,
	# but its own local rect doesn't, so item_rect_changed stays silent and
	# the mirror gets stuck at its previous screen-space location.
	# Opting into transform notifications fixes that — NOTIFICATION_TRANSFORM_CHANGED
	# fires whenever the global transform changes, including via ancestor moves.
	set_notify_transform(true)
	visibility_changed.connect(_sync_mirror_visibility)
	tree_exiting.connect(_destroy_mirror)
	add_to_group(GROUP)
	_ensure_mirror()
	_sync_mirror_geometry()
	_sync_mirror_visibility()
	# Honor the current effects state (Settings + debug bypass) on first paint.
	_apply_effects_state()


func _on_gui_input(event: InputEvent) -> void:
	if not DebugConfig.cheats_enabled:
		return
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			DebugConfig.debug_portrait_effects_disabled = \
					not DebugConfig.debug_portrait_effects_disabled
			DebugConfig.debug_portrait_effects_changed.emit()


## True when the HD portrait shaders should be skipped — either the player
## turned them off in Options (Settings.portrait_effects_enabled) or a dev
## left-clicked to bypass them (DebugConfig, session-only override).
func _effects_disabled() -> bool:
	return not Settings.portrait_effects_enabled or DebugConfig.debug_portrait_effects_disabled


## Applies the current effects state to this slot's mirror + overlay. When
## effects are disabled:
##   • Mirror's material is cleared (no tracking shader) so the line art
##     renders untouched.
##   • Overlay is hidden so its glass-effect ColorRect doesn't composite
##     over the line art at all.
## When effects are re-enabled, the original materials and visibility are
## restored from the slot's exports (which are untouched by this method).
func _apply_effects_state() -> void:
	var disabled: bool = _effects_disabled()
	if _mirror != null and is_instance_valid(_mirror):
		_mirror.material = null if disabled else projection_material
	if _overlay != null and is_instance_valid(_overlay):
		_overlay.visible = not disabled and _shows()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED:
		_sync_mirror_geometry()


func _draw() -> void:
	if show_debug_rect:
		draw_rect(Rect2(Vector2.ZERO, size), Color(1.0, 0.0, 1.0, 0.25), true)


func _ensure_mirror() -> void:
	if _mirror != null and is_instance_valid(_mirror):
		return
	var hd_layer: CanvasLayer = SceneRouter.get_hd_layer()
	if hd_layer == null:
		# GameRoot hasn't registered yet (the first scene's _ready can run
		# before GameRoot wires SceneRouter; headless tests never wire it).
		# Wait for the registration signal. This used to call_deferred itself:
		# a deferred call that re-defers runs again inside the SAME flush, so
		# with no HDLayer ever coming it spun until "Message queue out of
		# memory" and crashed the test runner (found 2026-09-07 when the
		# combat scene bound HD portraits under GUT).
		_wait_for_game_root()
		return
	_mirror_parent = hd_layer
	_mirror = TextureRect.new()
	_mirror.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mirror.texture_filter = texture_filter_override
	# The slot hands the mirror a rect already at the art's aspect
	# (art_rect_in), so plain SCALE never squashes and never letterboxes.
	_mirror.stretch_mode = TextureRect.STRETCH_SCALE
	# Without EXPAND_IGNORE_SIZE, TextureRect's minimum_size is the texture's
	# native pixel size — a 3024×4032 line art would clamp the mirror to the
	# whole HD texture even when we explicitly assign `size = (37, 37)`. The
	# slot's job is to dictate the rect; the texture must obey, not the other
	# way around.
	_mirror.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_mirror.texture = hd_texture
	_mirror.modulate = art_modulate
	_mirror.flip_h = flip_h
	# Respect the effects toggle: a mirror (re)created while effects are off must
	# start without the tracking shader. _apply_effects_state at the end of
	# _ready also covers this, but a deferred/standalone _ensure_mirror might run
	# after that, so set the correct material up front.
	_mirror.material = null if _effects_disabled() else projection_material
	if clip_to != null:
		_clipper = Control.new()
		_clipper.clip_contents = true
		_clipper.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hd_layer.add_child(_clipper)
		_clipper.add_child(_mirror)
		clip_to.item_rect_changed.connect(_sync_mirror_geometry)
	else:
		hd_layer.add_child(_mirror)
	# When the window resizes, HUDDisplay's on-screen position + integer scale
	# change. The slot's local rect doesn't move (it's in HUDViewport's fixed
	# 640×360 canvas), so NOTIFICATION_TRANSFORM_CHANGED won't fire — listen to
	# HUDDisplay.resized directly.
	var hud_display: TextureRect = SceneRouter.get_hud_display()
	if hud_display != null and not hud_display.item_rect_changed.is_connected(_sync_mirror_geometry):
		hud_display.item_rect_changed.connect(_sync_mirror_geometry)
	# Overlay (if configured) gets added AFTER the mirror so it draws on top
	# of the line art. Order matters — HDLayer renders its children in tree
	# order, so the overlay needs to come second.
	_ensure_overlay()
	_sync_mirror_geometry()
	_sync_mirror_visibility()




func _ensure_overlay() -> void:
	if overlay_material == null:
		return
	if _overlay != null and is_instance_valid(_overlay):
		return
	var hd_layer: CanvasLayer = SceneRouter.get_hd_layer()
	if hd_layer == null:
		# Same wait as _ensure_mirror — the registration handler builds both.
		_wait_for_game_root()
		return
	_overlay = ColorRect.new()
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.color = overlay_color
	_overlay.material = overlay_material
	hd_layer.add_child(_overlay)
	_sync_overlay_geometry()
	_sync_mirror_visibility()


## One connection per slot, however many callers asked; a slot that left the
## tree before registration builds nothing.
func _wait_for_game_root() -> void:
	if not SceneRouter.game_root_registered.is_connected(_on_game_root_registered):
		SceneRouter.game_root_registered.connect(_on_game_root_registered, CONNECT_ONE_SHOT)


func _on_game_root_registered() -> void:
	if not is_inside_tree():
		return
	_ensure_mirror()  # builds the overlay too, in draw order
	_apply_effects_state()


func _sync_mirror_geometry() -> void:
	# The slot lives in HUDViewport's 640×360 design canvas; the mirror lives
	# in HDLayer at the root viewport's native pixel resolution. Project the
	# slot's HUD-space rect through HUDDisplay (which gives us the on-screen
	# origin + integer scale) into native pixels.
	var rect: Rect2 = _native_rect_for_slot()
	if _mirror != null and is_instance_valid(_mirror):
		var art_rect: Rect2 = art_rect_in(rect)
		if _clipper != null and is_instance_valid(clip_to):
			var window: Rect2 = _native_rect_of(clip_to)
			_clipper.position = window.position
			_clipper.size = window.size
			art_rect.position -= window.position
		_mirror.position = art_rect.position
		_mirror.size = art_rect.size
	_sync_overlay_geometry()


func _sync_overlay_geometry() -> void:
	if _overlay == null or not is_instance_valid(_overlay):
		return
	var rect: Rect2 = _native_rect_for_slot()
	_overlay.position = rect.position
	_overlay.size = rect.size


func _native_rect_for_slot() -> Rect2:
	return _native_rect_of(self)


## A HUD control's rect in the root viewport's native pixels.
static func _native_rect_of(control: Control) -> Rect2:
	var hud_display: TextureRect = SceneRouter.get_hud_display()
	if hud_display == null:
		return Rect2(control.global_position, control.size)
	var scale_factor: float = float(SceneRouter.get_hud_scale())
	var native_pos: Vector2 = hud_display.position + control.global_position * scale_factor
	var native_size: Vector2 = control.size * scale_factor
	return Rect2(native_pos, native_size)


## Where the art lands inside a slot rect: fitted to its own aspect, never
## squashed, centered horizontally, standing on the slot's bottom edge. A
## square crop in a square box fills it exactly; a crop that disagrees with
## its box leaves headroom above instead of floating mid-frame with a band
## underneath. The glass overlay still covers the whole slot. No texture →
## the whole rect.
func art_rect_in(slot_rect: Rect2) -> Rect2:
	if hd_texture == null or hd_texture.get_height() <= 0:
		return slot_rect
	var aspect: float = float(hd_texture.get_width()) / float(hd_texture.get_height())
	var fitted: Rect2 = portrait_rect_in_area(slot_rect.size, aspect)
	return Rect2(slot_rect.position + fitted.position, fitted.size)


## The fit rule, pure: the largest rect of `aspect` that fits `area_size`,
## bottom-centered and pixel-snapped (fractional rects shimmer in the pixel
## viewport). The crew file frames its ring around this same rect.
static func portrait_rect_in_area(area_size: Vector2, aspect: float) -> Rect2:
	if area_size.x <= 0.0 or area_size.y <= 0.0 or aspect <= 0.0:
		return Rect2()
	var drawn_width: float
	var drawn_height: float
	if area_size.x / area_size.y > aspect:
		# The area is wider than the art: height fills, width follows.
		drawn_height = roundf(area_size.y)
		drawn_width = roundf(drawn_height * aspect)
	else:
		drawn_width = roundf(area_size.x)
		drawn_height = roundf(drawn_width / aspect)
	return Rect2(floorf((area_size.x - drawn_width) / 2.0),
			area_size.y - drawn_height, drawn_width, drawn_height)


## A stage going up hides every slot not on it; going down shows them again.
static func set_stage_up(tree: SceneTree, up: bool) -> void:
	stage_up = up
	tree.call_group(GROUP, "_sync_mirror_visibility")


func _shows() -> bool:
	return is_visible_in_tree() and (on_stage or not stage_up)


func _sync_mirror_visibility() -> void:
	var shows: bool = _shows()
	if _mirror != null and is_instance_valid(_mirror):
		_mirror.visible = shows
	if _overlay != null and is_instance_valid(_overlay):
		# Honor the effects state here too — when effects are disabled, the
		# overlay stays hidden regardless of slot visibility.
		_overlay.visible = shows and not _effects_disabled()


func _refresh_mirror_texture() -> void:
	if _mirror == null or not is_instance_valid(_mirror):
		return
	_mirror.texture = hd_texture
	# A new texture can mean a new aspect; the rect follows it.
	_sync_mirror_geometry()


func _destroy_mirror() -> void:
	if _mirror != null and is_instance_valid(_mirror):
		_mirror.queue_free()
	if _clipper != null and is_instance_valid(_clipper):
		_clipper.queue_free()
	_clipper = null
	if _overlay != null and is_instance_valid(_overlay):
		_overlay.queue_free()
	_mirror = null
	_overlay = null
	_mirror_parent = null
