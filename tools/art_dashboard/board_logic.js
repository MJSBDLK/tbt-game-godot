// The art board's rules, with no DOM: which file a box shows, a character's
// tier, the promotion trees, where a box's file goes, sprite geometry.
// dashboard.js draws the page from these; dashboard_test.js and
// check_on_disk.js run them in node.
"use strict";

(function (global) {

const DEFAULT_FPS = 12;  // ClipPlayer.DEFAULT_FPS
const THUMBNAIL_SIZE = 64;  // CSS px; sprites scale by whole device pixels inside it
const IDLE_COLUMNS = ["idle", "idle_animation"];
const NEXT_TIER = { red: "orange", orange: "yellow", yellow: "green" };
const TOP_TIER = 3;  // class tier; tier 3 promotes into nothing (data/classes/README.md)
const CHOICES = 2;  // each class below the top tier promotes into two

function frameCount(probe) {
	return Math.max(1, Math.floor(probe.width / probe.height));
}

// The candidate a requirement's cell shows, or null. Convention files win:
// after a rename the new file is the one Lawrence just made.
function shownCandidate(requirement, probes) {
	const minimumFrames = requirement.min_frames || 1;
	const found = requirement.candidates.filter((candidate) => {
		const probe = probes[candidate.path];
		return probe && probe.exists && (minimumFrames === 1 || frameCount(probe) >= minimumFrames);
	});
	return found.find((candidate) => candidate.convention) || found[0] || null;
}

// A plain melee clip filling the "melee physical" box: it counts, but the
// box says whose clip it is. Idle and line art candidates carry no clip.
function isStandIn(requirement, candidate) {
	return Boolean(candidate && candidate.clip) && candidate.clip !== requirement.id;
}

// What a box shows. "optional": an extra no color needs yet (crits).
// "inherited": a variant's box showing the art of the class it promotes from.
// "placeholder": in the game for now, but it doesn't count (placeholders.js).
// "unexported": its tag is drawn in the .aseprite but no PNG exists yet, so
// it doesn't count either: the game only reads PNGs.
function boxState(requirement, shown, inherited, placeholder, unexported) {
	if (shown) return isStandIn(requirement, shown) ? "stand-in" : "shown";
	if (placeholder) return "placeholder";
	if (unexported) return "unexported";
	if (!requirement.needed) return "not-needed";
	if (inherited) return "inherited";
	return requirement.tier === "extra" ? "optional" : "missing";
}

// Tier = one below the lowest tier with an unmet, needed requirement.
// "extra" requirements sit outside the ladder, so they never lower it.
// `placeholders` (path → why) and `sources` (unexported tags) never count;
// they're kept to show on the box.
function evaluateCharacter(character, probes, placeholders = {}, sources = {}) {
	const shown = {};
	const placeholderShown = {};
	const unexported = {};
	for (const requirement of character.requirements) {
		const counted = requirement.candidates.filter((candidate) => !(candidate.path in placeholders));
		shown[requirement.id] = shownCandidate({ ...requirement, candidates: counted }, probes);
		if (shown[requirement.id]) continue;
		placeholderShown[requirement.id] = shownCandidate(requirement, probes);
		unexported[requirement.id] = unexportedCandidate(requirement, sources);
	}
	const unmet = character.requirements.filter((requirement) => requirement.needed && !shown[requirement.id]);
	let tier = "green";
	for (const [needsTier, belowTier] of [["orange", "red"], ["yellow", "orange"], ["green", "yellow"]]) {
		if (unmet.some((requirement) => requirement.tier === needsTier)) {
			tier = belowTier;
			break;
		}
	}
	const nextTier = NEXT_TIER[tier];
	return {
		shown,
		placeholders: placeholderShown,
		unexported,
		unmet,
		tier,
		missingForNext: nextTier ? unmet.filter((requirement) => requirement.tier === nextTier) : [],
	};
}

// A character's promotion tree, from its `tree` in game_data.js:
// {id, name, tier, art, children, gap}, or null when its base isn't a pool
// class. `gap`: a class below the top tier with a slot not designed yet.
// Nothing under an empty slot is drawn: no unit can promote through it. A
// tier-3 class under both branches shows under each, but it's one variant.
function unitTree(classes, character) {
	const byId = new Map(classes.map((entry) => [entry.id, entry]));
	const grow = (slot, tier) => {
		const designed = (slot.promotions || []).filter((child) => byId.has(child.class));
		return {
			id: slot.class, name: byId.get(slot.class).name, tier, art: slot.art || null,
			children: designed.map((child) => grow(child, tier + 1)),
			gap: tier < TOP_TIER && designed.length < CHOICES,
		};
	};
	return byId.has(character.tree.class) ? grow(character.tree, 1) : null;
}

// "designed": every branch reaches the top tier. "not-designed": no promotions.
function treeStatus(tree) {
	const hasGap = (node) => node.gap || node.children.some(hasGap);
	if (!hasGap(tree)) return "designed";
	return tree.children.length === 0 ? "not-designed" : "partial";
}

// Per box, {candidate, owner}: the art's own file, else whatever the class it
// promotes from shows. `owner` is whose art it is, for the "= Squire" badge.
function resolveBoxes(owner, shown, parentResolved = {}) {
	const resolved = {};
	for (const requirement of owner.requirements) {
		const own = shown[requirement.id];
		resolved[requirement.id] = own ? { candidate: own, owner } : parentResolved[requirement.id] || null;
	}
	return resolved;
}

// Needed boxes (extras aside) that have the variant's own art.
function variantProgress(variant, evaluation) {
	const needed = variant.requirements.filter((requirement) => requirement.needed && requirement.tier !== "extra");
	return { drawn: needed.filter((requirement) => evaluation.shown[requirement.id]).length, total: needed.length };
}

// Ranked ids first in ranking order, the rest alphabetically after.
function sortCharacters(characters, ranking) {
	const rankOf = new Map(ranking.map((id, index) => [id, index]));
	return characters.slice().sort((first, second) => {
		const firstRank = rankOf.has(first.id) ? rankOf.get(first.id) : Infinity;
		const secondRank = rankOf.has(second.id) ? rankOf.get(second.id) : Infinity;
		return firstRank - secondRank || first.id.localeCompare(second.id);
	});
}

// Declared files off the convention whose convention twin doesn't exist yet.
function pendingRenames(characters, probes) {
	const seen = new Set();
	const renames = [];
	for (const character of characters) {
		for (const requirement of character.requirements) {
			for (const candidate of requirement.candidates) {
				if (!candidate.rename_to || seen.has(candidate.path)) continue;
				const from = probes[candidate.path];
				const to = probes[candidate.rename_to];
				if (!from || !from.exists || (to && to.exists)) continue;
				seen.add(candidate.path);
				renames.push({
					character: character.id,
					from: candidate.path,
					to: candidate.rename_to,
					how: renameInstruction(candidate.path, candidate.rename_to),
				});
			}
		}
	}
	return renames;
}

// Sprites are named by the exporter: folder = .aseprite file, file = tag.
const folderName = (path) => path.split("/").slice(-2, -1)[0];
const fileStem = (path) => path.split("/").pop().replace(/\.png$/, "");

// Where the exporter gets a sprite PNG: <folder>.aseprite beside the folder,
// the tag named after the file. null for files that aren't exported sprites.
function asepriteSource(path) {
	if (!path.startsWith("art/sprites/")) return null;
	const parts = path.split("/");
	const file = [...parts.slice(0, -2), `${folderName(path)}.aseprite`].join("/");
	return { file, clip: fileStem(path) };
}

// A box with no PNG whose tag is drawn: {candidate, file, clip, frames}, or
// null. `sources`: .aseprite path → its exportedClips (aseprite_tags.js).
function unexportedCandidate(requirement, sources) {
	const minimumFrames = requirement.min_frames || 1;
	const drawn = [];
	for (const candidate of requirement.candidates) {
		const source = asepriteSource(candidate.path);
		const frames = source && sources[source.file] ? sources[source.file][source.clip] : 0;
		if (frames >= minimumFrames) drawn.push({ candidate, ...source, frames });
	}
	return drawn.find((entry) => entry.candidate.convention) || drawn[0] || null;
}

// So a renamed PNG would come back on the next export: rename at the source.
function renameInstruction(from, to) {
	if (!from.startsWith("art/sprites/")) {
		return `Rename ${from.split("/").pop()} to ${to.split("/").pop()}.`;
	}
	const steps = [];
	if (folderName(from) !== folderName(to)) {
		steps.push(`${folderName(from)}.aseprite → ${folderName(to)}.aseprite`);
	}
	if (fileStem(from) !== fileStem(to)) {
		steps.push(`tag "${fileStem(from)}" → "${fileStem(to)}"`);
	}
	return `In Aseprite: ${steps.join(", ")}, then re-export.`;
}

// How to make a box's file: a sprite box is a tag in the character's
// .aseprite, line art is a file to save.
function deliveryHint(path, minimumFrames = 1) {
	if (!path.startsWith("art/sprites/")) return `Save as ${path}`;
	const frames = minimumFrames > 1 ? ` with ${minimumFrames}+ frames` : "";
	return `Tag "${fileStem(path)}"${frames} in ${folderName(path)}.aseprite, then Export Tags as PNGs`;
}

// `characterId` null: the generic form, for the box key.
function boxHint(column, characterId) {
	const path = column.convention.replaceAll("{id}", characterId || "<id>");
	return deliveryHint(path, column.min_frames);
}

function keyframeIndex(columnId, timing, frames) {
	if (IDLE_COLUMNS.includes(columnId)) return 0;
	const hitFrame = timing && Number.isInteger(timing.hit_frame) ? timing.hit_frame : Math.floor(frames / 2);
	return Math.min(Math.max(hitFrame, 0), frames - 1);
}

function frameDurations(timing, frames) {
	if (timing && Array.isArray(timing.frame_durations_ms) && timing.frame_durations_ms.length === frames) {
		return timing.frame_durations_ms;
	}
	const fps = Math.max(1, (timing && timing.fps) || DEFAULT_FPS);
	return new Array(frames).fill(1000 / fps);
}

// Background geometry for one frame of a strip at whole-device-pixel scale.
// `bounds` (the idle's art_bounds) crops to the figure so it reads bigger. A
// crop too big for the box even at one device pixel per pixel keeps its
// middle: a big canvas shows the figure at its centre, never a corner.
function spriteGeometry(probe, frameIndex, bounds, deviceRatio, size = THUMBNAIL_SIZE) {
	const frameSize = probe.height;
	const padding = 2;
	const crop = bounds
		? {
			left: Math.max(0, bounds.left - padding), top: Math.max(0, bounds.top - padding),
			right: Math.min(frameSize, bounds.right + padding), bottom: Math.min(frameSize, bounds.bottom + padding),
		}
		: { left: 0, top: 0, right: frameSize, bottom: frameSize };
	const deviceScale = Math.max(1, Math.floor((size * deviceRatio) / Math.max(crop.right - crop.left, crop.bottom - crop.top)));
	const scale = deviceScale / deviceRatio;
	const fits = Math.floor((size * deviceRatio) / deviceScale);
	[crop.left, crop.right] = keepMiddle(crop.left, crop.right, fits);
	[crop.top, crop.bottom] = keepMiddle(crop.top, crop.bottom, fits);
	const cropWidth = crop.right - crop.left;
	const cropHeight = crop.bottom - crop.top;
	return {
		width: cropWidth * scale,
		height: cropHeight * scale,
		size: [probe.width * scale, probe.height * scale],
		position: [-(frameIndex * frameSize + crop.left) * scale, -crop.top * scale],
		frameStep: frameSize * scale,
	};
}

// The middle `length` of [start, end), or the span itself when it's no longer.
function keepMiddle(start, end, length) {
	if (end - start <= length) return [start, end];
	const from = Math.floor((start + end - length) / 2);
	return [from, from + length];
}

// A clip in its own contact box (column.contact: melee, ranged, cast...)
// with no `hit` tag from Lawrence: the game strikes on its middle frame
// until he marks the contact. A stand-in is flagged in its own box only.
function needsHitMarker(column, shown, timing) {
	return Boolean(column.contact && shown && shown.clip === column.id && !(timing && timing.hit_marker));
}

// Line art: the portrait crop when it's on this file, else the top of the art.
function lineArtGeometry(probe, crop, path) {
	if (crop && crop.atlas === path && crop.width > 0) {
		const scale = THUMBNAIL_SIZE / crop.width;
		return {
			width: THUMBNAIL_SIZE,
			height: crop.height * scale,
			size: [probe.width * scale, probe.height * scale],
			position: [-crop.x * scale, -crop.y * scale],
		};
	}
	const scale = THUMBNAIL_SIZE / Math.min(probe.width, probe.height);
	return {
		width: THUMBNAIL_SIZE,
		height: THUMBNAIL_SIZE,
		size: [probe.width * scale, probe.height * scale],
		position: [-(probe.width * scale - THUMBNAIL_SIZE) / 2, 0],
	};
}

// A locked moveset's moves by the box each plays, in box order. "" is a move
// nothing describes yet; it goes last.
const MOVESET_CLIPS = ["melee", "ranged", "cast", ""];
function movesetGroups(moveset) {
	return MOVESET_CLIPS
		.map((clip) => ({ clip, moves: moveset.moves.filter((move) => move.clip === clip) }))
		.filter((group) => group.moves.length > 0);
}

// The schedule is the class's, so everyone who starts as that class learns it.
function sharesMoveset(characters, character) {
	return characters.filter((other) => other.id !== character.id && other.moveset
		&& other.tree.class === character.tree.class);
}

// ----------------------------------------------------- line-art landmarks ----

// Landmarks (landmarks.js) are fractions of the art's width and height, so a
// re-export at another size keeps them. Draft framing: nothing in the game
// reads landmarks yet. When it does, these numbers move to the game and the
// board reads them from game_data.js: one copy.
// No eye line suits every head: hats and domes reach 0.34-0.45 of the side
// above the eyes, so whatever the line, some top skims the edge. The
// character's crop_offset (the dragged square) fixes it, not this.
const PORTRAIT_FRAMING = {
	faceLengths: 6,  // the square's side, in eyes-to-chin lengths
	eyeLine: 0.38,  // how far down the square the eyes sit: the golden ratio's 0.382
	// Of the side. A turned face has its eyes off the head's middle, toward
	// where it faces: the square shifts the other way, to center the head.
	turnShift: 0.06,
};
const LANDMARK_KEYS = ["eyes", "chin", "floor"];
const FACINGS = ["left", "front", "right"];
const SOLID_ALPHA = 32;
const INK_MIN_PIXELS = 4;  // fewer solid pixels in a row or column are specks, not ink

// The portrait's square in the art's pixels, null until eyes and chin are
// placed. It may run past the art's edges: that part is transparent padding.
// crop_offset moves it in its own side lengths, so a resize keeps the framing.
function portraitCrop(landmarks, width, height) {
	if (!landmarks || !landmarks.eyes || !landmarks.chin) return null;
	const eyeX = landmarks.eyes[0] * width;
	const eyeY = landmarks.eyes[1] * height;
	const faceLength = Math.hypot(landmarks.chin[0] * width - eyeX, landmarks.chin[1] * height - eyeY);
	const side = Math.max(1, Math.round(faceLength * PORTRAIT_FRAMING.faceLengths * (landmarks.crop_scale || 1)));
	const towardBackOfHead = { left: 1, front: 0, right: -1 }[landmarks.facing || "front"];
	const [offsetX, offsetY] = landmarks.crop_offset || [0, 0];
	return {
		x: Math.round(eyeX - side / 2 + (towardBackOfHead * PORTRAIT_FRAMING.turnShift + offsetX) * side),
		y: Math.round(eyeY - (PORTRAIT_FRAMING.eyeLine - offsetY) * side),
		width: side,
		height: side,
	};
}

// From RGBA bytes: the bottom edge of the lowest inked row, as a fraction of
// the height. null when nothing is transparent (a page photo has no floor to find).
function measureFloor(rgba, width, height) {
	let lowest = -1;
	let anyClear = false;
	for (let row = height - 1; row >= 0 && !(lowest >= 0 && anyClear); row--) {
		let solid = 0;
		for (let index = row * width * 4 + 3, end = index + width * 4; index < end; index += 4) {
			if (rgba[index] > SOLID_ALPHA) solid++;
		}
		if (solid < width) anyClear = true;
		if (lowest < 0 && solid >= INK_MIN_PIXELS) lowest = row;
	}
	return anyClear && lowest >= 0 ? (lowest + 1) / height : null;
}

// Which of eyes, chin and floor aren't placed yet.
function missingLandmarks(landmarks) {
	return LANDMARK_KEYS.filter((key) => !landmarks || landmarks[key] === undefined);
}

// A landmarks file's text → its well-formed fields; anything else is dropped.
function parseLandmarks(text) {
	const raw = JSON.parse(text) || {};
	const fraction = (value) => typeof value === "number" && value >= 0 && value <= 1;
	const landmarks = {};
	for (const key of ["eyes", "chin"]) {
		if (Array.isArray(raw[key]) && raw[key].length === 2 && raw[key].every(fraction)) landmarks[key] = raw[key];
	}
	if (fraction(raw.floor)) landmarks.floor = raw.floor;
	if (fraction(raw.top)) landmarks.top = raw.top;
	if (FACINGS.includes(raw.facing)) landmarks.facing = raw.facing;
	if (typeof raw.crop_scale === "number" && raw.crop_scale > 0) landmarks.crop_scale = raw.crop_scale;
	if (isCropOffset(raw.crop_offset)) landmarks.crop_offset = raw.crop_offset;
	if (typeof raw.height === "number" && raw.height > 0) landmarks.height = raw.height;
	return landmarks;
}

// A dragged square's move, [x, y] in side lengths: more than one is off the art.
const CROP_OFFSET_LIMIT = 1;
function isCropOffset(value) {
	return Array.isArray(value) && value.length === 2
		&& value.every((each) => typeof each === "number" && Math.abs(each) <= CROP_OFFSET_LIMIT);
}

// Shift on a drag: only the axis the pointer has gone further along.
function alongOneAxis([x, y]) {
	return Math.abs(x) >= Math.abs(y) ? [x, 0] : [0, y];
}

// Fixed key order and 4 decimals (under half a pixel on 4032 px), so saves
// diff cleanly. top only once placed; crop_scale only when it isn't 1;
// crop_offset only once the square is dragged; height (inches) once set.
function landmarksText(landmarks) {
	const number = (value) => String(Number(value.toFixed(4)));
	const lines = [];
	for (const key of ["eyes", "chin"]) {
		if (landmarks[key]) lines.push(`"${key}": [${landmarks[key].map(number).join(", ")}]`);
	}
	if (landmarks.floor !== undefined) lines.push(`"floor": ${number(landmarks.floor)}`);
	if (landmarks.top !== undefined) lines.push(`"top": ${number(landmarks.top)}`);
	lines.push(`"facing": "${landmarks.facing || "front"}"`);
	if (landmarks.crop_scale && landmarks.crop_scale !== 1) lines.push(`"crop_scale": ${number(landmarks.crop_scale)}`);
	if (landmarks.crop_offset) lines.push(`"crop_offset": [${landmarks.crop_offset.map(number).join(", ")}]`);
	if (landmarks.height) lines.push(`"height": ${number(landmarks.height)}`);
	return `{\n\t${lines.join(",\n\t")}\n}\n`;
}

// art/lineart_fullres/assassin.png → assassin.landmarks.json, beside it.
function landmarksFileName(lineArtPath) {
	return lineArtPath.split("/").pop().replace(/\.png$/i, "") + ".landmarks.json";
}

// From RGBA bytes: the ink's left and right edges, as fractions of the width,
// and its top, of the height. null when nothing is transparent (a page photo)
// or nothing is drawn.
function measureInk(rgba, width, height) {
	const columns = new Uint32Array(width);
	const rows = new Uint32Array(height);
	let anyClear = false;
	for (let index = 3, pixel = 0; index < rgba.length; index += 4, pixel++) {
		if (rgba[index] > SOLID_ALPHA) {
			columns[pixel % width]++;
			rows[Math.floor(pixel / width)]++;
		} else {
			anyClear = true;
		}
	}
	const inked = (counts) => [...counts.keys()].filter((line) => counts[line] >= INK_MIN_PIXELS);
	const inkedColumns = inked(columns);
	const inkedRows = inked(rows);
	if (!anyClear || !inkedColumns.length || !inkedRows.length) return null;
	return { left: inkedColumns[0] / width, right: (inkedColumns[inkedColumns.length - 1] + 1) / width, top: inkedRows[0] / height };
}

// ------------------------------------------------------------- the lineup ----

// The dialogue screen, a draft: nothing in the game draws dialogue yet.
// Everyone stands on one floor at one scale, by height. The top edge hangs
// just under the anchor's chin, so his face is off the top (Ernesto's running
// gag, on purpose). Anyone whose chin would sit low gets raised clear of the
// dialog box: the floor is off screen, so only their size says they're short.
const DIALOGUE_SCREEN = {
	anchor: "ernesto",  // whose chin the top edge hangs under (character id)
	underChin: 0.5,  // inches from that chin down to the top edge
	shows: 60,  // inches of standing height the screen shows, top to bottom
	dialogBox: 0.3,  // the dialog box's share of the screen, up from its bottom
	chinClearance: 4,  // inches: the least room between the dialog box's top and a chin
};
const UNSET_HEIGHT = 68;  // inches: where a character with no height yet stands
const HEIGHT_LIMITS = [6, 300];  // inches

// How tall the drawn character stands, as a fraction of the art's height: the
// floor up to its "Height to" line (top) when one is placed, else to the top
// of the head. The line is for a pose the head doesn't measure (hunched,
// crouched, sitting, floating): where the head would be standing straight on
// the floor. A floater's floor stays the ground, so it keeps its hover. null
// until eyes, chin and floor are placed, or when they don't stack.
function standingHeight(landmarks) {
	if (!landmarks || !landmarks.eyes || !landmarks.chin || landmarks.floor === undefined) return null;
	const height = landmarks.floor - (landmarks.top !== undefined ? landmarks.top : headTop(landmarks));
	return height > 0 ? height : null;
}

// The top of the head, estimated: eyes sit halfway down a head, so it's one
// eyes-to-chin length above them. Hats and hair don't count.
function headTop(landmarks) {
	return 2 * landmarks.eyes[1] - landmarks.chin[1];
}

// A point's height off the floor, in inches, for art standing `inches` tall.
function inchesUp(landmarks, y, inches) {
	return ((landmarks.floor - y) / standingHeight(landmarks)) * inches;
}

// The screen's edges, in inches off the floor. null until the anchor stands
// and has a height.
function dialogueScreen(anchorLandmarks, anchorInches) {
	if (!standingHeight(anchorLandmarks) || !anchorInches) return null;
	const top = inchesUp(anchorLandmarks, anchorLandmarks.chin[1], anchorInches) - DIALOGUE_SCREEN.underChin;
	const bottom = top - DIALOGUE_SCREEN.shows;
	return { top, dialogBoxTop: bottom + DIALOGUE_SCREEN.dialogBox * DIALOGUE_SCREEN.shows, bottom };
}

// How far the dialogue raises a character, in inches: enough that its chin
// clears the dialog box by chinClearance. 0 when it already does.
function dialogueRaise(landmarks, inches, screen) {
	const chin = inchesUp(landmarks, landmarks.chin[1], inches);
	return Math.max(0, screen.dialogBoxTop + DIALOGUE_SCREEN.chinClearance - chin);
}

// Where a face lands on that screen, raise included. "above": off the top
// edge. "raised": lifted clear of the dialog box, its feet still behind it.
// "box": lifted so far its feet show over the box, so it needs something to
// stand on. "shown": the rest.
function screenFraming(landmarks, inches, screen) {
	const raise = dialogueRaise(landmarks, inches, screen);
	if (raise > screen.dialogBoxTop) return "box";
	if (raise > 0) return "raised";
	return inchesUp(landmarks, landmarks.eyes[1], inches) > screen.top ? "above" : "shown";
}

// 75 → 6'3"
function formatHeight(inches) {
	return `${Math.floor(inches / 12)}'${inches % 12}"`;
}

// Whole inches from 6'3", 6' 3", 6ft 3in, 6.5 (a lone number under 10 is
// feet), 75 or 75in. null for anything else, or past HEIGHT_LIMITS.
function parseHeight(text) {
	const typed = String(text).trim().toLowerCase().replace(/[’′]/g, "'").replace(/[”″]|''/g, '"');
	let inches = null;
	const lone = typed.match(/^(\d+(?:\.\d+)?)\s*(in|inches|")?$/);
	const feet = typed.match(/^(\d+(?:\.\d+)?)\s*(?:'|ft|feet|foot)\s*(?:(\d+(?:\.\d+)?)\s*(?:"|in|inches)?)?$/);
	if (lone) inches = Number(lone[1]) * (!lone[2] && Number(lone[1]) < 10 ? 12 : 1);
	else if (feet) inches = Number(feet[1]) * 12 + Number(feet[2] || 0);
	if (inches === null) return null;
	inches = Math.round(inches);
	return inches >= HEIGHT_LIMITS[0] && inches <= HEIGHT_LIMITS[1] ? inches : null;
}

const logic = {
	NEXT_TIER, TOP_TIER, frameCount, shownCandidate, isStandIn, boxState, evaluateCharacter, unitTree,
	treeStatus, resolveBoxes, variantProgress, sortCharacters, pendingRenames, folderName, asepriteSource,
	renameInstruction, deliveryHint, boxHint, keyframeIndex, frameDurations, spriteGeometry, lineArtGeometry,
	needsHitMarker, movesetGroups, sharesMoveset,
	PORTRAIT_FRAMING, CROP_OFFSET_LIMIT, alongOneAxis, FACINGS, portraitCrop, measureFloor, missingLandmarks, parseLandmarks, landmarksText,
	landmarksFileName, measureInk, DIALOGUE_SCREEN, UNSET_HEIGHT, HEIGHT_LIMITS, standingHeight, headTop, inchesUp,
	dialogueScreen, dialogueRaise, screenFraming, formatHeight, parseHeight,
};
if (typeof module !== "undefined") module.exports = logic;
else global.ArtBoardLogic = logic;

})(typeof window !== "undefined" ? window : globalThis);
