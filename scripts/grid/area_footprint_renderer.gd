## The aimed move's footprint on the board: while the player aims an area move
## (or a shaped shove) at a target, the cells it covers, turned to the real
## facing. Full-hit cells paint darker with an edge, splash cells lighter,
## cells a shove sweeps without damage in the no-damage color (the reach
## paint's code: red damage, azure neither), and each unit the area would hit
## gets an inset frame. Data comes from
## MoveTargeting.get_footprint / get_area_victims; this node only draws.
## Owned lazily by GridManager (preview_area / clear_area_preview), driven from
## InputManager._update_combat_preview.
##
## ART STATUS: programmer art in the move's intent color (GridManager.
## move_intent_color), on the ground-decal layer like the reach live-paint and
## wearing the same projection static. A placeholder for Lawrence's restyle:
## everything visual is a constant or an export here.
class_name AreaFootprintRenderer
extends Node2D


const STATIC_MATERIAL: ShaderMaterial = preload("res://resources/overlay_static.tres")

@export var full_fill_alpha: float = 0.42
@export var full_edge_alpha: float = 0.85
@export var splash_fill_alpha: float = 0.24  # the reach live-paint's tint
@export var shoved_fill_alpha: float = 0.42
## The victim frame sits this many px inside the cell edge.
@export var victim_frame_inset: float = 2.0
## Ground-decal layer, matching ThreatOverlayRenderer's: above the floor,
## below units.
@export var overlay_z_index: int = 1

var _cells: Dictionary = {}  # Vector2i -> AreaShape tier or MoveTargeting.SHOVED_ONLY
var _victim_cells: Array[Vector2i] = []
var _color: Color = Color.WHITE
var _no_damage_color: Color = Color.WHITE


func _ready() -> void:
	z_index = overlay_z_index
	material = STATIC_MATERIAL


## `cells`: MoveTargeting.get_footprint. `victim_cells`: where a unit the move
## would hit stands. `color`: the move's intent; `no_damage_color`: shoved-only
## cells.
func show_footprint(cells: Dictionary, victim_cells: Array[Vector2i], color: Color,
		no_damage_color: Color) -> void:
	_cells = cells
	_victim_cells = victim_cells
	_color = color
	_no_damage_color = no_damage_color
	queue_redraw()


func clear() -> void:
	_cells = {}
	_victim_cells = []
	queue_redraw()


func has_footprint() -> bool:
	return not _cells.is_empty()


func _draw() -> void:
	var size := float(GridManager.tile_size)
	var half := Vector2(size, size) * 0.5
	for cell: Vector2i in _cells:
		var tile: Tile = GridManager.get_tile(cell.x, cell.y)
		if tile == null:
			continue
		var rect := Rect2(to_local(tile.global_position) - half, Vector2(size, size))
		match _cells[cell]:
			AreaShape.FULL:
				draw_rect(rect, Color(_color, full_fill_alpha), true)
				draw_rect(rect, Color(_color, full_edge_alpha), false, 1.0)
			AreaShape.SPLASH:
				draw_rect(rect, Color(_color, splash_fill_alpha), true)
			MoveTargeting.SHOVED_ONLY:
				draw_rect(rect, Color(_no_damage_color, shoved_fill_alpha), true)
				draw_rect(rect, Color(_no_damage_color, full_edge_alpha), false, 1.0)
	for cell: Vector2i in _victim_cells:
		var tile: Tile = GridManager.get_tile(cell.x, cell.y)
		if tile == null:
			continue
		var rect := Rect2(to_local(tile.global_position) - half, Vector2(size, size))
		draw_rect(rect.grow(-victim_frame_inset), Color(_color, full_edge_alpha), false, 1.0)
