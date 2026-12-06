## The UNIT SHEET — middle column of Manage Units ([.claude/intermission.md]
## §3b, §3e). The selected unit's STATE, where every editable thing is a slot:
## ident, XP row, the stat block, move slots, passive slots, injury chips.
##
## The sheet never scrolls away and never changes shape. Clicking a slot
## SELECTS it (emitting `slot_selected` so the workbench can open the matching
## lane); clicking the open slot again deselects back to the unit summary.
## Injury selection deliberately does NOT survive switching units — injuries
## are personal; move/passive/stat selection does, so comparing loadouts
## across the squad is one click per unit (§3b).
##
## STAT ROWS (§3e, Radiant Dawn order): LABEL · GAUGE · NUMBER+tally · [−][+].
## The gauge is the shared StatCapBar (class track / global max). The number is
## the EFFECTIVE stat with the allocation tally riding it as `+` suffixes —
## `24++` says both what you have and how much of it you bought, which is what
## lets [−] exist: without the tally there's no telling refundable points from
## growth rolls. The [+]/[−] live HERE, on the row, so allocating never
## requires the workbench (§3d) — the workbench explains, the row changes.
## Hovering an enabled [+]/[−] previews the press on the number (`15→17`, in
## the StatUp gold) and its tooltip says why a point can round to nothing;
## hovering the row gives the StatBreakdown lines behind the number. Touch
## has no hover, so there the preview is a HOLD (Settings.tooltip_hold_ms)
## that never spends — the move chips' peek rule.
##
## The XP row is display-only until slice 4 wires the bEXP lane into it.
class_name UnitSheet
extends PanelContainer


## A slot was selected (kind: "move" / "passive" / "stat" / "injury", key:
## slot index, stat property name, or injury index) — or deselected
## (kind "none"). The workbench is downstream of this signal.
signal slot_selected(kind: String, key: Variant)
## The sheet mutated the character (StatUp allocation). Rail badges and any
## open workbench lane want a refresh; the hub's save latch wants re-arming.
signal changed
## The XP row was clicked (slice 4, RQD 2026-08-11): the player wants the
## bEXP spend view — the screen swaps this sheet for the BexpSpendPanel.
signal bexp_requested


## Display order + labels, the same convention StatFingerprint and the summary
## abbreviations teach. One row each, single column.
const STAT_ROWS: Array = [
	["max_hp", "HP"], ["strength", "STR"], ["special", "SPC"], ["skill", "SKL"],
	["agility", "AGL"], ["athleticism", "ATH"], ["defense", "DEF"], ["resistance", "RES"],
]

const MOVE_SLOT_COUNT: int = 4
## Four rows always; the ones past Learnset.passive_slots(level) (one through
## tier 1, two from the first promotion) render inert, so the grid's shape
## never changes as a unit grows.
const PASSIVE_SLOT_COUNT: int = 4
const CAP_BAR_HEIGHT: int = 3
const ICON_SIZE: int = 10
## Selection/hover chrome corner rounding, in px. 1px + antialiasing (RQD
## 2026-08-16): softens the selected border's corners without reading as a
## pill. Godot only feathers a StyleBoxFlat when it has rounded corners, so
## the radius is what switches the antialiasing on.
const SLOT_CORNER_RADIUS: int = 1
const ELEMENTAL_ICON_DIR: String = "res://art/sprites/ui/elemental_type_icons_10x10/"

## RQD's 9×9 [−]/[+] art (2026-08-10): a 1px outline ring + a 3px symbol,
## drawn in pure black so the UI tints it. Split at load into ring and symbol
## textures, because the two want different treatment — orthogonal glow on the
## SYMBOL, none on the ring (too tight; the halos would collide).
const ALLOC_ART_PATHS: Dictionary = {
	"−": "res://art/hud/minus_stat_hud_static.png",
	"+": "res://art/hud/plus_stat_hud_static.png",
}
static var _alloc_art_cache: Dictionary = {}


var _character: CharacterData = null
var _sel_kind: String = "none"
var _sel_key: Variant = null

var _stack: VBoxContainer = null


func _ready() -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = GameColors.HUD_PANEL_BACKGROUND
	style.border_color = GameColorPalette.get_color("Straw2", 3)
	style.set_border_width_all(1)
	add_theme_stylebox_override("panel", style)

	_stack = VBoxContainer.new()
	_stack.add_theme_constant_override("separation", 2)
	add_child(_stack)
	refresh()


# =============================================================================
# PURE COPY RULES
# =============================================================================

## `Spaceman · Lv 5` — the ident block's second line.
static func ident_sub_line(character: CharacterData) -> String:
	return "%s · Lv %d" % [
		Enums.get_class_display_name(character.current_class), character.level]


