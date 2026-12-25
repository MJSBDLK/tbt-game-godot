// The editor's core against the game's real files: node --test tools/map_editor/tests/
// Reading tests use the project as it is; anything that saves goes to a
// sandbox copy (sandbox.js).
"use strict";

const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const { test } = require("node:test");

const core = require("../core/index.js");
const { diskIo } = require("../mapedit.js");
const sandbox = require("./sandbox.js");

const { Project, MapScene, Tileset, Autotile, TerrainRules, Ops, Validate } = core;
const { ROOT } = sandbox;
const loaded = Project.load(diskIo(ROOT));
const mapText = (name) => fs.readFileSync(path.join(ROOT, "scenes/battle/maps", `${name}.tscn`), "utf8");

test("the page loads the core files Node loads, in the same order", () => {
	const html = fs.readFileSync(path.join(__dirname, "../index.html"), "utf8");
	const tags = [...html.matchAll(/<script src="core\/(\w+)\.js">/g)].map((match) => match[1]);
	assert.deepEqual(tags, core.FILES);
});

test("the tileset gives every layer its brushes", async () => {
	const { editing } = await loaded;
	const { terrain, pieces, spawn } = editing.groups;
	assert.equal(terrain[0].id, "Regolith", "plain floor leads the palette");
	const sheets = terrain.filter((brush) => brush.kind === "autotile");
	assert.ok(sheets.length >= 6, "the Webtyler floor sheets");
	for (const sheet of sheets) assert.equal(sheet.lookup.size, 47, `${sheet.id}: a 47-tile blob sheet`);
	assert.deepEqual(Tileset.findBrush(pieces, "castle_a").footprint, [2, 2]);
	assert.equal(Tileset.findBrush(pieces, "mountain").kind, "autotile");
	assert.deepEqual(spawn.map((brush) => brush.id), ["Player", "Enemy", "Boundary", ...core.Encounter.BUCKETS.map((bucket) => `Enemy:${bucket}`)]);
	assert.throws(() => Tileset.findBrush(pieces, "no_such_piece"), /No brush/);
});

test("a map opened and saved untouched is the same file, byte for byte", async () => {
	const project = await loaded;
	assert.ok(project.maps.length >= 5);
	for (const scenePath of project.maps) {
		const text = fs.readFileSync(path.join(ROOT, scenePath), "utf8");
		assert.equal(MapScene.serialize(MapScene.parse(text, scenePath)), text, scenePath);
	}
});

test("cells survive the trip through tile_map_data", () => {
	const cells = new Map([["-3,2", { source: 4, atlasX: 11, atlasY: 3, alternative: 0 }], ["0,-7", { source: 110, atlasX: 1, atlasY: 1, alternative: 0 }]]);
	const bytes = Uint8Array.from(atob(MapScene.encodeCells(cells)), (character) => character.charCodeAt(0));
	assert.equal(bytes.length, 2 + 12 * 2);
	assert.deepEqual([...MapScene.decodeCells(bytes).entries()].sort(), [...cells.entries()].sort());
});

// Godot painted these layers with its own terrain solver; ours must pick the
// same tile for every cell. (Maps with hand-placed tiles aren't listed.)
for (const [map, layer] of [["test_map_01", "terrain"], ["test_map_03", "terrain"], ["test_map_02", "modifier"]]) {
	test(`autotiling agrees with Godot on ${map}'s ${layer} layer`, async () => {
		const { editing } = await loaded;
		const cells = MapScene.parse(mapText(map), map).layers[layer];
		let checked = 0;
		for (const [key, cell] of cells) {
			const brush = editing.autotileBySource.get(cell.source);
			if (!brush) continue;
			assert.deepEqual(Autotile.tileFor(cells, brush, ...MapScene.cellOf(key)), [cell.atlasX, cell.atlasY], `${map} ${layer} ${key}`);
			checked++;
		}
		assert.ok(checked > 50, "the layer has autotiled cells to check");
	});
}

