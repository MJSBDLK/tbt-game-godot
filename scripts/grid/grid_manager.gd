## Core grid system managing tile storage, neighbor lookups, BFS movement range,
## A* pathfinding, and visual range display.
## Registered as Autoload "GridManager".
##
## All coordinates are INTEGER only. No 0.5 offsets.
## MOVEMENT_SCALE = 2 — internal half-tile precision for movement costs.
## Per-tile costs are multiplied by it (Grass 1.0 → 2, Road 0.5 → 1, Sand 2.0 → 4)
## so fractional terrain bonuses survive integer arithmetic. Unit budgets
## (`max_movement_range`) are scaled by the same factor in unit.gd.
extends Node

const MOVEMENT_SCALE: int = 2


## Per-tile movement cost in the scaled integer space used by both the
## movement-range BFS and the path-cost accumulator. Pulling this through
## one helper keeps the call sites below in lockstep — forget to scale
## one and units silently walk twice their `moveDistance`. The mover's
## passives can take the edge off rough ground (Pathfinder), never below 1.
func _scaled_tile_cost(tile: Tile, unit_type: String, unit: Node2D) -> int:
	var cost: float = tile.get_movement_cost_for_unit(unit_type)
	if cost > 1.0:
		var relief: float = terrain_cost_relief(unit)
		if relief > 0.0:
			cost = maxf(1.0, cost - relief)
	return roundi(cost * MOVEMENT_SCALE)


## How much the mover's passives take off a rough tile's cost (Pathfinder).
func terrain_cost_relief(unit: Node2D) -> float:
	if unit == null:
		return 0.0
	var relief: float = 0.0
	for handler: CombatEffect in PassiveRegistry.get_handlers_for(unit.get("character_data"), unit):
		relief = maxf(relief, handler.terrain_cost_relief())
	return relief

signal grid_ready

# Grid storage
var _grid: Dictionary = {}  # Dictionary<Vector2i, Tile>
var _grid_width: int = 0
var _grid_height: int = 0
var _grid_offset_x: int = 0
var _grid_offset_y: int = 0
var _tile_size: int = 16

# Visual state
var _hovered_tile: Tile = null
var _selected_tile: Tile = null
var _current_movement_range_tiles: Array[Tile] = []
var _current_attack_range_tiles: Array[Tile] = []
# Move-range live-paint (see "Move-range live-paint" section below).
var _move_range_preview_move: Move = null
var _move_range_preview_renderer: ThreatOverlayRenderer = null
# Attack-target cursor (see "Attack-target cursor" section below).
var _target_cursor_renderer: TargetCursorRenderer = null

# Public read-only accessors
var grid_width: int:
	get: return _grid_width
var grid_height: int:
	get: return _grid_height
var grid_offset_x: int:
	get: return _grid_offset_x
var grid_offset_y: int:
	get: return _grid_offset_y
var tile_size: int:
	get: return _tile_size


# =============================================================================
# GRID SETUP (called by TilemapGridBuilder)
# =============================================================================

## Register a tile in the grid at the given integer coordinates.
func register_tile(tile: Tile) -> void:
	var key := Vector2i(tile.grid_x, tile.grid_y)
	_grid[key] = tile


## Finalize grid dimensions after all tiles are registered.
func set_grid_bounds(width: int, height: int, offset_x: int = 0, offset_y: int = 0, p_tile_size: int = 16) -> void:
	_grid_width = width
	_grid_height = height
	_grid_offset_x = offset_x
	_grid_offset_y = offset_y
	_tile_size = p_tile_size
	DebugConfig.log_grid("GridManager: Grid ready — %dx%d, offset (%d,%d), tile_size=%d, %d tiles" % [
		width, height, offset_x, offset_y, p_tile_size, _grid.size()])
	grid_ready.emit()


## World-space (pixel) rectangle covering the playable map area. Used by the
## out-of-bounds vignette and the modifier overlay's edge-fade shader so both
## darken with the same boundary. Grid offsets are in game-grid coords (Y-up);
## the rect is in tilemap/world pixels (Y-down) — hence the Y flip.
func get_map_world_rect() -> Rect2:
	var origin_x: float = _grid_offset_x * _tile_size
	var min_tilemap_y: int = -_grid_offset_y - _grid_height + 1
	var origin_y: float = min_tilemap_y * _tile_size
	var size := Vector2(_grid_width * _tile_size, _grid_height * _tile_size)
	return Rect2(Vector2(origin_x, origin_y), size)


func is_grid_ready() -> bool:
	return _grid.size() > 0


