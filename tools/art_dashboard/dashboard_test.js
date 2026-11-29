// The art board's page logic, outside the browser: node --test tools/art_dashboard/dashboard_test.js
// (GUT can't run JavaScript; the data side is tests/unit/test_art_dashboard_data.gd.)
"use strict";

const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");
const os = require("node:os");
const zlib = require("node:zlib");
const board = require("./board_logic.js");
const asepriteTags = require("./aseprite_tags.js");
const { topCornerAlphas } = require("./check_on_disk.js");

const exists = (width, height) => ({ exists: true, width, height });
const candidate = (filePath, declared, convention, renameTo, clip) =>
	({ path: filePath, declared, convention, ...(renameTo ? { rename_to: renameTo } : {}), ...(clip ? { clip } : {}) });

function character(requirements) {
	return { id: "hero", name: "Hero", clips: {}, requirements };
}

function requirement(id, tier, needed, candidates, extra = {}) {
	return { id, tier, needed, candidates, ...extra };
}

const IDLE = [candidate("sprites/hero/idle.png", true, true)];
const HERO = character([
	requirement("idle", "orange", true, IDLE),
	requirement("idle_animation", "orange", true, IDLE, { min_frames: 2 }),
	requirement("melee", "yellow", true, [candidate("sprites/hero/melee.png", false, true)]),
	requirement("ranged", "yellow", false, [candidate("sprites/hero/ranged.png", false, true)]),
	requirement("hurt", "green", true, [candidate("sprites/hero/hurt.png", false, true)]),
]);


test("no idle is red, and an idle still alone stays red", () => {
	assert.equal(board.evaluateCharacter(HERO, {}).tier, "red");
	const still = { "sprites/hero/idle.png": exists(64, 64) };
	assert.equal(board.evaluateCharacter(HERO, still).tier, "red", "min_frames 2 wants an animation");
});

test("tiers climb as boxes fill, skipping what the moves never play", () => {
	const probes = { "sprites/hero/idle.png": exists(256, 64) };
	assert.equal(board.evaluateCharacter(HERO, probes).tier, "orange");
	probes["sprites/hero/melee.png"] = exists(640, 64);
	const yellow = board.evaluateCharacter(HERO, probes);
	assert.equal(yellow.tier, "yellow", "ranged isn't needed");
	assert.deepEqual(yellow.missingForNext.map((entry) => entry.id), ["hurt"]);
	probes["sprites/hero/hurt.png"] = exists(192, 64);
	assert.equal(board.evaluateCharacter(HERO, probes).tier, "green");
});

test("a plain clip stands in for a kind's own box: it counts, and says so", () => {
	const kindBox = requirement("melee_physical", "green", true, [
		candidate("sprites/hero/melee_physical.png", false, true, null, "melee_physical"),
		candidate("sprites/hero/melee.png", false, true, null, "melee"),
	]);
	const hero = character([requirement("idle", "orange", true, IDLE), kindBox]);
	const probes = { "sprites/hero/idle.png": exists(64, 64), "sprites/hero/melee.png": exists(640, 64) };
	const evaluation = board.evaluateCharacter(hero, probes);
	assert.equal(evaluation.tier, "green");
	assert.equal(board.boxState(kindBox, evaluation.shown.melee_physical), "stand-in");
	probes["sprites/hero/melee_physical.png"] = exists(640, 64);
	assert.equal(board.boxState(kindBox, board.shownCandidate(kindBox, probes)), "shown", "its own clip wins");
	assert.equal(board.boxState(requirement("idle", "orange", true, IDLE), IDLE[0]), "shown", "no clip, never a stand-in");
});

