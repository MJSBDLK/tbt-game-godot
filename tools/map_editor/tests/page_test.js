// The real page in a real browser, clicked and dragged like a person would
// (node/page_probe.js), on a sandbox copy of the project. Skipped where no
// Chromium-family browser is installed.
"use strict";

const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const { after, before, test } = require("node:test");

const core = require("../core/index.js");
const probe = require("../node/page_probe.js");
const sandbox = require("./sandbox.js");

const skip = probe.findBrowser() ? false : "no Chromium-family browser here (CHROME_BIN picks one)";
const MANIFEST = "data/missions/mission_manifest.json";
let box;
let page;

before(async () => {
	if (skip) return;
	box = sandbox.create();
	page = await probe.open(box.root);
});
after(() => {
	if (page) page.close();
	if (box) box.remove();
});

const onDisk = (file) => fs.readFileSync(path.join(box.root, file), "utf8");
const state = (expression) => page.evaluate(`JSON.stringify(${expression})`).then(JSON.parse);
const cellAt = (layer, x, y) => state(`MapEditor.app.state.scene.layers.${layer}.get("${x},${y}") || null`);
const clickButton = (selector, label) => page.evaluate(
	`[...document.querySelectorAll(${JSON.stringify(selector)})].find((node) => node.textContent.includes(${JSON.stringify(label)})).click()`).then(page.settle);
const save = async () => {
	await page.key("s", { control: true });
	await page.waitFor(`document.getElementById("save").disabled`, "the save to finish");
};

test("painting with the mouse autotiles, undoes, and saves the map file", { skip }, async () => {
	await page.openMap("test_map_01");
	const untouched = onDisk("scenes/battle/maps/test_map_01.tscn");
	const before = await cellAt("terrain", -8, 0);
	await clickButton("#palette .swatch", "Water");
	await page.drag([-8, 0], [-5, 0]);
	const painted = [await cellAt("terrain", -8, 0), await cellAt("terrain", -6, 0)];
	assert.equal(painted[0].source, painted[1].source);
	assert.notDeepEqual([painted[0].atlasX, painted[0].atlasY], [painted[1].atlasX, painted[1].atlasY], "an end and a middle of the run show different tiles");
	assert.equal(await state("MapEditor.app.state.undoStack.length"), 1, "one drag is one undo step");

	await page.key("z", { control: true });
	assert.deepEqual(await cellAt("terrain", -8, 0), before);
	await page.key("z", { control: true, shift: true });
	assert.deepEqual(await cellAt("terrain", -8, 0), painted[0]);

	await save();
	const saved = onDisk("scenes/battle/maps/test_map_01.tscn");
	assert.notEqual(saved, untouched);
	assert.deepEqual(core.MapScene.parse(saved, "x").layers.terrain.get("-6,0"), painted[1]);
	const otherLines = (text) => text.split("\n").filter((line) => !line.startsWith("tile_map_data")).join("\n");
	assert.equal(otherLines(saved), otherLines(untouched), "only tile data changed in the scene");
});

test("a piece goes down whole, and the inspector says how the cell plays", { skip }, async () => {
	await page.openMap("empty_test_map");
	await page.key("2");
	await page.evaluate(`[...document.querySelectorAll("#palette .swatch")].find((node) => node.title.startsWith("castle_a")).click()`);
	await page.click([0, 0]);
	assert.equal(await state("MapEditor.app.state.scene.layers.modifier.size"), 1);
	await page.move([1, 1]);
	await page.settle();
	assert.match(await page.evaluate(`document.getElementById("inspector").textContent`), /Plays as Castle/);
	await page.click([1, 1], "right");
	assert.equal(await state("MapEditor.app.state.scene.layers.modifier.size"), 0, "right-click on any of its cells erases it");
});

test("the Enemies layer places a lineup from a preset and saves it with its plan", { skip }, async () => {
	await page.openMap("empty_test_map");
	await page.key("5");
	await clickButton(".presets button", "Hard");
	await clickButton(".reroll button", "Unpin all");
	const enemies = await state("MapEditor.Encounter.current(MapEditor.app.state.project, MapEditor.app.state.scene)");
	assert.equal(enemies.length, 10, "two a deploy slot");
	assert.ok(enemies.every((enemy) => enemy.character && !enemy.pinned));

	await page.click([enemies[0].x, enemies[0].y]);
	assert.equal(await state("MapEditor.app.state.selectedEnemy"), `${enemies[0].x},${enemies[0].y}`);
	await page.evaluate(`(() => { const select = document.getElementById("enemy-bucket"); select.value = "Boss"; select.dispatchEvent(new Event("change", { bubbles: true })); })()`);
	await page.settle();

	await save();
	const mission = JSON.parse(onDisk(MANIFEST))["res://scenes/battle/maps/empty_test_map.tscn"];
	assert.equal(mission.enemies.length, 10);
	assert.deepEqual(mission.encounter.pinned, [[enemies[0].x, -enemies[0].y]], "the one edited by hand is pinned");
	const scene = core.MapScene.parse(onDisk("scenes/battle/maps/empty_test_map.tscn"), "x");
	assert.equal(scene.layers.spawn.size, 10 + 5 + 4, "ten enemies, five deploy slots, four boundary corners");
	assert.equal(fs.readFileSync(path.join(sandbox.ROOT, MANIFEST), "utf8").includes("empty_test_map"), false, "the real manifest wasn't written");
});

