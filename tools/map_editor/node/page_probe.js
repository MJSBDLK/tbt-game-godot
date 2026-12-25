// The real editor page, driven without a window: starts the local server on
// a spare port, opens the page in a headless Chromium-family browser, and
// talks to it over the DevTools protocol (Node's own WebSocket, nothing to
// install). `mapedit.js shot` uses it for pictures of the page; the page
// tests use it to click and paint for real.
//
// The browser gets a throwaway profile, so nothing here touches the one a
// person browses with. The page it drives is the real one on the real
// project: a probe that clicks Save, saves.
"use strict";

const { spawn } = require("child_process");
const fs = require("fs");
const os = require("os");
const path = require("path");
const { serve } = require("./server.js");

const BROWSERS = [
	"google-chrome", "google-chrome-stable", "chromium", "chromium-browser", "brave-browser", "microsoft-edge",
	"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
	"/Applications/Brave Browser.app/Contents/MacOS/Brave Browser",
	"/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge",
	"/Applications/Chromium.app/Contents/MacOS/Chromium",
];

// CHROME_BIN, else the first browser found. null when there is none.
function findBrowser() {
	if (process.env.CHROME_BIN) return process.env.CHROME_BIN;
	const folders = (process.env.PATH || "").split(path.delimiter);
	for (const candidate of BROWSERS) {
		const places = path.isAbsolute(candidate) ? [candidate] : folders.map((folder) => path.join(folder, candidate));
		const found = places.find((place) => fs.existsSync(place));
		if (found) return found;
	}
	return null;
}

function startBrowser(binary, profile, width, height) {
	// An editor's terminal can carry library paths meant for its own runtime;
	// a system browser started with them fails to load.
	const environment = { ...process.env };
	delete environment.LD_LIBRARY_PATH;
	const child = spawn(binary, [
		"--headless=new", "--remote-debugging-port=0", `--user-data-dir=${profile}`, "--no-first-run",
		// Root / unprivileged containers can't move into new namespaces; the
		// setuid sandbox then kills the zygote before any test runs.
		"--no-sandbox",
		"--no-default-browser-check", "--disable-gpu", "--hide-scrollbars", `--window-size=${width},${height}`, "about:blank",
	], { env: environment, stdio: ["ignore", "ignore", "pipe"], detached: true });
	const endpoint = new Promise((resolve, reject) => {
		let log = "";
		const timer = setTimeout(() => reject(new Error(`${binary} didn't open its debugging port in 20 s`)), 20000);
		child.stderr.on("data", (chunk) => {
			log += chunk;
			const match = /DevTools listening on (ws:\/\/\S+)/.exec(log);
			if (!match) return;
			clearTimeout(timer);
			resolve(match[1]);
		});
		child.once("exit", (code) => {
			clearTimeout(timer);
			reject(new Error(`${binary} exited (${code}) before it was ready:\n${log.slice(-600)}`));
		});
	});
	return { child, endpoint };
}

// A DevTools connection: send(method, params, sessionId) → result.
async function devtools(endpoint) {
	const socket = new WebSocket(endpoint);
	await new Promise((resolve, reject) => {
		socket.addEventListener("open", resolve, { once: true });
		socket.addEventListener("error", () => reject(new Error("Couldn't reach the browser's debugging port")), { once: true });
	});
	let lastId = 0;
	const waiting = new Map();
	const listeners = [];
	socket.addEventListener("message", (event) => {
		const message = JSON.parse(event.data);
		if (!message.id) return listeners.forEach((listener) => listener(message));
		const { resolve, reject } = waiting.get(message.id);
		waiting.delete(message.id);
		return message.error ? reject(new Error(`${message.error.message}`)) : resolve(message.result);
	});
	return {
		send: (method, params = {}, sessionId = undefined) => new Promise((resolve, reject) => {
			lastId++;
			waiting.set(lastId, { resolve, reject });
			socket.send(JSON.stringify({ id: lastId, method, params, sessionId }));
		}),
		listen: (listener) => listeners.push(listener),
		close: () => socket.close(),
	};
}