test("extras show as optional and never lower the tier", () => {
	const crit = requirement("crit_melee", "extra", true, [candidate("sprites/hero/crit_melee.png", false, true, null, "crit_melee")]);
	const hero = character([requirement("idle", "orange", true, IDLE), crit]);
	const evaluation = board.evaluateCharacter(hero, { "sprites/hero/idle.png": exists(64, 64) });
	assert.equal(evaluation.tier, "green");
	assert.deepEqual(evaluation.missingForNext, []);
	assert.equal(board.boxState(crit, null), "optional");
	assert.equal(board.boxState({ ...crit, needed: false }, null), "not-needed");
	assert.equal(board.boxState({ ...crit, tier: "green" }, null), "missing");
});

test("a placeholder shows on its box but never counts", () => {
	const lineArt = requirement("line_art", "orange", true, [candidate("lineart/hero.png", true, true)]);
	const hero = character([requirement("idle", "orange", true, IDLE), lineArt]);
	const probes = { "sprites/hero/idle.png": exists(64, 64), "lineart/hero.png": exists(3024, 4032) };
	assert.equal(board.evaluateCharacter(hero, probes).tier, "green");
	const marked = board.evaluateCharacter(hero, probes, { "lineart/hero.png": "a paper photo" });
	assert.equal(marked.tier, "red");
	assert.deepEqual(marked.missingForNext.map((entry) => entry.id), ["line_art"]);
	assert.equal(marked.placeholders.line_art.path, "lineart/hero.png");
	assert.equal(board.boxState(lineArt, marked.shown.line_art, null, marked.placeholders.line_art), "placeholder");
});

test("a tag drawn but not exported shows on its box but never counts", () => {
	const idle = [candidate("art/sprites/characters/hero/idle0.png", true, true)];
	const melee = requirement("melee", "yellow", true, [candidate("art/sprites/characters/hero/melee.png", false, true)]);
	const hero = character([
		requirement("idle", "orange", true, idle),
		requirement("idle_animation", "orange", true, idle, { min_frames: 2 }),
		melee,
	]);
	const sources = { "art/sprites/characters/hero.aseprite": { idle0: 1, melee: 9 } };
	const drawn = board.evaluateCharacter(hero, {}, {}, sources);
	assert.equal(drawn.tier, "red", "the game reads only PNGs");
	assert.equal(drawn.unexported.idle.clip, "idle0");
	assert.equal(drawn.unexported.idle_animation, null, "a 1-frame tag isn't an animation");
	assert.deepEqual(drawn.unexported.melee, { candidate: melee.candidates[0],
		file: "art/sprites/characters/hero.aseprite", clip: "melee", frames: 9 });
	assert.equal(board.boxState(melee, null, null, null, drawn.unexported.melee), "unexported");
	const exported = board.evaluateCharacter(hero, { "art/sprites/characters/hero/melee.png": exists(576, 64) }, {}, sources);
	assert.equal(exported.unexported.melee, undefined, "an exported box is just shown");
	assert.equal(board.evaluateCharacter(hero, {}).unexported.melee, null, "nothing read, nothing drawn");
});

test("a sprite's source is the .aseprite named after its folder", () => {
	assert.deepEqual(board.asepriteSource("art/sprites/characters/ma'am/idle0.png"),
		{ file: "art/sprites/characters/ma'am.aseprite", clip: "idle0" });
	assert.equal(board.asepriteSource("art/lineart_fullres/maam.png"), null, "line art isn't exported");
});

