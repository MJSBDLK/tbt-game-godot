// The game project as the map editor sees it: the files it reads, and the
// two kinds it writes (map scenes and the mission manifest).
//
// Everything goes through `io`, so the same code runs in the page (a folder
// picked in the browser, or the local server) and in the CLI (the disk):
//   io.readText(path) / io.readBytes(path) / io.writeText(path, text)
//   io.list(directory) → file names
// Paths are relative to the project root, forward slashes, no "res://".
"use strict";

(function (ns) {

const { Tileset, MapScene, TerrainRules, Ops, DrawList } = ns;

const PATHS = {
	tileset: "resources/battle_tileset.tres",
	modifierTerrain: "data/modifier_terrain.json",
	terrainData: "data/terrain_data.json",
	manifest: "data/missions/mission_manifest.json",
	artVariables: "scripts/core/art_variables.gd",
	unitShadow: "scripts/units/unit_shadow.gd",
	maps: "scenes/battle/maps",
	characters: "data/characters",
	battleScene: "scripts/managers/battle_scene.gd",
	campaignManager: "scripts/managers/campaign_manager.gd",
	enemyAi: "scripts/combat/enemy_ai.gd",
	missionCatalog: "scripts/managers/mission_catalog.gd",
	startScreen: "scripts/ui/start_screen.gd",
};
// The resources a new map scene wires up; each has its uid beside it.
const SCENE_SCRIPTS = {
	battleScene: "scripts/managers/battle_scene.gd",
	gridBuilder: "scripts/grid/tilemap_grid_builder.gd",
	cameraController: "scripts/managers/camera_controller.gd",
};

// `static var NAME: type = value` and `const NAME: type = value` lines of a
// GDScript file, numbers and booleans only.
function scriptValues(text) {
	const values = {};
	for (const match of text.matchAll(/^(?:static var|const) (\w+)(?::\s*\w+)?\s*:?=\s*(.+)$/gm)) {
		const raw = match[2].trim();
		if (raw === "true" || raw === "false") values[match[1]] = raw === "true";
		else if (/^-?\d+(\.\d+)?$/.test(raw)) values[match[1]] = Number(raw);
	}
	return values;
}

// The res:// paths in a GDScript array literal: `<declaration> ... = [ ... ]`.
function scriptPaths(text, declaration) {
	const declared = text.indexOf(declaration);
	const start = declared < 0 ? -1 : text.indexOf("= [", declared);
	const end = start < 0 ? -1 : text.indexOf("]", start);
	if (end < 0) return null;
	return [...text.slice(start, end).matchAll(/"res:\/\/([^"]+)"/g)].map((match) => match[1]);
}

// One number the game's scripts define, or a loud stop: the editor follows
// these, and a guess would quietly plan for a different game.
function required(values, name, path) {
	if (typeof values[name] !== "number") throw new Error(`Couldn't read ${name} from ${path}`);
	return values[name];
}

const directoryOf = (path) => path.slice(0, path.lastIndexOf("/"));
const baseName = (path) => path.slice(path.lastIndexOf("/") + 1).replace(/\.[^.]+$/, "");

async function load(io) {
	const tileset = Tileset.parse(await io.readText(PATHS.tileset));
	const rules = TerrainRules.create(
		JSON.parse(await io.readText(PATHS.modifierTerrain)),
		JSON.parse(await io.readText(PATHS.terrainData)));
	const knobs = {
		...scriptValues(await io.readText(PATHS.artVariables)),
		ALPHA_SOLID_THRESHOLD: scriptValues(await io.readText(PATHS.unitShadow)).ALPHA_SOLID_THRESHOLD,
	};
	for (const name of ["SHADOW_INK_ALPHA", "SHADOW_LENGTH", "SHADOW_SQUASH", "SHADOW_LEAN", "TERRAIN_SHADOW_NUDGE_Y", "ALPHA_SOLID_THRESHOLD"]) {
		if (typeof knobs[name] !== "number") throw new Error(`Couldn't read ${name} from the game's scripts`);
	}
	// What the enemy tools plan with (core/encounter.js), each from its owner.
	const missionValues = scriptValues(await io.readText(PATHS.missionCatalog));
	const enemyPool = {};
	for (const path of scriptPaths(await io.readText(PATHS.battleScene), "var enemy_spawn_pool") || []) {
		enemyPool[baseName(path)] = (enemyPool[baseName(path)] || 0) + 1;
	}
	const campaign = scriptPaths(await io.readText(PATHS.startScreen), "const CAMPAIGN_MISSIONS");

	const listings = new Map();
	const listed = async (directory) => {
		if (!listings.has(directory)) listings.set(directory, new Set(await io.list(directory)));
		return listings.get(directory);
	};
	for (const source of tileset.sources.values()) if (source.texture) await listed(directoryOf(source.texture));
	const exists = (path) => listings.has(directoryOf(path)) && listings.get(directoryOf(path)).has(path.slice(path.lastIndexOf("/") + 1));

	const characters = [];
	for (const name of [...await listed(PATHS.characters)].sort()) {
		if (!name.endsWith(".json")) continue;
		const data = JSON.parse(await io.readText(`${PATHS.characters}/${name}`));
		characters.push({
			id: baseName(name),
			name: data.characterName || baseName(name),
			type: data.primaryType || "",
			move: (data.physicalAttributes || {}).moveDistance || 3,
			sprite: String((data.sprite || {}).sheetPath || "").replace(/^res:\/\//, ""),
			stats: data.baseStats || {},
			growths: data.growthRates || {},
			moves: data.basePoolMoves || [],
		});
	}

	const moves = characters.map((character) => character.move).sort((left, right) => left - right);
	return {
		io, tileset, rules, knobs, characters,
		enemyPool,
		levelReach: required(scriptValues(await io.readText(PATHS.campaignManager)), "ENEMY_LEVEL_REACH", PATHS.campaignManager),
		guardReach: required(scriptValues(await io.readText(PATHS.enemyAi)), "GUARD_REACH", PATHS.enemyAi),
		missionDefaults: {
			parTurns: required(missionValues, "DEFAULT_PAR_TURNS", PATHS.missionCatalog),
			dawdleTurns: required(missionValues, "DEFAULT_DAWDLE_TURNS", PATHS.missionCatalog),
		},
		// The move distance most characters have: the squad's pace in estimates.
		squadMove: moves[Math.floor(moves.length / 2)] || 4,
		// The maps the campaign plays, in order (null: the list couldn't be read).
		campaign,
		editing: Ops.context(tileset),
		texturePaths: DrawList.texturePaths(tileset, exists),
		textures: new Map(),
		manifest: JSON.parse(await io.readText(PATHS.manifest)),
		maps: [...await listed(PATHS.maps)].filter((name) => name.endsWith(".tscn")).sort().map((name) => `${PATHS.maps}/${name}`),
	};
}

// "test_map_02" or a full path → the map's project path.
function mapPath(project, nameOrPath) {
	const wanted = baseName(nameOrPath);
	const found = project.maps.find((path) => baseName(path) === wanted);
	if (!found) throw new Error(`No map "${nameOrPath}". Maps: ${project.maps.map(baseName).join(", ")}`);
	return found;
}

async function openMap(project, nameOrPath) {
	const path = mapPath(project, nameOrPath);
	return MapScene.parse(await project.io.readText(path), path);
}

// Godot edits these same files. A map that changed on disk since it was
// opened is never overwritten: the save stops, and the map is reopened.
async function saveMap(project, scene) {
	const text = MapScene.serialize(scene);
	if (text !== scene.text) {
		if ((await project.io.readText(scene.path)) !== scene.text) {
			throw new Error(`${baseName(scene.path)} changed on disk since it was opened (saved from Godot?). Reopen it to carry on; this session's edits to it can't be merged.`);
		}
		await project.io.writeText(scene.path, text);
	}
	scene.text = text;
	scene.dirty.clear();
}

// A new map: `width` × `height` playable cells of `floor`, centred on the
// origin like the existing maps, with `margin` more cells of floor around
// it for the edge fade to fall on, and the boundary stamped. Saved, and
// returned open.
async function createMap(project, name, { width, height, margin = 2, floor = "Regolith" }) {
	if (!/^[a-z][a-z0-9_]*$/.test(name)) throw new Error("A map name is lowercase letters, digits and underscores (test_map_04)");
	const path = `${PATHS.maps}/${name}.tscn`;
	if (project.maps.includes(path)) throw new Error(`${path} already exists`);
	if (!(width >= 3 && height >= 3 && width <= 80 && height <= 80)) throw new Error("A map is 3 to 80 cells on each side");

	const uids = { scene: MapScene.uidText(randomId()) };
	const tilesetHeader = /^\[gd_resource[^\]]*uid="([^"]+)"/.exec(await project.io.readText(PATHS.tileset));
	uids.tileset = tilesetHeader ? tilesetHeader[1] : "";
	for (const [key, scriptPath] of Object.entries(SCENE_SCRIPTS)) {
		uids[key] = (await project.io.readText(`${scriptPath}.uid`)).trim();
	}
	const scene = MapScene.parse(MapScene.template(name, uids), path);

	const minX = -Math.floor(width / 2);
	const minY = -Math.floor(height / 2);
	const play = { minX, minY, maxX: minX + width - 1, maxY: minY + height - 1 };
	const floorBrush = Tileset.findBrush(project.editing.groups.terrain, floor);
	Ops.paint(scene, project.editing, "terrain", floorBrush,
		Ops.rectCells(play.minX - margin, play.minY - margin, play.maxX + margin, play.maxY + margin));
	Ops.setBoundary(scene, project.editing, play);

	await project.io.writeText(path, MapScene.serialize(scene));
	scene.text = MapScene.serialize(scene);
	scene.dirty.clear();
	project.maps = [...project.maps, path].sort();
	return scene;
}

function randomId() {
	let id = 0n;
	for (let index = 0; index < 4; index++) id = (id << 16n) | BigInt(Math.floor(Math.random() * 65536));
	return BigInt.asUintN(62, id) + 1n;
}

// The manifest key of a map: its res:// path.
const manifestKey = (scenePath) => `res://${scenePath}`;

// The mission manifest as text, in the file's own layout: two-space
// indents, and on one line each: an entry of a list (an enemy), a list of
// plain values or of pairs, a table of only plain values (a roster).
function formatManifest(manifest) {
	const isPlain = (value) => value === null || typeof value !== "object";
	const isFlat = (value) => isPlain(value) || (Array.isArray(value) && value.every(isPlain));
	const inline = (value) => {
		if (isPlain(value)) return JSON.stringify(value);
		if (Array.isArray(value)) return `[${value.map(inline).join(", ")}]`;
		return `{${Object.entries(value).map(([key, item]) => `${JSON.stringify(key)}: ${inline(item)}`).join(", ")}}`;
	};
	const format = (value, indent, inList) => {
		const pad = "  ".repeat(indent + 1);
		const close = "  ".repeat(indent);
		if (isPlain(value)) return JSON.stringify(value);
		if (Array.isArray(value)) {
			if (value.every(isPlain) || value.every((item) => Array.isArray(item) && item.every(isPlain))) return inline(value);
			return `[\n${value.map((item) => pad + format(item, indent + 1, true)).join(",\n")}\n${close}]`;
		}
		const entries = Object.entries(value);
		if (entries.length === 0) return "{}";
		if (inList && entries.every(([, item]) => isFlat(item))) return inline(value);
		if (indent > 0 && entries.every(([, item]) => isPlain(item))) return inline(value);
		return `{\n${entries.map(([key, item]) => `${pad}${JSON.stringify(key)}: ${format(item, indent + 1, false)}`).join(",\n")}\n${close}}`;
	};
	return format(manifest, 0, false) + "\n";
}

// Save one map's mission. Only that entry is written over the manifest as
// it stands on disk now, so missions edited elsewhere since are kept.
async function saveManifest(project, scene) {
	const key = manifestKey(scene.path);
	const onDisk = JSON.parse(await project.io.readText(PATHS.manifest));
	if (project.manifest[key]) onDisk[key] = project.manifest[key];
	else delete onDisk[key];
	await project.io.writeText(PATHS.manifest, formatManifest(onDisk));
	project.manifest = onDisk;
}

ns.Project = { PATHS, load, mapPath, openMap, saveMap, createMap, manifestKey, formatManifest, saveManifest, baseName, scriptValues };

})(globalThis.MapEditor = globalThis.MapEditor || {});