// Open the editor on `root`. Returns the page:
//   evaluate(js)            run in the page (awaits a promise), value back
//   waitFor(js, what)       until the expression is truthy
//   openMap(name)           through the page's own map loader
//   press / move / release  the mouse at a map cell (tilemap cell, y south)
//   click(cell, button)     press and release
//   drag(from, to, button)  press, move cell by cell, release
//   wheel(cell, deltaY)     one wheel event over a cell (negative = away from you)
//   key(key, modifiers)     a key press on the page
//   screenshot(file)        the whole page as a PNG
//   errors                  uncaught errors and console.error lines so far
//   close()
async function open(root, { width = 1440, height = 900 } = {}) {
	const binary = findBrowser();
	if (!binary) throw new Error("No Chromium-family browser found (Chrome, Chromium, Brave, Edge). Set CHROME_BIN to one.");
	const server = serve(root, 0, { quiet: true });
	await new Promise((resolve) => server.once("listening", resolve));
	const profile = fs.mkdtempSync(path.join(os.tmpdir(), "map-editor-probe-"));
	const browser = startBrowser(binary, profile, width, height);
	const close = () => {
		// The whole group: a launcher script's kill would leave the browser running.
		try {
			process.kill(-browser.child.pid);
		} catch (error) {
			browser.child.kill();
		}
		server.close();
		server.closeAllConnections();
		fs.rmSync(profile, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 });
	};

	try {
		const connection = await devtools(await browser.endpoint);
		const { targetId } = await connection.send("Target.createTarget", { url: "about:blank" });
		const { sessionId } = await connection.send("Target.attachToTarget", { targetId, flatten: true });
		const send = (method, params) => connection.send(method, params, sessionId);
		const errors = [];
		connection.listen((message) => {
			if (message.method === "Runtime.exceptionThrown") {
				const details = message.params.exceptionDetails;
				errors.push((details.exception && details.exception.description) || details.text);
			} else if (message.method === "Runtime.consoleAPICalled" && message.params.type === "error") {
				errors.push(message.params.args.map((argument) => argument.value || argument.description || "").join(" "));
			}
		});
		await send("Page.enable");
		await send("Runtime.enable");
		await send("Emulation.setDeviceMetricsOverride", { width, height, deviceScaleFactor: 1, mobile: false });

		const evaluate = async (expression) => {
			const result = await send("Runtime.evaluate", { expression, awaitPromise: true, returnByValue: true });
			if (result.exceptionDetails) {
				throw new Error((result.exceptionDetails.exception && result.exceptionDetails.exception.description) || result.exceptionDetails.text);
			}
			return result.result.value;
		};
		const waitFor = async (expression, what, timeout = 20000) => {
			for (const started = Date.now(); Date.now() - started < timeout;) {
				if (await evaluate(expression)) return;
				await new Promise((resolve) => setTimeout(resolve, 50));
			}
			throw new Error(`Timed out waiting for ${what}${errors.length ? `\n${errors.join("\n")}` : ""}`);
		};
		// Two frames on: whatever the page queued to draw has been drawn.
		const settle = () => evaluate("new Promise((resolve) => requestAnimationFrame(() => requestAnimationFrame(() => resolve(true))))");
		const BUTTONS = { left: 1, right: 2, middle: 4, none: 0 };
		const pointOf = ([x, y]) => evaluate(`MapEditor.app.view().clientPointOf(${x}, ${y})`);
		const mouse = async (type, cell, button, held) => {
			const [clientX, clientY] = await pointOf(cell);
			await send("Input.dispatchMouseEvent", { type, x: clientX, y: clientY, button, buttons: BUTTONS[held], clickCount: type === "mouseMoved" ? 0 : 1 });
		};
		const page = {
			errors, evaluate, waitFor, settle, close,
			url: `http://localhost:${server.address().port}/tools/map_editor/index.html`,
			openMap: async (name) => {
				await evaluate(`MapEditor.app.openMap(MapEditor.Project.mapPath(MapEditor.app.state.project, ${JSON.stringify(name)}))`);
				await settle();
			},
			press: (cell, button = "left") => mouse("mousePressed", cell, button, button),
			move: (cell, button = "none") => mouse("mouseMoved", cell, "none", button),
			release: (cell, button = "left") => mouse("mouseReleased", cell, button, "none"),
			click: async (cell, button = "left") => {
				await page.move(cell);
				await page.press(cell, button);
				await page.release(cell, button);
				await settle();
			},
			drag: async ([fromX, fromY], [toX, toY], button = "left") => {
				await page.move([fromX, fromY]);
				await page.press([fromX, fromY], button);
				const steps = Math.max(Math.abs(toX - fromX), Math.abs(toY - fromY));
				for (let step = 1; step <= steps; step++) {
					await page.move([Math.round(fromX + ((toX - fromX) * step) / steps), Math.round(fromY + ((toY - fromY) * step) / steps)], button);
				}
				await page.release([toX, toY], button);
				await settle();
			},
			wheel: async (cell, deltaY) => {
				const [clientX, clientY] = await pointOf(cell);
				await send("Input.dispatchMouseEvent", { type: "mouseWheel", x: clientX, y: clientY, deltaX: 0, deltaY });
				await settle();
			},
			key: async (key, { control = false, shift = false } = {}) => {
				const modifiers = (control ? 2 : 0) | (shift ? 8 : 0);
				const code = key.length === 1 ? `Key${key.toUpperCase()}` : key;
				const event = { key, code, modifiers, windowsVirtualKeyCode: key.length === 1 ? key.toUpperCase().charCodeAt(0) : 0 };
				await send("Input.dispatchKeyEvent", { type: "rawKeyDown", ...event });
				await send("Input.dispatchKeyEvent", { type: "keyUp", ...event });
				await settle();
			},
			screenshot: async (file) => {
				await settle();
				const { data } = await send("Page.captureScreenshot", { format: "png" });
				fs.writeFileSync(file, Buffer.from(data, "base64"));
			},
		};
		await send("Page.navigate", { url: page.url });
		await waitFor("Boolean(globalThis.MapEditor && MapEditor.app && MapEditor.app.state.scene && MapEditor.app.view())", "the editor to load a map");
		await settle();
		return page;
	} catch (error) {
		close();
		throw error;
	}
}

module.exports = { open, findBrowser };