// A minimal .aseprite: the header, then one frame holding a layer chunk to
// skip and the tags chunk. `oldCount`: the chunk count only in the 16-bit field.
function asepriteBytes(tags, { oldCount = false } = {}) {
	const entries = tags.map(([name, from, to]) => {
		const nameBytes = Buffer.from(name, "utf8");
		const entry = Buffer.alloc(19 + nameBytes.length);
		entry.writeUInt16LE(from, 0);
		entry.writeUInt16LE(to, 2);
		entry.writeUInt16LE(nameBytes.length, 17);
		nameBytes.copy(entry, 19);
		return entry;
	});
	const layer = Buffer.alloc(10);
	layer.writeUInt32LE(layer.length, 0);
	layer.writeUInt16LE(0x2004, 4);
	const tagsChunk = Buffer.concat([Buffer.alloc(16), ...entries]);
	tagsChunk.writeUInt32LE(tagsChunk.length, 0);
	tagsChunk.writeUInt16LE(0x2018, 4);
	tagsChunk.writeUInt16LE(tags.length, 6);
	const frame = Buffer.concat([Buffer.alloc(16), layer, tagsChunk]);
	frame.writeUInt32LE(frame.length, 0);
	frame.writeUInt16LE(0xF1FA, 4);
	if (oldCount) frame.writeUInt16LE(2, 6);
	else frame.writeUInt32LE(2, 12);
	const header = Buffer.alloc(128);
	header.writeUInt32LE(header.length + frame.length, 0);
	header.writeUInt16LE(0xA5E0, 4);
	header.writeUInt16LE(1, 6);
	return Buffer.concat([header, frame]);
}

test("tags come from the tags chunk, in old files and new", () => {
	const expected = [{ name: "melee", from: 0, to: 8 }, { name: "Idle 0", from: 9, to: 12 }];
	const tags = [["melee", 0, 8], ["Idle 0", 9, 12]];
	assert.deepEqual(asepriteTags.asepriteTags(asepriteBytes(tags)), expected);
	assert.deepEqual(asepriteTags.asepriteTags(asepriteBytes(tags, { oldCount: true })), expected);
	assert.equal(asepriteTags.asepriteTags(Buffer.alloc(200)), null, "not an .aseprite file");
});

test("a tag exports under the exporter's name, and markers export nothing", () => {
	const clips = asepriteTags.exportedClips(asepriteBytes([
		["Melee Special", 0, 5], ["arch_a_1x1", 6, 6], ["Ma'am", 7, 7],
		["hit", 2, 2], ["melee_hit", 3, 3], ["hit_ranged", 4, 4],
	]));
	assert.deepEqual(clips, { melee_special: 6, arch_a: 1, ma_am: 1 });
});

test("every character .aseprite on disk reads, with tags", () => {
	const folder = path.join(__dirname, "..", "..", "art", "sprites", "characters");
	const files = fs.readdirSync(folder).filter((name) => name.endsWith(".aseprite"));
	assert.ok(files.length > 0);
	for (const name of files) {
		const clips = asepriteTags.exportedClips(fs.readFileSync(path.join(folder, name)));
		assert.ok(clips && Object.keys(clips).length > 0, `${name} has tags the exporter would export`);
	}
});

test("every placeholder names a file some box looks for", () => {
	const sandbox = { window: {} };
	for (const file of ["game_data.js", "placeholders.js"]) {
		vm.runInNewContext(fs.readFileSync(path.join(__dirname, file), "utf8"), sandbox);
	}
	const looked = new Set(sandbox.window.ART_DASHBOARD_DATA.characters.flatMap((entry) =>
		entry.requirements.flatMap((need) => need.candidates.map((option) => option.path))));
	for (const placeholderPath of Object.keys(sandbox.window.ART_DASHBOARD_PLACEHOLDERS)) {
		assert.ok(looked.has(placeholderPath), `${placeholderPath} is a path the board checks`);
	}
});

// A minimal PNG: IHDR, one IDAT, IEND. CRCs are zero; the reader skips them.
function writePng(folder, name, width, colorType, rows) {
	const chunk = (type, body) => {
		const length = Buffer.alloc(4);
		length.writeUInt32BE(body.length);
		return Buffer.concat([length, Buffer.from(type, "latin1"), body, Buffer.alloc(4)]);
	};
	const header = Buffer.alloc(13);
	header.writeUInt32BE(width, 0);
	header.writeUInt32BE(rows.length, 4);
	header[8] = 8;
	header[9] = colorType;
	const file = path.join(folder, name);
	fs.writeFileSync(file, Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), chunk("IHDR", header),
		chunk("IDAT", zlib.deflateSync(Buffer.from(rows.flat()))), chunk("IEND", Buffer.alloc(0))]));
	return file;
}

