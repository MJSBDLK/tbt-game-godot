// resources/battle_tileset.tres as the editor's palette. Nothing here is
// hardcoded per sheet or per sprite: every brush is derived from what the
// tileset declares, so a sheet registered by tools/register_autotile_modifier.gd
// or a sprite minted by tools/register_modifier_tiles.gd shows up on the next
// load with no change to the editor.
//
// How a tile becomes a brush:
//   - a source whose tiles carry terrain peering bits is a Webtyler autotile
//     sheet: ONE brush, painted as a terrain (core/autotile.js picks the tile).
//     is_modifier decides whether it paints the floor or the piece layers.
//   - a source holding one is_modifier tile is a sprite (a stamped piece).
//   - a tile with spawn_faction is a spawn or boundary stamp.
//   - any other tile with a terrain_type is a plain floor stamp (Regolith).
"use strict";

(function (ns) {

const { parseSections, parseValue } = ns.GodotText;

// The eight neighbors a peering bit can name, clockwise from north. A tile's
// `peering` mask has bit `1 << index` set for each neighbor it expects to be
// the same terrain. y grows SOUTH, as in a TileMapLayer.
const NEIGHBORS = [
	{ key: "top_side", dx: 0, dy: -1 },
	{ key: "top_right_corner", dx: 1, dy: -1 },
	{ key: "right_side", dx: 1, dy: 0 },
	{ key: "bottom_right_corner", dx: 1, dy: 1 },
	{ key: "bottom_side", dx: 0, dy: 1 },
	{ key: "bottom_left_corner", dx: -1, dy: 1 },
	{ key: "left_side", dx: -1, dy: 0 },
	{ key: "top_left_corner", dx: -1, dy: -1 },
];
const FULL_MASK = 255;

function hexColor(color) {
	if (!color || color.type !== "Color") return "#888888";
	return "#" + color.args.slice(0, 3)
		.map((channel) => Math.round(Math.max(0, Math.min(1, channel)) * 255).toString(16).padStart(2, "0"))
		.join("");
}

function resourcePath(path) {
	return String(path).replace(/^res:\/\//, "");
}

// The tileset text as {tileSize, terrains, sources}. A source:
//   {id, name, texture, tiles: Map<"x,y", tile>}
// and a tile:
//   {atlasX, atlasY, width, height, terrain, peering, terrainType,
//    isModifier, spawnFaction, spawnDifficulty}
function parse(text) {
	const sections = parseSections(text);
	const texturePaths = {};
	const sourcesByResourceId = {};
	const resource = sections.find((section) => section.tag === "resource");
	if (!resource) throw new Error("battle_tileset.tres has no [resource] section");

	const customLayerNames = {};
	const terrains = [];
	let tileSize = 32;
	for (const entry of resource.properties) {
		const value = parseValue(entry.raw);
		const layer = /^custom_data_layer_(\d+)\/name$/.exec(entry.key);
		const terrain = /^terrain_set_0\/terrain_(\d+)\/(name|color)$/.exec(entry.key);
		if (layer) customLayerNames[layer[1]] = value;
		else if (terrain) {
			const index = Number(terrain[1]);
			terrains[index] = terrains[index] || { name: "", color: "#888888" };
			if (terrain[2] === "name") terrains[index].name = value;
			else terrains[index].color = hexColor(value);
		} else if (entry.key === "tile_size") tileSize = value.args[0];
	}

	for (const section of sections) {
		if (section.tag === "ext_resource") texturePaths[section.attributes.id] = resourcePath(section.attributes.path);
		if (section.tag !== "sub_resource" || section.attributes.type !== "TileSetAtlasSource") continue;
		const source = { id: -1, name: "", texture: "", tiles: new Map() };
		const tileAt = (atlasX, atlasY) => {
			const key = `${atlasX},${atlasY}`;
			if (!source.tiles.has(key)) {
				source.tiles.set(key, {
					atlasX, atlasY, width: 1, height: 1, terrain: -1, peering: 0,
					terrainType: "", isModifier: false, spawnFaction: "", spawnDifficulty: "",
				});
			}
			return source.tiles.get(key);
		};
		for (const entry of section.properties) {
			const value = parseValue(entry.raw);
			if (entry.key === "resource_name") source.name = value;
			else if (entry.key === "texture") source.texture = texturePaths[value.args[0]] || "";
			const match = /^(\d+):(\d+)\/(.+)$/.exec(entry.key);
			if (!match) continue;
			const tile = tileAt(Number(match[1]), Number(match[2]));
			const field = match[3];
			if (field === "size_in_atlas") [tile.width, tile.height] = value.args;
			else if (field === "0/terrain") tile.terrain = value;
			else if (field.startsWith("0/terrains_peering_bit/")) {
				const index = NEIGHBORS.findIndex((neighbor) => neighbor.key === field.slice("0/terrains_peering_bit/".length));
				if (index >= 0 && value >= 0) tile.peering |= 1 << index;
			} else if (field.startsWith("0/custom_data_")) {
				const layerName = customLayerNames[field.slice("0/custom_data_".length)];
				if (layerName === "terrain_type") tile.terrainType = value;
				else if (layerName === "is_modifier") tile.isModifier = value === true;
				else if (layerName === "spawn_faction") tile.spawnFaction = value;
				else if (layerName === "spawn_difficulty") tile.spawnDifficulty = value;
			}
		}
		sourcesByResourceId[section.attributes.id] = source;
	}

	const sources = new Map();
	for (const entry of resource.properties) {
		const match = /^sources\/(\d+)$/.exec(entry.key);
		if (!match) continue;
		const source = sourcesByResourceId[parseValue(entry.raw).args[0]];
		if (!source) continue;
		source.id = Number(match[1]);
		sources.set(source.id, source);
	}
	return { tileSize, terrains, sources };
}

function isAutotile(source) {
	for (const tile of source.tiles.values()) if (tile.terrain >= 0) return true;
	return false;
}

// Every brush the tileset can paint, by the layer group it belongs to:
//   {terrain: [...], pieces: [...], spawn: [...]}
// `pieces` serves both the modifier and the decoration layer: one sprite
// library, and the layer painted on decides gameplay.
// A brush: {id, label, kind, source, atlasX, atlasY, footprint, ...}, where
// atlasX/atlasY is the tile to stamp (or to show, for an autotile brush) and
// `lookup` (autotile only) maps a neighbor mask to [atlasX, atlasY].
function brushes(tileset) {
	const groups = { terrain: [], pieces: [], spawn: [] };
	const ids = [...tileset.sources.keys()].sort((left, right) => left - right);
	for (const id of ids) {
		const source = tileset.sources.get(id);
		const tiles = [...source.tiles.values()];
		if (tiles.length === 0) continue;
		if (isAutotile(source)) {
			const first = tiles.find((tile) => tile.terrain >= 0);
			const lookup = new Map();
			for (const tile of tiles) if (tile.terrain >= 0) lookup.set(tile.peering, [tile.atlasX, tile.atlasY]);
			const terrainName = (tileset.terrains[first.terrain] || {}).name || `Terrain ${first.terrain}`;
			// The palette shows a floor sheet by its interior tile and a piece
			// sheet by the tile that stands alone.
			const shown = lookup.get(first.isModifier ? 0 : FULL_MASK) || [first.atlasX, first.atlasY];
			(first.isModifier ? groups.pieces : groups.terrain).push({
				id: first.isModifier && source.name ? source.name : terrainName,
				label: terrainName,
				kind: "autotile",
				source: id,
				atlasX: shown[0],
				atlasY: shown[1],
				footprint: [1, 1],
				lookup,
				terrainType: first.terrainType,
				color: (tileset.terrains[first.terrain] || {}).color || "#888888",
				deprecated: source.texture.includes("/deprecated/"),
			});
			continue;
		}
		for (const tile of tiles) {
			const base = { source: id, atlasX: tile.atlasX, atlasY: tile.atlasY, footprint: [tile.width, tile.height] };
			if (tile.spawnFaction) {
				const suffix = tile.spawnDifficulty ? `:${tile.spawnDifficulty}` : "";
				groups.spawn.push({
					...base,
					id: tile.spawnFaction + suffix,
					label: tile.spawnFaction === "Enemy" ? `Enemy${tile.spawnDifficulty ? " · " + tile.spawnDifficulty : ""}` : tile.spawnFaction,
					kind: "spawn",
					faction: tile.spawnFaction,
					difficulty: tile.spawnDifficulty,
				});
			} else if (tile.isModifier && source.name) {
				groups.pieces.push({ ...base, id: source.name, label: source.name, kind: "sprite" });
			} else if (tile.terrainType) {
				groups.terrain.push({ ...base, id: tile.terrainType, label: tile.terrainType, kind: "stamp", terrainType: tile.terrainType });
			}
		}
	}
	// Plain floor first (it's what a new map is filled with), retired sheets last.
	const rank = (brush) => (brush.deprecated ? 2 : brush.kind === "stamp" ? 0 : 1);
	groups.terrain.sort((left, right) => rank(left) - rank(right));
	return groups;
}

const normalize = (text) => String(text).toLowerCase().replace(/[^a-z0-9]/g, "");

// The brush a person (or a script) means by `query`: its id, ignoring case
// and punctuation, else the one brush whose id starts with it. Throws with
// the candidates when it's unknown or ambiguous.
function findBrush(list, query) {
	const wanted = normalize(query);
	const exact = list.filter((brush) => normalize(brush.id) === wanted || normalize(brush.label) === wanted);
	if (exact.length >= 1) return exact[0];
	const starts = list.filter((brush) => normalize(brush.id).startsWith(wanted) || normalize(brush.label).startsWith(wanted));
	if (starts.length === 1) return starts[0];
	const names = (starts.length > 1 ? starts : list).map((brush) => brush.id).join(", ");
	throw new Error(starts.length > 1 ? `"${query}" matches several brushes: ${names}` : `No brush "${query}". Known: ${names}`);
}

// The brush that painted a cell, or null (a tile the palette can't paint).
function brushOfCell(list, cell) {
	if (!cell) return null;
	return list.find((brush) => brush.source === cell.source
		&& (brush.kind === "autotile" || (brush.atlasX === cell.atlasX && brush.atlasY === cell.atlasY))) || null;
}

ns.Tileset = { NEIGHBORS, FULL_MASK, parse, isAutotile, brushes, findBrush, brushOfCell };

})(globalThis.MapEditor = globalThis.MapEditor || {});
