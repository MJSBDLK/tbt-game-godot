// Enemy placement (core/encounter.js) on the game's real maps. Nothing here
// saves: every scene and manifest is an in-memory copy.
"use strict";

const assert = require("node:assert/strict");
const { test } = require("node:test");

const core = require("../core/index.js");
const { diskIo } = require("../mapedit.js");
const { ROOT } = require("./sandbox.js");

const { Project, MapScene, TerrainRules, Ops, Validate, Encounter } = core;
const { keyOf } = MapScene;

// A fresh project each time: tests write lineups into the manifest in memory.
const open = async (map) => {
	const project = await Project.load(diskIo(ROOT));
	return { project, scene: await Project.openMap(project, map) };
};
const plan = (project, scene, dials) => Encounter.normalize({ ...Encounter.defaultPlan(project, scene), pinned: [], ...dials }, project);
const cells = (enemies) => enemies.map((enemy) => keyOf(enemy.x, enemy.y)).sort();
const describe = (enemies) => enemies.map((enemy) => [enemy.x, enemy.y, enemy.character, enemy.order, enemy.bucket].join(" ")).sort();

test("the same plan on the same map places the same enemies", async () => {
	const { project, scene } = await open("test_map_03");
	const dials = plan(project, scene, { count: 12, groups: 3, seed: 41 });
	const first = Encounter.generate(project, scene, dials);
	assert.equal(first.enemies.length, 12);
	assert.deepEqual(first.warnings, []);
	assert.deepEqual(describe(Encounter.generate(project, scene, dials).enemies), describe(first.enemies));
	assert.notDeepEqual(cells(Encounter.generate(project, scene, { ...dials, seed: 42 }).enemies), cells(first.enemies), "another seed, another arrangement");
});

test("every placed enemy stands somewhere the game can use", async () => {
	for (const map of ["test_map_01", "test_map_02", "test_map_03"]) {
		const { project, scene } = await open(map);
		const result = Encounter.generate(project, scene, plan(project, scene, { count: 10, groups: 3, seed: 7, leader: "napdawg", guards: 2 }));
		const grid = TerrainRules.grid(scene, project.tileset, project.rules);
		const area = TerrainRules.playArea(scene, project.tileset);
		const players = TerrainRules.spawns(scene, project.tileset).players.map((spawn) => keyOf(spawn.x, spawn.y));
		const depth = TerrainRules.travelCosts(grid, project.rules, area, "", players);
		assert.equal(new Set(cells(result.enemies)).size, result.enemies.length, `${map}: one enemy a cell`);
		for (const enemy of result.enemies) {
			const key = keyOf(enemy.x, enemy.y);
			const type = project.characters.find((character) => character.id === enemy.character).type;
			assert.ok(TerrainRules.inBox(area, enemy.x, enemy.y) && project.rules.walkable(grid.get(key).terrain, type), `${map}: ${key} is playable ground`);
			assert.ok(depth.get(key) >= Encounter.SAFE_GAP, `${map}: ${key} is outside the squad's first move`);
			assert.ok(!players.includes(key));
		}
		Encounter.write(project, scene, result.enemies, null);
		assert.deepEqual(Validate.check(project, scene).filter((finding) => finding.level !== "note").map((finding) => finding.message), [], map);
	}
});

test("one more enemy adds one and moves nobody", async () => {
	const { project, scene } = await open("test_map_03");
	let before = null;
	for (let count = 4; count <= 14; count++) {
		const now = describe(Encounter.generate(project, scene, plan(project, scene, { count, groups: 3, seed: 5 })).enemies);
		assert.equal(now.length, count);
		if (before) assert.deepEqual(before.filter((enemy) => !now.includes(enemy)), [], `count ${count} kept the ${count - 1} before it`);
		before = now;
	}
});

test("aggression turns holders into chargers, a few at a time", async () => {
	const { project, scene } = await open("test_map_03");
	const chargers = (aggression) => Encounter.generate(project, scene, plan(project, scene, { count: 12, groups: 3, seed: 9, aggression }))
		.enemies.filter((enemy) => enemy.order === "charge").map((enemy) => keyOf(enemy.x, enemy.y));
	assert.equal(chargers(0).length, 0);
	assert.equal(chargers(1).length, 12);
	let before = [];
	for (const aggression of [0.25, 0.5, 0.75, 1]) {
		const now = chargers(aggression);
		assert.ok(now.length > before.length, `more charge at ${aggression}`);
		assert.deepEqual(before.filter((key) => !now.includes(key)), [], "nobody who charged went back to holding");
		before = now;
	}
});

