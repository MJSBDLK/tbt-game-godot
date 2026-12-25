#!/usr/bin/env node
// The map editor from a terminal: the same core the page runs (core/), on
// the files on disk. Made so a map can be read, painted, checked and looked
// at without a browser, by a person or by an agent.
//
//   node tools/map_editor/mapedit.js help
//
// Positions are GAME-GRID cells, x east and y NORTH: what the mission
// manifest's "at" and the in-game debug text use. (The .tscn stores y
// south; the core flips it.)
"use strict";

const fs = require("fs");
const path = require("path");
const core = require("./core/index.js");
const raster = require("./node/raster.js");

const { Project, MapScene, TerrainRules, Ops, DrawList, Validate, Encounter } = core;
// The game project: the one this file sits in, unless MAP_EDITOR_ROOT names
// another (the tests point it at a throwaway copy).
const ROOT = path.resolve(process.env.MAP_EDITOR_ROOT || path.join(__dirname, "../.."));

const HELP = `Map editor CLI. Positions are game-grid cells: x east, y north.

  maps                          every map, its size and what's on it
  palette                       the brushes each layer can be painted with
  info <map>                    one map in detail, with its findings
  show <map> [--all]            the map as text: terrain, spawns, lineup
  render <map> <out.png> [--scale 2] [--plain] [--grid]
                                the map as a picture (--plain: art only)
  new <name> --size 20x11 [--floor Regolith] [--margin 2]
  apply <map> [--ops '<json>' | --file ops.json] [--dry-run]
                                run edit ops (a JSON list; stdin if neither
                                flag is given), then check and save
  encounter <map> [dials] [--write]
                                place the enemies from a plan and say what the
                                squad would meet; saved only with --write.
                                No dials: the readout of what's there now.
  validate [map ...]            check maps (all of them by default)
  serve [--port 8765]           the editor page, for any browser
  shot <map> <out.png> [--layer enemies] [--size 1440x900] [--eval '<js>']
                                a picture of the editor PAGE with the map
                                open (headless Chrome, Brave, Edge or
                                Chromium; CHROME_BIN picks one). --eval runs
                                in the page first (MapEditor.app is the app).

Encounter dials (each starts from the map's stored plan, else a default):
  --preset easy|normal|hard|brutal   count, strength and aggression at once
  --count 8          enemies in all, pinned ones included
  --groups 3         how many clusters they stand in
  --strength 0.5     levels against the squad: -2 (weak) .. 2 (strong)
  --aggression 0.6   the share that charges from turn 1: 0 .. 1; the rest hold
  --distance 0.5     0 = on the squad's doorstep .. 1 = the far end of the map
  --roster grunt=2,bandit=1          who, by weight
  --leader napdawg --guards 2        a held leader at the back, and its guards
  --seed 7 | --reroll                another arrangement of the same plan
  --unpin            let the plan move the hand-placed enemies too

Edit ops (apply):
  {"op": "paint", "layer": "terrain", "brush": "Water / Regolith", "cells": [[0, 0], [1, 0]]}
  {"op": "rect",  "layer": "terrain", "brush": "road", "from": [-3, 2], "to": [4, 2]}
  {"op": "fill",  "layer": "terrain", "brush": "blue sand", "at": [0, 0]}
  {"op": "paint", "layer": "modifier", "brush": "castle_a", "cells": [[2, 3]]}
  {"op": "paint", "layer": "spawn", "brush": "Player", "cells": [[-6, 1], [-6, -1]]}
  {"op": "erase", "layer": "decoration", "from": [0, 0], "to": [3, 3]}
  {"op": "clear", "layer": "spawn"}
  {"op": "boundary", "from": [-10, 5], "to": [9, -5]}
  {"op": "enemy", "at": [5, 1], "character": "grunt", "order": "hold", "bucket": "High"}
  {"op": "enemy", "at": [5, 1], "order": "guard", "guard": "napdawg"}
  {"op": "enemy", "at": [5, 1], "to": [6, 2]}      {"op": "enemy", "at": [5, 1], "remove": true}
Layers: terrain, modifier, decoration, spawn. A brush is named as "palette"
lists it; case and punctuation don't matter, and a unique start is enough.
A multi-cell piece is placed by its north-west cell. An "enemy" op writes
the spawn stamp and the mission's lineup together, and pins that enemy
against re-rolls. Orders: charge, hold, guard. Level buckets: VeryLow, Low,
Normal, High, VeryHigh, Miniboss, Boss.`;