test("New map makes a scene file and opens it", { skip }, async () => {
	await page.evaluate(`document.getElementById("new-map").click()`);
	await page.evaluate(`(() => {
		document.getElementById("new-name").value = "zz_from_the_page";
		document.getElementById("new-width").value = 14;
		document.getElementById("new-height").value = 9;
		document.getElementById("new-map-form").requestSubmit();
	})()`);
	await page.waitFor(`MapEditor.app.state.scene.path.endsWith("zz_from_the_page.tscn")`, "the new map to open");
	assert.equal(core.MapScene.parse(onDisk("scenes/battle/maps/zz_from_the_page.tscn"), "x").layers.terrain.size, 18 * 13);
	assert.ok(await state(`[...document.getElementById("map-select").options].some((option) => option.value.endsWith("zz_from_the_page.tscn"))`));
});

// A plain wheel sends a notch as one event, of a size that differs by
// platform. A smooth wheel or a trackpad sends a stream of small ones; those
// are dispatched in one go here so their timing can't wobble.
test("a wheel notch is one small zoom step, however the device slices it", { skip }, async () => {
	await page.openMap("test_map_01");
	const levels = await state("MapEditor.View.ZOOM_LEVELS");
	const zoom = () => state("MapEditor.app.view().zoom()");
	const pause = () => new Promise((resolve) => setTimeout(resolve, 300));
	const stream = (count, deltaY) => page.evaluate(`(() => {
		const [clientX, clientY] = MapEditor.app.view().clientPointOf(0, 0);
		for (let part = 0; part < ${count}; part++) {
			document.getElementById("board").dispatchEvent(new WheelEvent("wheel", { deltaY: ${deltaY}, clientX, clientY, bubbles: true, cancelable: true }));
		}
		return true;
	})()`);
	for (let index = 1; index < levels.length; index++) {
		assert.ok(levels[index] / levels[index - 1] <= 1.5, `${levels[index - 1]}× to ${levels[index]}× is a small step`);
		if (levels[index - 1] >= 1 && levels[index] <= 4) assert.ok(levels[index] / levels[index - 1] <= 1.25, `${levels[index - 1]}× to ${levels[index]}× is a small step`);
	}
	const start = levels.indexOf(await zoom());
	assert.ok(start >= 3 && start <= levels.length - 5, `room to zoom both ways from the fitted ${levels[start]}×`);
	const under = await state("MapEditor.app.view().clientPointOf(0, 0)");

	for (const notch of [-53, -100, -120]) await page.wheel([0, 0], notch);
	assert.equal(await zoom(), levels[start + 3], "three whole notches in, whatever their size");
	const after = await state("MapEditor.app.view().clientPointOf(0, 0)");
	assert.ok(Math.abs(after[0] - under[0]) < 1 && Math.abs(after[1] - under[1]) < 1, "the cell under the pointer stays under it");

	await pause();
	await stream(8, 15);
	assert.equal(await zoom(), levels[start + 2], "a notch sent as eight small events is still one step out");

	await pause();
	await stream(30, 8);
	assert.equal(await zoom(), levels[start], "a trackpad stream steps by distance travelled");

	await pause();
	await stream(1, -4);
	assert.equal(await zoom(), levels[start + 1], "one faint event on its own still zooms");

	await pause();
	await stream(1, 0);
	assert.equal(await zoom(), levels[start + 1], "a sideways scroll doesn't zoom");
});

// Opened from disk the page reaches files through a folder handle instead of
// the server. The picker can't be driven here, but the browser's private
// file system hands out the same kind of handle.
test("the folder-handle file access reads, lists and writes", { skip }, async (context) => {
	if (!(await page.evaluate(`Boolean(navigator.storage && navigator.storage.getDirectory)`))) return context.skip("this browser has no private file system to stand in");
	const result = JSON.parse(await page.evaluate(`(async () => {
		const root = await navigator.storage.getDirectory();
		const folder = await root.getDirectoryHandle("probe", { create: true });
		await (await folder.getDirectoryHandle("scenes", { create: true })).getDirectoryHandle("maps", { create: true });
		const io = MapEditor.Io.folderIo(folder);
		await io.writeText("scenes/maps/a.tscn", "first");
		await io.writeText("scenes/maps/a.tscn", "second, shorter than nothing");
		await io.writeText("top.txt", "top");
		const read = [await io.readText("scenes/maps/a.tscn"), await io.list("scenes/maps"), new TextDecoder().decode(await io.readBytes("top.txt")), (await io.list("")).sort()];
		await root.removeEntry("probe", { recursive: true });
		return JSON.stringify(read);
	})()`));
	assert.deepEqual(result, ["second, shorter than nothing", ["a.tscn"], "top", ["scenes", "top.txt"]]);
});

test("the page raised no errors through all of that", { skip }, () => {
	assert.deepEqual(page.errors, []);
});
