#!/usr/bin/env node
// Stands in for Godot in play_test.js: dials in like AgentLink and answers
// every command with what it was sent.
"use strict";

const net = require("net");
const { LineReader } = require("../lines.js");

const port = Number(process.argv.find((argument) => argument.startsWith("--agent-port=")).split("=")[1]);
if (process.argv.includes("--map=broken")) {
	console.error("SCRIPT ERROR: Parse Error: broken map");
	process.exit(3);
}

if (process.argv.includes("--agent-tutor=off")) console.error("ERROR: at launch");

const socket = net.connect(port, "127.0.0.1", () => answer(0, true, `ready ${process.argv.slice(5).join(" ")}`));
const reader = new LineReader((line) => {
	const { id, args } = JSON.parse(line);
	if (args[0] === "crash") process.exit(7);
	if (args[0] === "bug") {
		console.error("SCRIPT ERROR: Invalid call");
		console.error("          at: _act (res://scripts/agent/agent_commands.gd:1)");
	}
	// The error goes down another pipe: give it time to land first.
	setTimeout(() => answer(id, args[0] !== "refuse", args.join("|")), 50);
});
socket.on("data", (chunk) => reader.push(chunk));
socket.on("close", () => process.exit(0));

function answer(id, ok, text) {
	socket.write(JSON.stringify({ id, ok, text }) + "\n");
}