## Remove all tiles outside the given game-grid rect (inclusive).
## Used when boundary corner markers define a smaller playable area.
## Movement and pathfinding stop naturally at tiles missing from _grid.
func trim_to_bounds(min_x: int, min_y: int, max_x: int, max_y: int) -> void:
	var keys_to_remove: Array[Vector2i] = []
	for coord: Vector2i in _grid:
		if coord.x < min_x or coord.x > max_x or coord.y < min_y or coord.y > max_y:
			keys_to_remove.append(coord)
	for coord: Vector2i in keys_to_remove:
		_grid.erase(coord)
	DebugConfig.log_grid("GridManager: trim_to_bounds [%d,%d]->[%d,%d] removed %d tiles, %d remain" % [
		min_x, min_y, max_x, max_y, keys_to_remove.size(), _grid.size()])


## Clear the entire grid (used when loading a new map).
func clear_grid() -> void:
	_grid.clear()
	_grid_width = 0
	_grid_height = 0
	_grid_offset_x = 0
	_grid_offset_y = 0
	_hovered_tile = null
	_selected_tile = null
	_current_movement_range_tiles.clear()
	_current_attack_range_tiles.clear()
	clear_move_range_preview()
	clear_displacement_preview()
	clear_area_preview()
	clear_target_cursor()


# =============================================================================
# TILE LOOKUP
# =============================================================================

## Get the tile at integer grid coordinates. Returns null if out of bounds.
## Also returns null if the stored tile has been freed — defends against
## scene-transition windows where this autoload is still polled (by
## InputManager._process) after the battle scene's tiles are queued for
## deletion.
func get_tile(x: int, y: int) -> Tile:
	var key := Vector2i(x, y)
	var entry: Variant = _grid.get(key, null)
	if entry == null or not is_instance_valid(entry):
		return null
	return entry as Tile


## Get the tile at a world position (converts pixel coords to grid coords).
## Pixel space uses TileMapLayer convention (Y-down), game grid uses Y-up.
func get_tile_at_position(world_position: Vector2) -> Tile:
	var cell_x := floori(world_position.x / float(_tile_size))
	var cell_y := floori(world_position.y / float(_tile_size))
	return get_tile(cell_x, -cell_y)  # Flip Y: TileMapLayer Y-down -> game grid Y-up


## Get the 4-directional neighbors of a tile (up, right, down, left).
func get_neighbors(tile: Tile) -> Array[Tile]:
	var neighbors: Array[Tile] = []
	var directions := [
		Vector2i(0, 1),   # up
		Vector2i(1, 0),   # right
		Vector2i(0, -1),  # down
		Vector2i(-1, 0),  # left
	]
	for direction: Vector2i in directions:
		var neighbor := get_tile(tile.grid_x + direction.x, tile.grid_y + direction.y)
		if neighbor != null:
			neighbors.append(neighbor)
	return neighbors


## The tiles a walk can step to from `tile`: the 4 orthogonal neighbours, plus
## the 4 diagonals when `diagonal` (steps_diagonally: Scamper), even between
## two units standing corner to corner. A diagonal step costs its tile, like
## any other. Zones of control and other adjacency stay get_neighbors.
func get_step_neighbors(tile: Tile, diagonal: bool) -> Array[Tile]:
	var neighbors := get_neighbors(tile)
	if not diagonal:
		return neighbors
	for direction: Vector2i in [Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, -1), Vector2i(-1, 1)]:
		var neighbor := get_tile(tile.grid_x + direction.x, tile.grid_y + direction.y)
		if neighbor != null:
			neighbors.append(neighbor)
	return neighbors


## Does `unit` walk diagonally too? Read once per flood or path, not per step.
func steps_diagonally(unit: Node2D) -> bool:
	if unit == null:
		return false
	for handler: CombatEffect in PassiveRegistry.get_handlers_for(unit.get("character_data"), unit):
		if handler.steps_diagonally():
			return true
	return false


# =============================================================================
# MOVEMENT RANGE — BFS FLOOD FILL
# =============================================================================