test("corner alphas come from the first scanline, whatever its filter", () => {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), "art-board-"));
	// Three RGBA pixels, alpha 0 / 255 / 128. Sub stores each byte minus the pixel to its left.
	const plain = writePng(folder, "none.png", 3, 6, [[0, 9, 9, 9, 0, 9, 9, 9, 255, 9, 9, 9, 128]]);
	assert.deepEqual(topCornerAlphas(plain), { left: 0, right: 128 });
	const sub = writePng(folder, "sub.png", 3, 6, [[1, 9, 9, 9, 0, 0, 0, 0, 255, 0, 0, 0, 129]]);
	assert.deepEqual(topCornerAlphas(sub), { left: 0, right: 128 }, "255 + 129 wraps to 128");
	const photo = writePng(folder, "photo.png", 2, 6, [[4, 200, 200, 200, 255, 0, 0, 0, 0]]);
	assert.deepEqual(topCornerAlphas(photo), { left: 255, right: 255 }, "Paeth on row 0 adds the left byte");
	assert.equal(topCornerAlphas(writePng(folder, "rgb.png", 1, 2, [[0, 1, 2, 3]])), null, "no alpha channel");
	fs.rmSync(folder, { recursive: true });
});

const CLASSES = [
	{ id: "squire", name: "Squire", tier: 1 },
	{ id: "mage", name: "Mage", tier: 1 },
	{ id: "knight", name: "Knight", tier: 2 },
	{ id: "page", name: "Page", tier: 2 },
	{ id: "void_knight", name: "Void Knight", tier: 3 },
	{ id: "banneret", name: "Banneret", tier: 3 },
	{ id: "warden", name: "Warden", tier: 3 },
];
const slot = (id, art, promotions) => ({ class: id, art, ...(promotions ? { promotions } : {}) });
// A character's tree as game_data.js has it: Squire into Knight or Page,
// Void Knight under both, and Page's other slot empty.
const squireTree = () => ({ tree: { class: "squire", promotions: [
	slot("knight", "palette", [slot("void_knight", "redraw"), slot("banneret", "palette")]),
	slot("page", "palette_layer", [slot("void_knight", "redraw"), slot("", "palette")]),
] } });

test("a character's tree marks the classes with a slot not designed yet", () => {
	const tree = board.unitTree(CLASSES, squireTree());
	assert.deepEqual(tree.children.map((node) => node.id), ["knight", "page"]);
	assert.deepEqual(tree.children[0].children.map((node) => node.id), ["void_knight", "banneret"]);
	assert.equal(tree.children[0].gap, false, "both of Knight's slots are designed");
	assert.equal(tree.children[1].gap, true, "Page: one slot empty");
	assert.equal(tree.children[1].children[0].id, "void_knight", "a class under both branches shows under each");
	assert.equal(tree.children[0].children[0].gap, false, "tier 3 is the top");
	assert.equal(tree.children[0].children[0].art, "redraw", "each slot says how its art gets made");
	assert.equal(board.unitTree(CLASSES, { tree: { class: "nobody", promotions: [] } }), null);
});

test("nothing under an empty slot is drawn: no unit promotes through it", () => {
	const character = squireTree();
	character.tree.promotions[0].class = "";
	const tree = board.unitTree(CLASSES, character);
	assert.deepEqual(tree.children.map((node) => node.id), ["page"]);
	assert.equal(tree.gap, true);
});

test("tree status: designed fills every slot", () => {
	assert.equal(board.treeStatus(board.unitTree(CLASSES, squireTree())), "partial", "Page's empty slot");
	assert.equal(board.treeStatus(board.unitTree(CLASSES, { tree: { class: "mage", promotions: [] } })), "not-designed",
		"no tree file");
	const full = squireTree();
	full.tree.promotions[1].promotions[1].class = "warden";
	assert.equal(board.treeStatus(board.unitTree(CLASSES, full)), "designed");
});

