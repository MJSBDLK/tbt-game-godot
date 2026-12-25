// Every way a map can be edited. The page's mouse tools and the CLI's
// scripted ops both land here, so a map painted by hand and one painted by a
// script are edited by the same code.
//
// Two levels:
//   - paint / erase / fill / setBoundary take TILEMAP cells and return the
//     list of changes they made: [{layer, key, before, after}]. That list is
//     what undo replays backwards (applyChanges).
//   - run(...) is the scripted form, in GAME-GRID coordinates (y up, what
//     the mission manifest and the in-game debug text use). Its op shapes
//     are documented on run itself.
//
// Rules the ops keep:
//   - Autotile sheets are painted as terrain: after any change, the cells in
//     and around it are re-fitted (core/autotile.js). Cells further away
//     keep whatever tile they had, hand-placed ones included.
//   - On the modifier and decoration layers a piece owns its whole
//     footprint: placing one removes any piece it would overlap on that
//     layer, and erasing any cell of a piece removes the piece.
"use strict";

(function (ns) {

const { Tileset, MapScene, Autotile, TerrainRules } = ns;
const { keyOf, cellOf } = MapScene;

const GROUP_OF_LAYER = { terrain: "terrain", modifier: "pieces", decoration: "pieces", spawn: "spawn" };

// What the ops need to know about the tileset, built once per load.
function context(tileset) {
	const groups = Tileset.brushes(tileset);
	const autotileBySource = new Map();
	for (const brush of [...groups.terrain, ...groups.pieces]) {
		if (brush.kind === "autotile") autotileBySource.set(brush.source, brush);
	}
	return { tileset, groups, autotileBySource };
}

const brushesFor = (editing, layer) => editing.groups[GROUP_OF_LAYER[layer]];

function sameCell(left, right) {
	if (!left || !right) return !left && !right;
	return left.source === right.source && left.atlasX === right.atlasX && left.atlasY === right.atlasY
		&& (left.alternative || 0) === (right.alternative || 0);
}

function setCell(scene, layer, key, cell, changes) {
	const cells = scene.layers[layer];
	const before = cells.get(key) || null;
	if (sameCell(before, cell)) return;
	if (cell) cells.set(key, cell);
	else cells.delete(key);
	changes.push({ layer, key, before, after: cell });
}

// One change a cell, however many times an op touched it, and none for a
// cell that ended where it started. Marks the layers that really changed.
function settle(scene, changes) {
	const byCell = new Map();
	for (const change of changes) {
		const id = `${change.layer}|${change.key}`;
		const first = byCell.get(id);
		if (first) first.after = change.after;
		else byCell.set(id, { ...change });
	}
	const settled = [...byCell.values()].filter((change) => !sameCell(change.before, change.after));
	for (const change of settled) scene.dirty.add(change.layer);
	return settled;
}

function refit(scene, editing, layer, keys, changes) {
	for (const [key, cell] of Autotile.resolveAround(scene.layers[layer], keys, editing.autotileBySource)) {
		setCell(scene, layer, key, cell, changes);
	}
}

function removeOverlapping(scene, editing, layer, x, y, width, height, changes) {
	for (const piece of TerrainRules.pieces(scene, layer, editing.tileset)) {
		const apart = piece.x >= x + width || piece.x + piece.width <= x || piece.y >= y + height || piece.y + piece.height <= y;
		if (!apart) setCell(scene, layer, piece.key, null, changes);
	}
}

// Paint `brush` at each [x, y]. A piece's [x, y] is its north-west cell.
function paint(scene, editing, layer, brush, cellList) {
	const changes = [];
	const isPieceLayer = GROUP_OF_LAYER[layer] === "pieces";
	for (const [x, y] of cellList) {
		const key = keyOf(x, y);
		const existing = scene.layers[layer].get(key);
		// Already this sheet: keep its tile, the refit below decides.
		if (brush.kind === "autotile" && existing && existing.source === brush.source) continue;
		if (isPieceLayer) removeOverlapping(scene, editing, layer, x, y, brush.footprint[0], brush.footprint[1], changes);
		setCell(scene, layer, key, { source: brush.source, atlasX: brush.atlasX, atlasY: brush.atlasY, alternative: 0 }, changes);
	}
	const keys = changes.map((change) => change.key).concat(cellList.map(([x, y]) => keyOf(x, y)));
	refit(scene, editing, layer, keys, changes);
	return settle(scene, changes);
}

function erase(scene, editing, layer, cellList) {
	const changes = [];
	for (const [x, y] of cellList) {
		if (GROUP_OF_LAYER[layer] === "pieces") removeOverlapping(scene, editing, layer, x, y, 1, 1, changes);
		else setCell(scene, layer, keyOf(x, y), null, changes);
	}
	refit(scene, editing, layer, changes.map((change) => change.key), changes);
	return settle(scene, changes);
}

// What a flood fill treats as "the same" as the cell it started on.
function identityAt(scene, editing, layer, x, y) {
	const cell = scene.layers[layer].get(keyOf(x, y));
	if (!cell) return "empty";
	return editing.autotileBySource.has(cell.source) ? `sheet ${cell.source}` : `${cell.source}:${cell.atlasX}:${cell.atlasY}`;
}

// The connected area around (x, y) that looks like it, inside `limit`
// ({minX, minY, maxX, maxY}); an empty area has no other edge to stop at.
function floodCells(scene, editing, layer, x, y, limit) {
	if (!TerrainRules.inBox(limit, x, y)) return [];
	const wanted = identityAt(scene, editing, layer, x, y);
	const seen = new Set([keyOf(x, y)]);
	const queue = [[x, y]];
	for (let index = 0; index < queue.length; index++) {
		const [currentX, currentY] = queue[index];
		for (const [dx, dy] of [[1, 0], [-1, 0], [0, 1], [0, -1]]) {
			const nextX = currentX + dx;
			const nextY = currentY + dy;
			const key = keyOf(nextX, nextY);
			if (seen.has(key) || !TerrainRules.inBox(limit, nextX, nextY)) continue;
			if (identityAt(scene, editing, layer, nextX, nextY) !== wanted) continue;
			seen.add(key);
			queue.push([nextX, nextY]);
		}
	}
	return queue;
}

// Cells of the rectangle between two corners, stepping by the brush's
// footprint so multi-cell pieces tile it without overlapping.
function rectCells(fromX, fromY, toX, toY, footprint = [1, 1]) {
	const cells = [];
	for (let y = Math.min(fromY, toY); y <= Math.max(fromY, toY); y += footprint[1]) {
		for (let x = Math.min(fromX, toX); x <= Math.max(fromX, toX); x += footprint[0]) cells.push([x, y]);
	}
	return cells;
}

// The playable rectangle: Boundary stamps on its four corners, replacing
// any that were there. (A spawn sitting on a corner is replaced too: the
// spawn layer holds one stamp a cell.)
function setBoundary(scene, editing, box) {
	const changes = [];
	const boundaryBrush = editing.groups.spawn.find((brush) => brush.faction === "Boundary");
	if (!boundaryBrush) throw new Error("The tileset has no Boundary stamp");
	for (const piece of TerrainRules.pieces(scene, "spawn", editing.tileset)) {
		if (piece.tile && piece.tile.spawnFaction === "Boundary") setCell(scene, "spawn", piece.key, null, changes);
	}
	if (box) {
		const corners = [[box.minX, box.minY], [box.maxX, box.minY], [box.minX, box.maxY], [box.maxX, box.maxY]];
		changes.push(...paint(scene, editing, "spawn", boundaryBrush, corners));
	}
	return settle(scene, changes);
}

// Replay a change list: forwards (redo) or backwards (undo).
function applyChanges(scene, changes, backwards) {
	const ordered = backwards ? [...changes].reverse() : changes;
	for (const change of ordered) {
		const cell = backwards ? change.before : change.after;
		if (cell) scene.layers[change.layer].set(change.key, cell);
		else scene.layers[change.layer].delete(change.key);
		scene.dirty.add(change.layer);
	}
}

// One scripted op, in game-grid coordinates ([x, y], y up). Returns the
// changes. The shapes:
//   {op: "paint",  layer, brush, cells: [[x, y], ...]}
//   {op: "rect",   layer, brush, from: [x, y], to: [x, y]}
//   {op: "fill",   layer, brush, at: [x, y]}
//   {op: "erase",  layer, cells: [...]}   or   {op: "erase", layer, from, to}
//   {op: "clear",  layer}
//   {op: "boundary", from: [x, y], to: [x, y]}   or   {op: "boundary", clear: true}
// `layer` is terrain | modifier | decoration | spawn; `brush` is a brush id
// (Tileset.findBrush: case and punctuation don't matter). A multi-cell piece
// is placed by its NORTH-WEST cell.
function run(scene, editing, op) {
	const toCell = ([x, y]) => [x, -y];
	if (op.op === "boundary") {
		if (op.clear) return setBoundary(scene, editing, null);
		const [fromX, fromY] = toCell(op.from);
		const [toX, toY] = toCell(op.to);
		return setBoundary(scene, editing, {
			minX: Math.min(fromX, toX), maxX: Math.max(fromX, toX), minY: Math.min(fromY, toY), maxY: Math.max(fromY, toY),
		});
	}
	if (!MapScene.LAYERS.includes(op.layer)) throw new Error(`Unknown layer "${op.layer}" (${MapScene.LAYERS.join(", ")})`);
	const brush = op.brush === undefined ? null : Tileset.findBrush(brushesFor(editing, op.layer), op.brush);
	const needBrush = () => {
		if (!brush) throw new Error(`"${op.op}" needs a brush`);
		return brush;
	};
	const span = () => rectCells(...toCell(op.from), ...toCell(op.to), brush ? brush.footprint : [1, 1]);
	switch (op.op) {
		case "paint": return paint(scene, editing, op.layer, needBrush(), op.cells.map(toCell));
		case "rect": return paint(scene, editing, op.layer, needBrush(), span());
		case "fill": {
			const limit = MapScene.bounds(scene, ["terrain"]);
			return paint(scene, editing, op.layer, needBrush(), floodCells(scene, editing, op.layer, ...toCell(op.at), limit));
		}
		case "erase": return erase(scene, editing, op.layer, op.cells ? op.cells.map(toCell) : span());
		case "clear": return erase(scene, editing, op.layer, [...scene.layers[op.layer].keys()].map(cellOf));
		default: throw new Error(`Unknown op "${op.op}"`);
	}
}

ns.Ops = { context, brushesFor, paint, erase, floodCells, rectCells, setBoundary, applyChanges, run, sameCell };

})(globalThis.MapEditor = globalThis.MapEditor || {});
