// The local server's guard rails (node/server.js), against a sandbox copy:
// what it serves, and above all what it refuses to write.
"use strict";

const assert = require("node:assert/strict");
const fs = require("node:fs");
const http = require("node:http");
const path = require("node:path");
const { after, before, test } = require("node:test");

const { serve } = require("../node/server.js");
const sandbox = require("./sandbox.js");

let box;
let server;
const MAP = "scenes/battle/maps/test_map_01.tscn";

before(async () => {
	box = sandbox.create();
	server = serve(box.root, 0, { quiet: true });
	await new Promise((resolve) => server.once("listening", resolve));
});
after(() => {
	server.close();
	box.remove();
});

// fetch() won't send a forged Host header, so requests are made by hand.
function request(method, target, { headers = {}, body = null } = {}) {
	return new Promise((resolve, reject) => {
		const outgoing = http.request({ host: "127.0.0.1", port: server.address().port, method, path: target, headers }, (response) => {
			const parts = [];
			response.on("data", (part) => parts.push(part));
			response.on("end", () => resolve({ status: response.statusCode, headers: response.headers, body: Buffer.concat(parts).toString("utf8") }));
		});
		outgoing.on("error", reject);
		outgoing.end(body);
	});
}
const api = (endpoint, file) => `/api/${endpoint}?path=${encodeURIComponent(file)}`;
const onDisk = (file) => fs.readFileSync(path.join(box.root, file), "utf8");

test("it serves the page, and the project's files to the page", async () => {
	const home = await request("GET", "/");
	assert.deepEqual([home.status, home.headers.location], [302, "/tools/map_editor/index.html"]);
	const page = await request("GET", "/tools/map_editor/index.html");
	assert.equal(page.status, 200);
	assert.match(page.headers["content-type"], /text\/html/);
	assert.equal((await request("GET", api("read", MAP))).body, onDisk(MAP));
	assert.ok(JSON.parse((await request("GET", api("list", "scenes/battle/maps"))).body).includes("test_map_01.tscn"));
	assert.equal((await request("GET", api("read", "scenes/battle/maps/nope.tscn"))).status, 404);
});

test("it serves nothing outside the editor's folder as a page, and nothing hidden or outside the project at all", async () => {
	assert.equal((await request("GET", "/project.godot")).status, 404);
	assert.equal((await request("GET", api("read", ".git/config"))).status, 403);
	assert.equal((await request("GET", api("read", "data/../.git/config"))).status, 403);
	assert.equal((await request("GET", api("read", "../outside.txt"))).status, 403);
	assert.equal((await request("GET", api("read", "/etc/hostname"))).status, 403);
	assert.equal((await request("GET", "/tools/map_editor/%2e%2e/%2e%2e/project.godot")).status, 404);
});

test("it answers only requests addressed to this machine", async () => {
	const elsewhere = await request("GET", api("read", MAP), { headers: { Host: "editor.example:8765" } });
	assert.equal(elsewhere.status, 403);
	assert.equal((await request("GET", api("read", MAP), { headers: { Host: `localhost:${server.address().port}` } })).status, 200);
});

test("it writes maps and the mission manifest for the editor, and nothing else for anyone", async () => {
	const fromEditor = { "X-Map-Editor": "1" };
	const original = onDisk(MAP);
	assert.equal((await request("PUT", api("write", MAP), { body: "no header" })).status, 403);
	assert.equal((await request("POST", api("write", MAP), { headers: fromEditor, body: "wrong method" })).status, 403);
	assert.equal(onDisk(MAP), original);
	for (const refused of ["project.godot", "scripts/managers/battle_scene.gd", "tools/map_editor/mapedit.js", "scenes/battle/maps/../unit.tscn",
		"scenes/battle/maps/Has Space.tscn", "scenes/battle/maps/sub/deep.tscn", "data/missions/other.json", ".git/config"]) {
		assert.equal((await request("PUT", api("write", refused), { headers: fromEditor, body: "x" })).status, 403, refused);
	}
	assert.equal(onDisk("project.godot"), "; map editor test sandbox\n");

	assert.equal((await request("PUT", api("write", MAP), { headers: fromEditor, body: "[gd_scene]\n" })).status, 200);
	assert.equal(onDisk(MAP), "[gd_scene]\n");
	assert.equal((await request("PUT", api("write", "scenes/battle/maps/brand_new.tscn"), { headers: fromEditor, body: "new" })).status, 200);
	assert.equal(onDisk("scenes/battle/maps/brand_new.tscn"), "new");
	assert.equal((await request("PUT", api("write", "data/missions/mission_manifest.json"), { headers: fromEditor, body: "{}\n" })).status, 200);
	assert.equal(fs.readFileSync(path.join(sandbox.ROOT, MAP), "utf8"), original, "the real project wasn't written");
});