## Calculate all tiles reachable by a unit within its movement range.
## Units can path through friendlies but cannot end on them.
## Enemy units block pathing entirely. A foe's zone of control ends the walk
## where it's entered, and the unit's leash caps how far it strays.
func get_movement_range(unit: Node2D) -> Array[Tile]:
	var valid_tiles: Array[Tile] = []
	if unit == null:
		return valid_tiles

	var current_tile: Tile = unit.get("current_tile")
	var max_movement: int = unit.get("max_movement_range")
	var unit_type: String = _get_unit_type(unit)

	if current_tile == null:
		DebugConfig.log_error("GridManager: Unit has no current_tile for movement range")
		return valid_tiles

	var zone := get_zone_of_control(unit)
	var leash := leash_tiles(unit)
	var diagonal := steps_diagonally(unit)
	var tile_costs: Dictionary = {}  # Dictionary<Tile, int>
	var tiles_to_check: Array[Tile] = []

	tile_costs[current_tile] = 0
	tiles_to_check.append(current_tile)

	while tiles_to_check.size() > 0:
		var check_tile: Tile = tiles_to_check.pop_front()
		if check_tile != current_tile and zone.has(check_tile):
			continue
		var current_cost: int = tile_costs[check_tile]
		var neighbors := get_step_neighbors(check_tile, diagonal)

		for neighbor: Tile in neighbors:
			if not neighbor.can_unit_move_to(unit_type):
				continue
			if leash >= 0 and _manhattan_distance(neighbor, current_tile) > leash:
				continue

			var move_cost := _scaled_tile_cost(neighbor, unit_type, unit)
			var cost_to_neighbor := current_cost + move_cost

			if cost_to_neighbor > max_movement:
				continue

			# Pass-through check (may be blocked by enemies / friendlies depending on passives).
			if neighbor != current_tile and _tile_blocks_passage(neighbor, unit):
				continue

			# Update if cheaper path found
			if not tile_costs.has(neighbor) or cost_to_neighbor < tile_costs[neighbor]:
				tile_costs[neighbor] = cost_to_neighbor
				tiles_to_check.append(neighbor)

				# Endpoint check: you can never END on an occupied tile.
				if _tile_is_valid_endpoint(neighbor, current_tile) and not valid_tiles.has(neighbor):
					valid_tiles.append(neighbor)

	return valid_tiles


## Terrain-aware approach-cost field: floods scaled movement costs outward from
## `goal_tiles` (one flood from them all) across tiles the unit's type can
## walk, IGNORING unit occupancy (units move between turns; terrain doesn't).
## Returns Dictionary<Tile, int> — cheapest route cost from each tile to the
## nearest goal. A missing key means no terrain route exists at all. The enemy
## AI walks by it, so it routes AROUND obstacles instead of into a dead end.
func get_approach_cost_field_to_nearest(goal_tiles: Array[Tile], unit: Node2D) -> Dictionary:
	var route_costs: Dictionary = {}
	if unit == null:
		return route_costs
	var unit_type: String = _get_unit_type(unit)
	var frontier: Array[Tile] = []
	for goal_tile: Tile in goal_tiles:
		if goal_tile != null:
			route_costs[goal_tile] = 0
			frontier.append(goal_tile)
	while not frontier.is_empty():
		var current: Tile = frontier.pop_front()
		var current_cost: int = route_costs[current]
		for neighbor: Tile in get_neighbors(current):
			if not neighbor.can_unit_move_to(unit_type):
				continue
			var cost_to_neighbor: int = current_cost + _scaled_tile_cost(neighbor, unit_type, unit)
			if not route_costs.has(neighbor) or cost_to_neighbor < route_costs[neighbor]:
				route_costs[neighbor] = cost_to_neighbor
				frontier.append(neighbor)
	return route_costs


## True if the given tile would block `moving_unit` from PASSING THROUGH.
## Allies never block. Enemies block unless moving_unit has the "Ghost" passive.
## Future-proofed to read additional passives without touching pathfinding code.
func _tile_blocks_passage(tile: Tile, moving_unit: Node2D) -> bool:
	if tile.current_unit == null:
		return false
	var occupant_faction: Variant = tile.current_unit.get("faction")
	var mover_faction: Variant = moving_unit.get("faction")
	if occupant_faction == mover_faction:
		return false  # Allies always pass through.
	# Enemy in the way — passes unless a passive lets the mover move through units.
	var character_data: Variant = moving_unit.get("character_data")
	if character_data != null:
		for handler: CombatEffect in PassiveRegistry.get_handlers_for(character_data, moving_unit):
			if handler.passes_through(moving_unit, tile.current_unit):
				return false
	return true


## True if the given tile is a valid MOVEMENT ENDPOINT for the moving unit.
## Endpoint rule is universal: you cannot end your turn on an occupied tile,
## regardless of faction or passives. start_tile is always valid (it's where you began).
func _tile_is_valid_endpoint(tile: Tile, start_tile: Tile) -> bool:
	if tile == start_tile:
		return true
	return tile.current_unit == null


