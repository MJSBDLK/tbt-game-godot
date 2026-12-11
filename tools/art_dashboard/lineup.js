// The lineup: every character whose line art has its eyes, chin and floor
// placed, standing on one floor at one scale, by height. The height is
// inches in the line art's landmarks file (landmarks.js saves it); how much
// of the art the character fills comes from the points (board_logic.js
// standingHeight). Over them, the draft dialogue screen and its raise
// (board_logic.js DIALOGUE_SCREEN). Three views, remembered: "Heights only"
// (the art alone, no screen or markers), "Under the screen", and "As in
// dialogue" (the short drawn raised).
//
// Drag a character up or down to change its height, or type it under it; a
// click opens its line art in the full view, to move its points. Line art
// without its points waits in a row underneath. Drawn only while the panel
// is open: it reads each standing PNG once, small, to pack them by their ink.
"use strict";

(function (global) {

const {
	shownCandidate, missingLandmarks, standingHeight, dialogueScreen, dialogueRaise, screenFraming,
	formatHeight, parseHeight, DIALOGUE_SCREEN, UNSET_HEIGHT, HEIGHT_LIMITS,
} = global.ArtBoardLogic;
const Landmarks = global.ArtBoardLandmarks;
const FOLDER = "art/lineart_fullres/";
const PIXELS_PER_INCH = 4;  // CSS px
const MINIMUM_FEET = 8;  // the stage is never shorter
const HEADROOM = 6;  // inches over the tallest thing drawn
const RULER_WIDTH = 34;  // CSS px down the left, for the feet
const FIGURE_GAP = 18;  // CSS px between two characters' ink
const SLOT_MIN_WIDTH = 92;  // CSS px: room for a narrow character's name and height
const BELOW_FLOOR = 0.08;  // of the standing height: art past the floor (a front foot) that still shows
// A page photo has no transparency to measure, so it shows as a box around
// the eyes, from a little over the head down to the floor.
const PHOTO_HALF_WIDTH = 0.22;  // of the art's width
const PHOTO_OVER_HEAD = 0.2;  // of the standing height
const DRAG_DEAD_ZONE = 4;  // CSS px a press may wander and still be a click

let page = null;  // dashboard.js's {probes, element, open, redraw}, from wire()
let characters = [];  // board order, from the last render
let figures = [];  // the drawn characters: {character, path, landmarks, standing, ink, inches, unset, nodes}
let stage = null;
let draws = 0;  // a newer draw makes an older one, still measuring, give up
let drag = null;
let stale = true;  // a render came while the panel was closed or a drag was on
let status = "";
const VIEWS = [  // [id, button, tooltip]
	["heights", "Heights only", "Everyone on one floor at their heights, nothing drawn over the art: to see if the proportions feel right."],
	["screen", "Under the screen", "Everyone on one floor, under the draft dialogue screen: whose face is off the top, whose chin sits low."],
	["dialogue", "As in dialogue", "The short raised as the dialogue raises them: chins clear of the dialog box. The dashed line under them is what they'd stand on."],
];
const VIEW_KEY = "tbt-art-board-lineup-view:" + global.location.pathname;
let view = loadView();


// ------------------------------------------------------------------- data ----

// Characters with line art in art/lineart_fullres, in board order.
function lineArtEntries() {
	return characters.flatMap((character) => {
		const requirement = character.requirements.find((each) => each.id === "line_art");
		const shown = requirement && shownCandidate(requirement, page.probes);
		if (!shown || !shown.path.startsWith(FOLDER)) return [];
		const landmarks = Landmarks.get(shown.path);
		return [{ character, path: shown.path, landmarks, standing: standingHeight(landmarks) }];
	});
}

function loadView() {
	try {
		const stored = global.localStorage.getItem(VIEW_KEY);
		return VIEWS.some(([id]) => id === stored) ? stored : "screen";
	} catch (error) {
		return "screen";
	}
}

function saveView() {
	try {
		global.localStorage.setItem(VIEW_KEY, view);
	} catch (error) {
		// Storage off: the view just doesn't survive a reload.
	}
}

function anchorScreen() {
	const anchor = figures.find((figure) => figure.character.id === DIALOGUE_SCREEN.anchor);
	return anchor && !anchor.unset ? dialogueScreen(anchor.landmarks, anchor.inches) : null;
}


// ------------------------------------------------------------------- draw ----

function render(sortedCharacters) {
	characters = sortedCharacters;
	const panel = document.getElementById("lineup");
	summarize(panel);
	if (!panel.open || drag) {
		stale = true;
		return;
	}
	stale = false;
	draw(panel.querySelector(".lineup-body"));
}

function summarize(panel) {
	const summary = panel.querySelector("summary");
	if (!Landmarks.folderState().granted) {
		summary.textContent = "Lineup";
		return;
	}
	const entries = lineArtEntries();
	const standing = entries.filter((entry) => entry.standing);
	const unset = standing.filter((entry) => !entry.landmarks.height).length;
	summary.textContent = `Lineup: ${standing.length} of ${entries.length} standing`
		+ (unset ? `, ${unset} without a height` : "");
}

async function draw(body) {
	const { element } = page;
	const state = Landmarks.folderState();
	if (!state.supported || !state.granted) {
		const lines = [element("p", "lineup-intro", state.supported
			? "The lineup reads each line art's landmarks file. Pick art/lineart_fullres once (read and write); after that the board asks once a session."
			: "The lineup reads each line art's landmarks file, which needs the File System Access API. In Brave: brave://flags/#file-system-access-api → Enabled → Relaunch.")];
		if (state.supported) {
			const connect = element("button", "notes-button", state.remembered ? "Allow the line art folder" : "Pick art/lineart_fullres");
			connect.type = "button";
			connect.addEventListener("click", async () => {
				if (await Landmarks.connect()) page.redraw();
			});
			lines.push(connect);
		}
		body.replaceChildren(...lines);
		return;
	}
	const run = ++draws;
	const entries = lineArtEntries();
	const standing = entries.filter((entry) => entry.standing);
	const inks = await Promise.all(standing.map((entry) => Landmarks.ink(entry.path)));
	if (run !== draws) return;
	figures = standing.map((entry, index) => ({
		...entry,
		ink: inks[index] || null,
		inches: entry.landmarks.height || UNSET_HEIGHT,
		unset: !entry.landmarks.height,
	}));
	build(body, entries.filter((entry) => !entry.standing));
	layout();
}

function build(body, unmarked) {
	const { element } = page;
	const oldScroll = body.querySelector(".lineup-scroll");
	const scrolledTo = oldScroll ? oldScroll.scrollLeft : 0;
	const intro = element("p", "lineup-intro",
		"Everyone with eyes, chin and floor placed, on one floor at one scale. Drag a character up or down to change its"
		+ " height, or type it under them (6'3\", 6.5 or 75). The dashed tick is what the height reaches: the top of the head,"
		+ " or its Height to line (yellow), for a pose the head doesn't measure. Click one to move its points. The shaded screen is a draft"
		+ " (\"Heights only\" hides it, and every marker): its top hangs just under Ernesto's chin, so his face is off the top. Anyone shorter than the"
		+ " dialog box allows is raised until their chin clears it; \"As in dialogue\" shows them raised. Heights save in each line art's"
		+ " landmarks file.");
	const mode = element("div", "lineup-mode");
	for (const [id, text, title] of VIEWS) {
		const button = element("button", "", text);
		Object.assign(button, { type: "button", title });
		button.setAttribute("aria-pressed", String(view === id));
		button.addEventListener("click", () => {
			view = id;
			saveView();
			for (const each of mode.children) each.setAttribute("aria-pressed", String(each === button));
			layout();
		});
		mode.append(button);
	}
	const scroll = element("div", "lineup-scroll");
	stage = element("div", "lineup-stage");
	scroll.append(stage);
	for (const figure of figures) figure.nodes = figureNodes(figure);

	const waiting = element("div", "lineup-unmarked");
	if (unmarked.length) {
		waiting.append(element("span", "lineup-unmarked-label", "Not standing yet, missing points:"));
		for (const entry of unmarked) {
			const { name, id } = entry.character;
			const shared = unmarked.some((other) => other !== entry && other.character.name === name);
			const chip = element("button", "lineup-chip", shared ? `${name} (${id})` : name);
			chip.type = "button";
			chip.title = `${entry.path}\nMissing: ${missingLandmarks(entry.landmarks).join(", ")}. Click to place them.`;
			chip.addEventListener("click", () => openLineArt(entry));
			waiting.append(chip);
		}
	}
	const statusLine = element("p", "lineup-status", status);
	body.replaceChildren(intro, mode, scroll, waiting, statusLine);
	scroll.scrollLeft = scrolledTo;
}

function figureNodes(figure) {
	const { element } = page;
	const name = figure.character.name;
	const box = element("div", "lineup-figure");
	box.title = `${name}: drag up or down to change the height; click to move the eyes, chin and floor.`;
	const image = element("img", "lineup-image");
	Object.assign(image, { src: page.probes[figure.path].url, alt: name, draggable: false });
	const eyes = element("span", "lineup-eyes");
	const reach = element("span", "lineup-reach");
	const step = element("span", "lineup-step");
	box.append(image, eyes, reach, step);

	const label = element("div", "lineup-label");
	const height = element("input", "lineup-height");
	Object.assign(height, { type: "text", spellcheck: false, placeholder: `${formatHeight(UNSET_HEIGHT)}?` });
	height.title = "Height, to the top of the head or its Height to line: 6'3\", 6' 3, 6.5 (feet) or 75 (inches). Enter saves.";
	const framing = element("span", "lineup-framing");
	label.append(element("strong", "lineup-name", name), height, framing);
	stage.append(box, label);
	wireFigure(figure, box, height);
	return { box, image, eyes, reach, step, label, height, framing };
}

// Everything's place, from each figure's height: on a draw and on every step of a drag.
function layout() {
	if (!stage) return;
	const screen = view === "heights" ? null : anchorScreen();
	let x = RULER_WIDTH;
	let above = Math.max(MINIMUM_FEET * 12, screen ? screen.top : 0) * PIXELS_PER_INCH;
	let below = 0;
	const boxes = figures.map((figure) => {
		const probe = page.probes[figure.path];
		const standingPixels = figure.inches * PIXELS_PER_INCH;
		const artHeight = standingPixels / figure.standing;
		const artWidth = (artHeight * probe.width) / probe.height;
		const floorFromTop = figure.landmarks.floor * artHeight;
		const eyesX = figure.landmarks.eyes[0];
		const { left, right } = figure.ink || { left: eyesX - PHOTO_HALF_WIDTH, right: eyesX + PHOTO_HALF_WIDTH };
		const inkWidth = (right - left) * artWidth;
		const width = Math.round(Math.max(SLOT_MIN_WIDTH, inkWidth));
		const top = figure.ink ? floorFromTop - figure.ink.top * artHeight : standingPixels * (1 + PHOTO_OVER_HEAD);
		const bottom = figure.ink ? Math.min(artHeight - floorFromTop, standingPixels * BELOW_FLOOR) : 0;
		const raise = screen ? dialogueRaise(figure.landmarks, figure.inches, screen) : 0;
		const lift = view === "dialogue" ? raise * PIXELS_PER_INCH : 0;
		const placed = {
			x, width, top, bottom, raise, lift, artWidth, artHeight, floorFromTop, imageLeft: -left * artWidth + (width - inkWidth) / 2,
		};
		x += width + FIGURE_GAP;
		above = Math.max(above, top + lift + HEADROOM * PIXELS_PER_INCH);
		below = Math.max(below, bottom);
		return placed;
	});
	const floorY = Math.ceil(above);
	const labelsY = floorY + Math.ceil(below) + 6;
	const width = Math.max(x, RULER_WIDTH + 200);
	Object.assign(stage.style, { width: `${width}px`, height: `${labelsY + 58}px` });
	stage.style.setProperty("--floor", `${floorY}px`);
	stage.classList.toggle("lineup-art-only", view === "heights");

	for (const [index, figure] of figures.entries()) {
		const placed = boxes[index];
		const { box, image, eyes, reach, step, label, height, framing } = figure.nodes;
		Object.assign(box.style, {
			left: `${placed.x}px`, top: `${floorY - placed.top - placed.lift}px`,
			width: `${placed.width}px`, height: `${placed.top + placed.bottom}px`,
		});
		Object.assign(image.style, {
			left: `${placed.imageLeft}px`, top: `${placed.top - placed.floorFromTop}px`,
			width: `${placed.artWidth}px`, height: `${placed.artHeight}px`,
		});
		Object.assign(eyes.style, {
			left: `${placed.imageLeft + figure.landmarks.eyes[0] * placed.artWidth}px`,
			top: `${placed.top - placed.floorFromTop + figure.landmarks.eyes[1] * placed.artHeight}px`,
		});
		// What the height measures to: its Height to line, else the top of its head.
		reach.style.top = `${placed.top - figure.inches * PIXELS_PER_INCH}px`;
		reach.classList.toggle("placed", figure.landmarks.top !== undefined);
		// Raised: where its feet stand, on nothing the screen shows (or on a box, once that would show).
		step.hidden = placed.lift === 0;
		step.style.top = `${placed.top}px`;
		box.classList.toggle("unset", figure.unset);
		box.classList.toggle("photo", !figure.ink);
		box.classList.toggle("dragging", Boolean(drag && drag.figure === figure && drag.moved));
		Object.assign(label.style, { left: `${placed.x}px`, top: `${labelsY}px`, width: `${placed.width}px` });
		if (global.document.activeElement !== height) height.value = figure.unset ? "" : formatHeight(figure.inches);
		height.classList.toggle("unset", figure.unset);
		const kind = screen ? screenFraming(figure.landmarks, figure.inches, screen) : "shown";
		const anchor = figure.character.id === DIALOGUE_SCREEN.anchor;
		const raised = `raised ${Math.round(placed.raise)}"`;
		framing.textContent = {
			above: anchor ? "face off the top: the gag" : "face off the top",
			raised: `${raised} in dialogue`,
			box: `${raised}: feet show, stand it on a box`,
		}[kind] || "";
		framing.className = `lineup-framing framing-${anchor ? "anchor" : kind}`;
	}
	drawLines(floorY, screen);
}

// The feet up the left, the floor, and the dialogue screen over everyone.
function drawLines(floorY, screen) {
	const { element } = page;
	for (const old of stage.querySelectorAll(".lineup-line, .lineup-band")) old.remove();
	const line = (inches, className, text) => {
		const node = element("div", `lineup-line ${className}`);
		node.style.top = `${floorY - inches * PIXELS_PER_INCH}px`;
		if (text) node.append(element("span", "lineup-line-text", text));
		stage.append(node);
	};
	for (let feet = 1; feet * 12 * PIXELS_PER_INCH < floorY; feet++) line(feet * 12, "lineup-foot", `${feet}'`);
	line(0, "lineup-floor");
	if (view === "heights") return;
	if (!screen) {
		line(MINIMUM_FEET * 12, "lineup-no-screen", "The dialogue screen shows once Ernesto stands and has a height.");
		return;
	}
	const band = element("div", "lineup-band");
	Object.assign(band.style, {
		top: `${floorY - screen.dialogBoxTop * PIXELS_PER_INCH}px`,
		height: `${(screen.dialogBoxTop - screen.bottom) * PIXELS_PER_INCH}px`,
	});
	band.append(element("span", "lineup-line-text", "Dialog box (draft)"));
	stage.append(band);
	line(screen.top, "lineup-screen-top", `Dialogue screen top (draft): ${DIALOGUE_SCREEN.underChin}" under Ernesto's chin`);
	line(screen.bottom, "lineup-screen-bottom", "Screen bottom");
}


// ------------------------------------------------------------------ input ----

// A press that moves is a drag: up is taller, one inch per inch of the stage.
// One that doesn't is a click: it opens the line art.
function wireFigure(figure, box, height) {
	box.addEventListener("pointerdown", (event) => {
		if (event.button !== 0) return;
		event.preventDefault();
		box.setPointerCapture(event.pointerId);
		drag = { figure, startY: event.clientY, startInches: figure.inches, moved: false };
	});
	box.addEventListener("pointermove", (event) => {
		if (!drag || drag.figure !== figure) return;
		const pixels = drag.startY - event.clientY;
		if (!drag.moved && Math.abs(pixels) < DRAG_DEAD_ZONE) return;
		drag.moved = true;
		const inches = clampHeight(Math.round(drag.startInches + pixels / PIXELS_PER_INCH));
		if (inches === figure.inches && !figure.unset) return;
		Object.assign(figure, { inches, unset: false });
		layout();
	});
	const finish = (event) => {
		if (!drag || drag.figure !== figure) return;
		const { moved } = drag;
		drag = null;
		if (moved) {
			saveHeight(figure);  // it redraws, if a render came meanwhile, once the height is in the file
			return;
		}
		if (event.type === "pointerup") openLineArt(figure);
		if (stale) render(characters);
	};
	box.addEventListener("pointerup", finish);
	box.addEventListener("pointercancel", finish);

	height.addEventListener("focus", () => height.select());
	height.addEventListener("keydown", (event) => {
		if (event.key === "Enter") height.blur();
		if (event.key === "Escape") {
			event.preventDefault();  // the panel isn't a dialog: Esc just puts the height back
			height.value = figure.unset ? "" : formatHeight(figure.inches);
			height.blur();
		}
	});
	height.addEventListener("change", () => {
		const inches = parseHeight(height.value);
		if (inches === null) {
			status = height.value.trim() ? `"${height.value}" isn't a height: try 6'3", 6.5 or 75.` : status;
			height.value = figure.unset ? "" : formatHeight(figure.inches);
			showStatus();
			return;
		}
		Object.assign(figure, { inches, unset: false });
		saveHeight(figure);
	});
}

function clampHeight(inches) {
	return Math.min(HEIGHT_LIMITS[1], Math.max(HEIGHT_LIMITS[0], inches));
}

async function saveHeight(figure) {
	const name = figure.character.name;
	layout();
	try {
		const saved = await Landmarks.saveHeight(figure.path, figure.inches);
		figure.landmarks.height = figure.inches;
		const time = new Date().toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" });
		status = saved ? `Saved ${name} at ${formatHeight(figure.inches)}, ${time}` : `${name}'s height isn't saved: allow the folder.`;
	} catch (error) {
		status = `Couldn't save ${name}'s height: ${error.message}`;
	}
	summarize(document.getElementById("lineup"));
	showStatus();
	if (stale) render(characters);
}

function showStatus() {
	const line = document.querySelector("#lineup .lineup-status");
	if (line) line.textContent = status;
}

function openLineArt(entry) {
	page.open({ title: `${entry.character.name} · Line art`, path: entry.path, lineArt: true, crop: entry.character.crop });
}


global.ArtBoardLineup = {
	wire(dashboard) {
		page = dashboard;
		const panel = document.getElementById("lineup");
		panel.addEventListener("toggle", () => {
			if (panel.open && stale) render(characters);
		});
	},
	render,
};

})(window);
