// Keeps one game running between play.js commands. play.js starts it detached;
// it launches Godot, waits for the game to dial in (scripts/agent/agent_link.gd),
// then passes commands from play.js to the game and answers back.
//
// It holds the game's output too: script errors go back with the next answer,
// and everything lands in the log. (The Godot snap prints nothing when its
// output is a plain file, so a pipe has to be read by somebody.)
"use strict";

const crypto = require("crypto");
const fs = require("fs");
const http = require("http");
const net = require("net");
const path = require("path");
const { spawn } = require("child_process");
const { LineReader, ErrorWatch } = require("./lines.js");

const IDLE_LIMIT_MS = 60 * 60 * 1000;
const START_LIMIT_MS = 90 * 1000;
const QUIT_GRACE_MS = 3000;

const { root, sessionFile, logFile, headless, gameArguments } = JSON.parse(process.argv[2]);
const token = crypto.randomBytes(16).toString("hex");
const log = fs.createWriteStream(logFile);
const errors = new ErrorWatch();
const waiting = new Map(); // command id -> callback
let game = null;
let gameSocket = null;
let nextId = 1;
let idleTimer = null;
let started = false;

function report(message) {
	started = true;
	if (process.connected) {
		process.send(message, () => process.disconnect());
	}
}

function shutDown() {
	fs.rmSync(sessionFile, { force: true });
	if (gameSocket) gameSocket.destroy(); // the game quits when the host goes
	setTimeout(() => {
		if (game && game.exitCode === null) game.kill("SIGKILL");
		process.exit(0);
	}, QUIT_GRACE_MS);
}

function stayAwake() {
	clearTimeout(idleTimer);
	idleTimer = setTimeout(shutDown, IDLE_LIMIT_MS);
}

function sendToGame(args, answer) {
	const id = nextId++;
	waiting.set(id, answer);
	gameSocket.write(JSON.stringify({ id, args }) + "\n");
}

function onGameLine(line) {
	const reply = JSON.parse(line);
	if (reply.id === 0) {
		openForCommands(reply.text);
		return;
	}
	const answer = waiting.get(reply.id);
	waiting.delete(reply.id);
	answer({ ok: reply.ok, text: reply.text, errors: errors.take() });
}

function openForCommands(greeting) {
	const server = http.createServer((request, response) => {
		if (request.headers["x-play-token"] !== token) {
			response.writeHead(403).end();
			return;
		}
		let body = "";
		request.on("data", (chunk) => (body += chunk));
		request.on("end", () => {
			stayAwake();
			const { args } = JSON.parse(body);
			const answer = (reply) => response.end(JSON.stringify(reply));
			if (args[0] === "stop") {
				answer({ ok: true, text: "Stopped.", errors: [] });
				shutDown();
			} else {
				sendToGame(args, answer);
			}
		});
	});
	server.listen(0, "127.0.0.1", () => {
		const session = { port: server.address().port, token, pid: process.pid, log: logFile };
		fs.writeFileSync(sessionFile, JSON.stringify(session), { mode: 0o600 });
		stayAwake();
		report({ ok: true, text: greeting, errors: errors.take() });
	});
}

function onGameExit(code) {
	fs.rmSync(sessionFile, { force: true });
	const text = `The game quit (exit ${code}). Log: ${path.relative(root, logFile)}`;
	const reply = { ok: false, text, errors: errors.take() };
	for (const answer of waiting.values()) answer(reply);
	if (!started) report(reply);
	setTimeout(() => process.exit(0), 200); // let the answers leave
}

const gameServer = net.createServer((socket) => {
	gameSocket = socket;
	const reader = new LineReader(onGameLine);
	socket.on("data", (chunk) => reader.push(chunk));
	socket.on("error", () => {});
});

gameServer.listen(0, "127.0.0.1", () => {
	const environment = { ...process.env };
	delete environment.LD_LIBRARY_PATH; // a VS Code snap terminal's breaks other programs
	game = spawn(
		process.env.GODOT_BIN || "godot-4",
		[...(headless ? ["--headless"] : []), "--path", root, "--", `--agent-port=${gameServer.address().port}`, ...gameArguments],
		{ cwd: root, env: environment, stdio: ["ignore", "pipe", "pipe"] }
	);
	for (const stream of [game.stdout, game.stderr]) {
		const reader = new LineReader((line) => {
			log.write(line + "\n");
			errors.read(line);
		});
		stream.on("data", (chunk) => reader.push(chunk));
	}
	game.on("error", (error) => {
		report({ ok: false, text: `Can't launch Godot: ${error.message}`, errors: [] });
		process.exit(1);
	});
	game.on("exit", onGameExit);
	setTimeout(() => {
		if (started) return;
		report({ ok: false, text: `The game never dialed in. Log: ${path.relative(root, logFile)}`, errors: errors.take() });
		shutDown();
	}, START_LIMIT_MS);
});