## Zone of control (Stonewall): the tiles next to a live foe of `mover` whose
## passives exert one. A walk may end on such a tile but never pass through it;
## only the tile the mover stands on is exempt, so it can step out of a zone.
## Returns Dictionary<Tile, bool>.
func get_zone_of_control(mover: Node2D) -> Dictionary:
	var zone: Dictionary = {}
	if mover == null:
		return zone
	var mover_faction: Variant = mover.get("faction")
	for tile: Tile in _grid.values():
		var occupant: Node2D = tile.current_unit
		if occupant == null or occupant == mover or occupant.get("faction") == mover_faction:
			continue
		if occupant.has_method("is_defeated") and occupant.is_defeated():
			continue
		for handler: CombatEffect in PassiveRegistry.get_handlers_for(occupant.get("character_data"), occupant):
			if handler.exerts_zone_of_control():
				for neighbor: Tile in get_neighbors(tile):
					zone[neighbor] = true
				break
	return zone


## Leash (On Duty): how many tiles from where its turn began `unit` may end up,
## or -1 for no limit. Walking measures from where the unit stands (it re-pins
## at its own turn start, and threat zones read the next walk from there);
## displacement measures from Unit.turn_start_cell (displacement_allows).
func leash_tiles(unit: Node2D) -> int:
	if unit == null:
		return -1
	var tightest := -1
	for handler: CombatEffect in PassiveRegistry.get_handlers_for(unit.get("character_data"), unit):
		var tiles := handler.leash_tiles()
		if tiles >= 0 and (tightest < 0 or tiles < tightest):
			tightest = tiles
	return tightest


## May a push, pull or throw carry `unit` onto `cell`? Only a leash says no:
## the cell must sit within leash_tiles of where the unit's turn began. A unit
## whose turn start was never pinned (displaced before its first turn, or after
## a load) is pinned where it stands now, so a second shove can't go further.
func displacement_allows(unit: Node2D, cell: Vector2i) -> bool:
	var leash := leash_tiles(unit)
	if leash < 0:
		return true
	var anchor: Variant = unit.get("turn_start_cell")
	if anchor == null:
		var tile: Tile = unit.get("current_tile")
		if tile == null:
			return true
		anchor = Vector2i(tile.grid_x, tile.grid_y)
		unit.set("turn_start_cell", anchor)
	var anchor_cell: Vector2i = anchor
	return absi(cell.x - anchor_cell.x) + absi(cell.y - anchor_cell.y) <= leash


## Calculate remaining movement range from last waypoint position.
func get_remaining_movement_range(unit: Node2D) -> Array[Tile]:
	var valid_tiles: Array[Tile] = []
	if unit == null:
		return valid_tiles

	var max_movement: int = unit.get("max_movement_range")
	var planned_waypoints: Array = unit.get("planned_waypoints")
	var unit_type: String = _get_unit_type(unit)

	var used_movement: int = unit.call("get_total_planned_movement_cost")
	var spent: Variant = unit.get("movement_spent_this_turn")
	var remaining_movement: int = max_movement - used_movement - (spent as int if spent is int else 0)
	if remaining_movement <= 0:
		return valid_tiles

	var origin: Tile = unit.get("current_tile")
	var start_tile: Tile = origin
	if planned_waypoints.size() > 0:
		start_tile = planned_waypoints[-1].get("tile")

	if start_tile == null or origin == null:
		return valid_tiles

	# A waypoint inside a foe's zone of control ends the walk there.
	var zone := get_zone_of_control(unit)
	if start_tile != origin and zone.has(start_tile):
		return valid_tiles
	var leash := leash_tiles(unit)
	var diagonal := steps_diagonally(unit)

	var tile_costs: Dictionary = {}
	var tiles_to_check: Array[Tile] = []

	tile_costs[start_tile] = 0
	tiles_to_check.append(start_tile)

	while tiles_to_check.size() > 0:
		var check_tile: Tile = tiles_to_check.pop_front()
		if check_tile != origin and zone.has(check_tile):
			continue
		var current_cost: int = tile_costs[check_tile]
		var neighbors := get_step_neighbors(check_tile, diagonal)

		for neighbor: Tile in neighbors:
			if not neighbor.can_unit_move_to(unit_type):
				continue
			if leash >= 0 and _manhattan_distance(neighbor, origin) > leash:
				continue

			var cost_to_neighbor := current_cost + _scaled_tile_cost(neighbor, unit_type, unit)
			if cost_to_neighbor > remaining_movement:
				continue
			if neighbor != start_tile and _tile_blocks_passage(neighbor, unit):
				continue

			if not tile_costs.has(neighbor) or cost_to_neighbor < tile_costs[neighbor]:
				tile_costs[neighbor] = cost_to_neighbor
				tiles_to_check.append(neighbor)
				if _tile_is_valid_endpoint(neighbor, start_tile) and not valid_tiles.has(neighbor):
					valid_tiles.append(neighbor)

	return valid_tiles


# =============================================================================
# VISUAL RANGE DISPLAY
# =============================================================================

