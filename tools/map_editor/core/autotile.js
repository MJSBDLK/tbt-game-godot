// Picks the tile of a Webtyler 47-tile sheet for each painted cell, so a
// terrain is painted as an AREA and its edges shape themselves, the way
// Godot's terrain brush does on these sheets (terrain mode "match corners
// and sides").
//
// A cell's neighbors are "the same terrain" when they were painted from the
// same sheet. An empty cell, or one from another sheet, is not: the sheet's
// own edge art shows there. A corner only counts when both sides beside it
// are the same terrain too, which is what makes the set 47 tiles and not 256.
// The mask → tile table comes from the sheet's peering bits in the tileset
// (brush.lookup), never from a table here.
"use strict";

(function (ns) {

const { NEIGHBORS } = ns.Tileset;
const { keyOf, cellOf } = ns.MapScene;

const BIT = Object.fromEntries(NEIGHBORS.map((neighbor, index) => [neighbor.key, 1 << index]));

// The neighbor mask of the cell at (x, y), given `same(dx, dy)`.
function maskAt(same) {
	const north = same(0, -1);
	const east = same(1, 0);
	const south = same(0, 1);
	const west = same(-1, 0);
	let mask = 0;
	if (north) mask |= BIT.top_side;
	if (east) mask |= BIT.right_side;
	if (south) mask |= BIT.bottom_side;
	if (west) mask |= BIT.left_side;
	if (north && east && same(1, -1)) mask |= BIT.top_right_corner;
	if (south && east && same(1, 1)) mask |= BIT.bottom_right_corner;
	if (south && west && same(-1, 1)) mask |= BIT.bottom_left_corner;
	if (north && west && same(-1, -1)) mask |= BIT.top_left_corner;
	return mask;
}

// The [atlasX, atlasY] the sheet behind `brush` shows at (x, y) of `cells`.
function tileFor(cells, brush, x, y) {
	const mask = maskAt((dx, dy) => {
		const neighbor = cells.get(keyOf(x + dx, y + dy));
		return Boolean(neighbor) && neighbor.source === brush.source;
	});
	const tile = brush.lookup.get(mask);
	if (!tile) throw new Error(`${brush.id}: the sheet has no tile for neighbor mask ${mask}`);
	return tile;
}

// After the cells at `changedKeys` were painted or erased: every autotile
// cell in or beside them, as [key, cell] pairs holding the tile it should
// show now. Cells further away can't be affected and are left as painted.
// `autotileBySource` maps a source id to its autotile brush.
function resolveAround(cells, changedKeys, autotileBySource) {
	const affected = new Set();
	for (const key of changedKeys) {
		const [x, y] = cellOf(key);
		for (let dy = -1; dy <= 1; dy++) {
			for (let dx = -1; dx <= 1; dx++) affected.add(keyOf(x + dx, y + dy));
		}
	}
	const updates = [];
	for (const key of affected) {
		const cell = cells.get(key);
		const brush = cell && autotileBySource.get(cell.source);
		if (!brush) continue;
		const [x, y] = cellOf(key);
		const [atlasX, atlasY] = tileFor(cells, brush, x, y);
		if (cell.atlasX !== atlasX || cell.atlasY !== atlasY) {
			updates.push([key, { source: cell.source, atlasX, atlasY, alternative: 0 }]);
		}
	}
	return updates;
}

ns.Autotile = { maskAt, tileFor, resolveAround };

})(globalThis.MapEditor = globalThis.MapEditor || {});