static func stat_label(stat_name: String) -> String:
	for entry: Array in STAT_ROWS:
		if entry[0] == stat_name:
			return entry[1]
	return stat_name


## Move.EMPTY is a real Move instance named "—" with move_id "empty", not a
## null — every slot-emptiness check has to go through here or the em-dash
## sentinel leaks into the UI as a move called "—".
static func is_empty_move(move: Move) -> bool:
	return move == null or move.move_id == "empty" or move.move_name == "" \
			or move.move_name == "—"


## The stat NUMBER's voice ladder — [body, glow]:
##   DANGER    effective below the unit's earned (base+growth) value — a
##             wound is showing, and that outranks even the cap story: a
##             capped-but-injured stat reading "maxed" would be a lie
##   AT_CAP    at the class ceiling — cap beats the modifier stories (Q4)
##   SECONDARY StatUps invested — the same pale-gold/violet pair the bar's
##             bonus segment wears, so "modified" is one voice everywhere (Q3)
##   PRIMARY   otherwise — it's just content
static func stat_number_voice(character: CharacterData, stat_name: String) -> Array:
	if int(character.get(stat_name)) < character.get_base_plus_growth(stat_name):
		return [GameColors.TEXT_DANGER, GameColors.TEXT_DANGER_GLOW]
	if character.is_at_stat_cap(stat_name):
		return [GameColors.TEXT_AT_CAP, GameColors.TEXT_AT_CAP_GLOW]
	if character.get_allocated_points(stat_name) > 0:
		return [GameColors.TEXT_SECONDARY, GameColors.TEXT_SECONDARY_GLOW]
	return [GameColors.TEXT_PRIMARY, GameColors.TEXT_PRIMARY_GLOW]


## `15→17`: the number the row would show after the press, for the [+]/[−]
## hover preview and their tooltips ("4+ computes to 4 and 15+ to 17 — if you
## don't know it's +10% this looks broken"). The arrow is
## a glyph drawn into UndeadPixelLight8 by tools/fonts/patch_pixel_glyphs.py.
static func preview_text(current_value: int, after_value: int) -> String:
	return "%d→%d" % [current_value, after_value]


## The EFFECTIVE stat if the allocation were `points` instead of what it is;
## everything else on the number (auras, statuses, injuries) rides along.
static func alloc_preview_value(character: CharacterData, stat_name: String, points: int) -> int:
	var level_value: int = character.get_base_plus_growth(stat_name)
	var clamped: int = clampi(points, 0, StatAllocation.PER_STAT_CAP)
	return int(character.get(stat_name)) \
			- StatAllocation.compute_delta(stat_name, level_value, character.get_allocated_points(stat_name)) \
			+ StatAllocation.compute_delta(stat_name, level_value, clamped)


## Tooltip for an enabled [+] (direction 1) or [−] (direction -1): the numbers
## in words, and when a spend rounds to nothing (the confusing case) which
## later point finally moves the number.
static func alloc_tooltip(character: CharacterData, stat_name: String, abbrev: String,
		direction: int) -> String:
	var points: int = character.get_allocated_points(stat_name)
	var current_value: int = int(character.get(stat_name))
	var after_value: int = alloc_preview_value(character, stat_name, points + direction)
	var pct: int = int(roundf(StatAllocation.PCT_PER_POINT * 100.0))
	var arrow: String = preview_text(current_value, after_value)
	if direction < 0:
		return "refund a StatUp: %s %s (−%d%%)" % [abbrev, arrow, pct]
	var line: String = "spend a StatUp: %s %s (+%d%%)" % [abbrev, arrow, pct]
	if after_value != current_value:
		return line
	for later: int in range(points + 2, StatAllocation.PER_STAT_CAP + 1):
		var later_value: int = alloc_preview_value(character, stat_name, later)
		if later_value != current_value:
			return line + " · rounds to nothing yet; point %d lifts it to %d" % [later, later_value]
	return line + " · rounds to nothing at this size"