const diskIo = (root) => ({
	readText: async (file) => fs.readFileSync(path.join(root, file), "utf8"),
	readBytes: async (file) => new Uint8Array(fs.readFileSync(path.join(root, file))),
	writeText: async (file, text) => fs.writeFileSync(path.join(root, file), text),
	list: async (directory) => fs.readdirSync(path.join(root, directory)),
});

// ["render", "m", "--scale", "2", "--grid"] → {positional: ["render", "m"], flags: {scale: "2", grid: true}}
function parseArguments(argv) {
	const positional = [];
	const flags = {};
	for (let index = 0; index < argv.length; index++) {
		if (!argv[index].startsWith("--")) positional.push(argv[index]);
		else if (index + 1 < argv.length && !argv[index + 1].startsWith("--")) flags[argv[index].slice(2)] = argv[++index];
		else flags[argv[index].slice(2)] = true;
	}
	return { positional, flags };
}

const name = (scenePath) => Project.baseName(scenePath);
const mission = (project, scene) => project.manifest[Project.manifestKey(scene.path)] || null;

function describeSize(project, scene) {
	const area = TerrainRules.playArea(scene, project.tileset);
	const floor = MapScene.bounds(scene, ["terrain"]);
	if (!floor) return "empty";
	const [west, north] = MapScene.gridOf(area.minX, area.minY);
	const [east, south] = MapScene.gridOf(area.maxX, area.maxY);
	return `${area.maxX - area.minX + 1}x${area.maxY - area.minY + 1} playable, x ${west}..${east}, y ${south}..${north}`
		+ ` (floor ${floor.maxX - floor.minX + 1}x${floor.maxY - floor.minY + 1})`;
}

function printFindings(findings) {
	if (findings.length === 0) console.log("  no findings");
	for (const finding of findings) console.log(`  ${finding.level.toUpperCase()}: ${finding.message}`);
}

// Counts of what's painted on a layer, by brush id.
function tally(project, scene, layer) {
	const counts = new Map();
	for (const cell of scene.layers[layer].values()) {
		const brush = core.Tileset.brushOfCell(Ops.brushesFor(project.editing, layer), cell);
		const id = brush ? brush.id : `source ${cell.source} (${cell.atlasX},${cell.atlasY})`;
		counts.set(id, (counts.get(id) || 0) + 1);
	}
	return [...counts.entries()].sort((left, right) => right[1] - left[1]).map(([id, count]) => `${id} x${count}`).join(", ");
}

// One character a terrain type in the text view; anything unlisted gets the
// next free letter.
const TERRAIN_GLYPHS = {
	Regolith: ".", Plains: ".", Sand: ":", Water: "~", Road: "=", Rock: "^", Plant: "t", VolcanicPlant: "v",
	Volcano: "V", Crater: "o", StoneEdifice: "#", Wall: "W", Castle: "C", Bridge: "H",
};