func display_movement_range(unit: Node2D) -> void:
	if unit == null:
		return
	clear_movement_range()

	var planned_waypoints: Array = unit.get("planned_waypoints")
	var spent: Variant = unit.get("movement_spent_this_turn")
	var movement_tiles: Array[Tile]
	# A plan on the board, or a walk already taken (Stride): flood what's left.
	if planned_waypoints.size() > 0 or (spent is int and spent > 0):
		movement_tiles = get_remaining_movement_range(unit)
	else:
		movement_tiles = get_movement_range(unit)

	for tile: Tile in movement_tiles:
		tile.set_color(GameColors.MOVEMENT_RANGE)
		_current_movement_range_tiles.append(tile)


func clear_movement_range() -> void:
	for tile: Tile in _current_movement_range_tiles:
		if tile != _selected_tile:
			tile.set_color(GameColors.TILE_DEFAULT)
	_current_movement_range_tiles.clear()


func is_in_current_movement_range(tile: Tile) -> bool:
	return _current_movement_range_tiles.has(tile)


func display_attack_range(attack_tiles: Array[Tile]) -> void:
	clear_attack_range()
	for tile: Tile in attack_tiles:
		tile.set_color(GameColors.ATTACK_RANGE)
		_current_attack_range_tiles.append(tile)


func clear_attack_range() -> void:
	for tile: Tile in _current_attack_range_tiles:
		if tile != _selected_tile:
			tile.set_color(GameColors.TILE_DEFAULT)
	_current_attack_range_tiles.clear()


# --- Move-range live-paint -----------------------------------------------------
# While a move chip holds attention in a menu (focus under the cursor model,
# hover under pointer — ui-style-guide §7), the board previews that move's reach
# footprint. Rendered on its OWN decal layer (a ThreatOverlayRenderer instance in
# MOVE_PREVIEW style), deliberately NOT Tile.set_color: the movement-range tint
# is still on the board while the action menu is open, and the stateful
# set_color/restore dance can't hold two owners without stomping.

func display_move_range_preview(unit: Unit, move: Move) -> void:
	if unit == null or move == null:
		clear_move_range_preview()
		return
	_move_range_preview_move = move
	var cells := {}
	for tile: Tile in MoveTargeting.get_reach_tiles(unit, move):
		cells[Vector2i(tile.grid_x, tile.grid_y)] = 1
	_ensure_move_range_preview_renderer().set_map(cells, move_range_preview_style(move))


## The paint carries the move's INTENT (RQD 2026-07-30, "the generally agreed
## upon color codes"): red = damaging, green = healing, blue = neither.
## `heals` wins over base_power — a heal's base_power is its heal amount
## (First Aid), not damage.
static func move_range_preview_style(move: Move) -> int:
	if move == null:
		return ThreatOverlayRenderer.Style.PREVIEW_NEUTRAL
	if move.heals:
		return ThreatOverlayRenderer.Style.PREVIEW_HEAL
	if move.base_power > 0:
		return ThreatOverlayRenderer.Style.PREVIEW_DAMAGE
	return ThreatOverlayRenderer.Style.PREVIEW_NEUTRAL


## The same intent as one palette color, for the aimed previews drawn as
## lines and frames (shove arrows, the area footprint).
static func move_intent_color(move: Move) -> Color:
	return intent_color(move_range_preview_style(move))


## A preview style's palette color: red damage, green heal, azure neither.
static func intent_color(style: int) -> Color:
	match style:
		ThreatOverlayRenderer.Style.PREVIEW_HEAL:
			return GameColorPalette.get_color("Green", 7)
		ThreatOverlayRenderer.Style.PREVIEW_DAMAGE:
			return GameColorPalette.get_color("Red", 7)
		_:
			return GameColorPalette.get_color("Azure", 7)


func clear_move_range_preview() -> void:
	_move_range_preview_move = null
	if _move_range_preview_renderer != null and is_instance_valid(_move_range_preview_renderer):
		_move_range_preview_renderer.clear()


# --- Displacement preview ------------------------------------------------------
# While the player aims a displacing move at a concrete target, ghosts of the
# future play on the board (DisplacementPreviewRenderer — its header is the
# spec). Driven from InputManager._update_combat_preview, the same choke point
# as the combat preview panel.

var _displacement_preview_renderer: DisplacementPreviewRenderer = null


func preview_displacement(attacker: Unit, target: Unit, move: Move) -> void:
	if attacker == null or target == null or move == null or move.displace_distance <= 0:
		clear_displacement_preview()
		return
	_ensure_displacement_preview_renderer().show_preview(attacker, target, move)


