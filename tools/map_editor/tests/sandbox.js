// A throwaway copy of the game project for tests that WRITE: the real art,
// tileset, rules and scripts by link, and copies of the only two things the
// editor writes (the maps folder and the mission manifest). Whatever a test
// saves lands in the temp folder; the working tree is never touched.
"use strict";

const fs = require("fs");
const os = require("os");
const path = require("path");

const ROOT = path.resolve(__dirname, "../../..");
const COPIED = ["scenes/battle/maps", "data/missions"];

// Mirror `relative` under `target`: a link, unless something to copy lives
// beneath it, in which case a real folder whose children get the same deal.
function mirror(relative, target) {
	const source = path.join(ROOT, relative);
	const destination = path.join(target, relative);
	if (COPIED.includes(relative)) return fs.cpSync(source, destination, { recursive: true });
	if (!COPIED.some((copied) => copied.startsWith(`${relative}/`))) return fs.symlinkSync(source, destination);
	fs.mkdirSync(destination);
	for (const name of fs.readdirSync(source)) mirror(`${relative}/${name}`, target);
	return undefined;
}

// {root, remove()}: call remove() when the test is done.
function create() {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), "map-editor-test-"));
	for (const top of ["art", "data", "resources", "scenes", "scripts", "tools"]) mirror(top, root);
	fs.writeFileSync(path.join(root, "project.godot"), "; map editor test sandbox\n");
	return { root, remove: () => fs.rmSync(root, { recursive: true, force: true }) };
}

module.exports = { ROOT, create };