function showMap(project, scene, showAll) {
	const grid = TerrainRules.grid(scene, project.tileset, project.rules);
	const { players, enemies } = TerrainRules.spawns(scene, project.tileset);
	const area = TerrainRules.playArea(scene, project.tileset);
	const box = showAll ? MapScene.bounds(scene, ["terrain"]) : area;
	if (!box) return console.log("(empty map)");
	const glyphs = { ...TERRAIN_GLYPHS };
	const spare = "abcdefghijklmnpqrsuwxyz".split("").filter((letter) => !Object.values(glyphs).includes(letter));
	const lineup = new Map(((mission(project, scene) || {}).enemies || []).map((entry) => [`${entry.at[0]},${-entry.at[1]}`, entry]));
	const used = new Set();
	const marks = new Map();
	for (const spawn of players) marks.set(`${spawn.x},${spawn.y}`, "P");
	for (const spawn of enemies) marks.set(`${spawn.x},${spawn.y}`, "E");

	const columns = [];
	for (let x = box.minX; x <= box.maxX; x++) columns.push(x);
	console.log("     " + columns.map((x) => (x % 5 === 0 ? String(x).padEnd(2) : "  ")).join("").trimEnd());
	for (let y = box.minY; y <= box.maxY; y++) {
		let row = String(-y).padStart(4) + " ";
		for (const x of columns) {
			const key = `${x},${y}`;
			const cell = grid.get(key);
			let glyph = " ";
			if (cell) {
				if (!TerrainRules.inBox(area, x, y)) glyph = ",";
				else {
					if (!glyphs[cell.terrain]) glyphs[cell.terrain] = spare.shift() || "?";
					glyph = glyphs[cell.terrain];
					used.add(cell.terrain);
				}
			}
			row += glyph + (marks.get(key) || " ");
		}
		console.log(row.trimEnd());
	}
	const legend = [...used].map((type) => {
		const walk = project.rules.walkable(type, "") ? `cost ${project.rules.moveCost(type, "")}` : "impassable";
		return `${glyphs[type]} ${type} (${walk})`;
	});
	console.log(`\nTerrain: ${legend.join(", ")}${showAll ? ";  , out of bounds" : ""}`);
	console.log(`Spawns: ${players.length} player (P), ${enemies.length} enemy (E)`);
	for (const spawn of enemies) {
		const entry = lineup.get(`${spawn.x},${spawn.y}`);
		const who = entry ? `${entry.character}, ${entry.order || "charge"}${entry.guard ? " " + entry.guard : ""}` : "unlisted (random pool)";
		console.log(`  E (${spawn.x}, ${-spawn.y})  ${spawn.difficulty || "Default"}  ${who}`);
	}
}

// The map as pixels. Editor view by default: out-of-bounds floor dimmed,
// the boundary outlined, spawn stamps, and the lineup's units standing on
// their spawns. `plain` leaves only what the game draws.
function renderMap(project, scene, { scale, plain, grid }) {
	const size = project.tileset.tileSize;
	const lists = DrawList.build(scene, project.tileset, project.rules, project.textures, project.knobs);
	const extent = DrawList.extent([...lists.terrain, ...lists.pieces]);
	if (!extent) throw new Error("Nothing painted to render");
	const target = raster.canvas(extent.width * scale, extent.height * scale, [24, 22, 30]);
	const draw = (items) => items.forEach((item) => raster.blit(target, project.textures, item, extent.x, extent.y, scale));
	draw(lists.terrain);
	draw(lists.pieces);
	const area = TerrainRules.playArea(scene, project.tileset);
	const toBox = (minX, minY, maxX, maxY) => ({ x: minX * size, y: minY * size, width: (maxX - minX + 1) * size, height: (maxY - minY + 1) * size });
	if (grid) {
		const floor = MapScene.bounds(scene, ["terrain"]);
		for (let x = floor.minX; x <= floor.maxX; x++) {
			for (let y = floor.minY; y <= floor.maxY; y++) raster.rectangle(target, toBox(x, y, x, y), [255, 255, 255, 0.12], extent.x, extent.y, scale, 1);
		}
	}
	if (!plain) {
		const floor = MapScene.bounds(scene, ["terrain"]);
		for (let x = floor.minX; x <= floor.maxX; x++) {
			for (let y = floor.minY; y <= floor.maxY; y++) {
				if (!TerrainRules.inBox(area, x, y)) raster.rectangle(target, toBox(x, y, x, y), [0, 0, 0, 0.45], extent.x, extent.y, scale);
			}
		}
		raster.rectangle(target, toBox(area.minX, area.minY, area.maxX, area.maxY), [255, 255, 255, 0.8], extent.x, extent.y, scale, scale);
		draw(lists.spawn.map((item) => ({ ...item, alpha: 0.75 })));
		for (const entry of (mission(project, scene) || {}).enemies || []) {
			const character = project.characters.find((candidate) => candidate.id === entry.character);
			if (!character || !character.sprite || !fs.existsSync(path.join(ROOT, character.sprite))) continue;
			if (!project.textures.has(character.sprite)) {
				for (const [key, texture] of raster.loadTextures(ROOT, [character.sprite])) project.textures.set(key, texture);
			}
			// Frame 0 of the idle strip (square frames), body centred on the cell.
			const frame = project.textures.get(character.sprite).height;
			raster.blit(target, project.textures, {
				texture: character.sprite, sx: 0, sy: 0, sw: frame, sh: frame, alpha: 1, shadow: false,
				dx: entry.at[0] * size + size / 2 - frame / 2, dy: -entry.at[1] * size + size / 2 - frame / 2,
			}, extent.x, extent.y, scale);
		}
	}
	return target;
}

