// mapedit.js as a person or an agent runs it: a map from nothing to a
// populated, checked, pictured mission, in a sandbox copy of the project.
"use strict";

const assert = require("node:assert/strict");
const { execFileSync } = require("node:child_process");
const fs = require("node:fs");
const path = require("node:path");
const { after, before, test } = require("node:test");

const sandbox = require("./sandbox.js");

const CLI = path.join(__dirname, "../mapedit.js");
const MAP = "scenes/battle/maps/zz_cli.tscn";
let box;
before(() => {
	box = sandbox.create();
});
after(() => box.remove());

const run = (...parameters) => execFileSync(process.execPath, [CLI, ...parameters], { env: { ...process.env, MAP_EDITOR_ROOT: box.root }, encoding: "utf8" });
const mission = () => JSON.parse(fs.readFileSync(path.join(box.root, "data/missions/mission_manifest.json"), "utf8"))[`res://${MAP}`];

test("a new map, painted, populated, checked and pictured from the terminal", () => {
	assert.match(run("new", "zz_cli", "--size", "16x10"), /Created scenes\/battle\/maps\/zz_cli\.tscn: 16x10 playable/);
	const painted = run("apply", "zz_cli", "--ops", JSON.stringify([
		{ op: "rect", layer: "terrain", brush: "water", from: [-1, 5], to: [0, -4] },
		{ op: "rect", layer: "terrain", brush: "road", from: [-8, 1], to: [7, 1] },
		{ op: "paint", layer: "modifier", brush: "castle_a", cells: [[4, 4]] },
		{ op: "rect", layer: "modifier", brush: "mountain", from: [3, -2], to: [5, -3] },
		{ op: "paint", layer: "spawn", brush: "Player", cells: [[-7, 3], [-7, 1], [-7, -1]] },
	]));
	assert.match(painted, /rect terrain "water": \d+ cell\(s\) changed/);
	assert.match(painted, /Saved scenes\/battle\/maps\/zz_cli\.tscn\n$/);

	const proposal = run("encounter", "zz_cli", "--preset", "normal", "--leader", "napdawg", "--guards", "1");
	assert.match(proposal, /Not saved/);
	assert.equal(mission(), undefined, "a proposal writes nothing");
	const placed = run("encounter", "zz_cli", "--preset", "normal", "--leader", "napdawg", "--guards", "1", "--write");
	assert.match(placed, /5 enemies against 3 deploy slots/);
	assert.match(placed, /Saved scenes\/battle\/maps\/zz_cli\.tscn and the mission manifest/);
	assert.equal(mission().enemies.length, 5);
	assert.equal(mission().encounter.leader, "napdawg");

	const leader = mission().enemies.find((entry) => entry.character === "napdawg");
	run("apply", "zz_cli", "--ops", JSON.stringify([{ op: "enemy", at: leader.at, bucket: "Boss" }, { op: "enemy", at: mission().enemies[4].at, remove: true }]));
	assert.equal(mission().enemies.length, 4);
	assert.deepEqual(mission().encounter.pinned, [leader.at]);
	assert.equal(mission().encounter.count, 4, "the plan's count follows a hand edit");

	assert.match(run("validate", "zz_cli"), /^zz_cli: ok\n/);
	assert.match(run("show", "zz_cli"), /Boss  napdawg, hold/);
	assert.match(run("encounter", "zz_cli"), /4 enemies against 3 deploy slots/);
	const picture = path.join(box.root, "zz_cli.png");
	assert.match(run("render", "zz_cli", picture, "--scale", "1"), /zz_cli\.png: \d+x\d+/);
	assert.deepEqual([...fs.readFileSync(picture).subarray(0, 4)], [0x89, 0x50, 0x4e, 0x47]);
	assert.equal(fs.existsSync(path.join(sandbox.ROOT, MAP)), false, "the real project wasn't written");
});

test("a bad request says what was wrong and saves nothing", () => {
	const fails = (...parameters) => {
		try {
			run(...parameters);
		} catch (error) {
			return error.stderr;
		}
		return "";
	};
	assert.match(fails("show", "no_such_map"), /No map "no_such_map"/);
	assert.match(fails("apply", "test_map_01", "--ops", '[{"op": "paint", "layer": "terrain", "brush": "lava", "cells": [[0, 0]]}]'), /No brush "lava"/);
	assert.match(fails("encounter", "test_map_01", "--leader", "nobody"), /no character "nobody"/);
	assert.match(run("help"), /Encounter dials/);
});