## Width of `text_value` at the sheet's 8px font. Slot buttons keep their
## content in ANCHORED children, which contribute NOTHING to minimum-size
## math — so any self-sized clickable row measures its content with this and
## claims the width explicitly. The un-measured injury chip collapsed to a
## red border sliver with its name painting outside the button's rect
## (RQD 2026-08-11 — "only the red sliver on the left side is clickable").
static func text_width(text_value: String) -> float:
	if UIManager.font_8px == null:
		return 0.0
	return ceilf(UIManager.font_8px.get_string_size(
			text_value, HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x)


# =============================================================================
# PUBLIC API
# =============================================================================

func set_character(character: CharacterData) -> void:
	_character = character
	# Move/passive/stat selection survives a unit switch (compare loadouts in
	# one click per unit); an injury selection doesn't — it names a wound the
	# next unit doesn't have. Silent on purpose: the screen re-shows the
	# workbench lane deterministically after set_character, so an emit here
	# would race it with a half-updated screen.
	if _sel_kind == "injury":
		_sel_kind = "none"
		_sel_key = null
	refresh()


func get_selection_kind() -> String:
	return _sel_kind


func get_selection_key() -> Variant:
	return _sel_key


## Full rebuild. Cold path, small tree — rebuilding beats reconciling.
func refresh() -> void:
	if _stack == null:
		return
	for child: Node in _stack.get_children():
		child.queue_free()
	if _character == null:
		return
	_build_ident()
	_build_xp_row()
	_stack.add_child(_make_stats_header())
	for entry: Array in STAT_ROWS:
		_stack.add_child(_make_stat_row(str(entry[0]), str(entry[1])))
	_stack.add_child(_section_header("MOVES"))
	_build_move_grid()
	_stack.add_child(_section_header("PASSIVES"))
	_build_passive_grid()
	_stack.add_child(_section_header("INJURIES"))
	_build_injury_row()


# =============================================================================
# SELECTION
# =============================================================================

func _pick(kind: String, key: Variant) -> void:
	# Clicking the open slot again closes it back to the unit summary.
	if kind == _sel_kind and key == _sel_key:
		_set_selection("none", null)
	else:
		_set_selection(kind, key)
	refresh()


func _set_selection(kind: String, key: Variant) -> void:
	_sel_kind = kind
	_sel_key = key
	slot_selected.emit(_sel_kind, _sel_key)


func _is_selected(kind: String, key: Variant) -> bool:
	return _sel_kind == kind and _sel_key == key


# =============================================================================
# IDENT + XP
# =============================================================================

func _build_ident() -> void:
	var ident := HBoxContainer.new()
	ident.add_theme_constant_override("separation", 6)
	var margin := _margins(5, 5, 5, 0)
	margin.add_child(ident)
	_stack.add_child(margin)

	var portrait := TextureRect.new()
	portrait.texture = CharacterPortrait.get_sprite_crop_for(_character)
	portrait.custom_minimum_size = Vector2(32, 32)
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	ident.add_child(portrait)

	var who := VBoxContainer.new()
	who.add_theme_constant_override("separation", 1)
	who.alignment = BoxContainer.ALIGNMENT_CENTER
	ident.add_child(who)

	who.add_child(GlowLabel.styled(_character.character_name, UIManager.font_11px, 11,
			GameColors.TEXT_PRIMARY, GameColors.TEXT_PRIMARY_GLOW))
	who.add_child(dim_label(ident_sub_line(_character)))

	var type_row := HBoxContainer.new()
	type_row.add_theme_constant_override("separation", 2)
	add_type_icon(type_row, _character.primary_type)
	add_type_icon(type_row, _character.secondary_type)
	who.add_child(type_row)


## Display-only until slice 4: the current XP toward the next level. The
## fill and readout wear the INFO voice — the same gold as the pool in the
## top bar, which is the tell that this number is where bEXP will land. The
## track wears StatCapBar's track pair so every gauge on the screen shares
## one ground.
func _build_xp_row() -> void:
	# The whole row is a slot button (slice 4): clicking it asks the screen
	# for the bEXP spend view. Content stays anchored inside — width comes
	# from the sheet's column, so no measuring needed here.
	var slot := slot_button(false)
	slot.custom_minimum_size = Vector2(0, 14)
	slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slot.tooltip_text = "allocate bonus EXP"
	slot.pressed.connect(func() -> void: bexp_requested.emit())
	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 3
	row.offset_right = -3
	row.add_theme_constant_override("separation", 5)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.add_child(row)
	var margin := _margins(2, 2, 1, 1)
	margin.add_child(slot)
	_stack.add_child(margin)

	var key_label := dim_label("XP")
	key_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(key_label)

	var track := Control.new()
	track.custom_minimum_size = Vector2(0, 4)
	track.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	track.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	track.add_child(glow_bar(StatCapBar.COLOR_TRACK, StatCapBar.COLOR_TRACK_GLOW, 1.0))
	var xp_ratio: float = clampf(_character.experience / float(CharacterData.XP_PER_LEVEL), 0.0, 1.0)
	if xp_ratio > 0.0:
		track.add_child(glow_bar(GameColors.TEXT_INFO, GameColors.TEXT_INFO_GLOW, xp_ratio))
	row.add_child(track)

	var price := GlowLabel.styled("%d/%d" % [_character.experience, CharacterData.XP_PER_LEVEL], UIManager.font_8px, 8,
			GameColors.TEXT_INFO, GameColors.TEXT_INFO_GLOW)
	price.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(price)


## An anchored glow segment filling `ratio` of its parent's width. The glow
## shader spends the outer 1px ring on the halo, so the rect is anchored to
## the parent's full height and the body reads 2px inside a 4px lane.
static func glow_bar(body: Color, glow: Color, ratio: float) -> GlowColorRect:
	var bar := GlowColorRect.new()
	bar.material = (load("res://resources/hud_glow.tres") as Material).duplicate()
	bar.color = body
	bar.glow_color = glow
	bar.set_anchors_preset(Control.PRESET_FULL_RECT)
	bar.anchor_right = ratio
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return bar


# =============================================================================
# STAT ROWS — §3e
# =============================================================================

func _make_stat_row(stat_name: String, abbrev: String) -> Button:
	var points: int = _character.get_allocated_points(stat_name)
	var level_value: int = _character.get_base_plus_growth(stat_name)
	var capped: bool = level_value >= _character.get_stat_cap(stat_name)
	var remaining: int = _character.available_stat_ups - _character.allocated_total()
	var current_value: int = int(_character.get(stat_name))
	var after_spend: int = alloc_preview_value(_character, stat_name, points + 1)
	var after_refund: int = alloc_preview_value(_character, stat_name, points - 1)

	var row := slot_button(_is_selected("stat", stat_name))
	row.name = "StatRow_" + stat_name
	row.custom_minimum_size = Vector2(0, 13)
	row.pressed.connect(_pick.bind("stat", stat_name))
	# The arithmetic behind the number, on hover. The gauge and the [−]/[+]
	# keep their own tips; the rest of the row falls through to this.
	row.tooltip_text = StatBreakdown.text(_character, stat_name)

	var content := HBoxContainer.new()
	content.set_anchors_preset(Control.PRESET_FULL_RECT)
	content.offset_left = 4
	content.offset_right = -4
	content.add_theme_constant_override("separation", 4)
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(content)

	var label := dim_label(abbrev)
	label.custom_minimum_size = Vector2(20, 0)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.nudge_baseline_down(2)
	content.add_child(label)

	# The gauge — class-cap track against the global ceiling, the same
	# component every other stat surface draws. PASS mouse filter: its tooltip
	# works while clicks fall through to the row.
	var cap_bar := StatCapBar.new(stat_name, CAP_BAR_HEIGHT)
	cap_bar.custom_minimum_size = Vector2(40, CAP_BAR_HEIGHT)
	cap_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cap_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	cap_bar.set_character(_character)
	cap_bar.tooltip_text = _cap_tooltip(stat_name, abbrev, level_value, capped)
	content.add_child(cap_bar)

	# `24++` — effective number, allocation tally as suffix (capped at
	# PER_STAT_CAP = 4, so it can never blow the row width). The number's
	# voice comes from stat_number_voice — see its docstring for the ladder.
	# The tally wears INFO (RQD round 3: "looked better in yellow") — it joins
	# the ★N badge and pool pips in the StatUp-accent gold rather than the
	# modifier violet-halo pair.
	var value_cluster := HBoxContainer.new()
	value_cluster.name = "Value"
	value_cluster.add_theme_constant_override("separation", 0)
	# Wide enough for the hover preview (`120→132` on an HP row) so the gauge
	# never jumps under the cursor; two-digit stats stay at the old 28.
	value_cluster.custom_minimum_size = Vector2(maxf(28.0, maxf(
			text_width(preview_text(current_value, after_spend)),
			text_width(preview_text(current_value, after_refund)))), 0)
	value_cluster.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var voice: Array = stat_number_voice(_character, stat_name)
	var number := GlowLabel.styled(str(current_value), UIManager.font_8px, 8, voice[0], voice[1])
	number.name = "Number"
	number.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	number.nudge_baseline_down(2)
	value_cluster.add_child(number)
	var tally: GlowLabel = null
	if points > 0:
		tally = GlowLabel.styled("+".repeat(points), UIManager.font_8px, 8,
				GameColors.TEXT_INFO, GameColors.TEXT_INFO_GLOW)
		tally.name = "Tally"
		tally.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		tally.nudge_baseline_down(2)
		value_cluster.add_child(tally)
	content.add_child(value_cluster)

	# Hovering an enabled [−]/[+] previews the press on the number itself:
	# `15→17` in the StatUp gold, the tally stepping aside. The percentage
	# rounds in ways a new player reads as broken ("4+ is still 4"); the
	# button's tooltip says the same thing in words.
	var show_preview: Callable = func(after_value: int) -> void:
		number.text = preview_text(current_value, after_value)
		number.add_theme_color_override("font_color", GameColors.TEXT_INFO)
		number.glow_color = GameColors.TEXT_INFO_GLOW
		if tally != null:
			tally.visible = false
	var end_preview: Callable = func() -> void:
		number.text = str(current_value)
		number.add_theme_color_override("font_color", voice[0])
		number.glow_color = voice[1]
		if tally != null:
			tally.visible = true

	var minus := _make_alloc_button("−", points > 0,
			alloc_tooltip(_character, stat_name, abbrev, -1) if points > 0 else "nothing allocated here",
			_on_stat_decrement.bind(stat_name), show_preview.bind(after_refund), end_preview)
	minus.name = "Minus"
	content.add_child(minus)
	var can_add: bool = remaining > 0 and points < StatAllocation.PER_STAT_CAP
	var plus_tip: String = alloc_tooltip(_character, stat_name, abbrev, 1)
	if points >= StatAllocation.PER_STAT_CAP:
		plus_tip = "%d points is the per-stat cap" % StatAllocation.PER_STAT_CAP
	elif remaining <= 0:
		plus_tip = "no StatUp to spend"
	var plus := _make_alloc_button("+", can_add, plus_tip,
			_on_stat_increment.bind(stat_name), show_preview.bind(after_spend), end_preview)
	plus.name = "Plus"
	content.add_child(plus)
	return row


func _cap_tooltip(stat_name: String, abbrev: String, level_value: int, capped: bool) -> String:
	var cap: int = _character.get_stat_cap(stat_name)
	var class_text: String = Enums.get_class_display_name(_character.current_class)
	if capped:
		return "%s is at the %s cap of %d — growths skip it, so bEXP levels concentrate elsewhere" % [
				abbrev, class_text, cap]
	return "%d of %d (%s cap) · game max %d" % [
			level_value, cap, class_text, _character.get_global_stat_cap(stat_name)]


## Splits the 9×9 button art into its ring and its symbol. Cached — the rows
## rebuild on every allocation click and the split only needs doing once.
static func _alloc_art_pieces(path: String) -> Array:
	if _alloc_art_cache.has(path):
		return _alloc_art_cache[path]
	var source: Image = (load(path) as Texture2D).get_image()
	source.convert(Image.FORMAT_RGBA8)
	var ring: Image = source.duplicate() as Image
	var symbol: Image = source.duplicate() as Image
	var width: int = source.get_width()
	var height: int = source.get_height()
	for y: int in height:
		for x: int in width:
			var on_ring: bool = x == 0 or y == 0 or x == width - 1 or y == height - 1
			if on_ring:
				symbol.set_pixel(x, y, Color(0, 0, 0, 0))
			else:
				ring.set_pixel(x, y, Color(0, 0, 0, 0))
	var pieces: Array = [ImageTexture.create_from_image(ring),
			ImageTexture.create_from_image(symbol)]
	_alloc_art_cache[path] = pieces
	return pieces


## The [−]/[+] pair — RQD's 9×9 art, tinted per state. A child Button inside
## the row button, so its clicks never bubble into slot selection. The
## SEMANTIC IDENTITY is PRIMARY (RQD 2026-08-10, superseding the earlier
## border-vocabulary read): ring and symbol both wear the PRIMARY body,
## brightening together on hover, and drop to MUTED when the press would do
## nothing. Only the symbol gets the orthogonal glow — the ring is too tight
## and the halos would collide. Buttons are rebuilt on every refresh, so
## each is constructed already in its enabled/disabled state — only hover
## mutates live.
func _make_alloc_button(glyph: String, enabled: bool, tip: String,
		handler: Callable, on_hover: Callable = Callable(), on_leave: Callable = Callable()) -> Button:
	var button := Button.new()
	button.custom_minimum_size = Vector2(9, 9)
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.disabled = not enabled
	button.tooltip_text = tip
	button.focus_mode = Control.FOCUS_NONE
	for state: String in ["normal", "hover", "pressed", "focus", "disabled"]:
		button.add_theme_stylebox_override(state, StyleBoxEmpty.new())

	var pieces: Array = _alloc_art_pieces(str(ALLOC_ART_PATHS[glyph]))
	var ring := make_icon(pieces[0] as Texture2D)
	ring.custom_minimum_size = Vector2.ZERO
	ring.position = Vector2.ZERO
	ring.size = Vector2(9, 9)
	ring.self_modulate = GameColors.TEXT_PRIMARY if enabled else GameColors.TEXT_MUTED
	button.add_child(ring)

	var symbol := make_icon(pieces[1] as Texture2D)
	symbol.custom_minimum_size = Vector2.ZERO
	symbol.position = Vector2.ZERO
	symbol.size = Vector2(9, 9)
	symbol.self_modulate = GameColors.TEXT_PRIMARY if enabled else GameColors.TEXT_MUTED
	var glow_material := (load("res://resources/hud_glow.tres") as Material).duplicate()
	(glow_material as ShaderMaterial).set_shader_parameter("glow_color",
			GameColors.TEXT_PRIMARY_GLOW if enabled else GameColors.TEXT_MUTED_GLOW)
	symbol.material = glow_material
	button.add_child(symbol)

	if enabled:
		button.mouse_entered.connect(func() -> void:
			ring.self_modulate = GameColors.brightened(GameColors.TEXT_PRIMARY)
			symbol.self_modulate = GameColors.brightened(GameColors.TEXT_PRIMARY)
			if on_hover.is_valid():
				on_hover.call())
		button.mouse_exited.connect(func() -> void:
			ring.self_modulate = GameColors.TEXT_PRIMARY
			symbol.self_modulate = GameColors.TEXT_PRIMARY
			if on_leave.is_valid():
				on_leave.call())
	button.pressed.connect(handler)
	_wire_touch_peek(button, tip, on_hover, on_leave)
	return button


## Touch hold-to-peek for an alloc button ("hold-to-peek here, at least until
## someone complains"). A genuine touch press held for
## Settings.tooltip_hold_ms shows what the mouse gets on hover — the `15→17`
## preview on the number plus the button's tooltip floated above it — and a
## matured hold NEVER spends: the in-flight press is forgotten (the disabled
## flip, as MoveChipButton does) and the release is swallowed. A quick tap
## still spends. Disabled buttons peek too: "no StatUp to spend" is exactly
## what a finger wants to read. A real mouse never arms the hold.
func _wire_touch_peek(button: Button, tip: String, on_hover: Callable, on_leave: Callable) -> void:
	# `token` outlives one press: a release-and-repress inside the hold time
	# must not let the FIRST press's timer mature the second. The timer can
	# also outlive the BUTTON (tap → spend → refresh rebuilds the rows), so it
	# holds a weakref: a lambda whose capture was freed errors on every call.
	var peek: Dictionary = {"token": 0, "held": false, "open": false}
	var button_ref: WeakRef = weakref(button)
	var mature: Callable = func(token: int) -> void:
		var live: Button = button_ref.get_ref() as Button
		if live == null or not peek.held or token != peek.token:
			return
		peek.held = false
		peek.open = true
		if not live.disabled:
			live.disabled = true
			live.disabled = false
		if on_hover.is_valid():
			on_hover.call()
		DenyTooltip.show_above(live, tip, 0.0)
	button.gui_input.connect(func(event: InputEvent) -> void:
		var mouse := event as InputEventMouseButton
		if mouse == null or mouse.button_index != MOUSE_BUTTON_LEFT:
			return
		if mouse.pressed:
			if not MoveTooltip.is_touch_pointer(mouse):
				return
			peek.token += 1
			peek.held = true
			get_tree().create_timer(Settings.tooltip_hold_ms / 1000.0).timeout.connect(
					mature.bind(peek.token))
			return
		peek.held = false
		if peek.open:
			peek.open = false
			if on_leave.is_valid():
				on_leave.call()
			DenyTooltip.dismiss()
			button.accept_event())


func _on_stat_increment(stat_name: String) -> void:
	var points: int = _character.get_allocated_points(stat_name)
	if points >= StatAllocation.PER_STAT_CAP:
		return
	if _character.allocated_total() >= _character.available_stat_ups:
		return
	# No stat-cap gate, on purpose: StatUps may exceed the class ceiling.
	_character.set_allocated_points(stat_name, points + 1)
	refresh()
	changed.emit()


func _on_stat_decrement(stat_name: String) -> void:
	var points: int = _character.get_allocated_points(stat_name)
	if points <= 0:
		return
	_character.set_allocated_points(stat_name, points - 1)
	refresh()
	changed.emit()


## The STATS section header with the unspent-StatUp pool riding its right
## edge — the negative space after the word was going unused while the pool's
## own line under the block cost 10px of a column that's running out of them
## (RQD 2026-08-11). Pips cap at ten with an overflow ellipsis; the header's
## height never changes as they come and go, so the rows below don't jump.
func _make_stats_header() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	row.add_child(dim_label("STATS"))

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(spacer)

	var unspent: int = _character.available_stat_ups - _character.allocated_total()
	if unspent > 0:
		var key := dim_label("StatUps")
		key.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(key)
		# UNSPENT pips advertise in the INFO voice (matching the rail's ★N
		# and the hub sub-line); they turn SECONDARY only once spent.
		var pips := HBoxContainer.new()
		pips.add_theme_constant_override("separation", 3)
		pips.tooltip_text = "%d StatUp unspent" % unspent
		pips.mouse_filter = Control.MOUSE_FILTER_PASS
		for i: int in mini(unspent, 10):
			var pip := GlowColorRect.new()
			pip.material = (load("res://resources/hud_glow.tres") as Material).duplicate()
			pip.color = GameColors.TEXT_INFO
			pip.glow_color = GameColors.TEXT_INFO_GLOW
			pip.custom_minimum_size = Vector2(4, 4)
			pip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			pip.mouse_filter = Control.MOUSE_FILTER_IGNORE
			pips.add_child(pip)
		row.add_child(pips)
		if unspent > 10:
			row.add_child(dim_label("…"))

	var margin := _margins(5, 5, 3, 0)
	margin.add_child(row)
	return margin


# =============================================================================
# MOVES / PASSIVES / INJURIES
# =============================================================================

func _build_move_grid() -> void:
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 4)
	grid.add_theme_constant_override("v_separation", 0)
	var margin := _margins(4, 4, 0, 0)
	margin.add_child(grid)
	_stack.add_child(margin)

	for i: int in MOVE_SLOT_COUNT:
		var move: Move = null
		if i < _character.equipped_moves.size():
			move = _character.equipped_moves[i]
		var empty: bool = is_empty_move(move)
		var slot := slot_button(_is_selected("move", i))
		slot.custom_minimum_size = Vector2(0, 14)
		slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slot.pressed.connect(_pick.bind("move", i))

		var content := HBoxContainer.new()
		content.set_anchors_preset(Control.PRESET_FULL_RECT)
		content.offset_left = 3
		content.add_theme_constant_override("separation", 3)
		content.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slot.add_child(content)
		if not empty:
			add_type_icon(content, move.element_type)
		var name_label: GlowLabel = muted_label("— empty —") if empty \
				else GlowLabel.styled(move.move_name, UIManager.font_8px, 8,
						GameColors.TEXT_PRIMARY, GameColors.TEXT_PRIMARY_GLOW)
		name_label.clip_text = true
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		name_label.nudge_baseline_down(1)
		content.add_child(name_label)
		grid.add_child(slot)