test("a variant box shows its own art, else what the class above it shows", () => {
	const idle = (stem) => requirement("idle", "orange", true, [candidate(`sprites/${stem}/idle.png`, false, true)]);
	const melee = (stem) => requirement("melee", "yellow", true, [candidate(`sprites/${stem}/melee.png`, false, true, null, "melee")]);
	const base = { ...character([idle("hero"), melee("hero")]), classLabel: "Squire" };
	const knight = { ...character([idle("hero_knight"), melee("hero_knight")]), id: "hero_knight", classLabel: "Knight" };
	const voidKnight = { ...character([idle("hero_void_knight"), melee("hero_void_knight")]), id: "hero_void_knight" };
	const probes = {
		"sprites/hero/idle.png": exists(256, 64),
		"sprites/hero/melee.png": exists(640, 64),
		"sprites/hero_knight/melee.png": exists(640, 64),
	};
	const baseResolved = board.resolveBoxes(base, board.evaluateCharacter(base, probes).shown);
	const knightEvaluation = board.evaluateCharacter(knight, probes);
	const knightResolved = board.resolveBoxes(knight, knightEvaluation.shown, baseResolved);
	assert.equal(knightResolved.idle.owner, base, "no knight idle: the squire's shows");
	assert.equal(knightResolved.melee.owner, knight, "its own melee wins");
	const voidResolved = board.resolveBoxes(voidKnight, board.evaluateCharacter(voidKnight, probes).shown, knightResolved);
	assert.equal(voidResolved.melee.owner, knight, "the nearest class above with the art");
	assert.equal(voidResolved.idle.owner, base, "through two tiers");

	assert.equal(board.boxState(knight.requirements[0], null, baseResolved.idle), "inherited");
	assert.equal(board.boxState(knight.requirements[0], null, null), "missing");
	assert.equal(board.boxState({ ...knight.requirements[0], needed: false }, null, baseResolved.idle), "not-needed");
	assert.equal(knightEvaluation.tier, "red", "inherited art never counts toward a variant's color");
	assert.deepEqual(board.variantProgress(knight, knightEvaluation), { drawn: 1, total: 2 });
});

test("a convention file beats the declared one: it's the newer art", () => {
	const renamed = requirement("idle", "orange", true, [
		candidate("sprites/max/idle.png", true, false, "sprites/spaceman/idle.png"),
		candidate("sprites/spaceman/idle.png", false, true),
	]);
	const both = { "sprites/max/idle.png": exists(64, 64), "sprites/spaceman/idle.png": exists(64, 64) };
	assert.equal(board.shownCandidate(renamed, both).path, "sprites/spaceman/idle.png");
	assert.equal(board.shownCandidate(renamed, { "sprites/max/idle.png": exists(64, 64) }).path, "sprites/max/idle.png");
});

test("renames list declared files whose convention twin doesn't exist yet", () => {
	const hero = character([requirement("idle", "orange", true, [
		candidate("art/sprites/characters/max/meleeside.png", true, false, "art/sprites/characters/spaceman/melee.png"),
		candidate("art/sprites/characters/spaceman/melee.png", false, true),
	])]);
	const before = { "art/sprites/characters/max/meleeside.png": exists(640, 64) };
	const renames = board.pendingRenames([hero, hero], before);
	assert.equal(renames.length, 1, "listed once");
	assert.equal(renames[0].how, 'In Aseprite: max.aseprite → spaceman.aseprite, tag "meleeside" → "melee", then re-export.');
	const after = { ...before, "art/sprites/characters/spaceman/melee.png": exists(640, 64) };
	assert.equal(board.pendingRenames([hero], after).length, 0);
});

test("rename instructions: tag only, and plain files outside sprites", () => {
	assert.equal(board.renameInstruction("art/sprites/characters/keener/shootside.png", "art/sprites/characters/keener/ranged.png"),
		'In Aseprite: tag "shootside" → "ranged", then re-export.');
	assert.equal(board.renameInstruction("art/lineart_fullres/big_troll.png", "art/lineart_fullres/ogre.png"),
		"Rename big_troll.png to ogre.png.");
});

