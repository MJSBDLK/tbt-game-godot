## Area shapes: what a move covers, as a picture. THE ONE SHAPE RESOLVER —
## area hits (MoveTargeting.get_area_victims), shaped shoves (DisplacementSystem
## others_in_shape), the board footprint and the chip glyph all read cells from
## here. Spec: data/design/combat-mechanics.md "AoE" + "Diagonals".
##
## A picture is rows of cells separated by spaces, as written in the move JSON
## ("area", and displace "shape"):
##     ". 2 ."
##     "2 1 2"      1 = full hit, 2 = splash, . = nothing
##     ". 2 ."
## Up is away from the user; the middle cell is where the move lands, so width
## and height are odd. The picture turns with the attack (4 facings).
##
## Shorthand names expand to pictures (picture_from), so every reader gets one:
##   single     the landing cell.
##   diamond(N) every cell within N steps (today's radius blasts).
##   row(N)     N cells across the attack, centred (N odd).
##   line(N)    N cells from the landing cell, running away from the user.
##   ring(N)    the square ring N cells out.
##
## Splash lands SPLASH_DAMAGE_SCALE of the damage and rolls no status. Even
## shapes (the same picture after a quarter turn) aim anywhere; uneven ones
## aim only along the user's row or column (MoveTargeting.aims_straight_only).
class_name AreaShape
extends RefCounted


const FULL: int = 1
const SPLASH: int = 2
## One number for every move: a splash hit lands half the damage.
const SPLASH_DAMAGE_SCALE: float = 0.5

const _TIER_BY_MARK := {"1": FULL, "2": SPLASH, ".": 0}


## The picture for a JSON value: a shorthand name, or an array of rows. Empty
## when it can't be read; picture_problem says why for anything else.
static func picture_from(source: Variant) -> PackedStringArray:
	if source is String or source is StringName:
		return expand_shorthand(String(source))
	if source is Array or source is PackedStringArray:
		var picture := PackedStringArray()
		for row: Variant in source:
			picture.append(String(row))
		return picture
	return PackedStringArray()


## "row(3)" → ["1 1 1"]. Empty for an unknown name or an even row.
static func expand_shorthand(shorthand: String) -> PackedStringArray:
	var kind := shorthand.strip_edges()
	var size := 1
	var open := kind.find("(")
	if open != -1 and kind.ends_with(")"):
		size = int(kind.substr(open + 1, kind.length() - open - 2))
		kind = kind.substr(0, open)
	if size < 1:
		return PackedStringArray()
	var picture := PackedStringArray()
	match kind:
		"single":
			picture.append("1")
		"diamond":
			for y: int in range(-size, size + 1):
				var marks := PackedStringArray()
				for x: int in range(-size, size + 1):
					marks.append("1" if absi(x) + absi(y) <= size else ".")
				picture.append(" ".join(marks))
		"row":
			if size % 2 == 0:
				return PackedStringArray()
			var marks := PackedStringArray()
			marks.resize(size)
			marks.fill("1")
			picture.append(" ".join(marks))
		"line":
			# The landing cell sits in the middle, so the empty half below it
			# keeps the line running away from the user.
			for i: int in range(2 * size - 1):
				picture.append("1" if i < size else ".")
		"ring":
			for y: int in range(-size, size + 1):
				var marks := PackedStringArray()
				for x: int in range(-size, size + 1):
					marks.append("1" if maxi(absi(x), absi(y)) == size else ".")
				picture.append(" ".join(marks))
	return picture


## Why `picture` can't be a shape, or "" when it can.
static func picture_problem(picture: PackedStringArray) -> String:
	if picture.is_empty():
		return "no rows (an unknown shorthand, or an even row(N)?)"
	if picture.size() % 2 == 0:
		return "an even number of rows: the landing cell must be the middle one"
	var width := -1
	for row: String in picture:
		var marks := row.split(" ", false)
		for mark: String in marks:
			if not _TIER_BY_MARK.has(mark):
				return "'%s' isn't a cell: use 1, 2 or ." % mark
		if width == -1:
			width = marks.size()
		elif marks.size() != width:
			return "rows of different widths"
	if width % 2 == 0:
		return "an even width: the landing cell must be the middle one"
	return ""


## The picture as rows of tiers (FULL, SPLASH, 0 = nothing), top row first.
static func tier_rows(picture: PackedStringArray) -> Array[PackedInt32Array]:
	var rows: Array[PackedInt32Array] = []
	for row: String in picture:
		var tiers := PackedInt32Array()
		for mark: String in row.split(" ", false):
			tiers.append(int(_TIER_BY_MARK.get(mark, 0)))
		rows.append(tiers)
	return rows


## The tier of the landing cell (the middle one).
static func landing_tier(picture: PackedStringArray) -> int:
	var rows := tier_rows(picture)
	if rows.is_empty():
		return 0
	var middle_row: PackedInt32Array = rows[rows.size() / 2]
	return middle_row[middle_row.size() / 2] if not middle_row.is_empty() else 0


## Board cells the picture covers when it lands on `landing` facing `facing`
## (a unit step, the attack's GridGeometry.direction_toward), keyed to their
## tier. Zero facing (a self-cast) reads the picture with up = north; only even
## shapes self-cast, so the turn can't matter. Far row first, left to right.
static func cells(picture: PackedStringArray, landing: Vector2i, facing: Vector2i) -> Dictionary:
	assert(facing == Vector2i.ZERO or absi(facing.x) + absi(facing.y) == 1,
			"AreaShape.cells: facing %s isn't a unit step" % facing)
	var forward := facing if facing != Vector2i.ZERO else Vector2i(0, 1)
	# Clockwise from forward in the Y-up grid: facing north, right is east.
	var right := Vector2i(forward.y, -forward.x)
	var rows := tier_rows(picture)
	var middle_row := rows.size() / 2
	var covered := {}
	for row_index: int in range(rows.size()):
		var tiers: PackedInt32Array = rows[row_index]
		var middle_column := tiers.size() / 2
		for column_index: int in range(tiers.size()):
			var tier: int = tiers[column_index]
			if tier == 0:
				continue
			var ahead := middle_row - row_index
			var aside := column_index - middle_column
			covered[landing + forward * ahead + right * aside] = tier
	return covered


## Even = the same picture after a quarter turn (cross, diamond, ring). Even
## shapes aim anywhere; uneven ones only along the user's row or column.
static func is_even(picture: PackedStringArray) -> bool:
	var rows := tier_rows(picture)
	var size := rows.size()
	for row: PackedInt32Array in rows:
		if row.size() != size:
			return false
	for row_index: int in range(size):
		for column_index: int in range(size):
			# Turned clockwise, cell (row, column) comes from (size-1-column, row).
			if rows[row_index][column_index] != rows[size - 1 - column_index][row_index]:
				return false
	return true


## True when any cell is a splash cell.
static func has_splash(picture: PackedStringArray) -> bool:
	for tiers: PackedInt32Array in tier_rows(picture):
		if tiers.has(SPLASH):
			return true
	return false


## A splash hit's damage: half, rounded down, never below 1 while the full hit
## would have done any.
static func splash_damage(damage: int) -> int:
	if damage <= 0:
		return damage
	return maxi(1, floori(damage * SPLASH_DAMAGE_SCALE))