func _build_passive_grid() -> void:
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 4)
	var margin := _margins(4, 4, 0, 0)
	margin.add_child(grid)
	_stack.add_child(margin)

	var open_slots: int = Learnset.passive_slots(_character.level)
	for i: int in PASSIVE_SLOT_COUNT:
		var passive_name: String = ""
		if i < _character.equipped_passives.size() and _character.equipped_passives[i] != null:
			passive_name = str(_character.equipped_passives[i])
		var empty: bool = passive_name == ""
		var locked: bool = i >= open_slots
		var slot := slot_button(_is_selected("passive", i) and not locked)
		slot.custom_minimum_size = Vector2(0, 14)
		slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if locked:
			slot.disabled = true
		else:
			slot.pressed.connect(_pick.bind("passive", i))

		var name_label: GlowLabel
		if locked:
			name_label = muted_label(locked_passive_text(i))
		elif empty:
			name_label = muted_label("— empty —")
		else:
			name_label = GlowLabel.styled(passive_name, UIManager.font_8px, 8,
					GameColors.TEXT_PRIMARY, GameColors.TEXT_PRIMARY_GLOW)
		name_label.clip_text = true
		name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		name_label.nudge_baseline_down(1)
		name_label.set_anchors_preset(Control.PRESET_FULL_RECT)
		name_label.offset_left = 3
		slot.add_child(name_label)
		grid.add_child(slot)


