// What a painted map MEANS in play: which terrain each cell ends up as, who
// can walk it, where the spawns and the playable boundary are. The editor
// shows this while you paint, and the encounter generator plans with it.
//
// The game owns these rules; this file follows them and must not invent any:
//   - sprite → terrain:  scripts/grid/modifier_terrain_map.gd over
//     data/modifier_terrain.json
//   - terrain → rules:   scripts/grid/terrain_data_manager.gd over
//     data/terrain_data.json
//   - the three-tier rule, spawns, boundary: scripts/grid/tilemap_grid_builder.gd
"use strict";

(function (ns) {

const { keyOf, cellOf } = ns.MapScene;

const TERRAIN_PROPERTIES = ["walkable", "movePenalty", "attackMultiplier", "defenseMultiplier", "avoidMultiplier"];

// `modifierTerrain` and `terrainData` are the two JSON files, parsed.
function create(modifierTerrain, terrainData) {
	const byPrefix = modifierTerrain.by_prefix || {};
	const bySprite = modifierTerrain.by_sprite || {};

	// The longest by_prefix key `name` starts with, or "".
	function family(name) {
		let best = "";
		for (const prefix of Object.keys(byPrefix)) {
			if (name.startsWith(prefix) && prefix.length > best.length) best = prefix;
		}
		return best;
	}

	// Terrain type of one cell of a sprite's footprint, `row` counted from
	// its north row. "" = no gameplay effect.
	function resolve(name, column, row) {
		const entry = bySprite[name];
		if (entry) {
			if (entry.cells && entry.cells[row] && entry.cells[row][column] !== undefined) return String(entry.cells[row][column]);
			if (entry.rows && entry.rows[row] !== undefined) return String(entry.rows[row]);
		}
		const prefix = family(name);
		return prefix ? String(byPrefix[prefix]) : "";
	}

	// A render hint (occlude, casts_shadow): the sprite's own entry, else the
	// longest "prefix*" wildcard entry that sets it.
	function renderHint(name, key) {
		if (bySprite[name] && bySprite[name][key] !== undefined) return bySprite[name][key];
		let best;
		let bestLength = -1;
		for (const [pattern, entry] of Object.entries(bySprite)) {
			if (!pattern.endsWith("*") || entry[key] === undefined) continue;
			const prefix = pattern.slice(0, -1);
			if (name.startsWith(prefix) && prefix.length > bestLength) {
				best = entry[key];
				bestLength = prefix.length;
			}
		}
		return best;
	}

	// A terrain the game has rules for; a stub holding only a _doc has none.
	function definition(type) {
		const entry = terrainData[type];
		if (!entry || type.startsWith("_") || typeof entry !== "object") return null;
		return TERRAIN_PROPERTIES.some((property) => property in entry) ? entry : null;
	}

	function value(type, property, unitType, fallback) {
		const entry = definition(type);
		const table = entry && entry[property];
		if (!table || typeof table !== "object") return fallback;
		const wanted = String(unitType || "").toUpperCase();
		for (const [key, override] of Object.entries(table)) {
			if (key !== "default" && key.toUpperCase() === wanted) return Number(override);
		}
		return "default" in table ? Number(table.default) : fallback;
	}

	return {
		family,
		resolve,
		isModifier: (name) => Boolean(bySprite[name] && (bySprite[name].rows || bySprite[name].cells)) || family(name) !== "",
		castsShadow: (name) => renderHint(name, "casts_shadow") !== false,
		occludesSolid: (name) => renderHint(name, "occlude") === "solid",
		isKnown: (type) => definition(type) !== null,
		// An unknown terrain is impassable in the game, loudly.
		walkable: (type, unitType) => definition(type) !== null && value(type, "walkable", unitType, 1) > 0,
		moveCost: (type, unitType) => value(type, "movePenalty", unitType, 1),
		defense: (type, unitType) => value(type, "defenseMultiplier", unitType, 1),
		avoid: (type, unitType) => value(type, "avoidMultiplier", unitType, 1),
		attack: (type, unitType) => value(type, "attackMultiplier", unitType, 1),
		terrainTypes: () => Object.keys(terrainData).filter((type) => definition(type) !== null),
		// The unit types a rule may single out, as the rules file lists them.
		unitTypes: () => ((terrainData._doc || {}).unit_types || []).map(String),
	};
}

// Every piece on a layer, anchored at its painted (north-west) cell:
//   [{key, x, y, cell, source, tile, name, width, height}]
// A cell whose source or tile is gone from the tileset has tile === null.
function pieces(scene, layer, tileset) {
	const found = [];
	for (const [key, cell] of scene.layers[layer]) {
		const [x, y] = cellOf(key);
		const source = tileset.sources.get(cell.source) || null;
		const tile = source ? source.tiles.get(keyOf(cell.atlasX, cell.atlasY)) || null : null;
		found.push({
			key, x, y, cell, source, tile,
			name: source ? source.name : "",
			width: tile ? tile.width : 1,
			height: tile ? tile.height : 1,
		});
	}
	return found;
}

// The piece on `layer` whose footprint covers (x, y), or null.
function pieceCovering(scene, layer, tileset, x, y) {
	return pieces(scene, layer, tileset).find((piece) =>
		x >= piece.x && x < piece.x + piece.width && y >= piece.y && y < piece.y + piece.height) || null;
}

// The gameplay grid: a Map from cell key to
//   {x, y, floor, modifier, terrain, piece}
// for every FLOOR cell (a cell with no floor is not on the grid). `terrain`
// is what the game plays: the modifier's terrain when one covers the cell
// (it REPLACES the floor's, never adds), else the floor's.
function grid(scene, tileset, rules) {
	const modifierTerrain = new Map();
	for (const piece of pieces(scene, "modifier", tileset)) {
		if (!piece.name) continue;
		for (let row = 0; row < piece.height; row++) {
			for (let column = 0; column < piece.width; column++) {
				const terrain = rules.resolve(piece.name, column, row);
				if (terrain) modifierTerrain.set(keyOf(piece.x + column, piece.y + row), { terrain, piece: piece.name });
			}
		}
	}
	const cells = new Map();
	for (const [key, cell] of scene.layers.terrain) {
		const [x, y] = cellOf(key);
		const source = tileset.sources.get(cell.source);
		const tile = source && source.tiles.get(keyOf(cell.atlasX, cell.atlasY));
		const floor = (tile && tile.terrainType) || "Plains";
		const modifier = modifierTerrain.get(key);
		cells.set(key, {
			x, y, floor,
			modifier: modifier ? modifier.terrain : "",
			piece: modifier ? modifier.piece : "",
			terrain: modifier ? modifier.terrain : floor,
		});
	}
	return cells;
}

// Spawn layer contents: {players: [{x, y}], enemies: [{x, y, difficulty}],
// boundary: {minX, minY, maxX, maxY} | null}, in tilemap cells. The boundary
// is the rectangle around every Boundary stamp; without one the game plays
// the whole floor.
function spawns(scene, tileset) {
	const result = { players: [], enemies: [], boundary: null };
	for (const piece of pieces(scene, "spawn", tileset)) {
		const faction = piece.tile ? piece.tile.spawnFaction : "";
		if (faction === "Player") result.players.push({ x: piece.x, y: piece.y });
		else if (faction === "Enemy") result.enemies.push({ x: piece.x, y: piece.y, difficulty: piece.tile.spawnDifficulty });
		else if (faction === "Boundary") {
			const box = result.boundary || { minX: piece.x, minY: piece.y, maxX: piece.x, maxY: piece.y };
			box.minX = Math.min(box.minX, piece.x);
			box.minY = Math.min(box.minY, piece.y);
			box.maxX = Math.max(box.maxX, piece.x);
			box.maxY = Math.max(box.maxY, piece.y);
			result.boundary = box;
		}
	}
	return result;
}

// The rectangle units can stand in: the boundary, else the floor's extent.
function playArea(scene, tileset) {
	return spawns(scene, tileset).boundary || ns.MapScene.bounds(scene, ["terrain"]);
}

const inBox = (box, x, y) => Boolean(box) && x >= box.minX && x <= box.maxX && y >= box.minY && y <= box.maxY;

// How far every cell is from `startKeys` for a unit of `unitType`, in
// movement points (a unit spends its move distance each turn): a Map from
// cell key to the cheapest total cost of walking there, entering each cell
// at its terrain's cost, four-way steps, inside `area`. Cells that can't be
// reached aren't in the Map. Other units are ignored, as in GridManager's
// approach field: they move, terrain doesn't.
function travelCosts(gridCells, rules, area, unitType, startKeys) {
	const costs = new Map();
	const heap = [];
	const push = (key, cost) => {
		heap.push([cost, key]);
		for (let child = heap.length - 1; child > 0;) {
			const parent = (child - 1) >> 1;
			if (heap[parent][0] <= heap[child][0]) break;
			[heap[parent], heap[child]] = [heap[child], heap[parent]];
			child = parent;
		}
	};
	const pop = () => {
		const top = heap[0];
		const last = heap.pop();
		if (heap.length > 0) {
			heap[0] = last;
			for (let parent = 0;;) {
				let least = parent;
				for (const child of [parent * 2 + 1, parent * 2 + 2]) {
					if (child < heap.length && heap[child][0] < heap[least][0]) least = child;
				}
				if (least === parent) break;
				[heap[parent], heap[least]] = [heap[least], heap[parent]];
				parent = least;
			}
		}
		return top;
	};
	for (const key of startKeys) {
		if (gridCells.has(key)) {
			costs.set(key, 0);
			push(key, 0);
		}
	}
	while (heap.length > 0) {
		const [cost, key] = pop();
		if (cost > costs.get(key)) continue;
		const { x, y } = gridCells.get(key);
		for (const [dx, dy] of [[1, 0], [-1, 0], [0, 1], [0, -1]]) {
			const nextKey = keyOf(x + dx, y + dy);
			const next = gridCells.get(nextKey);
			if (!next || !inBox(area, next.x, next.y) || !rules.walkable(next.terrain, unitType)) continue;
			const nextCost = cost + rules.moveCost(next.terrain, unitType);
			if (!costs.has(nextKey) || nextCost < costs.get(nextKey)) {
				costs.set(nextKey, nextCost);
				push(nextKey, nextCost);
			}
		}
	}
	return costs;
}

ns.TerrainRules = { create, pieces, pieceCovering, grid, spawns, playArea, inBox, travelCosts };

})(globalThis.MapEditor = globalThis.MapEditor || {});
