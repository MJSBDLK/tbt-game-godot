// Reading the game's two streams of lines: its answers, and its own output.
"use strict";

// Cuts a byte stream into whole lines, whatever pieces it arrives in.
class LineReader {
	constructor(onLine) {
		this.onLine = onLine;
		this.rest = Buffer.alloc(0);
	}

	push(chunk) {
		this.rest = Buffer.concat([this.rest, chunk]);
		let end;
		while ((end = this.rest.indexOf(10)) >= 0) {
			const line = this.rest.subarray(0, end).toString("utf8");
			this.rest = this.rest.subarray(end + 1);
			this.onLine(line);
		}
	}
}

const ERROR_LINE = /^(SCRIPT ERROR|USER ERROR|USER SCRIPT ERROR|ERROR):/;
const PLACE_LINE = /^\s+at: /;
// Headless Godot can't compile a shader that hands TEXTURE to a function
// (health_pip_bar). It draws nothing anyway, and a real window has no trouble.
const HEADLESS_NOISE = /custom_samplers/;

// Picks Godot's errors, each with the line saying where, out of its output.
class ErrorWatch {
	constructor(limit = 10) {
		this.limit = limit;
		this.found = [];
		this.expectsPlace = false;
	}

	read(line) {
		if (ERROR_LINE.test(line) && !HEADLESS_NOISE.test(line)) {
			this.found.push(line);
			this.expectsPlace = true;
		} else if (this.expectsPlace && PLACE_LINE.test(line)) {
			this.found[this.found.length - 1] += ` (${line.trim()})`;
			this.expectsPlace = false;
		}
	}

	// The errors since the last take, repeats folded.
	take() {
		const counts = new Map();
		for (const error of this.found) counts.set(error, (counts.get(error) || 0) + 1);
		this.found = [];
		this.expectsPlace = false;
		const lines = [...counts].map(([error, count]) => (count > 1 ? `${error} x${count}` : error));
		if (lines.length <= this.limit) return lines;
		return [...lines.slice(0, this.limit), `... and ${lines.length - this.limit} more in the log`];
	}
}

module.exports = { LineReader, ErrorWatch };