func _build_injury_row() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	var margin := _margins(5, 5, 0, 4)
	margin.add_child(row)
	_stack.add_child(margin)

	if _character.current_injuries.is_empty():
		row.add_child(muted_label("no injuries"))
		return

	for i: int in _character.current_injuries.size():
		var injury: Injury = _character.current_injuries[i]
		var data: InjuryData = injury.get_data()
		var display: String = data.display_name if data != null else injury.injury_id.capitalize()
		var has_icon: bool = data != null and data.icon_path != "" \
				and ResourceLoader.exists(data.icon_path)

		var chip := slot_button(_is_selected("injury", i))
		# Measured, not (0, h): the chip's content is anchored, so without a
		# claimed width the button collapsed to its border — see text_width.
		var chip_width: float = 3.0 + (ICON_SIZE + 2.0 if has_icon else 0.0) \
				+ text_width(display) + 3.0 + 2.0
		chip.custom_minimum_size = Vector2(chip_width, 12)
		chip.pressed.connect(_pick.bind("injury", i))
		# Injuries wear the DANGER voice, not the azure slot chrome — the chip
		# is a fact about damage, and its selected wash stays in that voice
		# (the mockup's chips were sem-danger all along; WARNING was a misread).
		# Border on SELECTION only (RQD 2026-08-11 round 6): an always-on
		# border read as a bank of pressed buttons; at rest the chip is just
		# icon + DANGER text on the quiet chrome.
		if _is_selected("injury", i):
			var chip_style: StyleBoxFlat = chip.get_theme_stylebox("normal") as StyleBoxFlat
			chip_style.border_color = GameColors.TEXT_DANGER
			chip_style.set_border_width_all(1)
			chip_style.bg_color = GameColors.with_alpha(GameColors.TEXT_DANGER, 0.25)

		var content := HBoxContainer.new()
		content.set_anchors_preset(Control.PRESET_FULL_RECT)
		content.offset_left = 3
		content.offset_right = -3
		content.add_theme_constant_override("separation", 2)
		content.mouse_filter = Control.MOUSE_FILTER_IGNORE
		chip.add_child(content)
		if has_icon:
			content.add_child(make_icon(load(data.icon_path) as Texture2D))
		var name_label := GlowLabel.styled(display, UIManager.font_8px, 8,
				GameColors.TEXT_DANGER, GameColors.TEXT_DANGER_GLOW)
		name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		content.add_child(name_label)
		row.add_child(chip)


