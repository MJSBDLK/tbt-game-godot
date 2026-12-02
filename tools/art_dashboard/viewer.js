// The art board's clips in motion: a box's clip plays on hover, and a click
// opens the full view. There a clip plays its whole canvas (so its placement
// on the canvas shows) at the biggest whole-device-pixel scale that fits;
// line art shows whole. A re-check while it's open (alt-tab back from
// Aseprite) redraws it from the fresh export. dashboard.js draws the boxes:
// it remembers each one's source here and calls refresh() after a render.
"use strict";

(function (global) {

const { frameCount, frameDurations, spriteGeometry } = global.ArtBoardLogic;
const VIEWER_MARGIN = 24;  // CSS px between the art and the window

const sources = new WeakMap();  // thumbnail → {title, path, timing, lineArt}
let page = null;  // dashboard.js's {probes, element, thumbnailElement}, from wire()


// -------------------------------------------------------------- hover play ----

let playing = null;
function startPlayback(thumbnail) {
	stopPlayback();
	const durations = JSON.parse(thumbnail.dataset.durations);
	const frameStep = Number(thumbnail.dataset.frameStep);
	const baseX = Number(thumbnail.dataset.baseX);
	const keyframe = Number(thumbnail.dataset.keyframe);
	const originX = baseX + keyframe * frameStep;  // position of frame 0
	let frame = 0;
	const state = { thumbnail, timer: 0 };
	const step = () => {
		thumbnail.style.backgroundPositionX = `${originX - frame * frameStep}px`;
		const wait = durations[frame];
		frame = (frame + 1) % durations.length;
		state.timer = global.setTimeout(step, wait);
	};
	playing = state;
	step();
}

function stopPlayback() {
	if (!playing) return;
	global.clearTimeout(playing.timer);
	playing.thumbnail.style.backgroundPositionX = `${playing.thumbnail.dataset.baseX}px`;
	playing = null;
}


// ------------------------------------------------------------- full view ----

const Viewer = {
	source: null,
	sprite: null,  // the playing clip's element; null for line art
	frame: 0,
	paused: false,
	timer: 0,

	open(source) {
		stopPlayback();
		Object.assign(this, { source, frame: 0, paused: false });
		document.getElementById("viewer-title").textContent = source.title;
		document.getElementById("viewer-path").textContent = source.path;
		document.getElementById("viewer-keys").hidden = source.lineArt;
		document.getElementById("viewer").showModal();
		this.draw();
	},

	close() {
		global.clearTimeout(this.timer);
		Object.assign(this, { source: null, sprite: null });
	},

	// From the current probe: on open, on resize, and after every re-check.
	draw() {
		global.clearTimeout(this.timer);
		const probeResult = page.probes[this.source.path];
		const stage = document.getElementById("viewer-stage");
		const label = document.getElementById("viewer-frame");
		this.sprite = null;
		if (!probeResult || !probeResult.exists) {
			stage.replaceChildren(page.element("p", "viewer-gone", "Not on disk any more (renamed or deleted?)."));
			label.textContent = "";
			return;
		}
		if (this.source.lineArt) {
			const image = page.element("img", "viewer-line-art");
			image.src = probeResult.url;
			image.alt = this.source.title;
			stage.replaceChildren(image);
			label.textContent = `${probeResult.width} × ${probeResult.height}`;
			return;
		}
		const deviceRatio = global.devicePixelRatio || 1;
		const room = Math.min(stage.clientWidth, stage.clientHeight) - 2 * VIEWER_MARGIN;
		this.geometry = spriteGeometry(probeResult, 0, null, deviceRatio, Math.max(1, room));
		this.durations = frameDurations(this.source.timing, frameCount(probeResult));
		this.scale = Math.round((this.geometry.frameStep / probeResult.height) * deviceRatio);
		this.canvas = probeResult.height;
		this.frame %= this.durations.length;
		this.sprite = page.thumbnailElement(probeResult, this.geometry);
		this.sprite.classList.add("viewer-sprite");
		stage.replaceChildren(this.sprite);
		this.show();
	},

	show() {
		global.clearTimeout(this.timer);
		const { frame, durations, geometry, source } = this;
		this.sprite.style.backgroundPositionX = `${geometry.position[0] - frame * geometry.frameStep}px`;
		const hit = source.timing && source.timing.hit_frame === frame ? " (hit)" : "";
		document.getElementById("viewer-frame").textContent = `Frame ${frame + 1} of ${durations.length}${hit}`
			+ ` · ${Math.round(durations[frame])} ms · ${this.canvas} px canvas at ×${this.scale}`
			+ (this.paused ? " · paused" : "");
		if (this.paused || durations.length < 2) return;
		this.timer = global.setTimeout(() => {
			this.frame = (frame + 1) % durations.length;
			this.show();
		}, durations[frame]);
	},

	togglePause() {
		this.paused = !this.paused;
		this.show();
	},

	step(delta) {
		const frames = this.durations.length;
		Object.assign(this, { paused: true, frame: (this.frame + delta + frames) % frames });
		this.show();
	},
};

function wire(grid, dashboard) {
	page = dashboard;
	grid.addEventListener("mouseover", (event) => {
		const thumbnail = event.target.closest(".thumbnail[data-frames]");
		if (thumbnail && (!playing || playing.thumbnail !== thumbnail)) startPlayback(thumbnail);
	});
	grid.addEventListener("mouseout", (event) => {
		if (playing && !playing.thumbnail.contains(event.relatedTarget)) stopPlayback();
	});
	const dialog = document.getElementById("viewer");
	grid.addEventListener("click", (event) => {
		if (event.target.closest(".note-button")) return;
		const cell = event.target.closest(".cell");
		const source = cell && sources.get(cell.querySelector(".thumbnail"));
		if (source) Viewer.open(source);
	});
	dialog.addEventListener("close", () => Viewer.close());
	document.getElementById("viewer-close").addEventListener("click", () => dialog.close());
	document.getElementById("viewer-stage").addEventListener("click", (event) => {
		if (Viewer.sprite && Viewer.sprite.contains(event.target)) Viewer.togglePause();
		else dialog.close();
	});
	dialog.addEventListener("keydown", (event) => {
		if (!Viewer.sprite) return;
		const actions = { " ": () => Viewer.togglePause(), ArrowLeft: () => Viewer.step(-1), ArrowRight: () => Viewer.step(1) };
		if (!actions[event.key]) return;
		event.preventDefault();
		actions[event.key]();
	});
	global.addEventListener("resize", () => {
		if (Viewer.sprite) Viewer.draw();
	});
}

global.ArtBoardViewer = {
	wire,
	// What the full view shows when this box is clicked.
	remember: (thumbnail, source) => sources.set(thumbnail, source),
	// After a render: the hovered box is gone; an open full view redraws.
	refresh() {
		stopPlayback();
		if (Viewer.source) Viewer.draw();
	},
};

})(window);