func clear_displacement_preview() -> void:
	if _displacement_preview_renderer != null and is_instance_valid(_displacement_preview_renderer):
		_displacement_preview_renderer.clear()


func _ensure_displacement_preview_renderer() -> DisplacementPreviewRenderer:
	if _displacement_preview_renderer == null or not is_instance_valid(_displacement_preview_renderer):
		_displacement_preview_renderer = DisplacementPreviewRenderer.new()
		_displacement_preview_renderer.name = "DisplacementPreviewRenderer"
		# Same mounting as the move-range renderer: child of this autoload =
		# root-viewport canvas at identity, so world coords pass straight through.
		add_child(_displacement_preview_renderer)
	return _displacement_preview_renderer


# --- Area footprint ------------------------------------------------------------
# While the player aims an area move (or a shaped shove) at a tile, the board
# paints what it covers, turned to the real facing (AreaFootprintRenderer).
# Driven from InputManager._update_combat_preview, beside the displacement
# preview.

var _area_preview_renderer: AreaFootprintRenderer = null


## Paint `move`'s footprint aimed from `attacker` at `target_tile`; a null tile
## or a plain one-target move clears it.
func preview_area(attacker: Unit, target_tile: Tile, move: Move) -> void:
	var footprint := MoveTargeting.get_footprint(attacker, target_tile, move)
	if footprint.is_empty():
		clear_area_preview()
		return
	var victim_cells: Array[Vector2i] = []
	# The aimed unit is hit; a self-cast's user never is.
	if target_tile.current_unit is Unit and target_tile.current_unit != attacker:
		victim_cells.append(Vector2i(target_tile.grid_x, target_tile.grid_y))
	for victim: Unit in MoveTargeting.get_area_victims(attacker, target_tile, move):
		var cell := Vector2i(victim.current_tile.grid_x, victim.current_tile.grid_y)
		if not victim_cells.has(cell):
			victim_cells.append(cell)
	_ensure_area_preview_renderer().show_footprint(footprint, victim_cells, move_intent_color(move),
			intent_color(ThreatOverlayRenderer.Style.PREVIEW_NEUTRAL))


func clear_area_preview() -> void:
	if _area_preview_renderer != null and is_instance_valid(_area_preview_renderer):
		_area_preview_renderer.clear()


func _ensure_area_preview_renderer() -> AreaFootprintRenderer:
	if _area_preview_renderer == null or not is_instance_valid(_area_preview_renderer):
		_area_preview_renderer = AreaFootprintRenderer.new()
		_area_preview_renderer.name = "AreaFootprintRenderer"
		# Same mounting as the move-range renderer: child of this autoload =
		# root-viewport canvas at identity, so world coords pass straight through.
		add_child(_area_preview_renderer)
	return _area_preview_renderer


## The move currently live-painted (null = none). UI and tests read the state
## here instead of poking the renderer.
func move_range_preview_move() -> Move:
	return _move_range_preview_move


# --- Board cursor --------------------------------------------------------------
# The keyboard/controller cursor's "you are here" on the board: §14 corner
# brackets around the tile it points at (TargetCursorRenderer). Worn by both
# of InputManager's board cursors — the free map cursor and the constrained
# attack-target cursor — one at a time. CURSOR model only — mouse hover keeps
# its tile tint and the OS cursor.

func display_target_cursor(tile: Tile) -> void:
	if tile == null:
		clear_target_cursor()
		return
	_ensure_target_cursor_renderer().set_tile(tile)


func clear_target_cursor() -> void:
	if _target_cursor_renderer != null and is_instance_valid(_target_cursor_renderer):
		_target_cursor_renderer.clear()


func target_cursor_tile() -> Tile:
	if _target_cursor_renderer == null or not is_instance_valid(_target_cursor_renderer):
		return null
	return _target_cursor_renderer.target_tile()


func _ensure_target_cursor_renderer() -> TargetCursorRenderer:
	if _target_cursor_renderer == null or not is_instance_valid(_target_cursor_renderer):
		_target_cursor_renderer = TargetCursorRenderer.new()
		_target_cursor_renderer.name = "TargetCursorRenderer"
		add_child(_target_cursor_renderer)
	return _target_cursor_renderer


func _ensure_move_range_preview_renderer() -> ThreatOverlayRenderer:
	if _move_range_preview_renderer == null or not is_instance_valid(_move_range_preview_renderer):
		_move_range_preview_renderer = ThreatOverlayRenderer.new()
		_move_range_preview_renderer.name = "MoveRangePreviewRenderer"
		# Child of this autoload = root-viewport canvas, same space the world
		# renders in; the renderer positions cells via to_local(global), so an
		# identity parent transform reproduces tile positions exactly.
		add_child(_move_range_preview_renderer)
		assert(_move_range_preview_renderer.is_inside_tree(),
				"GridManager: move-range preview renderer failed to enter the tree")
	return _move_range_preview_renderer