# =============================================================================
# SHARED WIDGET HELPERS
# =============================================================================

## The common slot chrome: transparent at rest, azure wash on hover, azure
## border + wash when selected — the same vocabulary as the rail cards.
## PUBLIC STATIC (RQD 2026-08-11): the battle-side UnitDetailPanel builds its
## move/passive rows from these same helpers, so the two venues can't drift.
## What a locked passive slot says: when it opens, if anything opens it yet.
static func locked_passive_text(slot_index: int) -> String:
	if slot_index < Learnset.passive_slots(Learnset.FIRST_PROMOTION_LEVEL):
		return "Opens at %d" % Learnset.FIRST_PROMOTION_LEVEL
	return "Locked"


static func slot_button(selected: bool) -> Button:
	var button := Button.new()
	button.focus_mode = Control.FOCUS_NONE
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color.TRANSPARENT
	var hover := StyleBoxFlat.new()
	hover.bg_color = GameColors.with_alpha(GameColorPalette.get_color("Azure", 2), 0.3)
	# The wash and the selected border share one shape (see SLOT_CORNER_RADIUS).
	for style: StyleBoxFlat in [normal, hover]:
		style.set_corner_radius_all(SLOT_CORNER_RADIUS)
		style.anti_aliasing = true
	if selected:
		normal.bg_color = GameColors.with_alpha(GameColorPalette.get_color("Azure", 2), 0.6)
		normal.border_color = GameColors.INTERACTIVE_BORDER_FOCUS
		normal.set_border_width_all(1)
		hover = normal
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", hover)
	button.add_theme_stylebox_override("focus", hover)
	return button


