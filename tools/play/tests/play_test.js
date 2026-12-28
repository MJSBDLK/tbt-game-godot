// The way between a shell and the game: play.js, host.js, lines.js. A stand-in
// plays the game's part, so this needs no Godot.
//
// Run: node --test tools/play/tests/play_test.js
"use strict";

const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { spawnSync } = require("node:child_process");

const { LineReader, ErrorWatch } = require("../lines.js");
const { parseStart } = require("../play.js");

const PLAY = path.join(__dirname, "..", "play.js");
const FAKE_GAME = path.join(__dirname, "fake_game.js");

function sandbox(context) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), "play-test-"));
	const play = (...args) => {
		const result = spawnSync(process.execPath, [PLAY, ...args], { encoding: "utf8", timeout: 20000, env: { ...process.env, PLAY_ROOT: root, GODOT_BIN: FAKE_GAME } });
		return { code: result.status, text: result.stdout };
	};
	context.after(() => {
		play("stop");
		fs.rmSync(root, { recursive: true, force: true });
	});
	return { root, play, session: path.join(root, ".godot", "play_session.json") };
}

test("lines survive being cut anywhere, letters included", () => {
	const lines = [];
	const reader = new LineReader((line) => lines.push(line));
	for (const byte of Buffer.from("dawdle · 12\nnext\nhalf")) reader.push(Buffer.from([byte]));
	assert.deepEqual(lines, ["dawdle · 12", "next"]);
});

test("errors come with their place, repeats folded, and only once", () => {
	const watch = new ErrorWatch(2);
	const output = ["Godot Engine v4.8", "SCRIPT ERROR: a", "   at: f (x.gd:1)", "SCRIPT ERROR: a", "   at: f (x.gd:1)", "WARNING: fine", "ERROR: b", "ERROR: c"];
	for (const line of output) watch.read(line);
	assert.deepEqual(watch.take(), ["SCRIPT ERROR: a (at: f (x.gd:1)) x2", "ERROR: b", "... and 1 more in the log"]);
	assert.deepEqual(watch.take(), []);
});

test("start's flags become the game's arguments", () => {
	assert.deepEqual(parseStart(["--seed", "7", "--no-tutor"]), {
		headless: true, speed: null, campaign: true,
		gameArguments: ["--agent-seed=7", "--agent-tutor=off", "--agent-speed=10"],
	});
	const watched = parseStart(["--map", "test_map_02", "--window"]);
	assert.equal(watched.campaign, false);
	assert.equal(watched.headless, false);
	assert.deepEqual(watched.gameArguments, ["--map=test_map_02", "--agent-speed=1"]);
	assert.throws(() => parseStart(["--sed", "7"]), /doesn't know --sed/);
	assert.throws(() => parseStart(["--seed"]), /needs a value/);
	assert.throws(() => parseStart(["--speed", "fast"]), /above 0/);
});

test("a game from start to stop", (context) => {
	const { play, session } = sandbox(context);
	assert.match(play("look").text, /No game is running/);
	const started = play("start");
	assert.equal(started.code, 0);
	assert.match(started.text, /choose\|New Campaign/, "a campaign begins by itself");
	assert.equal(fs.statSync(session).mode & 0o777, 0o600, "the token is the player's alone");
	assert.match(play("start").text, /already running/);

	const acted = play("act", "maam", "to", "-3,2", "wait");
	assert.deepEqual([acted.code, acted.text.trim()], [0, "act|maam|to|-3,2|wait"]);
	assert.equal(play("refuse").code, 1);
	const bug = play("bug").text;
	assert.match(bug, /Errors from the game[\s\S]*Invalid call \(at: _act/);
	assert.doesNotMatch(play("look").text, /Invalid call/, "told once");

	assert.match(play("stop").text, /Stopped/);
	assert.equal(fs.existsSync(session), false);
	assert.match(play("look").text, /No game is running/);
});

test("an error at launch is told, whichever way the game starts", (context) => {
	const { play } = sandbox(context);
	assert.match(play("start", "--no-tutor").text, /ERROR: at launch/);
	play("stop");
	assert.match(play("start", "--no-tutor", "--map", "anything").text, /ERROR: at launch/);
});

test("a crash is told, and the next game can start", (context) => {
	const { play } = sandbox(context);
	play("start", "--map", "anything");
	const crashed = play("crash");
	assert.equal(crashed.code, 1);
	assert.match(crashed.text, /The game quit \(exit 7\)/);
	assert.match(play("look").text, /No game is running/);
	assert.equal(play("start", "--map", "anything").code, 0);
});

test("a game that dies before it dials in says so", (context) => {
	const { play } = sandbox(context);
	const failed = play("start", "--map", "broken");
	assert.equal(failed.code, 1);
	assert.match(failed.text, /The game quit \(exit 3\)[\s\S]*broken map/);
});

test("a session left by a dead host is cleared away", (context) => {
	const { play, session } = sandbox(context);
	fs.mkdirSync(path.dirname(session), { recursive: true });
	fs.writeFileSync(session, JSON.stringify({ port: 1, token: "x", pid: 2 ** 22 + 1 }));
	assert.match(play("look").text, /No game is running/);
	assert.equal(play("start", "--map", "anything").code, 0);
});