test("delivery hints: a tag in the character's .aseprite, or a file to save", () => {
	assert.equal(board.deliveryHint("art/sprites/characters/maam/melee_physical.png"),
		'Tag "melee_physical" in maam.aseprite, then Export Tags as PNGs');
	assert.equal(board.deliveryHint("art/sprites/characters/maam/idle.png", 2),
		'Tag "idle" with 2+ frames in maam.aseprite, then Export Tags as PNGs');
	assert.equal(board.deliveryHint("art/lineart_fullres/maam.png"), "Save as art/lineart_fullres/maam.png");
	const lineArt = { convention: "art/lineart_fullres/{id}.png" };
	assert.equal(board.boxHint(lineArt, "spaceman"), "Save as art/lineart_fullres/spaceman.png");
	assert.equal(board.boxHint(lineArt, null), "Save as art/lineart_fullres/<id>.png", "the box key's generic form");
});

test("keyframes: idles show frame 0, clips their hit frame, else the middle", () => {
	assert.equal(board.keyframeIndex("idle_animation", { hit_frame: 3 }, 8), 0);
	assert.equal(board.keyframeIndex("melee", { hit_frame: 5 }, 10), 5);
	assert.equal(board.keyframeIndex("melee", {}, 10), 5);
	assert.equal(board.keyframeIndex("melee", undefined, 7), 3);
	assert.equal(board.keyframeIndex("melee", { hit_frame: 40 }, 10), 9, "clamped");
});

test("frame durations: the sidecar when it matches the strip, else fps", () => {
	assert.deepEqual(board.frameDurations({ frame_durations_ms: [80, 120] }, 2), [80, 120]);
	assert.deepEqual(board.frameDurations({ frame_durations_ms: [80], fps: 10 }, 2), [100, 100]);
	assert.deepEqual(board.frameDurations(undefined, 3), [1000 / 12, 1000 / 12, 1000 / 12]);
});

test("sprites scale by whole device pixels", () => {
	const small = board.spriteGeometry(exists(640, 64), 5, null, 2);
	assert.equal(small.width, 64, "64 px frames at 2 device px each");
	assert.deepEqual(small.position, [-320, -0]);
	assert.equal(board.spriteGeometry(exists(96, 96), 0, null, 2).width, 48, "96 px frames can't double inside 64 CSS px");
	const cropped = board.spriteGeometry(exists(64, 64), 0, { left: 19, top: 8, right: 43, bottom: 42 }, 2);
	assert.deepEqual([cropped.width, cropped.height], [42, 57], "art bounds + 2 px, tripled");
});

test("a frame too big for its box shows its middle, never its corner", () => {
	const big = board.spriteGeometry(exists(256, 128), 1, null, 1);
	assert.deepEqual([big.width, big.height], [64, 64], "a 128 px frame at 1:1 fills the 64 px box");
	assert.deepEqual(big.position, [-(128 + 32), -32], "the middle 64 px of frame 1");
	const summary = board.spriteGeometry(exists(96, 96), 0, null, 1, 36);
	assert.deepEqual(summary.position, [-30, -30], "the middle 36 px of a 96 px frame");
});

test("the full view shows a clip's whole canvas at the biggest whole-device-pixel scale", () => {
	const full = board.spriteGeometry(exists(512, 64), 0, null, 2, 1000);
	assert.deepEqual([full.width, full.height], [992, 992], "31 device px per pixel at 200% (2000 / 64, floored)");
	assert.deepEqual(full.position, [-0, -0], "frame 0, uncropped");
	assert.equal(full.frameStep, 992, "playback steps a whole canvas per frame");
});