func _section_header(title: String) -> Control:
	var margin := _margins(5, 5, 3, 0)
	margin.add_child(dim_label(title))
	return margin


## Structural text — headers, keys — wears the SECONDARY voice.
static func dim_label(text_value: String) -> GlowLabel:
	return GlowLabel.styled(text_value, UIManager.font_8px, 8,
			GameColors.TEXT_SECONDARY, GameColors.TEXT_SECONDARY_GLOW)


## Absence — empty slots, "no injuries" — wears MUTED (its own pair, never a
## modulated SECONDARY; the violet halo goes muddy under an alpha fade).
static func muted_label(text_value: String) -> GlowLabel:
	return GlowLabel.styled(text_value, UIManager.font_8px, 8,
			GameColors.TEXT_MUTED, GameColors.TEXT_MUTED_GLOW)


func _margins(left: int, right: int, top: int, bottom: int) -> MarginContainer:
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", left)
	margin.add_theme_constant_override("margin_right", right)
	margin.add_theme_constant_override("margin_top", top)
	margin.add_theme_constant_override("margin_bottom", bottom)
	return margin


static func add_type_icon(parent: Container, element_type: Enums.ElementalType) -> void:
	if element_type == Enums.ElementalType.NONE:
		return
	var path: String = ELEMENTAL_ICON_DIR + \
			str(Enums.ElementalType.keys()[element_type]).to_lower() + ".png"
	if not ResourceLoader.exists(path):
		return
	parent.add_child(make_icon(load(path) as Texture2D))


static func make_icon(texture: Texture2D) -> TextureRect:
	var icon := TextureRect.new()
	icon.texture = texture
	icon.custom_minimum_size = Vector2(ICON_SIZE, ICON_SIZE)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return icon