test("a modifier's terrain replaces the floor's, never adds to it", async () => {
	const project = await loaded;
	const { rules } = project;
	assert.equal(rules.resolve("castle_a", 0, 0), "Wall");
	assert.equal(rules.resolve("castle_a", 0, 1), "Castle");
	assert.ok(rules.isModifier("mountain_a"));
	assert.equal(rules.walkable("NoSuchTerrain", ""), false, "a terrain with no rules is impassable, as in the game");

	const scene = MapScene.parse(mapText("empty_test_map"), "scenes/battle/maps/empty_test_map.tscn");
	const floor = TerrainRules.grid(scene, project.tileset, rules).get("0,0").terrain;
	Ops.paint(scene, project.editing, "modifier", Tileset.findBrush(project.editing.groups.pieces, "castle_a"), [[0, 0]]);
	Ops.paint(scene, project.editing, "decoration", Tileset.findBrush(project.editing.groups.pieces, "castle_a"), [[4, 0]]);
	const grid = TerrainRules.grid(scene, project.tileset, rules);
	assert.deepEqual([grid.get("0,0").terrain, grid.get("1,1").terrain], ["Wall", "Castle"]);
	assert.equal(grid.get("0,0").floor, floor);
	assert.equal(grid.get("4,0").terrain, floor, "the same piece on the decoration layer changes nothing");
});

test("painting autotiles the neighbours, and undo puts the file back exactly", async () => {
	const { editing } = await loaded;
	const text = mapText("empty_test_map");
	const scene = MapScene.parse(text, "scenes/battle/maps/empty_test_map.tscn");
	const water = Tileset.findBrush(editing.groups.terrain, "Water");
	const steps = [
		Ops.paint(scene, editing, "terrain", water, Ops.rectCells(-2, -1, 1, 1)),
		Ops.paint(scene, editing, "terrain", water, [[2, 0]]),
		Ops.erase(scene, editing, "terrain", [[0, 0]]),
	];
	for (const [key, cell] of scene.layers.terrain) {
		if (cell.source !== water.source) continue;
		assert.deepEqual(Autotile.tileFor(scene.layers.terrain, water, ...MapScene.cellOf(key)), [cell.atlasX, cell.atlasY], `water at ${key}`);
	}
	assert.equal(scene.layers.terrain.has("0,0"), false);
	assert.notEqual(MapScene.serialize(scene), text);
	assert.deepEqual(MapScene.parse(MapScene.serialize(scene), scene.path).layers.terrain, scene.layers.terrain, "what's saved is what's painted");
	for (const changes of steps.reverse()) Ops.applyChanges(scene, changes, true);
	assert.equal(MapScene.serialize(scene), text);
});

test("a piece replaces what it overlaps, and erasing any of its cells removes it", async () => {
	const { editing } = await loaded;
	const scene = MapScene.parse(mapText("empty_test_map"), "scenes/battle/maps/empty_test_map.tscn");
	const castle = Tileset.findBrush(editing.groups.pieces, "castle_a");
	Ops.paint(scene, editing, "modifier", castle, [[0, 0]]);
	Ops.paint(scene, editing, "modifier", castle, [[1, 1]]);
	assert.deepEqual([...scene.layers.modifier.keys()], ["1,1"], "the second castle overlapped the first");
	Ops.erase(scene, editing, "modifier", [[2, 2]]);
	assert.equal(scene.layers.modifier.size, 0, "erased by its far corner");
});

test("the boundary is four corner stamps, and scripted ops speak the game's grid", async () => {
	const project = await loaded;
	const scene = MapScene.parse(mapText("empty_test_map"), "scenes/battle/maps/empty_test_map.tscn");
	Ops.run(scene, project.editing, { op: "boundary", from: [-4, 3], to: [5, -2] });
	assert.deepEqual(TerrainRules.spawns(scene, project.tileset).boundary, { minX: -4, minY: -3, maxX: 5, maxY: 2 });
	Ops.run(scene, project.editing, { op: "paint", layer: "spawn", brush: "enemy:high", cells: [[2, 1]] });
	assert.deepEqual(TerrainRules.spawns(scene, project.tileset).enemies.filter((spawn) => spawn.difficulty === "High").map((spawn) => [spawn.x, spawn.y]), [[2, -1]]);
	assert.throws(() => Ops.run(scene, project.editing, { op: "paint", layer: "sky", brush: "x", cells: [] }), /Unknown layer/);
});

test("the mission manifest is rewritten in its own layout", async () => {
	const text = fs.readFileSync(path.join(ROOT, Project.PATHS.manifest), "utf8");
	assert.equal(Project.formatManifest(JSON.parse(text)), text);
});

