#!/usr/bin/env node
// Play the game from a terminal, a command at a time. Made for AI agents:
// every command prints what happened and what the game is waiting for.
//
//   node tools/play/play.js help
//
// The commands themselves are the game's (scripts/agent/agent_commands.gd);
// this starts and stops the game and passes them along. host.js keeps the
// game running in between.
"use strict";

const fs = require("fs");
const http = require("http");
const path = require("path");
const { fork } = require("child_process");

// The game this file sits in, unless PLAY_ROOT names another folder (the tests').
const ROOT = path.resolve(process.env.PLAY_ROOT || path.join(__dirname, "../.."));
// Godot's own folder: ignored by git, and one per checkout.
const SESSION_FILE = path.join(ROOT, ".godot", "play_session.json");
const LOG_FILE = path.join(ROOT, ".godot", "play.log");
const HEADLESS_SPEED = 10;

const HELP = `Play the game from a terminal. Cells are x,y: x east, y north.

  start [flags]            launch the game and begin a new campaign
    --map test_map_02      one battle on this map instead, no campaign
    --menu                 stop at the main menu
    --seed 7               the same dice every time
    --window               a real window, so a person can watch
    --speed 10             how fast animations run (headless: ${HEADLESS_SPEED}, window: 1)
    --no-tutor             skip the tutorial's dialogue
  stop                     quit the game

  look                     where things stand, and what the game waits for
  unit <unit>              all about one unit, enemies too: stats, every move it
                           may use, passives, what its statuses do
  options <unit>           where it can walk, and who it can hit from where
  forecast <unit> [to x,y] <move> on <target>
                           the odds, before you commit
  danger [x,y]             how many enemies could strike each cell next turn

  act <unit> [to x,y] <move> on <target> [side x,y]
  act <unit> [to x,y] wait
                           a unit's whole turn. side: which way a sideways
                           push goes, if it asks.
  act <unit> arm <move>    pick the move it counters with. Free: it still has
                           its turn. Attacking arms the move you used.
  end                      end your turn early; it ends by itself once
                           everyone has acted
  save [slot]              save the campaign, in battle or between missions.
                           With every slot taken it asks which to overwrite.
  load [number]            list the saves, or go back to one

  continue                 press on through a level-up, a result or dialogue
  choose <number or name>  answer the tutor

Between missions:
  roster [unit]            the squad, or one member and everything they can do
  act <unit> <action> [<slot or amount>]
                           deploy, bench, statup str, take back str,
                           equip <move or passive> <slot>, give bonus xp <amount>
  recruit [number]         who asks to join, or take one
  begin                    begin the mission
  new                      a new campaign, from the main menu

Units go by the short names \`look\` shows (grunt2), or by their cell.
Examples: act ernesto to 3,-2 Cut on grunt2
          act maam Pull Back on ernesto
          act maam equip Stride 1`;

function parseStart(args) {
	const options = { headless: true, speed: null, campaign: true, gameArguments: [] };
	const takesValue = new Set(["--map", "--seed", "--speed"]);
	for (let index = 0; index < args.length; index++) {
		const flag = args[index];
		const value = takesValue.has(flag) ? args[++index] : null;
		if (takesValue.has(flag) && value === undefined) throw new Error(`${flag} needs a value`);
		if (flag === "--map") {
			options.campaign = false;
			options.gameArguments.push(`--map=${value}`);
		} else if (flag === "--seed") options.gameArguments.push(`--agent-seed=${value}`);
		else if (flag === "--speed") options.speed = Number(value);
		else if (flag === "--window") options.headless = false;
		else if (flag === "--menu") options.campaign = false;
		else if (flag === "--no-tutor") options.gameArguments.push("--agent-tutor=off");
		else throw new Error(`start doesn't know ${flag}`);
	}
	const speed = options.speed ?? (options.headless ? HEADLESS_SPEED : 1);
	if (!(speed > 0)) throw new Error("--speed needs a number above 0");
	options.gameArguments.push(`--agent-speed=${speed}`);
	return options;
}

function readSession() {
	if (!fs.existsSync(SESSION_FILE)) return null;
	const session = JSON.parse(fs.readFileSync(SESSION_FILE, "utf8"));
	try {
		process.kill(session.pid, 0);
		return session;
	} catch {
		fs.rmSync(SESSION_FILE, { force: true }); // its host died without cleaning up
		return null;
	}
}

function launch(options) {
	fs.mkdirSync(path.dirname(SESSION_FILE), { recursive: true });
	const settings = {
		root: ROOT,
		sessionFile: SESSION_FILE,
		logFile: LOG_FILE,
		headless: options.headless,
		gameArguments: options.gameArguments,
	};
	return new Promise((resolve) => {
		const host = fork(path.join(__dirname, "host.js"), [JSON.stringify(settings)], { detached: true, stdio: ["ignore", "ignore", "ignore", "ipc"] });
		host.once("message", (reply) => {
			host.unref();
			resolve(reply);
		});
		host.once("exit", () => resolve({ ok: false, text: "The host quit before the game started.", errors: [] }));
	});
}

function send(session, args) {
	return new Promise((resolve) => {
		const request = http.request({ host: "127.0.0.1", port: session.port, method: "POST", headers: { "x-play-token": session.token } }, (response) => {
			let body = "";
			response.on("data", (chunk) => (body += chunk));
			response.on("end", () => resolve(JSON.parse(body)));
		});
		request.on("error", (error) => resolve({ ok: false, text: `Lost the game: ${error.message}`, errors: [] }));
		request.end(JSON.stringify({ args }));
	});
}

async function start(args) {
	const options = parseStart(args);
	if (readSession()) return { ok: false, text: "A game is already running. `look` to see it, `stop` to quit it.", errors: [] };
	const reply = await launch(options);
	if (!reply.ok || !options.campaign) return reply;
	const begun = await send(readSession(), ["new"]);
	return { ...begun, errors: [...reply.errors, ...begun.errors] };
}

async function main(args) {
	if (args.length === 0 || args[0] === "help" || args[0] === "--help") {
		console.log(HELP);
		return 0;
	}
	let reply;
	if (args[0] === "start") {
		reply = await start(args.slice(1));
	} else {
		const session = readSession();
		if (!session) {
			console.log("No game is running. Begin with: node tools/play/play.js start");
			return 1;
		}
		reply = await send(session, args);
	}
	console.log(reply.text);
	if (reply.errors.length > 0) console.log(`\nErrors from the game (a bug, not your move):\n  ${reply.errors.join("\n  ")}`);
	return reply.ok ? 0 : 1;
}

module.exports = { parseStart };

if (require.main === module) {
	main(process.argv.slice(2)).then(
		(code) => process.exit(code),
		(error) => {
			console.log(error.message);
			process.exit(1);
		}
	);
}