async function readOps(flags) {
	let text;
	if (typeof flags.ops === "string") text = flags.ops;
	else if (typeof flags.file === "string") text = fs.readFileSync(flags.file, "utf8");
	else text = fs.readFileSync(0, "utf8");
	const ops = JSON.parse(text);
	return Array.isArray(ops) ? ops : [ops];
}

// An "enemy" op of apply, in game-grid cells like the rest.
function enemyOp(project, scene, op) {
	const toCell = ([x, y]) => [x, -y];
	if (!Array.isArray(op.at)) throw new Error('An "enemy" op needs "at": [x, y]');
	if (op.remove) return Encounter.remove(project, scene, toCell(op.at));
	if (op.to) return Encounter.move(project, scene, toCell(op.at), toCell(op.to));
	const fields = {};
	for (const field of ["character", "order", "guard", "bucket", "pinned"]) if (op[field] !== undefined) fields[field] = op[field];
	return Encounter.place(project, scene, toCell(op.at), fields);
}

// The map's plan (stored, else the default) with the command line's dials on top.
function planFromFlags(project, scene, flags) {
	const stored = (mission(project, scene) || {}).encounter;
	let plan = stored ? Encounter.normalize(stored, project) : Encounter.defaultPlan(project, scene);
	if (flags.unpin) plan.pinned = [];
	if (flags.preset) plan = Encounter.withPreset(plan, String(flags.preset), project, scene);
	for (const dial of ["count", "groups", "strength", "aggression", "distance", "guards", "seed"]) {
		if (flags[dial] === undefined) continue;
		if (!Number.isFinite(Number(flags[dial]))) throw new Error(`--${dial} takes a number`);
		plan[dial] = Number(flags[dial]);
	}
	if (flags.reroll) plan.seed = Math.floor(Math.random() * 1000000);
	if (flags.leader !== undefined) plan.leader = flags.leader === true || flags.leader === "none" ? "" : String(flags.leader);
	if (typeof flags.roster === "string") {
		plan.roster = {};
		for (const part of flags.roster.split(",")) {
			const [id, weight] = part.split("=");
			if (!project.characters.some((character) => character.id === id)) throw new Error(`--roster: no character "${id}" in data/characters`);
			plan.roster[id] = weight === undefined ? 1 : Number(weight);
		}
	}
	if (plan.leader && !project.characters.some((character) => character.id === plan.leader)) throw new Error(`--leader: no character "${plan.leader}"`);
	return Encounter.normalize(plan, project);
}

