## The target-scheme glyph on move chips: what a move hits, beside its range
## digits ("scheme + digits", ui-style-guide "Move chips"). A one-target move
## is a crosshair. An area move draws its AreaShape picture: an X per full cell
## and a dot per splash cell, 3x3 px each ("Glyph growth"), up to MAX_COLUMNS
## x MAX_ROWS cells. A bigger picture draws as its solid silhouette, tiers
## left out; the board footprint stays the truth. Color says WHO: bone =
## hostile (the quiet default), teal = friendly (ally/self, the loud
## exception). The chip owns the color choice, including the disabled
## grey-down; this node only draws.
##
## The seat is 10x10, wider when a picture needs it (the chip widens with it);
## an 11 px picture overhangs the seat by a pixel.
##
## Inside a chip, neither the shadow nor the ink is drawn here: the chip's fill
## shader draws both from this node's shape texture, split per pixel across
## the usage boundary only it knows (`ink_in_chip_shader = true`). Standalone,
## this node draws the tinted shape itself.
##
## When Lawrence authors real scheme art, swap the generated texture for
## sprites — the mask plumbing keeps working as long as the sprite has
## transparent padding.
class_name TargetSchemeGlyph
extends Control


const GLYPH_SIZE: int = 10
## Transparent padding around the cells in the shape texture — gives the
## shadow mask room for its 1px offset.
const PAD: int = 1
## Where the shadow falls relative to the shape (classic down-right).
const SHADOW_OFFSET: Vector2 = Vector2(1, 1)
## One picture cell: 3x3 px (the smallest an X reads at) plus a 1 px gap.
const CELL_PITCH: int = 4
const CELL_SIZE: int = 3
## The largest picture marked cell for cell: 19 px wide, 11 px tall.
const MAX_COLUMNS: int = 5
const MAX_ROWS: int = 3
## A silhouette uses 2 px per cell while it fits the 10 px seat, 1 px past
## that, and keeps every Nth cell once even that outgrows these.
const SILHOUETTE_MAX_ROWS: int = 11
const SILHOUETTE_MAX_COLUMNS: int = 19

## Shape textures are shared across every chip — white cells, tinted at
## draw time by glyph_color. Keyed by the picture's rows.
static var _shape_textures: Dictionary = {}

var glyph_color: Color = Color.WHITE:
	set(value):
		if glyph_color == value:
			return
		glyph_color = value
		queue_redraw()

## The move's AreaShape picture; empty = the single-target crosshair.
var area: PackedStringArray = PackedStringArray():
	set(value):
		if area == value:
			return
		area = value
		custom_minimum_size = Vector2(seat_size(area))
		queue_redraw()

## When the chip shader renders the ink (per-side contrast cuts), this node
## must not paint its single-color shape on top. Layout + mask only.
var ink_in_chip_shader: bool = false:
	set(value):
		if ink_in_chip_shader == value:
			return
		ink_in_chip_shader = value
		queue_redraw()


func _ready() -> void:
	custom_minimum_size = Vector2(seat_size(area))
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	if ink_in_chip_shader:
		return
	var texture := shape_texture(area)
	# The quad extends PAD px past the control on every side — that's where
	# the outline paints. Siblings don't clip against this control.
	draw_texture_rect(texture, Rect2(Vector2(-PAD, -PAD), texture.get_size()),
			false, glyph_color)


## The glyph's seat: 10x10, wider for a picture that needs it.
static func seat_size(area_picture: PackedStringArray) -> Vector2i:
	var cells := _trimmed(area_picture)
	if cells.is_empty():
		return Vector2i(GLYPH_SIZE, GLYPH_SIZE)
	return Vector2i(maxi(GLYPH_SIZE, _shape_size(cells).x), GLYPH_SIZE)


## Public: MoveChipButton feeds this same texture to the chip shader as the
## shadow mask, so shape and shadow can never disagree. Covers the seat plus
## PAD on every side.
static func shape_texture(area_picture: PackedStringArray) -> ImageTexture:
	var key := "|".join(area_picture)
	if _shape_textures.has(key):
		return _shape_textures[key]
	var seat := seat_size(area_picture)
	var image := Image.create(seat.x + PAD * 2, seat.y + PAD * 2, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.0, 0.0, 0.0, 0.0))
	for pixel: Rect2i in _pixels(area_picture, seat):
		image.fill_rect(Rect2i(pixel.position + Vector2i(PAD, PAD), pixel.size), Color.WHITE)
	var texture := ImageTexture.create_from_image(image)
	_shape_textures[key] = texture
	return texture


