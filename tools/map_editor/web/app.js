// The map editor page: what's open, which layer and tool are in hand, and
// the panels around the board. Every edit goes through core/ops.js and is
// one entry on the undo stack; the board (web/view.js) only draws `state`
// and reports the mouse.
//
// The Enemies layer is its own module (web/enemies.js): this file hands it
// the mouse while that layer is active.
"use strict";

(function (ns) {

const { Io, View, Project, Ops, MapScene, TerrainRules, Tileset, Validate, Encounter, EnemyPanel, Dom } = ns;
const { element, byId } = Dom;
const { keyOf } = MapScene;

const LAYERS = [
	{ id: "terrain", label: "Terrain", hint: "The floor. A unit can only stand where there is some." },
	{ id: "modifier", label: "Modifiers", hint: "Pieces that change the terrain under them: a tree here is cover, a wall here blocks." },
	{ id: "decoration", label: "Decorations", hint: "The same pieces, for looks only: nothing here changes play." },
	{ id: "spawn", label: "Spawns", hint: "Where the squad deploys, and the edge of the playable map." },
	{ id: "enemies", label: "Enemies", hint: "Who the enemy fields, where, and how hard they are." },
];
const TOOLS = [
	{ id: "brush", label: "Brush", key: "B", tip: "Drag to paint. Right-drag erases." },
	{ id: "rect", label: "Box", key: "R", tip: "Drag a box to fill it. Right-drag a box to erase it." },
	{ id: "fill", label: "Fill", key: "F", tip: "Click to fill the connected area." },
	{ id: "erase", label: "Erase", key: "E", tip: "Drag to erase." },
	{ id: "pick", label: "Pick", key: "I", tip: "Click anything to paint with it. Alt-click does this from any tool." },
];
const LAST_MAP_KEY = "tbt-map-editor:last-map";

const state = {
	project: null,
	scene: null,
	grid: new Map(),
	layer: "terrain",
	tool: "brush",
	brushes: { terrain: null, pieces: null, spawn: null },
	visible: { terrain: true, modifier: true, decoration: true, spawn: true },
	showGrid: true,
	showRules: false,
	rulesType: "",
	findings: [],
	litFinding: null,
	preview: null,
	selectedEnemy: null,
	pinnedEnemies: null,
	enemyReach: null,
	manifestDirty: false,
	undoStack: [],
	redoStack: [],
};
let view = null;
let stroke = null;

function setStatus(text, isError = false) {
	byId("status").textContent = text;
	byId("status").classList.toggle("error", isError);
}

const groupOfLayer = (layer) => (layer === "terrain" ? "terrain" : layer === "spawn" ? "spawn" : "pieces");
const activeBrush = () => state.brushes[groupOfLayer(state.layer)];
const isDirty = () => Boolean(state.scene) && (state.scene.dirty.size > 0 || state.manifestDirty);
const mission = () => state.project.manifest[Project.manifestKey(state.scene.path)] || null;
const gridText = (x, y) => `(${x}, ${-y})`;

// The spawn layer's own brushes: enemies are placed on the Enemies layer.
const spawnBrushes = () => state.project.editing.groups.spawn.filter((brush) => brush.faction !== "Enemy");
const paletteBrushes = (layer) => (layer === "spawn" ? spawnBrushes() : Ops.brushesFor(state.project.editing, layer));

// -------------------------------------------------------------- edits ----

// After anything changed the map: what it means in play, what's wrong with
// it, and a fresh picture.
function refresh() {
	const { project, scene } = state;
	state.grid = TerrainRules.grid(scene, project.tileset, project.rules);
	state.findings = Validate.check(project, scene);
	EnemyPanel.sync(state);
	view.invalidate();
	renderMission();
	renderFindings();
	renderInspector(view.hoverCell());
	renderTopBar();
}

// How long two edits with the same tag still count as one drag of a dial.
const MERGE_WINDOW_MS = 1200;

// One undoable step: the cell changes, and (when the mission changed too)
// its manifest entry before and after. Steps that share a `tag` and follow
// each other closely fold into one, so dragging a dial is a single undo.
function commit(changes, lineup = null, tag = "") {
	const sameMission = !lineup || JSON.stringify(lineup.before) === JSON.stringify(lineup.after);
	if (changes.length === 0 && sameMission) return;
	const last = state.undoStack[state.undoStack.length - 1];
	const now = performance.now();
	if (tag && last && last.tag === tag && now - last.time < MERGE_WINDOW_MS && state.redoStack.length === 0) {
		last.changes.push(...changes);
		if (lineup) last.lineup = { before: last.lineup ? last.lineup.before : lineup.before, after: lineup.after };
		last.time = now;
	} else state.undoStack.push({ changes: [...changes], lineup, tag, time: now });
	state.redoStack = [];
	if (lineup) state.manifestDirty = true;
	refresh();
}

function travel(from, to, backwards) {
	const step = from.pop();
	if (!step) return;
	Ops.applyChanges(state.scene, step.changes, backwards);
	if (step.lineup) {
		const entry = backwards ? step.lineup.before : step.lineup.after;
		const key = Project.manifestKey(state.scene.path);
		if (entry) state.project.manifest[key] = entry;
		else delete state.project.manifest[key];
		state.manifestDirty = true;
	}
	step.time = 0;
	to.push(step);
	state.selectedEnemy = null;
	refresh();
}
const undo = () => travel(state.undoStack, state.redoStack, true);
const redo = () => travel(state.redoStack, state.undoStack, false);

async function save() {
	if (!isDirty()) return;
	try {
		await Project.saveMap(state.project, state.scene);
		if (state.manifestDirty) await Project.saveManifest(state.project, state.scene);
		state.manifestDirty = false;
		setStatus(`Saved ${Project.baseName(state.scene.path)}`);
	} catch (error) {
		setStatus(`Couldn't save: ${error.message}`, true);
	}
	renderTopBar();
}

// -------------------------------------------------------------- tools ----

// Cells of the straight run from one cell to another, so a fast drag
// leaves no gaps.
function lineCells([fromX, fromY], [toX, toY]) {
	const cells = [];
	const steps = Math.max(Math.abs(toX - fromX), Math.abs(toY - fromY));
	for (let step = 0; step <= steps; step++) {
		const along = steps === 0 ? 0 : step / steps;
		cells.push([Math.round(fromX + (toX - fromX) * along), Math.round(fromY + (toY - fromY) * along)]);
	}
	return cells;
}

const boxOf = ([fromX, fromY], [toX, toY]) => ({
	minX: Math.min(fromX, toX), maxX: Math.max(fromX, toX), minY: Math.min(fromY, toY), maxY: Math.max(fromY, toY),
});

// On the spawn layer the eraser leaves enemy stamps alone: those belong to
// the Enemies layer, which keeps them in step with the lineup.
function erasable(cells) {
	if (state.layer !== "spawn") return cells;
	const enemies = new Set(TerrainRules.spawns(state.scene, state.project.tileset).enemies.map((spawn) => keyOf(spawn.x, spawn.y)));
	return cells.filter(([x, y]) => !enemies.has(keyOf(x, y)));
}

// Paint (or erase) cells with what's in hand. A multi-cell piece lands on
// its own grid measured from `origin`, so a drag never overlaps itself.
function applyToCells(cells, erasing, origin) {
	const { scene, project } = state;
	if (erasing) return Ops.erase(scene, project.editing, state.layer, erasable(cells));
	const brush = activeBrush();
	if (!brush) return [];
	const [width, height] = brush.footprint;
	const snapped = cells.filter(([x, y]) => (x - origin[0]) % width === 0 && (y - origin[1]) % height === 0);
	return Ops.paint(scene, project.editing, state.layer, brush, snapped);
}

function pickAt([x, y]) {
	const { scene, project } = state;
	for (const layer of ["spawn", "decoration", "modifier", "terrain"]) {
		if (!state.visible[layer]) continue;
		const piece = TerrainRules.pieceCovering(scene, layer, project.tileset, x, y);
		const brush = piece && Tileset.brushOfCell(paletteBrushes(layer), piece.cell);
		if (!brush) continue;
		state.brushes[groupOfLayer(layer)] = brush;
		setLayer(layer);
		if (state.tool === "pick" || state.tool === "erase") setTool("brush");
		return;
	}
}

// Dragging a box with the Boundary stamp in hand sets the playable area.
const settingBoundary = () => state.layer === "spawn" && activeBrush() && activeBrush().faction === "Boundary";

const handlers = {
	down(cell, event) {
		if (state.layer === "enemies") return EnemyPanel.down(cell, event);
		if (event.altKey || state.tool === "pick") return pickAt(cell);
		const erasing = event.button === 2 || state.tool === "erase";
		const boxing = !erasing && settingBoundary() ? true : state.tool === "rect";
		stroke = { start: cell, last: cell, erasing, boxing, changes: [] };
		if (state.tool === "fill" && !erasing) {
			const limit = MapScene.bounds(state.scene, ["terrain"]);
			stroke.changes = applyToCells(Ops.floodCells(state.scene, state.project.editing, state.layer, cell[0], cell[1], limit), false, cell);
		} else if (!boxing) stroke.changes = applyToCells([cell], erasing, cell);
		updatePreview(cell);
		view.invalidate();
		return undefined;
	},

	move(cell, button, event) {
		renderInspector(cell);
		if (state.layer === "enemies") return EnemyPanel.move(cell);
		if (stroke && !stroke.boxing && state.tool !== "fill") {
			stroke.changes.push(...applyToCells(lineCells(stroke.last, cell).slice(1), stroke.erasing, stroke.start));
			stroke.last = cell;
			view.invalidate();
		}
		updatePreview(cell);
		return undefined;
	},

	up(cell, button, event) {
		if (state.layer === "enemies") return EnemyPanel.up(cell);
		if (!stroke) return undefined;
		const finished = stroke;
		stroke = null;
		if (finished.boxing) {
			const box = boxOf(finished.start, cell);
			if (!finished.erasing && settingBoundary()) finished.changes = Ops.setBoundary(state.scene, state.project.editing, box);
			else {
				const footprint = finished.erasing || !activeBrush() ? [1, 1] : activeBrush().footprint;
				const cells = Ops.rectCells(box.minX, box.minY, box.maxX, box.maxY, footprint);
				finished.changes = applyToCells(cells, finished.erasing, [box.minX, box.minY]);
			}
		}
		commit(finished.changes);
		updatePreview(cell);
		return undefined;
	},

	leave() {
		state.preview = null;
		renderInspector(null);
		view.redraw();
	},

	zoomed: (zoom) => {
		byId("zoom").textContent = `${zoom}×`;
	},
};

function updatePreview(cell) {
	if (state.layer === "enemies") return;
	const erasing = stroke ? stroke.erasing : state.tool === "erase";
	if (stroke && stroke.boxing) state.preview = { rect: boxOf(stroke.start, cell), erase: erasing };
	else if (state.tool === "pick") state.preview = { cells: [cell], brush: null };
	else if (!stroke && settingBoundary()) state.preview = { cells: [cell], brush: null };
	else state.preview = { cells: [cell], brush: erasing ? null : activeBrush(), erase: erasing };
	const tip = stroke && stroke.boxing ? `${state.preview.rect.maxX - state.preview.rect.minX + 1} × ${state.preview.rect.maxY - state.preview.rect.minY + 1}` : "";
	renderTip(tip);
	view.redraw();
}

// ------------------------------------------------------------- panels ----

function setLayer(layer) {
	state.layer = layer;
	state.preview = null;
	state.selectedEnemy = null;
	stroke = null;
	renderLayers();
	renderPalette();
	EnemyPanel.sync(state);
	renderTip();
	view.redraw();
}

function setTool(tool) {
	state.tool = tool;
	renderTools();
	renderTip();
}

function renderLayers() {
	byId("layers").replaceChildren(...LAYERS.map((layer, index) => {
		// The Enemies layer draws on the spawn layer's stamps, so they share an eye.
		const eyeLayer = layer.id === "enemies" ? "spawn" : layer.id;
		return element("div", { class: `layer${state.layer === layer.id ? " active" : ""}`, onclick: () => setLayer(layer.id) }, [
			element("span", { class: "name", text: layer.label }),
			element("span", { class: "key", text: String(index + 1) }),
			layer.id === "enemies" ? null : element("button", {
				class: `eye${state.visible[eyeLayer] ? "" : " off"}`, type: "button", title: "Show or hide this layer", text: "👁",
				onclick: (event) => {
					event.stopPropagation();
					state.visible[eyeLayer] = !state.visible[eyeLayer];
					renderLayers();
					view.redraw();
				},
			}),
		]);
	}));
	byId("layer-hint").textContent = LAYERS.find((layer) => layer.id === state.layer).hint;
}

function renderTools() {
	byId("tools").replaceChildren(...TOOLS.map((tool) => element("button", {
		class: `tool${state.tool === tool.id ? " active" : ""}`, type: "button", title: `${tool.tip} (${tool.key})`,
		onclick: () => setTool(tool.id),
	}, [tool.label, element("span", { class: "key", text: tool.key })])));
}

// A brush as a small picture: its tile, or the whole sprite trimmed to its ink.
function thumbnail(brush, pixels = 48) {
	const { tileset, textures } = state.project;
	const texture = textures.get(tileset.sources.get(brush.source).texture);
	const size = tileset.tileSize;
	if (brush.kind === "sprite" && texture) return Dom.thumbnail(texture, { x: 0, y: 0, width: texture.width, height: texture.height }, pixels, true);
	return Dom.thumbnail(texture, { x: brush.atlasX * size, y: brush.atlasY * size, width: size, height: size }, pixels, false);
}

function swatch(brush, label, title) {
	const group = groupOfLayer(state.layer);
	return element("button", {
		class: `swatch${state.brushes[group] === brush ? " active" : ""}${brush.deprecated ? " retired" : ""}`, type: "button", title,
		onclick: () => {
			state.brushes[group] = brush;
			if (state.tool === "erase" || state.tool === "pick") setTool("brush");
			renderPalette();
			renderTip();
		},
	}, [thumbnail(brush, state.layer === "terrain" || state.layer === "spawn" ? 32 : 48), element("span", { class: "label", text: label })]);
}

// What a terrain type does, in a phrase: "cost 2", "blocks", "cost 2, cover".
function effectOf(type) {
	const { rules } = state.project;
	if (!type) return "no effect";
	if (!rules.isKnown(type)) return `${type}: no rules`;
	const parts = [rules.walkable(type, "") ? `cost ${rules.moveCost(type, "")}` : "blocks"];
	if (rules.defense(type, "") > 1 || rules.avoid(type, "") > 1) parts.push("cover");
	return `${type}: ${parts.join(", ")}`;
}

function renderPalette() {
	const palette = byId("palette");
	byId("tools-section").hidden = state.layer === "enemies";
	if (state.layer === "enemies") {
		byId("palette-title").textContent = "Enemy placement";
		palette.className = "palette enemy-panel";
		return EnemyPanel.render(palette, state);
	}
	byId("palette-title").textContent = "Paint with";
	palette.className = "palette";
	const { rules } = state.project;
	const brushes = paletteBrushes(state.layer);
	const group = groupOfLayer(state.layer);
	if (!brushes.includes(state.brushes[group])) state.brushes[group] = brushes[0] || null;

	if (state.layer === "terrain") {
		return palette.replaceChildren(element("div", { class: "swatches wide" }, brushes.map((brush) =>
			swatch(brush, brush.label.replace(" / Regolith", ""), `${brush.label}\n${effectOf(brush.terrainType)}${brush.deprecated ? "\nRetired art" : ""}`))));
	}
	if (state.layer === "spawn") {
		const notes = { Player: "A deploy slot for the squad.", Boundary: "Drag a box: the playable area." };
		return palette.replaceChildren(
			element("div", { class: "swatches wide" }, brushes.map((brush) => swatch(brush, brush.label, notes[brush.faction] || ""))),
			element("p", { class: "hint", text: "Player: click each deploy slot. Boundary: drag a box around the playable area. Enemies have their own layer." }));
	}
	// Pieces, grouped by family; the heading says what the family does in play.
	const families = new Map();
	for (const brush of brushes) {
		const family = rules.family(brush.id) || brush.id;
		if (!families.has(family)) families.set(family, []);
		families.get(family).push(brush);
	}
	return palette.replaceChildren(...[...families.entries()].map(([family, members]) => {
		const [, height] = members[0].footprint;
		const rows = [];
		for (let row = 0; row < height; row++) rows.push(rules.resolve(members[0].id, 0, row));
		const effect = state.layer === "decoration" ? "looks only" : [...new Set(rows)].map(effectOf).join(" over ");
		return element("div", { class: "palette-group" }, [
			element("h3", {}, [family, " ", element("span", { class: "effect", text: `· ${effect}` })]),
			element("div", { class: "swatches" }, members.map((brush) => {
				const size = brush.kind === "autotile" ? "shapes itself" : `${brush.footprint[0]}×${brush.footprint[1]}`;
				return swatch(brush, brush.kind === "autotile" ? "autotile" : brush.id.slice(family.length + 1) || brush.id, `${brush.id} · ${size}`);
			})),
		]);
	}));
}

function renderTip(extra = "") {
	let text;
	if (state.layer === "enemies") text = "Click an enemy to edit it, drag to move it, click empty ground to add one. Right-click removes.";
	else if (settingBoundary()) text = "Drag a box around the playable area.";
	else text = TOOLS.find((tool) => tool.id === state.tool).tip;
	byId("tip").textContent = `${extra ? extra + " · " : ""}${text} Space-drag or middle-drag pans; the wheel zooms.`;
}

// Every unit type a terrain rule singles out, for the lens and the inspector.
function exceptions(type, property, format) {
	const { rules } = state.project;
	const common = rules[property](type, "");
	return rules.unitTypes().filter((unitType) => rules[property](type, unitType) !== common)
		.map((unitType) => `${unitType} ${format(rules[property](type, unitType))}`).join(", ");
}

function renderInspector(cell) {
	const inspector = byId("inspector");
	if (!cell || !state.scene) return inspector.replaceChildren(element("p", { class: "empty", text: "Point at a cell to see how it plays." }));
	const [x, y] = cell;
	const { project, scene } = state;
	const { rules } = project;
	const info = state.grid.get(keyOf(x, y));
	const lines = [element("div", { class: "where", text: gridText(x, y) })];
	if (!info) {
		lines.push(element("p", { class: "empty", text: "No floor here: not part of the map." }));
		return inspector.replaceChildren(...lines);
	}
	const type = info.terrain;
	lines.push(element("div", { class: "plays" }, ["Plays as ", element("b", { text: type }),
		info.modifier ? element("span", { class: "except", text: `  (${info.piece} replaces ${info.floor})` }) : null]));
	const rows = [];
	const row = (label, value, except) => rows.push(element("dt", { text: label }),
		element("dd", {}, [value, except ? element("div", { class: "except", text: except }) : null]));
	if (!rules.isKnown(type)) row("Walk", element("span", { class: "bad", text: "no rules: impassable" }));
	else {
		const walkable = rules.walkable(type, "");
		const yesNo = (value) => (value ? "can" : "can't");
		row("Walk", walkable ? `yes, cost ${rules.moveCost(type, "")}` : element("span", { class: "bad", text: "blocked" }),
			[exceptions(type, "walkable", yesNo), walkable ? exceptions(type, "moveCost", (value) => `cost ${value}`) : ""].filter(Boolean).join(" · "));
		const times = (value) => `×${value}`;
		row("Defense", times(rules.defense(type, "")), exceptions(type, "defense", times));
		row("Avoid", times(rules.avoid(type, "")), exceptions(type, "avoid", times));
		const attack = exceptions(type, "attack", times);
		if (attack || rules.attack(type, "") !== 1) row("Attack", times(rules.attack(type, "")), attack);
	}
	const decoration = TerrainRules.pieceCovering(scene, "decoration", project.tileset, x, y);
	if (decoration && decoration.name) row("Decoration", decoration.name);
	const spawn = TerrainRules.pieceCovering(scene, "spawn", project.tileset, x, y);
	if (spawn && spawn.tile) {
		const entry = ((mission() || {}).enemies || []).find((enemy) => enemy.at[0] === x && enemy.at[1] === -y);
		const who = entry ? `: ${entry.character}, ${entry.order || "charge"}${entry.guard ? " " + entry.guard : ""}` : "";
		row("Spawn", `${spawn.tile.spawnFaction}${spawn.tile.spawnDifficulty ? " · " + spawn.tile.spawnDifficulty : ""}${who}`);
	}
	lines.push(element("dl", {}, rows));
	return inspector.replaceChildren(...lines);
}

function renderMission() {
	const panel = byId("mission");
	const entry = mission();
	if (!entry) {
		return panel.replaceChildren(
			element("p", { class: "hint", text: "Not in the mission manifest: no name, par or lineup yet, and its enemies come from the game's random pool." }),
			element("button", { type: "button", text: "Add to the manifest", onclick: () => {
				Encounter.ensureMission(state.project, state.scene);
				commit([], { before: null, after: structuredClone(mission()) });
			} }));
	}
	const campaign = state.project.campaign;
	const turn = campaign ? campaign.indexOf(state.scene.path) : -1;
	const field = (label, key, type) => element("label", {}, [label, element("input", {
		id: `mission-${key}`, type, value: entry[key], min: type === "number" ? 1 : undefined,
		onchange: (event) => {
			const before = structuredClone(entry);
			entry[key] = type === "number" ? Math.max(1, Number(event.target.value) || 1) : event.target.value;
			commit([], { before, after: structuredClone(entry) });
		},
	})]);
	return panel.replaceChildren(field("Name in the game", "display_name", "text"),
		element("div", { class: "row" }, [field("Par turns", "par_turns", "number"), field("Dawdle turns", "dawdle_turns", "number")]),
		campaign ? element("p", { class: "hint", text: turn >= 0 ? `Mission ${turn + 1} of ${campaign.length} in the campaign.`
			: "Not in the campaign: run the scene from Godot to play it." }) : null);
}

function renderFindings() {
	const shown = state.findings;
	const errors = shown.filter((finding) => finding.level === "error").length;
	byId("findings-count").textContent = shown.length === 0 ? "" : errors > 0 ? `· ${errors} to fix` : `· ${shown.length}`;
	if (shown.length === 0) return byId("findings").replaceChildren(element("li", { class: "clean", text: "Nothing wrong with this map." }));
	const rank = { error: 0, warning: 1, note: 2 };
	return byId("findings").replaceChildren(...[...shown].sort((left, right) => rank[left.level] - rank[right.level]).map((finding) =>
		element("li", {
			class: `finding ${finding.level}${finding.cells.length > 0 ? " has-cells" : ""}`, text: finding.message,
			title: finding.cells.length > 0 ? "Click to go there" : "",
			onmouseenter: () => {
				state.litFinding = finding;
				view.redraw();
			},
			onmouseleave: () => {
				state.litFinding = null;
				view.redraw();
			},
			onclick: () => view.centerOn(finding.cells),
		})));
}

function renderTopBar() {
	const dirty = isDirty();
	byId("save").disabled = !dirty;
	byId("save").textContent = dirty ? "Save •" : "Saved";
	byId("undo").disabled = state.undoStack.length === 0;
	byId("redo").disabled = state.redoStack.length === 0;
	document.title = `${dirty ? "• " : ""}${state.scene ? Project.baseName(state.scene.path) : "Map editor"} · Map editor`;
}

function renderMapSelect() {
	const { project } = state;
	byId("map-select").replaceChildren(...project.maps.map((path) => {
		const entry = project.manifest[Project.manifestKey(path)];
		const name = Project.baseName(path);
		return element("option", { value: path, selected: Boolean(state.scene) && state.scene.path === path,
			text: entry && entry.display_name ? `${entry.display_name}  (${name})` : name });
	}));
}

// --------------------------------------------------------------- maps ----

async function openMap(path) {
	state.scene = await Project.openMap(state.project, path);
	state.undoStack = [];
	state.redoStack = [];
	state.manifestDirty = false;
	state.selectedEnemy = null;
	localStorage.setItem(LAST_MAP_KEY, path);
	EnemyPanel.opened(state);
	renderMapSelect();
	renderPalette();
	refresh();
	view.frameMap();
	setStatus("");
}

// Unsaved manifest edits belong to the map that made them: drop them with it.
async function leaveMap() {
	if (!isDirty()) return true;
	if (!confirm(`${Project.baseName(state.scene.path)} has unsaved changes. Discard them?`)) return false;
	if (state.manifestDirty) state.project.manifest = JSON.parse(await state.project.io.readText(Project.PATHS.manifest));
	return true;
}

function wireNewMapDialog() {
	const dialog = byId("new-map-dialog");
	byId("new-map").addEventListener("click", () => {
		byId("new-floor").replaceChildren(...state.project.editing.groups.terrain.filter((brush) => !brush.deprecated)
			.map((brush) => element("option", { value: brush.id, text: brush.label })));
		byId("new-error").textContent = "";
		dialog.showModal();
	});
	byId("new-cancel").addEventListener("click", () => dialog.close());
	byId("new-map-form").addEventListener("submit", async (event) => {
		event.preventDefault();
		if (!(await leaveMap())) return;
		try {
			const scene = await Project.createMap(state.project, byId("new-name").value.trim(), {
				width: Number(byId("new-width").value), height: Number(byId("new-height").value),
				margin: Number(byId("new-margin").value), floor: byId("new-floor").value,
			});
			dialog.close();
			if (state.scene) state.scene.dirty.clear();
			state.manifestDirty = false;
			await openMap(scene.path);
			setStatus(`Created ${Project.baseName(scene.path)}`);
		} catch (error) {
			byId("new-error").textContent = error.message;
		}
	});
}

function wireControls() {
	byId("map-select").addEventListener("change", async (event) => {
		if (await leaveMap()) {
			state.scene.dirty.clear();
			state.manifestDirty = false;
			await openMap(event.target.value);
		} else renderMapSelect();
	});
	byId("undo").addEventListener("click", undo);
	byId("redo").addEventListener("click", redo);
	byId("save").addEventListener("click", save);
	byId("zoom-in").addEventListener("click", () => view.zoomBy(1));
	byId("zoom-out").addEventListener("click", () => view.zoomBy(-1));
	byId("zoom-fit").addEventListener("click", () => view.frameMap());
	byId("show-grid").addEventListener("change", (event) => {
		state.showGrid = event.target.checked;
		view.redraw();
	});
	byId("show-rules").addEventListener("change", (event) => {
		state.showRules = event.target.checked;
		view.redraw();
	});
	byId("rules-type").addEventListener("change", (event) => {
		state.rulesType = event.target.value;
		state.showRules = true;
		byId("show-rules").checked = true;
		view.redraw();
	});
	window.addEventListener("beforeunload", (event) => {
		if (isDirty()) event.preventDefault();
	});
	window.addEventListener("keydown", (event) => {
		if (/^(INPUT|SELECT|TEXTAREA)$/.test(event.target.tagName) || document.querySelector("dialog[open]")) return;
		const key = event.key.toLowerCase();
		if (event.ctrlKey || event.metaKey) {
			if (key === "s") save();
			else if (key === "z" && event.shiftKey) redo();
			else if (key === "z") undo();
			else if (key === "y") redo();
			else return;
			event.preventDefault();
			return;
		}
		const tool = TOOLS.find((candidate) => candidate.key.toLowerCase() === key);
		if (tool && state.layer !== "enemies") setTool(tool.id);
		else if (key >= "1" && key <= String(LAYERS.length)) setLayer(LAYERS[Number(key) - 1].id);
		else if (key === "g") byId("show-grid").click();
		else if (key === "t") byId("show-rules").click();
		else if (key === "=" || key === "+") view.zoomBy(1);
		else if (key === "-") view.zoomBy(-1);
		else if (key === "0") byId("zoom-fit").click();
		else if (key === "escape") {
			stroke = null;
			state.preview = null;
			state.selectedEnemy = null;
			EnemyPanel.sync(state);
			view.redraw();
		}
	});
}

// ---------------------------------------------------------------- boot ----

async function start(io) {
	byId("connect").hidden = true;
	setStatus("Loading the game's tileset and art…");
	const project = await Project.load(io);
	await Io.loadTextures(io, project.texturePaths, project.textures);
	state.project = project;
	byId("rules-type").replaceChildren(element("option", { value: "", text: "most units" }),
		...project.rules.unitTypes().map((type) => element("option", { value: type, text: type })));

	view = View.create(byId("board"), () => state, handlers);
	EnemyPanel.attach({ state, commit, view, setStatus });
	wireControls();
	wireNewMapDialog();
	renderLayers();
	renderTools();
	renderTip();
	const last = localStorage.getItem(LAST_MAP_KEY);
	await openMap(project.maps.includes(last) ? last : project.maps[0]);
	setStatus(`Editing through the ${io.label}`);
}

async function boot() {
	const connection = await Io.connect();
	if (connection.io) return start(connection.io);
	byId("connect").hidden = false;
	if (connection.unsupported) {
		byId("connect-text").innerHTML = "This browser can't open a folder from a page on disk. Use Chrome or Edge, or run "
			+ "<code>node tools/map_editor/mapedit.js serve</code> in the game's folder and open the address it prints (any browser).";
		return undefined;
	}
	byId("connect-text").textContent = "The editor reads the tileset, art and rules straight from the game's folder, and saves maps back "
		+ "into it. Pick the folder that holds project.godot (tbt-game-godot). The browser asks once a session.";
	byId("connect-button").hidden = false;
	byId("connect-button").addEventListener("click", async () => {
		try {
			const io = await Io.pickFolder(connection.remembered);
			if (io) await start(io);
		} catch (error) {
			byId("connect").hidden = false;
			byId("connect-error").textContent = error.message;
		}
	});
	return undefined;
}

boot().catch((error) => {
	setStatus(error.message, true);
	byId("connect").hidden = false;
	byId("connect-text").textContent = "The editor couldn't start.";
	byId("connect-error").textContent = error.message;
	console.error(error);
});

// For the CLI's page probe (mapedit.js shot): the live state and the board.
ns.app = { state, view: () => view, setLayer, setTool, save, undo, redo, openMap };

})(globalThis.MapEditor = globalThis.MapEditor || {});