## Get all tiles within Manhattan distance of a center tile.
func get_tiles_within_range(center_tile: Tile, attack_range: int) -> Array[Tile]:
	var tiles_in_range: Array[Tile] = []
	if center_tile == null:
		return tiles_in_range

	# Search within bounding box
	for x: int in range(center_tile.grid_x - attack_range, center_tile.grid_x + attack_range + 1):
		for y: int in range(center_tile.grid_y - attack_range, center_tile.grid_y + attack_range + 1):
			var check_tile := get_tile(x, y)
			if check_tile == null:
				continue
			var distance := absi(check_tile.grid_x - center_tile.grid_x) + absi(check_tile.grid_y - center_tile.grid_y)
			if distance <= attack_range and distance > 0:
				tiles_in_range.append(check_tile)

	return tiles_in_range


# =============================================================================
# HOVER / SELECTION
# =============================================================================

func set_hovered_tile(tile: Tile) -> void:
	# Restore previous hovered tile color
	if _hovered_tile != null and _hovered_tile != _selected_tile:
		if _current_movement_range_tiles.has(_hovered_tile):
			_hovered_tile.set_color(GameColors.MOVEMENT_RANGE)
		elif _current_attack_range_tiles.has(_hovered_tile):
			_hovered_tile.set_color(GameColors.ATTACK_RANGE)
		else:
			_hovered_tile.set_color(GameColors.TILE_DEFAULT)

	_hovered_tile = tile

	if _hovered_tile != null and _hovered_tile != _selected_tile:
		if _current_movement_range_tiles.has(_hovered_tile):
			_hovered_tile.set_color(GameColors.MOVEMENT_RANGE_HOVERED)
		elif _current_attack_range_tiles.has(_hovered_tile):
			_hovered_tile.set_color(GameColors.ATTACK_RANGE_HOVERED)
		else:
			_hovered_tile.set_color(GameColors.TILE_HOVERED)


func set_selected_tile(tile: Tile) -> void:
	if _selected_tile != null:
		_selected_tile.set_color(GameColors.TILE_DEFAULT)
	_selected_tile = tile
	if _selected_tile != null:
		_selected_tile.set_color(GameColors.TILE_SELECTED)


func clear_selected_tile() -> void:
	if _selected_tile != null:
		_selected_tile.set_color(GameColors.TILE_DEFAULT)
		_selected_tile = null


# =============================================================================
# A* PATHFINDING
# =============================================================================

## Find shortest path from start_tile to target_tile for the given unit.
## Returns an array of tiles (excluding start, including target).
func find_path(start_tile: Tile, target_tile: Tile, unit: Node2D) -> Array[Tile]:
	var empty_path: Array[Tile] = []
	if start_tile == null or target_tile == null or unit == null:
		return empty_path

	var unit_type: String = _get_unit_type(unit)
	if not target_tile.can_unit_move_to(unit_type):
		return empty_path
	if target_tile.current_unit != null and target_tile != start_tile:
		return empty_path

	# Same movement limits as the range BFS, so a highlighted tile always has a
	# path and the path never cuts through what the range went around. The zone
	# exemption and the leash centre are where the unit stands, not the segment's
	# start (a waypoint).
	var origin: Tile = unit.get("current_tile")
	if origin == null:
		origin = start_tile
	var zone := get_zone_of_control(unit)
	var leash := leash_tiles(unit)
	var diagonal := steps_diagonally(unit)

	var open_list: Array[PathNode] = []
	var closed_set: Dictionary = {}  # Dictionary<Tile, bool>
	var node_map: Dictionary = {}    # Dictionary<Tile, PathNode>

	var start_node := PathNode.new(start_tile)
	start_node.cost_from_start = 0
	start_node.estimated_cost_to_goal = _step_estimate(start_tile, target_tile, diagonal)
	open_list.append(start_node)
	node_map[start_tile] = start_node

	while open_list.size() > 0:
		# Find node with lowest total score
		var current_node: PathNode = open_list[0]
		for i: int in range(1, open_list.size()):
			var candidate: PathNode = open_list[i]
			if candidate.total_path_score < current_node.total_path_score or \
				(candidate.total_path_score == current_node.total_path_score and \
				 candidate.estimated_cost_to_goal < current_node.estimated_cost_to_goal):
				current_node = candidate

		open_list.erase(current_node)
		closed_set[current_node.tile] = true

		# Found target
		if current_node.tile == target_tile:
			return _retrace_path(start_node, current_node)
		if current_node.tile != origin and zone.has(current_node.tile):
			continue

		var neighbors := get_step_neighbors(current_node.tile, diagonal)
		for neighbor: Tile in neighbors:
			if not neighbor.can_unit_move_to(unit_type) or closed_set.has(neighbor):
				continue
			if leash >= 0 and _manhattan_distance(neighbor, origin) > leash:
				continue

			# Route through _tile_blocks_passage so passives (Ghost) and any
			# future pass-through rules apply identically to the BFS preview
			# in get_movement_range. Previously this branch had its own inline
			# ally-vs-enemy check that didn't know about Ghost — units saw
			# "reachable" preview tiles past enemies but find_path couldn't
			# compute a path through them, so clicks silently failed.
			if neighbor != target_tile and _tile_blocks_passage(neighbor, unit):
				continue

			var new_cost := current_node.cost_from_start + _scaled_tile_cost(neighbor, unit_type, unit)

			var neighbor_node: PathNode
			if not node_map.has(neighbor):
				neighbor_node = PathNode.new(neighbor)
				neighbor_node.estimated_cost_to_goal = _step_estimate(neighbor, target_tile, diagonal)
				neighbor_node.cost_from_start = 999999
				node_map[neighbor] = neighbor_node
				open_list.append(neighbor_node)
			else:
				neighbor_node = node_map[neighbor]

			if new_cost < neighbor_node.cost_from_start:
				neighbor_node.cost_from_start = new_cost
				neighbor_node.parent = current_node
				if not open_list.has(neighbor_node):
					open_list.append(neighbor_node)

	# No path found
	DebugConfig.log_grid("No path from %s to %s" % [start_tile.get_coordinates(), target_tile.get_coordinates()])
	return empty_path