test("strength moves the level buckets, and levels follow the game's bands", async () => {
	const { project, scene } = await open("test_map_03");
	const average = (strength) => Encounter.summary(project, scene, Encounter.generate(project, scene, plan(project, scene, { count: 12, strength })).enemies).levels.average;
	assert.ok(average(-2) < average(0) && average(0) < average(2));
	assert.ok(Math.abs(average(0)) < 0.5, "even strength centres on the squad's median");
	const reach = project.levelReach;
	assert.deepEqual([Encounter.levelOffsets(project, "VeryLow").low, Encounter.levelOffsets(project, "VeryHigh").high], [-reach, reach]);
	assert.equal(Encounter.levelOffsets(project, "Normal").middle, 0);
	assert.ok(Encounter.levelOffsets(project, "Boss").low >= reach, "bosses sit above the band");
});

test("the roster's weights decide who shows up", async () => {
	const { project, scene } = await open("test_map_03");
	const result = Encounter.generate(project, scene, plan(project, scene, { count: 12, roster: { grunt: 3, bandit: 1 } }));
	const count = (id) => result.enemies.filter((enemy) => enemy.character === id).length;
	assert.deepEqual([count("grunt"), count("bandit")], [9, 3]);
});

test("a leader holds the back with its guards beside it", async () => {
	const { project, scene } = await open("test_map_03");
	const result = Encounter.generate(project, scene, plan(project, scene, { count: 10, groups: 3, leader: "napdawg", guards: 3, roster: { grunt: 1, bandit: 1 } }));
	const leaders = result.enemies.filter((enemy) => enemy.character === "napdawg");
	assert.equal(leaders.length, 1);
	assert.deepEqual([leaders[0].order, leaders[0].bucket], ["hold", "Miniboss"]);
	const guards = result.enemies.filter((enemy) => enemy.order === "guard");
	assert.equal(guards.length, 3);
	for (const guard of guards) {
		assert.equal(guard.guard, "napdawg");
		assert.ok(Math.abs(guard.x - leaders[0].x) + Math.abs(guard.y - leaders[0].y) <= project.guardReach, "within the AI's guard reach");
	}
	const depthOf = new Map(TerrainRules.travelCosts(TerrainRules.grid(scene, project.tileset, project.rules), project.rules,
		TerrainRules.playArea(scene, project.tileset), "", TerrainRules.spawns(scene, project.tileset).players.map((spawn) => keyOf(spawn.x, spawn.y))));
	const depths = result.enemies.map((enemy) => depthOf.get(keyOf(enemy.x, enemy.y))).sort((left, right) => right - left);
	assert.ok(depthOf.get(keyOf(leaders[0].x, leaders[0].y)) >= depths[3], "the leader is among the deepest");
});

test("a map's hand-placed enemies are pinned, and survive every re-roll", async () => {
	const { project, scene } = await open("test_map_01");
	const byHand = describe(Encounter.current(project, scene));
	assert.equal(byHand.length, 6);
	const start = Encounter.defaultPlan(project, scene);
	assert.equal(start.pinned.length, 6);
	for (const seed of [1, 2, 3]) {
		const result = Encounter.generate(project, scene, { ...start, count: 9, seed });
		assert.equal(result.enemies.length, 9);
		assert.deepEqual(byHand.filter((enemy) => !describe(result.enemies).includes(enemy)), []);
	}
});