## Inked rects in seat space (may start at -1: an 11 px picture overhangs).
static func _pixels(area_picture: PackedStringArray, seat: Vector2i) -> Array[Rect2i]:
	var pixels: Array[Rect2i] = []
	var cells := _trimmed(area_picture)
	if cells.is_empty():
		# Crosshair: center pip + four edge ticks.
		pixels.append(Rect2i(4, 4, 2, 2))
		pixels.append(Rect2i(4, 1, 2, 1))
		pixels.append(Rect2i(4, 8, 2, 1))
		pixels.append(Rect2i(1, 4, 1, 2))
		pixels.append(Rect2i(8, 4, 1, 2))
		return pixels
	var size := _shape_size(cells)
	var origin := Vector2i(floori((seat.x - size.x) / 2.0), floori((seat.y - size.y) / 2.0))
	if _marks_cell_for_cell(cells):
		for row: int in range(cells.size()):
			for column: int in range(cells[row].size()):
				var corner := origin + Vector2i(column, row) * CELL_PITCH
				match cells[row][column]:
					AreaShape.FULL:
						for offset: Vector2i in [Vector2i(0, 0), Vector2i(2, 0), Vector2i(1, 1),
								Vector2i(0, 2), Vector2i(2, 2)]:
							pixels.append(Rect2i(corner + offset, Vector2i.ONE))
					AreaShape.SPLASH:
						pixels.append(Rect2i(corner + Vector2i(1, 1), Vector2i.ONE))
		return pixels
	var block := _silhouette_block(cells)
	var step := _silhouette_step(cells)
	for row: int in range(0, cells.size(), step):
		for column: int in range(0, cells[row].size(), step):
			if cells[row][column] != 0:
				pixels.append(Rect2i(origin + Vector2i(column / step, row / step) * block,
						Vector2i(block, block)))
	return pixels


## The picture's tiers trimmed to its marked cells; [] for no area.
static func _trimmed(area_picture: PackedStringArray) -> Array[PackedInt32Array]:
	var rows := AreaShape.tier_rows(area_picture)
	var top := rows.size()
	var bottom := -1
	var left := 1 << 30
	var right := -1
	for row: int in range(rows.size()):
		for column: int in range(rows[row].size()):
			if rows[row][column] == 0:
				continue
			top = mini(top, row)
			bottom = maxi(bottom, row)
			left = mini(left, column)
			right = maxi(right, column)
	var trimmed: Array[PackedInt32Array] = []
	if bottom == -1:
		return trimmed
	for row: int in range(top, bottom + 1):
		trimmed.append(rows[row].slice(left, right + 1))
	return trimmed


static func _marks_cell_for_cell(cells: Array[PackedInt32Array]) -> bool:
	return cells.size() <= MAX_ROWS and cells[0].size() <= MAX_COLUMNS


## The drawn shape's size in px, marks or silhouette.
static func _shape_size(cells: Array[PackedInt32Array]) -> Vector2i:
	var rows := cells.size()
	var columns := cells[0].size()
	if _marks_cell_for_cell(cells):
		return Vector2i(_span(columns), _span(rows))
	var block := _silhouette_block(cells)
	var step := _silhouette_step(cells)
	return Vector2i(ceili(columns / float(step)), ceili(rows / float(step))) * block


static func _silhouette_block(cells: Array[PackedInt32Array]) -> int:
	var fits_doubled := cells.size() * 2 <= GLYPH_SIZE and cells[0].size() * 2 <= SILHOUETTE_MAX_COLUMNS
	return 2 if fits_doubled else 1


static func _silhouette_step(cells: Array[PackedInt32Array]) -> int:
	return maxi(1, maxi(ceili(cells.size() / float(SILHOUETTE_MAX_ROWS)),
			ceili(cells[0].size() / float(SILHOUETTE_MAX_COLUMNS))))


## Pixels spanned by `count` cells: cells and the gaps between them.
static func _span(count: int) -> int:
	return count * CELL_PITCH - (CELL_PITCH - CELL_SIZE)
