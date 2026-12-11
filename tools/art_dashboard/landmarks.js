// Line-art landmarks: the eyes, chin and floor on each line art, placed in
// its full view (viewer.js hands line art here) and saved beside the PNG as
// <name>.landmarks.json. The math and the file format are board_logic.js
// (portraitCrop, landmarksText). Saving needs art/lineart_fullres picked once
// (folders.js); until then edits last until the page reloads, and the board
// can't tell which art is unmarked, so its "mark" badges stay off.
//
// The panel: three steps. The next click on the art places the lit one, then
// the next unplaced step lights. A placed point drags, and so does the crop
// square while no step is lit (crop_offset; Shift keeps it on one axis). The floor starts
// measured (the lowest inked row; a page photo has none) and saves with the
// first edit. Every change saves at once: git is the undo. A fourth step,
// "Height to", is optional and lights only when clicked: a line, like the
// floor, that the lineup measures the height to instead of the top of the head.
//
// The same file holds the character's height in inches, set in the lineup
// (lineup.js), not here: "Clear all" leaves it.
"use strict";

(function (global) {

const {
	CROP_OFFSET_LIMIT, alongOneAxis, FACINGS, portraitCrop, measureFloor, measureInk, missingLandmarks, parseLandmarks, landmarksText,
	landmarksFileName, headTop,
} = global.ArtBoardLogic;
const { supported, rememberedFolder, connectFolder } = global.ArtBoardFolders;
const FOLDER = "art/lineart_fullres/";
const ART_MARGIN = 24;  // CSS px between the art and the edge of its area
const PREVIEW_SIZE = 128;
const INK_SAMPLE_WIDTH = 400;  // px: the lineup only needs the ink's bounds roughly
const STEPS = [
	{ key: "eyes", label: "Eyes", hint: "Between the eyes" },
	{ key: "chin", label: "Chin", hint: "Bottom of the face" },
	{ key: "floor", label: "Floor", hint: "Where the feet touch the ground. A flier: where its shadow falls." },
	{
		key: "top", label: "Height to", optional: true,
		hint: "Optional, for a pose its head doesn't measure (hunched, crouched, sitting, floating): where its head would be standing straight on the floor line. A creature: wherever its height reaches.",
	},
];
const LINE_KEYS = ["floor", "top"];  // a line across the art, not a point
const FACING_LABELS = { left: "◀ Left", front: "Front", right: "Right ▶" };

let element = null;  // dashboard.js's, from wire()


// ------------------------------------------------------------ the files ----

const Store = {
	folder: null,
	granted: false,
	saved: new Map(),  // landmarks file name → landmarks on disk
	pending: new Map(),  // landmarks file name → edits made before the folder could save them
	floors: new Map(),  // PNG name → measured floor; null for a page photo
	inks: new Map(),  // PNG name → the ink's {left, right, top}; null for a page photo
	changed: false,  // something saved since the board last drew its badges
	writes: Promise.resolve(),  // one write at a time: a drag can save twice in a row

	async restore() {
		if (!supported) return;
		({ handle: this.folder, granted: this.granted } = await rememberedFolder("lineart", "readwrite"));
		if (this.granted) await this.read();
	},

	// On a click. True once the folder is readable and pending edits are saved.
	async connect() {
		try {
			const handle = await connectFolder("lineart", this.folder, {
				mode: "readwrite",
				isRight: async (picked) => picked.name === "lineart_fullres",
				wrongFolder: "Pick the folder art/lineart_fullres inside the game's repo.",
			});
			if (!handle) return false;
			Object.assign(this, { folder: handle, granted: true });
			await this.read();
			for (const [name, landmarks] of [...this.pending]) await this.save(name, landmarks);
			return true;
		} catch (error) {
			global.alert(`Couldn't open the line art folder: ${error.message}`);
			return false;
		}
	},

	// Every landmarks file. False when the folder can't be read this session.
	async read() {
		if (!this.granted) return false;
		const saved = new Map();
		try {
			for await (const [name, entry] of this.folder.entries()) {
				if (entry.kind !== "file" || !name.endsWith(".landmarks.json")) continue;
				try {
					saved.set(name, parseLandmarks(await (await entry.getFile()).text()));
				} catch (error) {
					console.warn(`Skipping unreadable ${name}`, error);
				}
			}
		} catch (error) {
			this.granted = false;  // permission withdrawn: ask again on the next click
			return false;
		}
		this.saved = saved;
		return true;
	},

	get(name) {
		return this.pending.get(name) || this.saved.get(name) || {};
	},

	// True when it reached the disk; false when it's waiting for the folder.
	save(name, landmarks) {
		if (!this.granted) {
			this.pending.set(name, landmarks);
			return Promise.resolve(false);
		}
		const write = this.writes.then(async () => {
			const file = await (await this.folder.getFileHandle(name, { create: true })).createWritable();
			await file.write(landmarksText(landmarks));
			await file.close();
			this.saved.set(name, landmarks);
			this.pending.delete(name);
			this.changed = true;
			return true;
		});
		this.writes = write.catch(() => {});
		return write;
	},

	async remove(name) {
		this.pending.delete(name);
		this.saved.delete(name);
		this.changed = true;
		if (this.granted) await this.folder.removeEntry(name).catch(() => {});
	},

	// undefined when it can't read yet.
	floor(pngName) {
		return this.measured(this.floors, pngName, {}, measureFloor);
	},

	ink(pngName) {
		return this.measured(this.inks, pngName, { resizeWidth: INK_SAMPLE_WIDTH }, measureInk);
	},

	// Read from the file, not the page's <img>: a file:// image taints a canvas.
	async measured(cache, pngName, bitmapOptions, measure) {
		if (cache.has(pngName)) return cache.get(pngName);
		if (!this.granted) return undefined;
		try {
			const file = await (await this.folder.getFileHandle(pngName)).getFile();
			const bitmap = await global.createImageBitmap(file, bitmapOptions);
			const canvas = new global.OffscreenCanvas(bitmap.width, bitmap.height);
			const context = canvas.getContext("2d", { willReadFrequently: true });
			context.drawImage(bitmap, 0, 0);
			const result = measure(context.getImageData(0, 0, bitmap.width, bitmap.height).data, bitmap.width, bitmap.height);
			bitmap.close();
			cache.set(pngName, result);
			return result;
		} catch (error) {
			console.warn(`Couldn't measure ${pngName}`, error);
			return undefined;
		}
	},
};


// ----------------------------------------------------------- the editor ----

let editor = null;  // the open full view's art, panel and working landmarks

// Builds the editor into the viewer's stage. False when the art isn't in
// art/lineart_fullres, so the viewer shows it plain.
function show(stage, source, probeResult) {
	if (!source.path.startsWith(FOLDER)) return false;
	// A re-check redraws the viewer: keep the lit step and any drag.
	if (editor && editor.source.path === source.path && stage.contains(editor.root)) return true;
	hide();
	const name = landmarksFileName(source.path);
	const landmarks = structuredClone(Store.get(name));
	editor = {
		source, name, landmarks,
		pngName: source.path.slice(FOLDER.length),
		size: [probeResult.width, probeResult.height],
		url: probeResult.url,
		measured: false,  // the floor shown came from measuring, not from a click or the file
		pagePhoto: false,
		active: missingLandmarks(landmarks)[0] || null,
		drag: null,
		savedAt: 0,
		error: "",
	};
	build(stage);
	measure();
	update();
	return true;
}

function hide() {
	if (editor) editor.observer.disconnect();
	editor = null;
}

function build(stage) {
	const root = element("div", "landmark-layout");
	const area = element("div", "landmark-area");
	const art = element("div", "landmark-art");
	const image = element("img", "landmark-image");
	Object.assign(image, { src: editor.url, alt: editor.source.title, draggable: false });
	const crop = element("div", "landmark-crop");
	crop.dataset.key = "crop";
	const markers = {
		eyes: marker("eyes", "Eyes"), chin: marker("chin", "Chin"), floor: marker("floor", "Floor"), top: marker("top", "Height to"),
	};
	// While "Height to" is lit and unplaced: the head's top, what the height reaches without it.
	const headLine = element("div", "landmark-marker landmark-top landmark-head-line");
	headLine.append(element("span", "landmark-tag", "Top of the head, if there's no Height to"));
	art.append(image, crop, headLine, markers.eyes, markers.chin, markers.floor, markers.top);
	area.append(art);
	const panel = buildPanel();
	root.append(area, panel.root);
	stage.replaceChildren(root);
	Object.assign(editor, { root, area, art, crop, markers, headLine, panel });
	editor.observer = new global.ResizeObserver(fit);
	editor.observer.observe(area);
	wireArt(art);
}

function marker(key, label) {
	const node = element("div", `landmark-marker landmark-${key}`);
	node.dataset.key = key;
	if (!LINE_KEYS.includes(key)) node.append(element("span", "landmark-ring"));
	node.append(element("span", "landmark-tag", label));
	return node;
}

function buildPanel() {
	const root = element("aside", "landmark-panel");
	root.append(element("h2", "landmark-heading", "Landmarks"),
		element("p", "landmark-intro", "Click the art to place the lit point. Every portrait crop is worked out from these three."));

	const steps = element("ol", "landmark-steps");
	const stepButtons = {};
	for (const [index, step] of STEPS.entries()) {
		const button = element("button", `landmark-step landmark-${step.key}`);
		button.type = "button";
		button.dataset.step = step.key;
		const text = element("span", "landmark-step-text");
		const hint = element("span", "landmark-step-hint", step.hint);
		text.append(element("strong", "", step.label), hint);
		const state = element("span", "landmark-step-state");
		button.append(element("span", "landmark-step-dot", String(index + 1)), text, state);
		const item = element("li", "landmark-step-item");
		item.append(button);
		let remove = null;
		if (step.optional) {
			remove = element("button", "landmark-step-remove", "Remove");
			remove.type = "button";
			remove.addEventListener("click", () => {
				delete editor.landmarks[step.key];
				persist();
			});
			item.append(remove);
		}
		steps.append(item);
		stepButtons[step.key] = { button, hint, state, remove };
	}
	steps.addEventListener("click", (event) => {
		const button = event.target.closest("[data-step]");
		if (!button) return;
		editor.active = editor.active === button.dataset.step ? null : button.dataset.step;
		update();
	});
	const warning = element("p", "landmark-warning");

	const facing = element("div", "landmark-facing");
	for (const value of FACINGS) {
		const button = element("button", "", FACING_LABELS[value]);
		button.type = "button";
		button.dataset.facing = value;
		facing.append(button);
	}
	facing.addEventListener("click", (event) => {
		const button = event.target.closest("[data-facing]");
		if (!button) return;
		editor.landmarks.facing = button.dataset.facing;
		persist();
	});
	const facingRow = element("div", "landmark-row");
	facingRow.append(element("span", "landmark-label", "Face turned"), facing);
	const facingHint = element("p", "landmark-row-hint",
		"Where the face points, not where the eyes glance. The crop shifts to keep the head in the middle.");

	const previews = element("div", "landmark-previews");
	const fromLandmarks = preview("From landmarks");
	const inGame = preview("In the game now");
	previews.append(fromLandmarks.figure, inGame.figure);

	const sizeRow = element("div", "landmark-row landmark-size");
	sizeRow.title = "The crop's size for this character only, when the usual framing doesn't suit it.";
	const slider = element("input");
	Object.assign(slider, { type: "range", min: "0.6", max: "1.6", step: "0.05" });
	const sizeValue = element("output");
	const sizeReset = element("button", "notes-button landmark-reset", "Reset");
	sizeReset.type = "button";
	sizeRow.append(element("span", "landmark-label", "Crop size"), slider, sizeValue, sizeReset);
	slider.addEventListener("input", () => {
		editor.landmarks.crop_scale = Number(slider.value);
		update();
	});
	slider.addEventListener("change", () => persist());
	sizeReset.addEventListener("click", () => {
		delete editor.landmarks.crop_scale;
		persist();
	});

	const positionRow = element("div", "landmark-row landmark-position");
	positionRow.title = "Where the crop sits, for this character only: when its hat or hair meets the edge.";
	const positionReset = element("button", "notes-button landmark-reset", "Reset");
	positionReset.type = "button";
	positionRow.append(element("span", "landmark-label", "Crop position"),
		element("span", "landmark-position-hint", "Drag the square on the art. Shift: one axis"), positionReset);
	positionReset.addEventListener("click", () => {
		delete editor.landmarks.crop_offset;
		persist();
	});

	const footer = element("footer", "landmark-footer");
	const status = element("span", "landmark-status");
	const connect = element("button", "notes-button landmark-connect");
	connect.type = "button";
	const clear = element("button", "notes-button landmark-clear", "Clear all");
	clear.type = "button";
	const actions = element("div", "landmark-actions");
	actions.append(connect, clear);
	footer.append(status, actions);
	connect.addEventListener("click", async () => {
		if (!(await Store.connect()) || !editor) return;
		editor.landmarks = structuredClone(Store.get(editor.name));
		if (Store.saved.has(editor.name)) editor.savedAt = Date.now();
		await measure();
		update();
	});
	clear.addEventListener("click", async () => {
		if (!global.confirm("Clear this art's eyes, chin and floor?")) return;
		const kept = editor.landmarks.height ? { height: editor.landmarks.height } : {};
		if (kept.height) await Store.save(editor.name, kept);
		else await Store.remove(editor.name);
		Object.assign(editor, { landmarks: structuredClone(kept), measured: false, savedAt: 0, error: "" });
		await measure();
		editor.active = missingLandmarks(editor.landmarks)[0] || null;
		update();
	});

	root.append(steps, warning, facingRow, facingHint, previews, sizeRow, positionRow, footer);
	return {
		root, stepButtons, warning, facing, fromLandmarks, inGame, slider, sizeValue, sizeReset, positionReset,
		status, connect, clear,
	};
}

function preview(caption) {
	const figure = element("figure", "landmark-preview");
	const picture = element("div", "landmark-preview-picture");
	figure.append(picture, element("figcaption", "", caption));
	return { figure, picture };
}

// The floor, when the art doesn't have one yet: measured once the folder is readable.
async function measure() {
	if (!editor || editor.landmarks.floor !== undefined) return;
	const current = editor;
	const floor = await Store.floor(current.pngName);
	if (editor !== current || current.landmarks.floor !== undefined) return;
	current.pagePhoto = floor === null;
	if (typeof floor === "number") {
		Object.assign(current.landmarks, { floor });
		current.measured = true;
		if (current.active === "floor") current.active = missingLandmarks(current.landmarks)[0] || null;
	}
	update();
}

// The art at the biggest size its area holds, whole.
function fit() {
	if (!editor) return;
	const [width, height] = editor.size;
	const room = [editor.area.clientWidth - 2 * ART_MARGIN, editor.area.clientHeight - 2 * ART_MARGIN];
	const scale = Math.max(0.01, Math.min(room[0] / width, room[1] / height));
	editor.art.style.width = `${Math.floor(width * scale)}px`;
	editor.art.style.height = `${Math.floor(height * scale)}px`;
}

// A click on the art places the lit step there; a marker drags from wherever
// it was grabbed (its label too), so grabbing never makes it jump. The crop
// square only takes the pointer while no step is lit (CSS: .placing).
function wireArt(art) {
	art.addEventListener("pointerdown", (event) => {
		if (event.button !== 0) return;
		const handle = event.target.closest("[data-key]");
		const key = handle ? handle.dataset.key : editor.active;
		if (!key) return;
		event.preventDefault();
		art.setPointerCapture(event.pointerId);
		const pointer = pointerFraction(event);
		if (key === "crop") {
			const { width } = portraitCrop(editor.landmarks, ...editor.size);
			const from = editor.landmarks.crop_offset || [0, 0];
			editor.drag = { key, placing: false, moved: false, pointer, from, side: width };
			update();
			return;
		}
		const point = !handle ? pointer : LINE_KEYS.includes(key) ? [pointer[0], editor.landmarks[key]] : editor.landmarks[key];
		editor.drag = { key, placing: !handle, moved: false, offset: [point[0] - pointer[0], point[1] - pointer[1]] };
		if (handle) update();
		else moveTo(event);
	});
	art.addEventListener("pointermove", (event) => {
		if (editor && editor.drag) moveTo(event);
	});
	const finish = () => {
		if (!editor || !editor.drag) return;
		const { key, placing, moved } = editor.drag;
		editor.drag = null;
		if (placing || editor.active === key) editor.active = missingLandmarks(editor.landmarks)[0] || null;
		if (moved) persist();
		else update();
	};
	art.addEventListener("pointerup", finish);
	art.addEventListener("pointercancel", finish);
}

function pointerFraction(event) {
	const bounds = editor.art.getBoundingClientRect();
	return [(event.clientX - bounds.left) / bounds.width, (event.clientY - bounds.top) / bounds.height];
}

function moveTo(event) {
	const { key, offset } = editor.drag;
	const clamp = (value) => Math.min(1, Math.max(0, value));
	const pointer = pointerFraction(event);
	if (key === "crop") {
		moveCrop(pointer, event.shiftKey);
		return;
	}
	const [x, y] = [clamp(pointer[0] + offset[0]), clamp(pointer[1] + offset[1])];
	editor.drag.moved = true;
	if (LINE_KEYS.includes(key)) {
		editor.landmarks[key] = y;
		if (key === "floor") editor.measured = false;
	} else {
		editor.landmarks[key] = [x, y];
	}
	update();
}

// The square follows the pointer; its offset is in its own side lengths.
function moveCrop(pointer, oneAxis) {
	const { pointer: start, from, side } = editor.drag;
	const limit = (value) => Math.min(CROP_OFFSET_LIMIT, Math.max(-CROP_OFFSET_LIMIT, value));
	const moved = [0, 1].map((axis) => (pointer[axis] - start[axis]) * editor.size[axis] / side);
	const [x, y] = oneAxis ? alongOneAxis(moved) : moved;
	editor.landmarks.crop_offset = [limit(from[0] + x), limit(from[1] + y)];
	Object.assign(editor.drag, { moved: true, last: pointer });
	update();
}

// Shift pressed or let go mid-drag snaps at once, without waiting for the mouse.
function shiftChanged(event) {
	if (event.key !== "Shift" || !editor || !editor.drag || editor.drag.key !== "crop" || !editor.drag.last) return;
	moveCrop(editor.drag.last, event.shiftKey);
}

async function persist() {
	const current = editor;
	update();
	try {
		const saved = await Store.save(current.name, structuredClone(current.landmarks));
		current.measured = false;
		current.error = "";
		if (saved) current.savedAt = Date.now();
	} catch (error) {
		current.error = error.message;
	}
	if (editor === current) update();
}

const percent = (value) => `${value * 100}%`;

// Everything on screen, from the working landmarks.
function update() {
	if (!editor) return;
	const { landmarks, markers, panel, size: [width, height] } = editor;
	for (const key of ["eyes", "chin"]) {
		const point = landmarks[key];
		markers[key].hidden = !point;
		if (point) Object.assign(markers[key].style, { left: percent(point[0]), top: percent(point[1]) });
	}
	for (const key of LINE_KEYS) {
		markers[key].hidden = landmarks[key] === undefined;
		if (landmarks[key] !== undefined) markers[key].style.top = percent(landmarks[key]);
	}
	markers.floor.classList.toggle("measured", editor.measured);
	editor.headLine.hidden = !(editor.active === "top" && landmarks.top === undefined && landmarks.eyes && landmarks.chin);
	if (!editor.headLine.hidden) editor.headLine.style.top = percent(headTop(landmarks));
	for (const node of [...Object.values(markers), editor.crop]) {
		node.classList.toggle("dragging", Boolean(editor.drag && editor.drag.key === node.dataset.key));
	}
	editor.art.classList.toggle("placing", Boolean(editor.active));

	const crop = portraitCrop(landmarks, width, height);
	editor.crop.hidden = !crop;
	if (crop) {
		Object.assign(editor.crop.style, {
			left: percent(crop.x / width), top: percent(crop.y / height),
			width: percent(crop.width / width), height: percent(crop.height / height),
		});
	}

	for (const { key, optional } of STEPS) {
		const { button, hint, state, remove } = panel.stepButtons[key];
		button.classList.toggle("active", editor.active === key);
		button.classList.toggle("placed", landmarks[key] !== undefined);
		state.textContent = landmarks[key] === undefined || optional ? "" : key === "floor" && editor.measured ? "measured" : "✓";
		if (remove) remove.hidden = landmarks[key] === undefined;
		if (key === "floor") {
			hint.textContent = editor.pagePhoto && landmarks.floor === undefined
				? "A page photo has no floor to measure: click where the feet touch."
				: STEPS[2].hint;
		}
	}
	panel.warning.textContent = landmarkWarning(landmarks);
	panel.warning.hidden = !panel.warning.textContent;

	for (const button of panel.facing.children) {
		button.setAttribute("aria-pressed", String((landmarks.facing || "front") === button.dataset.facing));
	}
	paintPreview(panel.fromLandmarks.picture, crop, "Place the eyes and chin");
	const handCrop = editor.source.crop;
	paintPreview(panel.inGame.picture, handCrop && handCrop.atlas === editor.source.path ? handCrop : null, "No crop yet");
	const scale = landmarks.crop_scale || 1;
	panel.slider.value = String(scale);
	panel.sizeValue.textContent = `${Math.round(scale * 100)}%`;
	panel.sizeReset.disabled = scale === 1;
	panel.positionReset.disabled = !landmarks.crop_offset;

	const { text, connect } = saveStatus();
	panel.status.textContent = text;
	panel.status.classList.toggle("landmark-status-error", Boolean(editor.error));
	panel.connect.hidden = !connect;
	panel.connect.textContent = connect || "";
	panel.clear.disabled = Object.keys(landmarks).every((key) => key === "height");
	fit();
}

function landmarkWarning({ eyes, chin, floor, top }) {
	if (eyes && chin && chin[1] <= eyes[1]) return "The chin is above the eyes. Swapped?";
	if (chin && floor !== undefined && floor <= chin[1]) return "The floor is above the chin.";
	if (top !== undefined && floor !== undefined && top >= floor) return "Height to is below the floor.";
	return "";
}

function paintPreview(picture, crop, emptyText) {
	picture.textContent = crop ? "" : emptyText;
	if (!crop) {
		picture.style.backgroundImage = "none";
		return;
	}
	const [width, height] = editor.size;
	const scale = PREVIEW_SIZE / Math.max(crop.width, crop.height);
	Object.assign(picture.style, {
		backgroundImage: `url("${editor.url}")`,
		backgroundSize: `${width * scale}px ${height * scale}px`,
		backgroundPosition: `${-crop.x * scale}px ${-crop.y * scale}px`,
	});
}

// The footer's words, and its button's label when there is one.
function saveStatus() {
	if (!supported) {
		return { text: "Saving needs the File System Access API. In Brave: brave://flags/#file-system-access-api → Enabled → Relaunch." };
	}
	if (!Store.granted) {
		const placed = Object.keys(editor.landmarks).length > 0 && !editor.measured;
		const lead = placed ? "Not saved yet. " : "";
		return Store.folder
			? { text: `${lead}Allow the line art folder once this session to save.`, connect: "Allow saving" }
			: { text: `${lead}To save, pick art/lineart_fullres once.`, connect: "Pick the folder" };
	}
	if (editor.error) return { text: `Couldn't save: ${editor.error}` };
	if (editor.savedAt) {
		const time = new Date(editor.savedAt).toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" });
		return { text: `Saved ${editor.name} at ${time}` };
	}
	return { text: Store.saved.has(editor.name) ? `In ${editor.name}` : "Nothing saved yet." };
}


global.ArtBoardLandmarks = {
	wire(dashboardElement) {
		element = dashboardElement;
		global.document.addEventListener("keydown", shiftChanged);
		global.document.addEventListener("keyup", shiftChanged);
	},
	restore: () => Store.restore(),
	read: () => Store.read(),
	show,
	hide,
	// Which landmarks this line art lacks; null when the board can't know.
	missing(path) {
		if (!Store.granted || !path.startsWith(FOLDER)) return null;
		return missingLandmarks(Store.get(landmarksFileName(path)));
	},
	// For the lineup: the folder, the landmarks, the height and where the ink is.
	folderState: () => ({ supported, granted: Store.granted, remembered: Boolean(Store.folder) }),
	connect: () => Store.connect(),
	get: (path) => structuredClone(Store.get(landmarksFileName(path))),
	saveHeight(path, inches) {
		const name = landmarksFileName(path);
		return Store.save(name, { ...structuredClone(Store.get(name)), height: inches });
	},
	ink: (path) => Store.ink(path.slice(FOLDER.length)),
	// True once after a save, so the board redraws its badges when the view closes.
	takeChanged() {
		const changed = Store.changed;
		Store.changed = false;
		return changed;
	},
};

})(window);
