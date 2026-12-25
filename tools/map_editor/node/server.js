// `mapedit.js serve`: the editor page over http://localhost, for browsers
// that can't open a folder themselves (Firefox, Safari, Brave by default).
// The page reads project files through /api/read and /api/list, and writes
// through /api/write.
//
// This serves a working copy to anything that can reach the port, so:
//   - it listens on 127.0.0.1 only, and answers only requests addressed to
//     localhost (a web page elsewhere can't reach it by pointing its own
//     name at this machine);
//   - it WRITES only map scenes and the mission manifest, whatever is asked;
//   - a write must carry the X-Map-Editor header, which a browser won't let
//     another site's page send here.
"use strict";

const fs = require("fs");
const http = require("http");
const path = require("path");

const CONTENT_TYPES = {
	".html": "text/html; charset=utf-8", ".js": "text/javascript; charset=utf-8", ".css": "text/css; charset=utf-8",
	".json": "application/json", ".png": "image/png",
};
const WRITABLE = [/^scenes\/battle\/maps\/[a-z0-9_]+\.tscn$/, /^data\/missions\/mission_manifest\.json$/];
const PAGE = "/tools/map_editor/index.html";

// A project-relative path as an absolute one, or null when it leaves the
// project or names a hidden file (.git, .godot, .claude).
function resolveInside(root, relative) {
	const absolute = path.resolve(root, relative);
	const inside = path.relative(root, absolute);
	if (inside.startsWith("..") || path.isAbsolute(inside)) return null;
	if (inside.split(path.sep).some((part) => part.startsWith("."))) return null;
	return absolute;
}

// Port 0 takes any free one (server.address().port, once listening).
function serve(root, port, { quiet = false } = {}) {
	const server = http.createServer((request, response) => {
		const url = new URL(request.url, `http://${request.headers.host || "localhost"}`);
		const send = (status, body, type = "text/plain; charset=utf-8") => {
			response.writeHead(status, { "Content-Type": type, "Cache-Control": "no-store" });
			response.end(body);
		};
		if (!["localhost", "127.0.0.1"].includes(url.hostname)) return send(403, "Addressed to another host");

		if (url.pathname === "/") {
			response.writeHead(302, { Location: PAGE });
			return response.end();
		}
		const isApi = url.pathname.startsWith("/api/");
		const relative = isApi ? url.searchParams.get("path") || "" : decodeURIComponent(url.pathname.slice(1));
		const absolute = resolveInside(root, relative);
		if (!absolute) return send(403, "Outside the project");

		try {
			if (url.pathname === "/api/write") {
				if (request.method !== "PUT" || request.headers["x-map-editor"] !== "1") return send(403, "Not a write from the editor");
				if (!WRITABLE.some((pattern) => pattern.test(relative))) return send(403, `The editor doesn't write ${relative}`);
				const parts = [];
				request.on("data", (part) => parts.push(part));
				request.on("end", () => {
					fs.writeFileSync(absolute, Buffer.concat(parts));
					send(200, "saved");
				});
				return undefined;
			}
			if (request.method !== "GET") return send(405, "GET only");
			if (url.pathname === "/api/list") return send(200, JSON.stringify(fs.readdirSync(absolute)), CONTENT_TYPES[".json"]);
			// /api/read, or a file of the page itself.
			if (!isApi && !relative.startsWith("tools/map_editor/")) return send(404, "Not part of the editor page");
			return send(200, fs.readFileSync(absolute), CONTENT_TYPES[path.extname(absolute)] || "application/octet-stream");
		} catch (error) {
			return send(error.code === "ENOENT" ? 404 : 500, error.message);
		}
	});
	server.listen(port, "127.0.0.1", () => {
		if (!quiet) console.log(`Map editor: http://localhost:${server.address().port}/   (Ctrl+C stops it)`);
	});
	return server;
}

module.exports = { serve };