const commands = {
	async maps(project) {
		for (const scenePath of project.maps) {
			const scene = await Project.openMap(project, scenePath);
			const { players, enemies } = TerrainRules.spawns(scene, project.tileset);
			const entry = mission(project, scene);
			const findings = Validate.check(project, scene);
			console.log(`${name(scenePath).padEnd(20)} ${describeSize(project, scene)}; ${players.length}P ${enemies.length}E; `
				+ `${entry ? `"${entry.display_name}"` : "not in manifest"}; ${Validate.worst(findings)}`);
		}
	},

	async palette(project) {
		const { terrain, pieces, spawn } = project.editing.groups;
		console.log("terrain layer:");
		for (const brush of terrain) {
			console.log(`  ${brush.id.padEnd(28)} ${brush.kind === "autotile" ? "autotile sheet" : "single tile"} → ${brush.terrainType}${brush.deprecated ? "  (retired art)" : ""}`);
		}
		console.log("modifier and decoration layers (one library; on the modifier layer a piece changes the terrain):");
		for (const brush of pieces) {
			const [width, height] = brush.footprint;
			const rows = [];
			for (let row = 0; row < height; row++) rows.push(project.rules.resolve(brush.id, 0, row) || "no effect");
			console.log(`  ${brush.id.padEnd(28)} ${brush.kind === "autotile" ? "autotile sheet" : `${width}x${height}`.padEnd(14)} → ${[...new Set(rows)].join(" over ")}`);
		}
		console.log("spawn layer:");
		console.log("  " + spawn.map((brush) => brush.id).join(", "));
	},

	async info(project, { positional }) {
		const scene = await Project.openMap(project, positional[1]);
		console.log(`${scene.path}\n  ${describeSize(project, scene)}`);
		for (const layer of MapScene.LAYERS) console.log(`  ${layer}: ${scene.layers[layer].size} cells${scene.layers[layer].size ? " — " + tally(project, scene, layer) : ""}`);
		const entry = mission(project, scene);
		console.log(entry ? `  manifest: "${entry.display_name}", par ${entry.par_turns}, dawdle ${entry.dawdle_turns}, ${(entry.enemies || []).length} in the lineup` : "  manifest: not listed");
		console.log("findings:");
		printFindings(Validate.check(project, scene));
	},

	async show(project, { positional, flags }) {
		showMap(project, await Project.openMap(project, positional[1]), Boolean(flags.all));
	},

	async render(project, { positional, flags }) {
		if (!positional[2]) throw new Error("render <map> <out.png>");
		const scene = await Project.openMap(project, positional[1]);
		project.textures = raster.loadTextures(ROOT, project.texturePaths);
		const image = renderMap(project, scene, { scale: Number(flags.scale || 2), plain: Boolean(flags.plain), grid: Boolean(flags.grid) });
		fs.writeFileSync(positional[2], raster.encode(image));
		console.log(`${positional[2]}: ${image.width}x${image.height}`);
	},

	async new(project, { positional, flags }) {
		const size = /^(\d+)x(\d+)$/.exec(String(flags.size || ""));
		if (!positional[1] || !size) throw new Error("new <name> --size 20x11 [--floor Regolith] [--margin 2]");
		const scene = await Project.createMap(project, positional[1], {
			width: Number(size[1]), height: Number(size[2]),
			margin: flags.margin === undefined ? 2 : Number(flags.margin), floor: flags.floor || "Regolith",
		});
		console.log(`Created ${scene.path}: ${describeSize(project, scene)}`);
		console.log("Next: paint it (apply), place enemies (encounter). The campaign plays it once it's in CAMPAIGN_MISSIONS (scripts/ui/start_screen.gd).");
	},

	async apply(project, { positional, flags }) {
		const scene = await Project.openMap(project, positional[1]);
		let lineupChanged = false;
		for (const op of await readOps(flags)) {
			if (op.op === "enemy") {
				enemyOp(project, scene, op);
				lineupChanged = true;
				console.log(`enemy at (${op.at.join(", ")}): ${op.remove ? "removed" : op.to ? `moved to (${op.to.join(", ")})` : "set"}`);
				continue;
			}
			const changes = Ops.run(scene, project.editing, op);
			console.log(`${op.op}${op.layer ? " " + op.layer : ""}${op.brush ? ` "${op.brush}"` : ""}: ${changes.length} cell(s) changed`);
		}
		console.log("findings:");
		printFindings(Validate.check(project, scene));
		if (flags["dry-run"]) return console.log("Dry run: nothing saved.");
		await Project.saveMap(project, scene);
		if (lineupChanged) await Project.saveManifest(project, scene);
		console.log(`Saved ${scene.path}${lineupChanged ? " and the mission manifest" : ""}`);
	},

	async encounter(project, { positional, flags }) {
		const scene = await Project.openMap(project, positional[1]);
		const dials = ["preset", "count", "groups", "strength", "aggression", "distance", "roster", "leader", "guards", "seed", "reroll", "unpin"];
		if (!dials.some((dial) => flags[dial] !== undefined)) {
			showMap(project, scene, false);
			console.log("\n" + Encounter.summary(project, scene).lines.join("\n"));
			const stored = (mission(project, scene) || {}).encounter;
			return console.log(stored ? `Plan: ${JSON.stringify(stored)}` : "No plan stored: these enemies were placed by hand.");
		}
		const plan = planFromFlags(project, scene, flags);
		const result = Encounter.generate(project, scene, plan);
		Encounter.write(project, scene, result.enemies, plan);
		showMap(project, scene, false);
		console.log("\n" + Encounter.summary(project, scene).lines.join("\n"));
		for (const warning of result.warnings) console.log(`WARNING: ${warning}`);
		console.log(`Plan: ${JSON.stringify(mission(project, scene).encounter)}`);
		console.log("findings:");
		printFindings(Validate.check(project, scene));
		if (!flags.write) return console.log("Not saved: add --write to keep it.");
		await Project.saveMap(project, scene);
		await Project.saveManifest(project, scene);
		console.log(`Saved ${scene.path} and the mission manifest`);
	},

	async validate(project, { positional }) {
		let failed = false;
		for (const scenePath of positional.length > 1 ? positional.slice(1) : project.maps) {
			const scene = await Project.openMap(project, scenePath);
			const findings = Validate.check(project, scene);
			console.log(`${name(scene.path)}: ${Validate.worst(findings)}`);
			printFindings(findings);
			failed = failed || Validate.worst(findings) === "error";
		}
		if (failed) process.exitCode = 1;
	},

	async serve(project, { flags }) {
		require("./node/server.js").serve(ROOT, Number(flags.port || 8765));
	},

	async shot(project, { positional, flags }) {
		if (!positional[2]) throw new Error("shot <map> <out.png> [--layer enemies] [--size 1440x900] [--eval '<js>']");
		const size = /^(\d+)x(\d+)$/.exec(String(flags.size || "1440x900"));
		if (!size) throw new Error("--size takes WIDTHxHEIGHT");
		const page = await require("./node/page_probe.js").open(ROOT, { width: Number(size[1]), height: Number(size[2]) });
		try {
			await page.openMap(Project.baseName(Project.mapPath(project, positional[1])));
			if (flags.layer) await page.evaluate(`MapEditor.app.setLayer(${JSON.stringify(String(flags.layer))})`);
			if (typeof flags.eval === "string") console.log("eval:", JSON.stringify(await page.evaluate(flags.eval)));
			await page.screenshot(positional[2]);
			console.log(`${positional[2]}: the page at ${size[1]}x${size[2]}`);
			for (const error of page.errors) console.log(`PAGE ERROR: ${error}`);
			if (page.errors.length > 0) process.exitCode = 1;
		} finally {
			page.close();
		}
	},
};

async function main() {
	const parsed = parseArguments(process.argv.slice(2));
	const command = commands[parsed.positional[0]];
	if (!command) return console.log(HELP);
	await command(await Project.load(diskIo(ROOT)), parsed);
}

if (require.main === module) {
	main().catch((error) => {
		console.error(`mapedit: ${error.message}`);
		process.exitCode = 1;
	});
}

module.exports = { ROOT, diskIo, renderMap, showMap };
