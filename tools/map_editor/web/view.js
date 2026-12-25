// The board: draws the open map on the canvas and turns the mouse into
// cells. It owns the camera and nothing else. What to draw comes from the
// app's state each frame, and what a click MEANS is the app's business
// (handlers.down / move / up, in tilemap cells).
//
// Drawing order, back to front: the map as the game draws it (the blit
// lists of core/draw_list.js), then what only an editor shows: the
// out-of-bounds dim and boundary, the rules lens, the grid, spawn stamps,
// the lineup's units, finding marks, and the tool's preview.
"use strict";

(function (ns) {

const { MapScene, TerrainRules, DrawList, Project } = ns;
const { keyOf } = MapScene;

// Every step lands a 32 px tile on whole screen pixels, so no seams show;
// the whole numbers are the ones where the art's own pixels stay square.
const ZOOM_LEVELS = [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2, 2.5, 3, 3.5, 4, 5, 6, 8];
// A notched wheel sends a whole notch as one event of at least WHEEL_NOTCH
// pixels (its size differs by platform). A smooth wheel or a trackpad sends
// a stream of small ones: those zoom once as they start, then once per
// WHEEL_GLIDE pixels, until WHEEL_PAUSE milliseconds of quiet.
const WHEEL_NOTCH = 40;
const WHEEL_GLIDE = 120;
const WHEEL_PAUSE = 200;
const ORDER_MARKS = { charge: "▶", hold: "■", guard: "◆" };
const COLORS = {
	background: "#17161c",
	boundary: "rgba(255, 255, 255, 0.85)",
	outside: "rgba(8, 8, 14, 0.5)",
	grid: "rgba(255, 255, 255, 0.10)",
	blocked: "rgba(224, 85, 85, 0.50)",
	slow: "rgba(232, 145, 58, 0.16)",
	fast: "rgba(92, 184, 92, 0.34)",
	error: "#e05555",
	warning: "#e0c341",
	preview: "#ffffff",
	erase: "#e05555",
	reach: "rgba(224, 85, 85, 0.26)",
};

function create(canvas, getState, handlers) {
	const context = canvas.getContext("2d");
	const camera = { x: 0, y: 0, zoom: 2 };
	let lists = null;
	let listsFor = null;
	let frameQueued = false;
	let hoverCell = null;
	let panning = null;
	let spaceHeld = false;
	let pressedButton = -1;
	const wheel = { time: -Infinity, direction: 0, travel: 0 };

	const tileSize = () => getState().project.tileset.tileSize;
	const pixelRatio = () => window.devicePixelRatio || 1;

	function invalidate() {
		lists = null;
		redraw();
	}

	function redraw() {
		if (frameQueued) return;
		frameQueued = true;
		requestAnimationFrame(() => {
			frameQueued = false;
			draw();
		});
	}

	// Canvas CSS pixel → world pixel → cell.
	const worldAt = (clientX, clientY) => {
		const bounds = canvas.getBoundingClientRect();
		return [(clientX - bounds.left) / camera.zoom + camera.x, (clientY - bounds.top) / camera.zoom + camera.y];
	};
	const cellAt = (clientX, clientY) => worldAt(clientX, clientY).map((value) => Math.floor(value / tileSize()));

	// Show the playable map and a cell around it, at the biggest zoom step
	// that fits. (The floor painted past the boundary is only there for the
	// game's edge fade to fall on.)
	function frameMap() {
		const { scene, project } = getState();
		const box = scene && TerrainRules.playArea(scene, project.tileset);
		const width = canvas.clientWidth;
		const height = canvas.clientHeight;
		if (!box || width === 0) return redraw();
		const size = tileSize();
		const mapWidth = (box.maxX - box.minX + 3) * size;
		const mapHeight = (box.maxY - box.minY + 3) * size;
		camera.zoom = [...ZOOM_LEVELS].reverse().find((zoom) => mapWidth * zoom <= width && mapHeight * zoom <= height) || ZOOM_LEVELS[0];
		camera.x = (box.minX - 1) * size + mapWidth / 2 - width / camera.zoom / 2;
		camera.y = (box.minY - 1) * size + mapHeight / 2 - height / camera.zoom / 2;
		handlers.zoomed(camera.zoom);
		return redraw();
	}

	function centerOn(cells) {
		if (cells.length === 0) return;
		const size = tileSize();
		const middleX = cells.reduce((sum, [x]) => sum + x, 0) / cells.length + 0.5;
		const middleY = cells.reduce((sum, [, y]) => sum + y, 0) / cells.length + 0.5;
		camera.x = middleX * size - canvas.clientWidth / camera.zoom / 2;
		camera.y = middleY * size - canvas.clientHeight / camera.zoom / 2;
		redraw();
	}

	function zoomBy(steps, clientX, clientY) {
		const index = ZOOM_LEVELS.indexOf(camera.zoom);
		const next = ZOOM_LEVELS[Math.max(0, Math.min(ZOOM_LEVELS.length - 1, index + steps))];
		if (next === camera.zoom) return;
		const [worldX, worldY] = worldAt(clientX, clientY);
		const bounds = canvas.getBoundingClientRect();
		camera.zoom = next;
		camera.x = worldX - (clientX - bounds.left) / next;
		camera.y = worldY - (clientY - bounds.top) / next;
		handlers.zoomed(next);
		redraw();
	}

	// A texture record as something drawImage takes; a generated shadow
	// arrives as raw pixels and becomes a canvas on first use.
	function drawable(texture) {
		if (!texture || texture.empty) return null;
		if (!texture.image && texture.data) {
			texture.image = new OffscreenCanvas(texture.width, texture.height);
			texture.image.getContext("2d").putImageData(new ImageData(texture.data, texture.width, texture.height), 0, 0);
		}
		return texture.image || null;
	}

	function blit(textures, item, alphaScale = 1) {
		const image = drawable(textures.get(item.texture));
		if (!image) return;
		context.globalAlpha = item.alpha * alphaScale;
		context.drawImage(image, item.sx, item.sy, item.sw, item.sh, item.dx, item.dy, item.sw, item.sh);
	}

	function draw() {
		const state = getState();
		const ratio = pixelRatio();
		const width = Math.round(canvas.clientWidth * ratio);
		const height = Math.round(canvas.clientHeight * ratio);
		if (canvas.width !== width || canvas.height !== height) {
			canvas.width = width;
			canvas.height = height;
		}
		context.setTransform(1, 0, 0, 1, 0, 0);
		context.globalAlpha = 1;
		context.fillStyle = COLORS.background;
		context.fillRect(0, 0, width, height);
		if (!state.scene) return;

		const { project, scene, visible } = state;
		const { tileset, textures } = project;
		const size = tileSize();
		const scale = camera.zoom * ratio;
		// World pixels from here on; the origin snapped to a device pixel so art stays crisp.
		context.setTransform(scale, 0, 0, scale, -Math.round(camera.x * scale), -Math.round(camera.y * scale));
		context.imageSmoothingEnabled = false;

		if (!lists || listsFor !== scene) {
			lists = DrawList.build(scene, tileset, project.rules, textures, project.knobs);
			listsFor = scene;
		}
		if (visible.terrain) lists.terrain.forEach((item) => blit(textures, item));
		lists.pieces.forEach((item) => visible[item.layer] && blit(textures, item));
		context.globalAlpha = 1;

		const floor = MapScene.bounds(scene, ["terrain"]);
		const area = TerrainRules.playArea(scene, tileset);
		const grid = state.grid;
		if (floor && area) {
			context.fillStyle = COLORS.outside;
			for (const cell of grid.values()) {
				if (!TerrainRules.inBox(area, cell.x, cell.y)) context.fillRect(cell.x * size, cell.y * size, size, size);
			}
			if (state.showRules) drawRules(state, grid, area, size);
			if (state.showGrid) {
				context.fillStyle = COLORS.grid;
				const line = 1 / scale;
				for (let x = floor.minX; x <= floor.maxX + 1; x++) context.fillRect(x * size, floor.minY * size, line, (floor.maxY - floor.minY + 1) * size);
				for (let y = floor.minY; y <= floor.maxY + 1; y++) context.fillRect(floor.minX * size, y * size, (floor.maxX - floor.minX + 1) * size, line);
			}
			context.strokeStyle = COLORS.boundary;
			context.lineWidth = 2 / scale;
			context.strokeRect(area.minX * size, area.minY * size, (area.maxX - area.minX + 1) * size, (area.maxY - area.minY + 1) * size);
		}

		if (visible.spawn) {
			// Stamps recede unless the spawn layers are the ones being worked on.
			const working = state.layer === "spawn" || state.layer === "enemies";
			lists.spawn.forEach((item) => blit(textures, item, working ? 0.9 : 0.55));
			context.globalAlpha = 1;
			// Where the selected enemy can walk in one turn.
			context.fillStyle = COLORS.reach;
			for (const [x, y] of state.enemyReach || []) context.fillRect(x * size, y * size, size, size);
			drawUnits(state, size);
		}
		drawFindings(state, size, scale);
		drawPreview(state, size, scale);
	}

	// The rules lens: who can't walk here, and what it costs those who can,
	// for the unit type picked in the lens (state.rulesType, "" = most units).
	function drawRules(state, grid, area, size) {
		const { rules } = state.project;
		for (const cell of grid.values()) {
			if (!TerrainRules.inBox(area, cell.x, cell.y)) continue;
			const walkable = rules.walkable(cell.terrain, state.rulesType);
			const cost = rules.moveCost(cell.terrain, state.rulesType);
			if (walkable && cost === 1) continue;
			context.fillStyle = !walkable ? COLORS.blocked : cost < 1 ? COLORS.fast : COLORS.slow;
			// Costlier ground reads darker: one more wash per extra point.
			const washes = walkable && cost > 1 ? Math.min(3, Math.round(cost) - 1) : 1;
			for (let wash = 0; wash < washes; wash++) context.fillRect(cell.x * size, cell.y * size, size, size);
		}
	}

	// The lineup's units, standing on their spawns: frame 0 of the idle
	// strip (square frames, body centred on the cell), with the order under it.
	function drawUnits(state, size) {
		const { project, scene } = state;
		const mission = project.manifest[Project.manifestKey(scene.path)];
		for (const entry of (mission && mission.enemies) || []) {
			if (!Array.isArray(entry.at)) continue;
			const [x, y] = [entry.at[0], -entry.at[1]];
			const character = project.characters.find((candidate) => candidate.id === entry.character);
			const image = character && drawable(project.textures.get(character.sprite));
			const centerX = x * size + size / 2;
			const centerY = y * size + size / 2;
			if (image) {
				const frame = image.height;
				context.drawImage(image, 0, 0, frame, frame, centerX - frame / 2, centerY - frame / 2, frame, frame);
			}
			const selected = state.selectedEnemy === keyOf(x, y);
			context.font = "600 7px system-ui, sans-serif";
			context.textAlign = "left";
			context.textBaseline = "alphabetic";
			const label = (ORDER_MARKS[entry.order || "charge"] || "?") + (image ? "" : ` ${entry.character}`);
			context.lineWidth = 2;
			context.strokeStyle = "rgba(0, 0, 0, 0.85)";
			context.strokeText(label, x * size + 1.5, y * size + size - 1.5);
			context.fillStyle = state.pinnedEnemies && state.pinnedEnemies.has(keyOf(x, y)) ? "#ffd66b" : "#ffffff";
			context.fillText(label, x * size + 1.5, y * size + size - 1.5);
			if (selected) {
				context.strokeStyle = COLORS.preview;
				context.lineWidth = 1;
				context.strokeRect(x * size + 0.5, y * size + 0.5, size - 1, size - 1);
			}
		}
	}

	function drawFindings(state, size, scale) {
		context.lineWidth = 2 / scale;
		for (const finding of state.findings) {
			if (finding.level === "note") continue;
			const lit = state.litFinding === finding;
			context.strokeStyle = COLORS[finding.level];
			context.globalAlpha = lit ? 1 : 0.7;
			for (const [x, y] of finding.cells) {
				context.strokeRect(x * size + 1 / scale, y * size + 1 / scale, size - 2 / scale, size - 2 / scale);
				if (lit) {
					context.fillStyle = COLORS[finding.level];
					context.globalAlpha = 0.3;
					context.fillRect(x * size, y * size, size, size);
					context.globalAlpha = 1;
				}
			}
		}
		context.globalAlpha = 1;
	}

	// What the tool would do: state.preview = {cells, brush, layer, rect, erase}.
	function drawPreview(state, size, scale) {
		const preview = state.preview;
		if (!preview) return;
		const { tileset, textures } = state.project;
		context.lineWidth = 1.5 / scale;
		context.strokeStyle = preview.erase ? COLORS.erase : COLORS.preview;
		if (preview.rect) {
			const { minX, minY, maxX, maxY } = preview.rect;
			context.fillStyle = preview.erase ? "rgba(224, 85, 85, 0.18)" : "rgba(255, 255, 255, 0.14)";
			context.fillRect(minX * size, minY * size, (maxX - minX + 1) * size, (maxY - minY + 1) * size);
			context.strokeRect(minX * size, minY * size, (maxX - minX + 1) * size, (maxY - minY + 1) * size);
			return;
		}
		for (const [x, y] of preview.cells || []) {
			const brush = preview.brush;
			const [width, height] = brush && !preview.erase ? brush.footprint : [1, 1];
			if (brush && !preview.erase) {
				const source = tileset.sources.get(brush.source);
				const image = drawable(textures.get(source.texture));
				if (image) {
					context.globalAlpha = 0.6;
					if (brush.kind === "sprite") {
						context.drawImage(image, x * size + (width * size - image.width) / 2, y * size + (height * size - image.height) / 2);
					} else {
						context.drawImage(image, brush.atlasX * size, brush.atlasY * size, size, size, x * size, y * size, size, size);
					}
					context.globalAlpha = 1;
				}
			}
			context.strokeRect(x * size, y * size, width * size, height * size);
		}
	}

	// ------------------------------------------------------------ pointer ----

	canvas.addEventListener("contextmenu", (event) => event.preventDefault());

	canvas.addEventListener("pointerdown", (event) => {
		canvas.setPointerCapture(event.pointerId);
		if (event.button === 1 || (event.button === 0 && spaceHeld)) {
			panning = { clientX: event.clientX, clientY: event.clientY, x: camera.x, y: camera.y };
			canvas.classList.add("panning");
			event.preventDefault();
			return;
		}
		pressedButton = event.button;
		handlers.down(cellAt(event.clientX, event.clientY), event);
	});

	canvas.addEventListener("pointermove", (event) => {
		if (panning) {
			camera.x = panning.x - (event.clientX - panning.clientX) / camera.zoom;
			camera.y = panning.y - (event.clientY - panning.clientY) / camera.zoom;
			return redraw();
		}
		const cell = cellAt(event.clientX, event.clientY);
		if (hoverCell && hoverCell[0] === cell[0] && hoverCell[1] === cell[1]) return undefined;
		hoverCell = cell;
		return handlers.move(cell, pressedButton, event);
	});

	const release = (event) => {
		if (panning) {
			panning = null;
			canvas.classList.remove("panning");
			return;
		}
		if (pressedButton < 0) return;
		const button = pressedButton;
		pressedButton = -1;
		handlers.up(cellAt(event.clientX, event.clientY), button, event);
	};
	canvas.addEventListener("pointerup", release);
	canvas.addEventListener("pointercancel", release);

	canvas.addEventListener("pointerleave", () => {
		hoverCell = null;
		handlers.leave();
	});

	// Zoom steps for one wheel event: 1 in, -1 out, 0 while a stream of small
	// events is still adding up.
	function wheelStep(event) {
		// Scroll counted in lines or pages comes a notch at a time.
		const travel = Math.abs(event.deltaY) * (event.deltaMode === 0 ? 1 : WHEEL_NOTCH);
		if (travel === 0) return 0;
		const direction = event.deltaY < 0 ? 1 : -1;
		const fresh = direction !== wheel.direction || event.timeStamp - wheel.time > WHEEL_PAUSE;
		wheel.time = event.timeStamp;
		wheel.direction = direction;
		wheel.travel = fresh ? 0 : wheel.travel + travel;
		if (!fresh && travel < WHEEL_NOTCH && wheel.travel < WHEEL_GLIDE) return 0;
		wheel.travel = 0;
		return direction;
	}

	canvas.addEventListener("wheel", (event) => {
		event.preventDefault();
		const steps = wheelStep(event);
		if (steps !== 0) zoomBy(steps, event.clientX, event.clientY);
	}, { passive: false });

	window.addEventListener("keydown", (event) => {
		if (event.code === "Space" && !/^(INPUT|SELECT|TEXTAREA|BUTTON)$/.test(document.activeElement.tagName)) {
			spaceHeld = true;
			canvas.classList.add("can-pan");
			event.preventDefault();
		}
	});
	window.addEventListener("keyup", (event) => {
		if (event.code === "Space") {
			spaceHeld = false;
			canvas.classList.remove("can-pan");
		}
	});
	new ResizeObserver(redraw).observe(canvas);

	return {
		redraw,
		invalidate,
		frameMap,
		centerOn,
		zoomBy: (steps) => {
			const bounds = canvas.getBoundingClientRect();
			zoomBy(steps, bounds.left + bounds.width / 2, bounds.top + bounds.height / 2);
		},
		zoom: () => camera.zoom,
		hoverCell: () => hoverCell,
		// For the CLI's page probe: where a cell is on screen.
		clientPointOf: (x, y) => {
			const bounds = canvas.getBoundingClientRect();
			return [bounds.left + ((x + 0.5) * tileSize() - camera.x) * camera.zoom, bounds.top + ((y + 0.5) * tileSize() - camera.y) * camera.zoom];
		},
	};
}

ns.View = { create, ZOOM_LEVELS };

})(globalThis.MapEditor = globalThis.MapEditor || {});