test("writing keeps the stamps and the lineup in step, and undoes cleanly", async () => {
	const { project, scene } = await open("test_map_02");
	const key = Project.manifestKey(scene.path);
	const textBefore = MapScene.serialize(scene);
	const entryBefore = structuredClone(project.manifest[key]);
	const dials = plan(project, scene, { count: 7, leader: "squash", guards: 1 });
	const result = Encounter.generate(project, scene, dials);
	const step = Encounter.write(project, scene, result.enemies, dials);

	const stamps = TerrainRules.spawns(scene, project.tileset).enemies;
	assert.deepEqual(stamps.map((spawn) => `${keyOf(spawn.x, spawn.y)} ${spawn.difficulty}`).sort(), result.enemies.map((enemy) => `${keyOf(enemy.x, enemy.y)} ${enemy.bucket}`).sort());
	const mission = project.manifest[key];
	assert.deepEqual(mission.enemies.map((entry) => keyOf(entry.at[0], -entry.at[1])).sort(), cells(result.enemies));
	assert.ok(mission.enemies.every((entry) => (entry.order === "guard") === ("guard" in entry)), "only a guard names a ward (MissionCatalog asserts it)");
	assert.deepEqual(mission.encounter, dials);
	assert.equal(mission.display_name, entryBefore.display_name, "the rest of the mission is untouched");
	assert.deepEqual(describe(Encounter.current(project, scene)), describe(result.enemies), "it reads back as written");
	assert.doesNotThrow(() => JSON.parse(Project.formatManifest(project.manifest)));

	Ops.applyChanges(scene, step.changes, true);
	assert.equal(MapScene.serialize(scene), textBefore);
	assert.deepEqual(step.lineup.before, entryBefore);
});

test("hand edits place, move and remove one enemy, and refuse nonsense", async () => {
	const { project, scene } = await open("test_map_02");
	const before = Encounter.current(project, scene).length;
	const free = Encounter.generate(project, scene, plan(project, scene, { count: 2, seed: 3 })).enemies.map((enemy) => [enemy.x, enemy.y]);
	const at = (cell) => Encounter.current(project, scene).find((enemy) => enemy.x === cell[0] && enemy.y === cell[1]);

	Encounter.place(project, scene, free[0], { character: "grunt", order: "hold", bucket: "High" });
	assert.deepEqual([at(free[0]).character, at(free[0]).order, at(free[0]).bucket], ["grunt", "hold", "High"]);
	Encounter.place(project, scene, free[0], { order: "guard", guard: "thumps" });
	assert.equal(project.manifest[Project.manifestKey(scene.path)].enemies.find((entry) => entry.character === "grunt" && entry.guard === "thumps").order, "guard");
	Encounter.move(project, scene, free[0], free[1]);
	assert.equal(at(free[0]), undefined);
	assert.equal(at(free[1]).guard, "thumps");
	assert.equal(Encounter.current(project, scene).length, before + 1);
	Encounter.remove(project, scene, free[1]);
	assert.equal(Encounter.current(project, scene).length, before);
	assert.equal(project.manifest[Project.manifestKey(scene.path)].encounter, undefined, "a map tuned by hand stores no plan");

	const player = TerrainRules.spawns(scene, project.tileset).players[0];
	assert.throws(() => Encounter.place(project, scene, [player.x, player.y], { character: "grunt" }), /can stand/);
	assert.throws(() => Encounter.place(project, scene, free[0], { character: "nobody" }), /No character/);
	assert.throws(() => Encounter.place(project, scene, free[0], { character: "grunt", order: "guard" }), /guards/);
	assert.throws(() => Encounter.place(project, scene, free[0], { character: "grunt", order: "flee" }), /Unknown order/);
});

test("the readout counts what's on the map", async () => {
	const { project, scene } = await open("test_map_01");
	const summary = Encounter.summary(project, scene);
	assert.deepEqual([summary.count, summary.slots, summary.perSlot], [6, 4, 1.5]);
	assert.deepEqual(summary.orders, { charge: 3, hold: 3, guard: 0 });
	assert.equal(summary.arrivals.reduce((sum, arrival) => sum + arrival.count, 0) + summary.stranded, 3, "every charger arrives or is stranded");
	assert.ok(summary.firstContact >= 1 && summary.farthestWalk >= 1);
	assert.equal(summary.lines.length, 6);
});

test("the presets scale with the deploy slots", async () => {
	const { project, scene } = await open("test_map_03");
	const slots = TerrainRules.spawns(scene, project.tileset).players.length;
	const counts = Object.keys(Encounter.PRESETS).map((id) => Encounter.withPreset(plan(project, scene, {}), id, project, scene).count);
	assert.deepEqual(counts, Object.values(Encounter.PRESETS).map((preset) => Math.round(slots * preset.perSlot)));
	assert.deepEqual([...counts].sort((left, right) => left - right), counts, "each preset fields more than the one before");
});