test("the campaign's maps have nothing for the game to trip on", async () => {
	const project = await loaded;
	assert.ok(project.campaign.length > 0, "CAMPAIGN_MISSIONS was read");
	for (const scenePath of project.campaign) {
		const findings = Validate.check(project, await Project.openMap(project, scenePath));
		assert.deepEqual(findings.filter((finding) => finding.level === "error"), [], scenePath);
	}
});

test("the numbers the editor follows are read from the game's scripts", async () => {
	const project = await loaded;
	for (const knob of ["SHADOW_INK_ALPHA", "SHADOW_LENGTH", "SHADOW_SQUASH", "SHADOW_LEAN", "ALPHA_SOLID_THRESHOLD"]) assert.equal(typeof project.knobs[knob], "number", knob);
	assert.ok(project.levelReach > 0 && project.guardReach > 0);
	assert.ok(Object.keys(project.enemyPool).length > 0, "BattleScene.enemy_spawn_pool was read");
	for (const id of Object.keys(project.enemyPool)) assert.ok(project.characters.some((character) => character.id === id), `${id} has a character file`);
	assert.ok(project.rules.unitTypes().includes("Plant"));
});

test("a new map is a scene Godot's own layout, playable area bounded and floored", async () => {
	const box = sandbox.create();
	try {
		const project = await Project.load(diskIo(box.root));
		const scene = await Project.createMap(project, "zz_new_map", { width: 12, height: 8, margin: 2, floor: "Regolith" });
		const text = fs.readFileSync(path.join(box.root, scene.path), "utf8");
		assert.match(text, /^\[gd_scene format=4 uid="uid:\/\/[a-y0-8]+"\]/);
		assert.equal(MapScene.serialize(MapScene.parse(text, scene.path)), text);
		assert.equal(scene.layers.terrain.size, 16 * 12);
		const area = TerrainRules.playArea(scene, project.tileset);
		assert.deepEqual([area.maxX - area.minX + 1, area.maxY - area.minY + 1], [12, 8]);
		assert.ok(TerrainRules.inBox(area, 0, 0), "centred on the origin");
		assert.deepEqual(Validate.check(project, scene).filter((finding) => finding.level === "error").map((finding) => finding.message), ["No player spawns", "No enemy spawns"]);
		await assert.rejects(Project.createMap(project, "zz_new_map", { width: 12, height: 8 }), /already exists/);
		await assert.rejects(Project.createMap(project, "Bad Name", { width: 12, height: 8 }), /lowercase/);
		assert.equal(fs.existsSync(path.join(ROOT, scene.path)), false, "the real project wasn't written");
	} finally {
		box.remove();
	}
});

test("saving never overwrites what changed on disk in the meantime", async () => {
	const box = sandbox.create();
	try {
		const project = await Project.load(diskIo(box.root));
		const scene = await Project.openMap(project, "test_map_01");
		const file = path.join(box.root, scene.path);
		Ops.run(scene, project.editing, { op: "paint", layer: "terrain", brush: "Water", cells: [[0, 0]] });
		fs.writeFileSync(file, fs.readFileSync(file, "utf8") + "\n; touched in Godot\n");
		await assert.rejects(Project.saveMap(project, scene), /changed on disk/);
		assert.match(fs.readFileSync(file, "utf8"), /touched in Godot/);

		// The manifest: this map's mission goes in, another mission edited meanwhile stays.
		const manifestFile = path.join(box.root, Project.PATHS.manifest);
		const elsewhere = JSON.parse(fs.readFileSync(manifestFile, "utf8"));
		elsewhere["res://scenes/battle/maps/test_map_02.tscn"].par_turns = 99;
		fs.writeFileSync(manifestFile, Project.formatManifest(elsewhere));
		project.manifest[Project.manifestKey(scene.path)].display_name = "Renamed Here";
		await Project.saveManifest(project, scene);
		const saved = JSON.parse(fs.readFileSync(manifestFile, "utf8"));
		assert.equal(saved["res://scenes/battle/maps/test_map_01.tscn"].display_name, "Renamed Here");
		assert.equal(saved["res://scenes/battle/maps/test_map_02.tscn"].par_turns, 99);
	} finally {
		box.remove();
	}
});