test("a clip that lands a hit asks for Lawrence's hit tag until it has one", () => {
	const melee = { id: "melee", contact: true };
	const own = candidate("sprites/hero/melee.png", false, true, null, "melee");
	assert.equal(board.needsHitMarker(melee, own, undefined), true, "no sidecar marker");
	assert.equal(board.needsHitMarker(melee, own, { hit_frame: 3 }), true, "a frame picked by eye isn't his tag");
	assert.equal(board.needsHitMarker(melee, own, { hit_frame: 3, hit_marker: true }), false);
	const standIn = candidate("sprites/hero/melee.png", false, true, null, "melee");
	assert.equal(board.needsHitMarker({ id: "melee_physical", contact: true }, standIn, undefined), false,
		"flagged in its own box only");
	assert.equal(board.needsHitMarker({ id: "hurt" }, candidate("sprites/hero/hurt.png", false, true, null, "hurt"), undefined),
		false, "a hurt clip has no contact frame");
	assert.equal(board.needsHitMarker(melee, null, undefined), false, "nothing drawn, nothing to mark");
});

test("a moveset lists its moves under the box each plays, in box order", () => {
	const move = (name, clip) => ({ name, clip, kit: false, built: true, special: false, description: "" });
	const moveset = { moves: [move("Hurl", "ranged"), move("Lift", "cast"), move("Pound", "melee"),
		move("Extort", ""), move("Maul", "melee")], passives: [] };
	const groups = board.movesetGroups(moveset);
	assert.deepEqual(groups.map((group) => group.clip), ["melee", "ranged", "cast", ""], "nothing-says goes last");
	assert.deepEqual(groups[0].moves.map((entry) => entry.name), ["Pound", "Maul"], "learning order inside a box");
	assert.deepEqual(board.movesetGroups({ moves: [move("Pound", "melee")], passives: [] }).map((group) => group.clip),
		["melee"], "a box no move plays isn't listed");
});

test("everyone who starts as a class shares its moveset", () => {
	const unit = (id, base, moveset) => ({ id, tree: { class: base }, ...(moveset ? { moveset } : {}) });
	const squash = unit("squash", "fighter", {});
	const characters = [squash, unit("grasker", "fighter", {}), unit("thumps", "heavy", {}), unit("pica", "fighter")];
	assert.deepEqual(board.sharesMoveset(characters, squash).map((other) => other.id), ["grasker"],
		"not itself, not another class, not a character without the moveset");
});

test("line art uses the portrait crop only when it's on the same file", () => {
	const crop = { atlas: "art/lineart_fullres/ernesto.png", x: 990, y: 400, width: 1000, height: 1000 };
	const geometry = board.lineArtGeometry(exists(3024, 4032), crop, "art/lineart_fullres/ernesto.png");
	assert.equal(geometry.width, 64);
	assert.ok(Math.abs(geometry.position[0] + 63.36) < 1e-9);
	const uncropped = board.lineArtGeometry(exists(3024, 4032), crop, "art/lineart_fullres/other.png");
	assert.equal(uncropped.height, 64);
});

test("the real generated data evaluates: nothing on disk is red, everything is green, variants too", () => {
	const source = fs.readFileSync(path.join(__dirname, "game_data.js"), "utf8");
	const sandbox = { window: {} };
	vm.runInNewContext(source, sandbox);
	const data = sandbox.window.ART_DASHBOARD_DATA;
	assert.ok(data.characters.length > 0);
	for (const entry of data.characters.flatMap((character) => [character, ...character.variants])) {
		assert.equal(board.evaluateCharacter(entry, {}).tier, "red", entry.id);
		const everything = {};
		for (const need of entry.requirements) {
			for (const option of need.candidates) everything[option.path] = exists(128, 64);
		}
		assert.equal(board.evaluateCharacter(entry, everything).tier, "green", entry.id);
	}
	for (const entry of data.characters) {
		assert.ok(board.unitTree(data.classes, entry), `${entry.id}'s tree starts at ${entry.tree.class}, a pool class`);
	}
});