## Calculate the total movement cost of a path for a given unit.
func calculate_path_cost(path: Array[Tile], unit: Node2D = null) -> int:
	if path.is_empty():
		return 0
	var total_cost := 0
	var unit_type: String = _get_unit_type(unit)
	for tile: Tile in path:
		total_cost += _scaled_tile_cost(tile, unit_type, unit)
	return total_cost


# =============================================================================
# PRIVATE HELPERS
# =============================================================================

func _manhattan_distance(tile_a: Tile, tile_b: Tile) -> int:
	return absi(tile_a.grid_x - tile_b.grid_x) + absi(tile_a.grid_y - tile_b.grid_y)


## A*'s estimate of the steps left, never above the real cost (every step
## costs at least 1): Chebyshev for a diagonal walker, Manhattan otherwise.
func _step_estimate(tile_a: Tile, tile_b: Tile, diagonal: bool) -> int:
	if diagonal:
		return maxi(absi(tile_a.grid_x - tile_b.grid_x), absi(tile_a.grid_y - tile_b.grid_y))
	return _manhattan_distance(tile_a, tile_b)


func _retrace_path(start_node: PathNode, end_node: PathNode) -> Array[Tile]:
	var path: Array[Tile] = []
	if start_node.tile == end_node.tile:
		return path

	var current_node := end_node
	var safety := 0
	while current_node != start_node and safety < 200:
		safety += 1
		if current_node == null:
			DebugConfig.log_error("GridManager: null node during path retrace")
			break
		path.append(current_node.tile)
		if current_node.parent == null and current_node != start_node:
			DebugConfig.log_error("GridManager: broken parent chain at %s" % current_node.tile.get_coordinates())
			break
		current_node = current_node.parent

	if safety >= 200:
		DebugConfig.log_error("GridManager: path retrace hit safety limit")

	path.reverse()
	return path


## Public accessor for a unit's terrain-type key (its primary ElementalType as a
## string, or Air while it's ALOFT) — the same value movement and pathfinding
## use. MoveTargeting reaches for this when building Extendo's reach predicate,
## so the rule stays single-source.
func get_unit_type(unit: Node2D) -> String:
	return _get_unit_type(unit)


func _get_unit_type(unit: Node2D) -> String:
	if StatusEffectSystem.get_effect_stacks(unit, "ALOFT") > 0:
		return Enums.elemental_type_to_string(Enums.ElementalType.AIR)
	return grounded_unit_type(unit)


## The unit's own terrain key, borrowed flight (ALOFT) aside: the ground it
## can stand on once the flight wears off.
func grounded_unit_type(unit: Node2D) -> String:
	if unit == null:
		return ""
	var character_data: Variant = unit.get("character_data")
	if character_data == null:
		return ""
	var primary_type: Variant = character_data.get("primary_type")
	if primary_type == null:
		return ""
	return Enums.elemental_type_to_string(primary_type)
