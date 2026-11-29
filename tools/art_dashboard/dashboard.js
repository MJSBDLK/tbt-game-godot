// Art board: Lawrence's bookmark. Opened straight from disk (file://), so it
// can load images and scripts but not JSON or folder listings. The game's
// facts come from game_data.js (generated); PRESENCE is decided here by
// loading each candidate file as an image, so the board always shows what's
// on disk, not what someone last typed. The rules it draws by (tiers, trees,
// which file a box shows) are in board_logic.js.
//
// Flow: paint the last check from browser storage, load every candidate,
// repaint, save. The window regaining focus re-checks, so alt-tabbing back
// from Aseprite shows the export; "Scan now" re-checks everything, for a
// board on another screen. Line art is 3024×4032 (≈48 MB decoded each), so
// found line art is only re-read on a full reload (or Scan now); sprites
// every time. With art/sprites/characters granted (folders.js), each check
// also reads the .aseprite files: a box whose tag is drawn but has no PNG
// shows "export", and doesn't count until it's exported.
//
// Each character is a <details>: closed, one pip per box (so closed rows line
// up like a grid); open, its boxes grouped by the color that needs them, and
// its locked moveset (the class schedule) collapsed, if it has one. New boxes go in
// game_data_generator.gd's COLUMNS and need no layout work here.
//
// Class variants (the character redrawn for each class its tree promotes
// into) sit outside the alpha counts. The trees are data/classes/, edited in
// class_trees.html. The "Class trees" panel draws every character's tree;
// inside an open row, a collapsible copy of it gives each variant the full
// box set. A variant box without its own art shows, dimmed, what the class it
// promotes from shows.
//
// Notes and the .aseprite scan need the File System Access API; the page is
// only ever granted the two folders folders.js names, and works without them.
"use strict";

(function (global) {

const {
	NEXT_TIER, TOP_TIER, frameCount, boxState, evaluateCharacter, unitTree, treeStatus,
	resolveBoxes, variantProgress, sortCharacters, pendingRenames, folderName, boxHint,
	keyframeIndex, frameDurations, spriteGeometry, lineArtGeometry, needsHitMarker, asepriteSource,
	movesetGroups, sharesMoveset,
} = global.ArtBoardLogic;
const { rememberedFolder, connectFolder, hasFile, Sources } = global.ArtBoardFolders;
// How a variant's art gets made: its tree slot's `art` (data/classes/README.md).
const ART_KINDS = {
	palette: "a palette swap of the clothes layer",
	palette_layer: "a palette swap of the clothes layer, plus a touch-up layer named after the class",
	redraw: "drawn from scratch",
};
const REPOSITORY_ROOT = "../../";

// --------------------------------------------------------------- probing ----

// Every file:// page shares one storage origin, so the key names the page.
const CACHE_KEY = "tbt-art-board:" + global.location.pathname;
const probes = {};  // path → {exists, width, height, url}
const pageStamp = Date.now();

function probe(path, stamp) {
	return new Promise((resolve) => {
		const image = new Image();
		const url = REPOSITORY_ROOT + path + "?v=" + stamp;
		image.onload = () => resolve({ exists: true, width: image.naturalWidth, height: image.naturalHeight, url });
		image.onerror = () => resolve({ exists: false, width: 0, height: 0, url });
		image.src = url;
	});
}

function allCandidatePaths(data) {
	const paths = new Map();  // path → is line art
	for (const art of data.characters.flatMap((character) => [character, ...character.variants])) {
		for (const requirement of art.requirements) {
			for (const candidate of requirement.candidates) {
				paths.set(candidate.path, requirement.id === "line_art");
				if (candidate.rename_to) paths.set(candidate.rename_to, requirement.id === "line_art");
			}
		}
	}
	return paths;
}

let checking = null;
async function checkFiles(data, { fullReload }) {
	if (checking) return checking;
	const stamp = Date.now();
	const started = performance.now();
	const work = [];
	for (const [path, isLineArt] of allCandidatePaths(data)) {
		const known = probes[path];
		// Found line art keeps its decoded image until a full reload (see header).
		if (!fullReload && isLineArt && known && known.exists) continue;
		work.push(probe(path, stamp).then((result) => { probes[path] = result; }));
	}
	checking = Promise.all(work).then(() => {
		checking = null;
		return performance.now() - started;
	});
	return checking;
}

function loadCache() {
	try {
		const cached = JSON.parse(global.localStorage.getItem(CACHE_KEY) || "null");
		if (!cached || !cached.probes) return null;
		for (const [path, result] of Object.entries(cached.probes)) {
			probes[path] = { ...result, url: REPOSITORY_ROOT + path + "?v=" + pageStamp };
		}
		Sources.clips = cached.sources || {};
		return cached.checkedAt;
	} catch (error) {
		return null;
	}
}

function saveCache() {
	const stored = {};
	for (const [path, result] of Object.entries(probes)) {
		stored[path] = { exists: result.exists, width: result.width, height: result.height };
	}
	try {
		global.localStorage.setItem(CACHE_KEY, JSON.stringify({ checkedAt: Date.now(), probes: stored, sources: Sources.clips }));
	} catch (error) {
		// Storage off (private window): the board just paints after the check.
	}
}


// ------------------------------------------------------------- rendering ----

const element = (tag, className, text) => {
	const node = document.createElement(tag);
	if (className) node.className = className;
	if (text !== undefined) node.textContent = text;
	return node;
};

const TIER_LABELS = { red: "Red", orange: "Orange", yellow: "Yellow", green: "Green" };
const BOX_GROUPS = [
	{ tier: "orange", label: "Orange needs" },
	{ tier: "yellow", label: "Yellow needs" },
	{ tier: "green", label: "Green needs" },
	{ tier: "extra", label: "Extras: no color needs these yet" },
];
const STATE_WORDS = {
	shown: "done", "stand-in": "covered by another clip", missing: "missing",
	optional: "optional", "not-needed": "its moves never play it",
	inherited: "missing, shows the class it promotes from",
	placeholder: "placeholder, doesn't count",
	unexported: "drawn in Aseprite, not exported yet",
};
// Path → why the file doesn't count yet (placeholders.js).
let placeholderReasons = {};
const SUMMARY_THUMBNAIL_SIZE = 36;

// Characters open in the grid. null until the viewer opens or closes one:
// until then the next-up character is the open one, and follows along.
const OPEN_KEY = "tbt-art-board-open:" + global.location.pathname;
let openCharacters = loadOpen();

function loadOpen() {
	try {
		const stored = JSON.parse(global.localStorage.getItem(OPEN_KEY) || "null");
		return Array.isArray(stored) ? new Set(stored) : null;
	} catch (error) {
		return null;
	}
}

function saveOpen() {
	try {
		global.localStorage.setItem(OPEN_KEY, JSON.stringify([...openCharacters]));
	} catch (error) {
		// Storage off: open rows just don't survive a reload.
	}
}

// Class-variant trees the viewer opened, and the class each one shows.
const VARIANTS_KEY = "tbt-art-board-variants:" + global.location.pathname;
const variantView = loadVariantView();

function loadVariantView() {
	try {
		const stored = JSON.parse(global.localStorage.getItem(VARIANTS_KEY) || "null");
		if (stored && Array.isArray(stored.open)) return { open: new Set(stored.open), selected: stored.selected || {} };
	} catch (error) {
		// Storage off: every tree starts closed.
	}
	return { open: new Set(), selected: {} };
}

function saveVariantView() {
	try {
		global.localStorage.setItem(VARIANTS_KEY,
			JSON.stringify({ open: [...variantView.open], selected: variantView.selected }));
	} catch (error) {
		// Storage off: the trees just don't survive a reload.
	}
}

// Moves lists the viewer opened (by character); every list starts closed.
const MOVESETS_KEY = "tbt-art-board-movesets:" + global.location.pathname;
const openMovesets = loadMovesets();

function loadMovesets() {
	try {
		const stored = JSON.parse(global.localStorage.getItem(MOVESETS_KEY) || "null");
		if (Array.isArray(stored)) return new Set(stored);
	} catch (error) {
		// Storage off: every list starts closed.
	}
	return new Set();
}

function saveMovesets() {
	try {
		global.localStorage.setItem(MOVESETS_KEY, JSON.stringify([...openMovesets]));
	} catch (error) {
		// Storage off: open lists just don't survive a reload.
	}
}

let nextUpId = null;
const isOpen = (id) => (openCharacters ? openCharacters.has(id) : id === nextUpId);

function render(data, ranking) {
	stopPlayback();
	const characters = sortCharacters(data.characters, ranking);
	const evaluations = new Map(characters.map((character) =>
		[character.id, evaluateCharacter(character, probes, placeholderReasons, Sources.clips)]));
	const columns = data.columns;
	const next = characters.find((character) => ["red", "orange"].includes(evaluations.get(character.id).tier));
	nextUpId = next ? next.id : null;
	renderSummary(characters, evaluations);
	renderNextUp(next, evaluations, ranking, columns);
	renderRenames(pendingRenames(characters, probes), characters);
	renderGrid(characters, evaluations, columns, ranking, data.classes);
	Notes.decorate();
	if (Viewer.source) Viewer.draw();
}

function renderSummary(characters, evaluations) {
	const summary = document.getElementById("summary");
	summary.replaceChildren();
	for (const tier of ["red", "orange", "yellow", "green"]) {
		const count = characters.filter((character) => evaluations.get(character.id).tier === tier).length;
		const chip = element("span", `tier-chip tier-${tier}`, `${TIER_LABELS[tier]} ${count}`);
		summary.append(chip);
	}
	const goodEnough = characters.filter((character) => ["yellow", "green"].includes(evaluations.get(character.id).tier)).length;
	summary.append(element("span", "summary-alpha", `Good enough for alpha: ${goodEnough} of ${characters.length}`));
}

function renderNextUp(next, evaluations, ranking, columns) {
	const panel = document.getElementById("next-up");
	panel.replaceChildren();
	if (!next) {
		panel.append(element("span", "next-up-done", "Every character is good enough for alpha."));
		return;
	}
	const evaluation = evaluations.get(next.id);
	const rank = ranking.indexOf(next.id);
	panel.append(element("span", "next-up-label", "Next up"));
	panel.append(element("span", "next-up-name", (rank >= 0 ? `#${rank + 1} ` : "") + next.name));
	panel.append(element("span", "next-up-needs", `to reach ${TIER_LABELS[NEXT_TIER[evaluation.tier]].toLowerCase()}:`));
	const list = element("ul", "next-up-list");
	for (const requirement of evaluation.missingForNext) {
		const column = columns.find((candidate) => candidate.id === requirement.id);
		const item = element("li");
		item.append(element("span", "need-chip", column.label), element("span", "need-how", boxHint(column, next.id)));
		const placeholder = evaluation.placeholders[requirement.id];
		if (placeholder) item.append(element("span", "need-placeholder", `Placeholder in the game now: ${placeholderReasons[placeholder.path]}`));
		const unexported = evaluation.unexported[requirement.id];
		if (unexported) item.append(element("span", "need-unexported", `Drawn: just export ${unexported.file.split("/").pop()}`));
		list.append(item);
	}
	panel.append(list);
}

function columnLabel(id, columns) {
	const column = columns.find((candidate) => candidate.id === id);
	return column ? column.label : id;
}

function renderRenames(renames, characters) {
	const panel = document.getElementById("renames");
	panel.hidden = renames.length === 0;
	panel.querySelector("summary").textContent = `Renames to do (${renames.length})`;
	const list = panel.querySelector("ul");
	list.replaceChildren();
	for (const character of characters) {
		const own = renames.filter((rename) => rename.character === character.id);
		if (own.length === 0) continue;
		const group = element("li", "rename-group");
		group.append(element("strong", "", character.name));
		const items = element("ul");
		for (const rename of own) {
			const item = element("li");
			item.append(element("code", "", rename.from), element("span", "rename-arrow", " → "),
				element("code", "", rename.to), element("span", "rename-how", rename.how));
			items.append(item);
		}
		group.append(items);
		list.append(group);
	}
}

// The box key doubles as the home of column notes.
function renderBoxKey(columns) {
	const list = document.querySelector("#box-key ul");
	list.replaceChildren();
	for (const group of BOX_GROUPS) {
		for (const column of columns.filter((candidate) => candidate.tier === group.tier)) {
			const item = element("li", "box-key-item");
			item.dataset.noteTarget = `column--${column.id}`;
			item.dataset.noteLabel = `${column.label} (every character)`;
			const needed = group.tier === "extra" ? "extra" : `for ${group.tier}`;
			const text = element("span", "key-text");
			text.append(element("strong", "", column.label), element("span", "key-how", boxHint(column, null)),
				element("span", "key-fallback", `Missing: the game shows ${column.fallback}.`));
			item.append(element("span", `key-tier tier-text-${group.tier}`, needed), text);
			list.append(item);
		}
	}
}

// Every character's promotion tree, in board order: the ones with a
// promotion drawn in full (click the name to see its variants), the rest as
// a base class and a "?". Then trees for units with no character yet, with
// their notes: nothing to jump to, no art to track.
function renderClassTrees(classes, characters, designs) {
	const panel = document.getElementById("class-trees");
	const trees = characters.map((character) => ({ character, tree: unitTree(classes, character) }))
		.filter(({ tree }) => tree);
	const statuses = new Map(trees.map(({ character, tree }) => [character.id, treeStatus(tree)]));
	const counted = (status) => trees.filter(({ character }) => statuses.get(character.id) === status).length;
	panel.querySelector("summary").textContent = `Class trees: ${counted("designed")} of ${trees.length} designed`
		+ (counted("partial") ? `, ${counted("partial")} partly` : "");

	const branch = (node) => {
		const item = element("li", "tree-branch");
		const card = element("div", "class-node");
		card.append(element("span", "class-node-name", node.name));
		item.append(card);
		const children = treeChildren(node, branch);
		if (children) item.append(children);
		return item;
	};
	const treeList = ({ character, tree }, compact) => {
		const list = element("ul", compact ? "tree class-tree class-tree-compact" : "tree class-tree");
		const root = branch(tree);
		const link = element("button", "unit-link", character.name);
		link.type = "button";
		link.dataset.jump = character.id;
		link.title = `Open ${character.name}'s class variants`;
		root.querySelector(".class-node").prepend(link);
		list.append(root);
		return list;
	};

	const body = panel.querySelector(".class-trees-body");
	body.replaceChildren(element("p", "class-trees-intro",
		"Each character's promotion tree, by tier, left to right. A dashed ? is a slot not designed yet."
		+ " The trees live in data/classes/: edit them in the class tree editor (Class trees, top right)."));
	const drawn = element("div", "class-trees-drawn");
	const undesigned = element("div", "class-trees-undesigned");
	for (const each of trees) {
		const compact = statuses.get(each.character.id) === "not-designed";
		(compact ? undesigned : drawn).append(treeList(each, compact));
	}
	body.append(drawn, element("h3", "class-trees-heading", "Not designed yet"), undesigned);

	const unitless = element("div", "class-trees-drawn");
	for (const design of designs) {
		const tree = unitTree(classes, design);
		if (!tree) continue;
		const item = element("div", "class-trees-design");
		const list = element("ul", "tree class-tree");
		list.append(branch(tree));
		item.append(list);
		if (design.notes) item.append(element("p", "class-trees-notes", design.notes));
		unitless.append(item);
	}
	if (unitless.children.length) body.append(element("h3", "class-trees-heading", "No unit yet"), unitless);
}

// Opens a character's row and its class variants, and scrolls to them.
function showVariants(characterId) {
	const row = document.querySelector(`details.character[data-character="${CSS.escape(characterId)}"]`);
	if (!row) return;
	row.open = true;
	const variants = row.querySelector("details.variants");
	if (variants) variants.open = true;
	row.scrollIntoView({ block: "start" });
}

function renderGrid(characters, evaluations, columns, ranking, classes) {
	const grid = document.getElementById("grid");
	grid.replaceChildren();
	const nameCounts = new Map();
	for (const character of characters) nameCounts.set(character.name, (nameCounts.get(character.name) || 0) + 1);
	for (const character of characters) {
		const evaluation = evaluations.get(character.id);
		const section = element("details", `character tier-${evaluation.tier}`);
		section.dataset.character = character.id;
		section.open = isOpen(character.id);
		section.append(renderCharacterSummary(character, evaluation, columns, ranking, nameCounts.get(character.name) > 1));
		section.append(renderCharacterBody(character, evaluation, columns, classes, characters));
		grid.append(section);
	}
}

function renderCharacterSummary(character, evaluation, columns, ranking, nameClash) {
	const summary = element("summary", "character-summary");
	const rank = ranking.indexOf(character.id);
	summary.append(element("span", "chevron"), element("span", "grid-rank", rank >= 0 ? String(rank + 1) : "–"));

	const still = element("span", "summary-thumbnail");
	const idle = evaluation.shown.idle;
	if (idle) {
		const probeResult = probes[idle.path];
		const timing = character.clips[idle.path];
		const geometry = spriteGeometry(probeResult, 0, timing ? timing.art_bounds : null,
			global.devicePixelRatio || 1, SUMMARY_THUMBNAIL_SIZE);
		still.append(thumbnailElement(probeResult, geometry));
	}
	summary.append(still);

	const name = element("span", "grid-name");
	const label = element("span", "grid-name-text", character.name);
	if (nameClash) label.append(element("span", "grid-name-id", character.id));
	name.append(element("span", `tier-dot tier-${evaluation.tier}`), label);
	name.title = `${character.id}: ${TIER_LABELS[evaluation.tier]}`;
	name.dataset.noteTarget = `character--${character.id}`;
	name.dataset.noteLabel = character.name;
	summary.append(name, renderPips(character, evaluation, columns));

	const needs = evaluation.missingForNext.map((requirement) => columnLabel(requirement.id, columns)
		+ (evaluation.unexported[requirement.id] ? " (export)" : ""));
	const nextTier = NEXT_TIER[evaluation.tier];
	summary.append(element("span", `summary-needs tier-text-${nextTier || "green"}`,
		nextTier ? `${TIER_LABELS[nextTier]}: ${needs.join(" · ")}` : "Done"));
	return summary;
}

// One pip per box, in box order, so collapsed rows line up like a grid.
function renderPips(character, evaluation, columns, inherited = {}) {
	const pips = element("span", "pips");
	for (const group of BOX_GROUPS) {
		const cluster = element("span", "pip-group");
		for (const column of columns.filter((candidate) => candidate.tier === group.tier)) {
			const requirement = character.requirements.find((candidate) => candidate.id === column.id);
			const state = boxState(requirement, evaluation.shown[column.id], inherited[column.id],
				evaluation.placeholders[column.id], evaluation.unexported[column.id]);
			const pip = element("span", `pip pip-${state} pip-tier-${group.tier}`);
			pip.title = `${column.label}: ${STATE_WORDS[state]}`;
			cluster.append(pip);
		}
		pips.append(cluster);
	}
	return pips;
}

function renderCharacterBody(character, evaluation, columns, classes, characters) {
	const body = element("div", "character-body");
	body.append(...renderBoxGroups(character, evaluation, columns));
	// Placeholder reasons in plain view, not just in tooltips.
	for (const column of columns) {
		const placeholder = evaluation.placeholders[column.id];
		if (!placeholder) continue;
		const note = element("p", "placeholder-note");
		note.append(element("strong", "", `${column.label} is a placeholder. `),
			element("span", "", placeholderReasons[placeholder.path]));
		body.append(note);
	}
	if (character.moveset) body.append(renderMoveset(character, columns, classes, characters));
	const variants = renderVariants(character, evaluation, columns, classes);
	if (variants) body.append(variants);
	return body;
}

// The locked kit (its class's schedule), each move under the box it plays:
// what the poses are for. The boxes' needs already follow it. Collapsed by
// default: the boxes are what a visit is for.
function renderMoveset(character, columns, classes, characters) {
	const { moves, passives } = character.moveset;
	const section = element("details", "moveset");
	section.dataset.character = character.id;
	section.open = openMovesets.has(character.id);
	const className = (classes.find((entry) => entry.id === character.tree.class) || {}).name;
	const summary = element("summary", "moveset-summary");
	summary.append(element("span", "chevron"), element("span", "moveset-title", "Moves"),
		element("span", "", `${className}'s schedule: ${moves.length} moves, ${passives.length} passives`));
	section.append(summary);
	const designed = [...moves, ...passives].some((entry) => !entry.built);
	let intro = "In learning order. Bold: the starting kit."
		+ (designed ? " Dimmed: designed, not in the game yet." : "") + " Hover a name for what it does.";
	const others = sharesMoveset(characters, character).map((other) => other.name);
	if (others.length) intro += ` ${others.join(", ")} also start as ${className} and learn the same.`;
	section.append(element("p", "moveset-intro", intro));
	const list = element("dl", "moveset-list");
	for (const group of movesetGroups(character.moveset)) {
		list.append(element("dt", "", group.clip ? columnLabel(group.clip, columns) : "No clip yet"),
			movesetNames(group.moves, group.clip === "ranged" ? "Plays melee up close. " : ""));
	}
	list.append(element("dt", "", "Passives"), movesetNames(character.moveset.passives, ""));
	section.append(list);
	return section;
}

function movesetNames(entries, note) {
	const names = element("dd");
	entries.forEach((entry, index) => {
		if (index > 0) names.append(", ");
		const name = element("span", `move${entry.kit ? " move-kit" : ""}${entry.built ? "" : " move-designed"}`, entry.name);
		if (entry.special) name.append(element("span", "move-special", "spec"));
		name.title = (entry.built ? "" : "Not in the game yet. ") + note + entry.description;
		names.append(name);
	});
	return names;
}

// The boxes, grouped by the color that needs them. `inherited`: a variant's
// fallback per box (resolveBoxes of the class it promotes from).
function renderBoxGroups(character, evaluation, columns, inherited) {
	const sections = [];
	for (const group of BOX_GROUPS) {
		const groupColumns = columns.filter((column) => column.tier === group.tier);
		if (groupColumns.length === 0) continue;
		const section = element("section", "box-group");
		section.append(element("h3", `box-group-title tier-line-${group.tier}`, group.label));
		const boxes = element("div", "boxes");
		for (const column of groupColumns) {
			const box = element("div", "box");
			box.append(renderCell(character, evaluation, column, columns, inherited), element("span", "box-label", column.label));
			boxes.append(box);
		}
		section.append(boxes);
		sections.push(section);
	}
	return sections;
}

// A node's children as a tree list, or null at the top tier. A class not
// designed past gets one dashed "?" child.
function treeChildren(node, renderChild) {
	if (!node.gap && node.children.length === 0) return null;
	const list = element("ul", node.gap ? "tree-children tree-children-gap" : "tree-children");
	if (node.gap) {
		const gap = element("li", "tree-branch tree-branch-gap");
		gap.append(element("span", "tree-gap", "? not designed"));
		list.append(gap);
	}
	for (const child of node.children) list.append(renderChild(child));
	return list;
}

// The character's own promotion tree, a card per class, and the picked
// variant's boxes under it. Collapsed by default: alpha doesn't need it.
function renderVariants(character, evaluation, columns, classes) {
	const tree = unitTree(classes, character);
	if (!tree || (!tree.gap && tree.children.length === 0)) return null;
	const section = element("details", "variants");
	section.dataset.character = character.id;
	section.open = variantView.open.has(character.id);
	const classNames = new Map(classes.map((entry) => [entry.id, entry.name]));
	const variants = new Map(character.variants.map((variant) => [variant.class, {
		...variant, name: `${character.name} (${classNames.get(variant.class)})`,
		classLabel: classNames.get(variant.class), isVariant: true,
	}]));
	const evaluations = new Map(character.variants.map((variant) =>
		[variant.class, evaluateCharacter(variant, probes, placeholderReasons, Sources.clips)]));

	const summary = element("summary", "variants-summary");
	summary.append(element("span", "chevron"), element("span", "variants-title", "Class variants"));
	if (tree.children.length === 0) summary.append(element("span", "variants-none", `${tree.name}'s promotions aren't designed yet`));
	for (const [id, variant] of variants) {
		const chip = element("span", "variant-chip");
		chip.append(element("span", `tier-dot tier-${evaluations.get(id).tier}`), variant.classLabel);
		summary.append(chip);
	}
	section.append(summary);

	const stored = variantView.selected[character.id];
	const selectedId = variants.has(stored) ? stored : tree.children.length ? tree.children[0].id : null;
	let selected = null;
	const base = { ...character, classLabel: tree.name };
	const card = (art, artEvaluation, inherited, isBase) => {
		const node = element(isBase ? "div" : "button", "variant-card");
		const head = element("span", "variant-card-head");
		head.append(element("span", `tier-dot tier-${artEvaluation.tier}`), element("span", "variant-card-name", art.classLabel));
		if (isBase) {
			node.classList.add("variant-card-base");
			node.title = `${character.name} as ${art.classLabel}: the boxes above.`;
			head.append(element("span", "variant-card-count", "base"));
		} else {
			const progress = variantProgress(art, artEvaluation);
			head.append(element("span", "variant-card-count", `${progress.drawn}/${progress.total}`));
		}
		node.append(head, renderPips(art, artEvaluation, columns, inherited));
		return node;
	};
	const branch = (node, parentResolved) => {
		const item = element("li", "tree-branch");
		let resolved;
		if (node === tree) {
			resolved = resolveBoxes(base, evaluation.shown);
			item.append(card(base, evaluation, {}, true));
		} else {
			const variant = variants.get(node.id);
			const variantEvaluation = evaluations.get(node.id);
			resolved = resolveBoxes(variant, variantEvaluation.shown, parentResolved);
			const button = card(variant, variantEvaluation, parentResolved, false);
			button.type = "button";
			if (ART_KINDS[node.art]) button.title = `${character.name} as ${node.name}: ${ART_KINDS[node.art]}.`;
			if (node.id === selectedId && !selected) {
				selected = { variant, evaluation: variantEvaluation, inherited: parentResolved, art: node.art,
					baseFile: evaluation.shown.idle ? folderName(evaluation.shown.idle.path) : character.id };
				button.classList.add("selected");
			}
			button.addEventListener("click", () => {
				variantView.selected[character.id] = node.id;
				saveVariantView();
				section.replaceWith(renderVariants(character, evaluation, columns, classes));
				Notes.decorate();
			});
			item.append(button);
		}
		const children = treeChildren(node, (child) => branch(child, resolved));
		if (children) item.append(children);
		return item;
	};

	const body = element("div", "variants-body");
	const heads = element("div", "tier-heads");
	for (let tier = tree.tier; tier <= TOP_TIER; tier++) heads.append(element("span", "tier-head", `Tier ${tier}`));
	const list = element("ul", "tree variant-tree");
	list.append(branch(tree, {}));
	body.append(heads, list);
	if (selected) body.append(renderVariantPane(character, selected, columns));
	section.append(body);
	return section;
}

function renderVariantPane(character, { variant, evaluation, inherited, art, baseFile }, columns) {
	const pane = element("div", "variant-pane");
	const progress = variantProgress(variant, evaluation);
	const head = element("div", "variant-pane-head");
	head.append(element("strong", "", `${character.name} as ${variant.classLabel}`),
		element("span", "variant-pane-count", `${progress.drawn} of ${progress.total} drawn`));
	// What Lawrence makes, by the slot's `art`. Palette swaps come from the
	// recolor exporter (planned), so only a redraw is a copy of a file to
	// change: whatever the variant falls back to, usually its base.
	const from = inherited.idle;
	const ownFile = from
		? `Its own file: ${variant.id}.aseprite, a copy of ${folderName(from.candidate.path)}.aseprite to change.`
		: `Its own file: ${variant.id}.aseprite.`;
	const swap = `A palette swap: the exporter will recolor ${baseFile}.aseprite's clothes layer with ${variant.classLabel}'s colors (planned)`;
	const how = {
		palette: `${swap}, so there's nothing to draw by hand.`,
		palette_layer: `${swap}. Touch-ups go on a layer named "${variant.class}" in ${baseFile}.aseprite.`,
		redraw: `Drawn from scratch. ${ownFile}`,
	}[art] || ownFile;
	head.append(element("span", "variant-pane-how",
		how + (from ? ` Dimmed boxes show the ${from.owner.classLabel} art it falls back to.` : "")));
	const boxes = element("div", "variant-pane-boxes");
	boxes.append(...renderBoxGroups(variant, evaluation, columns, inherited));
	pane.append(head, boxes);
	return pane;
}

function thumbnailElement(probeResult, geometry) {
	const thumbnail = element("div", "thumbnail");
	thumbnail.style.backgroundImage = `url("${probeResult.url}")`;
	Object.assign(thumbnail.style, {
		width: `${geometry.width}px`,
		height: `${geometry.height}px`,
		backgroundSize: `${geometry.size[0]}px ${geometry.size[1]}px`,
		backgroundPosition: `${geometry.position[0]}px ${geometry.position[1]}px`,
	});
	thumbnail.dataset.baseX = geometry.position[0];
	return thumbnail;
}

function renderCell(character, evaluation, column, columns, inherited = {}) {
	const cell = element("div", "cell");
	cell.dataset.noteTarget = `cell--${character.id}--${column.id}`;
	cell.dataset.noteLabel = `${character.name} · ${column.label}`;
	const requirement = character.requirements.find((candidate) => candidate.id === column.id);
	const fallback = inherited[column.id];
	const placeholder = evaluation.placeholders[column.id];
	const unexported = evaluation.unexported[column.id];
	const state = boxState(requirement, evaluation.shown[column.id], fallback, placeholder, unexported);
	const shown = evaluation.shown[column.id] || placeholder;
	const how = boxHint(column, character.id);
	if (state === "not-needed") {
		cell.classList.add("cell-not-needed");
		cell.append(element("span", "cell-dash", "—"));
		cell.title = "Its moves never play this.";
		return cell;
	}
	if (state === "missing" || state === "optional") {
		cell.classList.add(`cell-${state}`);
		cell.append(element("div", "cell-empty"));
		cell.title = (state === "optional"
			? `Optional: no color needs it yet. Without it the game shows ${column.fallback}.`
			: `Missing. Until it's drawn the game shows ${column.fallback}.`) + `\nTo add it: ${how}.`;
		return cell;
	}
	if (state === "unexported") {
		const source = unexported.file.split("/").pop();
		const frames = unexported.frames === 1 ? "1 frame" : `${unexported.frames} frames`;
		cell.classList.add("cell-unexported");
		cell.append(element("div", "cell-empty", frames), element("span", "badge badge-unexported", "export"));
		cell.title = `Drawn, not exported: tag "${unexported.clip}" (${frames}) in ${source}.`
			+ `\nThe game reads only the PNG, so it doesn't count yet. Export Tags as PNGs on ${source}.`;
		return cell;
	}
	if (state === "inherited") {
		const whose = `${fallback.owner.classLabel}'s ${columnLabel(fallback.candidate.clip || column.id, columns).toLowerCase()}`;
		cell.classList.add("cell-inherited");
		cell.append(cellThumbnail(fallback.owner, column, fallback.candidate),
			element("span", "badge badge-uses", `= ${fallback.owner.classLabel}`));
		cell.title = `Missing: shows ${whose} until its own is drawn.\nTo add it: ${how}.`;
		return cell;
	}
	cell.append(cellThumbnail(character, column, shown));

	const notes = [];
	if (state === "placeholder") {
		cell.classList.add("cell-placeholder");
		cell.append(element("span", "badge badge-placeholder", "placeholder"));
		notes.push(`Placeholder: ${placeholderReasons[shown.path]}`,
			"It's in the game for now, but doesn't count toward a color.", `To replace it: ${how}.`);
	} else if (state === "stand-in") {
		const owner = columnLabel(shown.clip, columns);
		cell.classList.add("cell-stand-in");
		cell.append(element("span", "badge badge-uses", `= ${owner}`));
		notes.push(`Covered by the ${owner} clip, so it counts. Draw its own only if it should look different:`, `${how}.`);
	} else if (!shown.declared && !character.isVariant) {
		// Nothing loads variants yet, so there's nothing to wire them into.
		cell.append(element("span", "badge badge-new", "new"));
		notes.push("Drawn, not in the game yet: Claude wires it in.");
	}
	if (needsHitMarker(column, shown, character.clips[shown.path])) {
		cell.append(element("span", "badge badge-hit", "hit?"));
		notes.push(`No hit marker: the hit lands on the middle frame for now. Tag the contact frame "hit" in ${asepriteSource(shown.path).file.split("/").pop()}, then Export Tags as PNGs.`);
	}
	cell.title = [shown.path, ...notes].join("\n");
	return cell;
}

// A box's picture: line art at its portrait crop, a clip at its keyframe
// (played on hover).
function cellThumbnail(character, column, shown) {
	const probeResult = probes[shown.path];
	let geometry;
	let playback = null;
	if (column.id === "line_art") {
		geometry = lineArtGeometry(probeResult, character.crop, shown.path);
	} else {
		const timing = character.clips[shown.path];
		const frames = frameCount(probeResult);
		const bounds = column.id === "idle" && timing ? timing.art_bounds : null;
		const keyframe = keyframeIndex(column.id, timing, frames);
		geometry = spriteGeometry(probeResult, keyframe, bounds, global.devicePixelRatio || 1);
		if (frames > 1 && column.id !== "idle") playback = { frames, keyframe, durations: frameDurations(timing, frames) };
	}
	const thumbnail = thumbnailElement(probeResult, geometry);
	viewerSources.set(thumbnail, { title: `${character.name} · ${column.label}`, path: shown.path,
		timing: character.clips[shown.path], lineArt: column.id === "line_art" });
	if (column.id === "line_art") thumbnail.classList.add("thumbnail-smooth");
	if (playback) {
		thumbnail.dataset.frames = playback.frames;
		thumbnail.dataset.keyframe = playback.keyframe;
		thumbnail.dataset.frameStep = geometry.frameStep;
		thumbnail.dataset.durations = JSON.stringify(playback.durations);
	}
	return thumbnail;
}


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
// A box's picture, clicked, fills the window: a clip plays its whole canvas
// (so its placement on the canvas shows) at the biggest whole-device-pixel
// scale that fits; line art shows whole. A re-check while it's open (alt-tab
// back from Aseprite) redraws it from the fresh export.

const viewerSources = new WeakMap();  // thumbnail → {title, path, timing, lineArt}
const VIEWER_MARGIN = 24;  // CSS px between the art and the window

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
		const probeResult = probes[this.source.path];
		const stage = document.getElementById("viewer-stage");
		const label = document.getElementById("viewer-frame");
		this.sprite = null;
		if (!probeResult || !probeResult.exists) {
			stage.replaceChildren(element("p", "viewer-gone", "Not on disk any more (renamed or deleted?)."));
			label.textContent = "";
			return;
		}
		if (this.source.lineArt) {
			const image = element("img", "viewer-line-art");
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
		this.sprite = thumbnailElement(probeResult, this.geometry);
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

function wireViewer(grid) {
	const dialog = document.getElementById("viewer");
	grid.addEventListener("click", (event) => {
		if (event.target.closest(".note-button")) return;
		const cell = event.target.closest(".cell");
		const source = cell && viewerSources.get(cell.querySelector(".thumbnail"));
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


// ----------------------------------------------------------------- notes ----
// File names and shape: notes/README.md. Never required.

const Notes = {
	supported: global.ArtBoardFolders.supported,
	folder: null,
	notes: new Map(),  // file name → note
	editing: null,

	async restore() {
		if (!this.supported) return this.setStatus("unsupported");
		const { handle, granted } = await rememberedFolder("notes", "readwrite");
		if (!handle) return this.setStatus("off");
		this.folder = handle;
		if (granted) return this.open();
		this.setStatus("allow");
	},

	async connect() {
		try {
			const handle = await connectFolder("notes", this.folder, {
				mode: "readwrite",
				isRight: async (picked) => picked.name === "notes" && (await hasFile(picked, "README.md")),
				wrongFolder: "Pick the folder tools/art_dashboard/notes inside the game's repo.",
			});
			if (!handle) return;
			this.folder = handle;
			await this.open();
		} catch (error) {
			global.alert(`Notes couldn't connect: ${error.message}`);
		}
	},

	async open() {
		this.notes.clear();
		for await (const [name, entry] of this.folder.entries()) {
			if (entry.kind !== "file" || !name.endsWith(".json")) continue;
			try {
				this.notes.set(name, JSON.parse(await (await entry.getFile()).text()));
			} catch (error) {
				console.warn(`Skipping unreadable note ${name}`, error);
			}
		}
		this.setStatus("on");
		this.decorate();
	},

	setStatus(status) {
		this.status = status;
		const button = document.getElementById("notes-button");
		const labels = {
			unsupported: "Notes: off in this browser",
			off: "Turn on notes",
			allow: "Allow notes",
			on: `Notes (${this.notes.size})`,
		};
		button.textContent = labels[status];
		button.title = status === "unsupported"
			? "Notes need the File System Access API. In Brave: brave://flags/#file-system-access-api → Enabled → Relaunch."
			: status === "on" ? "Click a character, column or box's ✎ to write a note." : "Pick tools/art_dashboard/notes once.";
		document.body.classList.toggle("notes-on", status === "on");
	},

	decorate() {
		if (this.status !== "on") return;
		for (const target of document.querySelectorAll("[data-note-target]")) {
			let button = target.querySelector(":scope > .note-button");
			if (!button) {
				button = element("button", "note-button", "✎");
				button.type = "button";
				target.append(button);
			}
			const note = this.notes.get(target.dataset.noteTarget + ".json");
			button.classList.toggle("has-note", Boolean(note));
			button.title = note ? note.text || "Reply waiting" : "Write a note";
		}
	},

	edit(target) {
		const fileName = target.dataset.noteTarget + ".json";
		const note = this.notes.get(fileName) || { replies: [] };
		this.editing = { fileName, target: parseTarget(target.dataset.noteTarget), note };
		document.getElementById("note-title").textContent = `Note: ${target.dataset.noteLabel}`;
		document.getElementById("note-text").value = note.text || "";
		const replies = document.getElementById("note-replies");
		replies.replaceChildren();
		for (const reply of note.replies || []) {
			const item = element("div", "note-reply");
			item.append(element("strong", "", `${reply.author}: `), element("span", "", reply.text));
			replies.append(item);
		}
		const dialog = document.getElementById("note-dialog");
		dialog.returnValue = "";  // Esc keeps the old value, which would re-save
		dialog.showModal();
	},

	async save(text) {
		const { fileName, target, note } = this.editing;
		const trimmed = text.trim();
		if (!trimmed && !(note.replies || []).length) {
			await this.folder.removeEntry(fileName).catch(() => {});
			this.notes.delete(fileName);
		} else {
			const updated = { target, text: trimmed, updated: new Date().toISOString(), replies: note.replies || [] };
			const file = await (await this.folder.getFileHandle(fileName, { create: true })).createWritable();
			await file.write(JSON.stringify(updated, null, "\t") + "\n");
			await file.close();
			this.notes.set(fileName, updated);
		}
		this.setStatus("on");
		this.decorate();
	},
};

function parseTarget(key) {
	const [kind, first, second] = key.split("--");
	if (kind === "cell") return { kind, character: first, column: second };
	if (kind === "character") return { kind, character: first };
	if (kind === "column") return { kind, column: first };
	return { kind: "board" };
}

// ------------------------------------------------------------------ start ----

function formatTime(timestamp) {
	return new Date(timestamp).toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" });
}

async function start() {
	const data = global.ART_DASHBOARD_DATA;
	const ranking = global.ART_DASHBOARD_RANKING || [];
	placeholderReasons = global.ART_DASHBOARD_PLACEHOLDERS || {};
	const status = document.getElementById("status");
	if (!data) {
		status.textContent = "game_data.js didn't load. Is this page inside the game's repo?";
		return;
	}
	renderBoxKey(data.columns);
	renderClassTrees(data.classes, sortCharacters(data.characters, ranking), data.designs || []);
	const cachedAt = loadCache();
	if (cachedAt) {
		render(data, ranking);
		status.textContent = `Last check ${formatTime(cachedAt)} · checking files…`;
	} else {
		status.textContent = "Checking files…";
	}
	document.body.classList.add("checking");

	const refresh = async (fullReload) => {
		document.body.classList.add("checking");
		const [elapsed, readSources] = await Promise.all([checkFiles(data, { fullReload }), Sources.read()]);
		render(data, ranking);
		saveCache();
		document.body.classList.remove("checking");
		const sourcesNote = readSources || !Sources.supported ? ""
			: Sources.folder ? " · .aseprite files not re-read: Scan now" : " · Scan now once to see tags not exported yet";
		status.textContent = `Checked ${formatTime(Date.now())} (${Math.round(elapsed)} ms)${sourcesNote}`;
	};
	const scanButton = document.getElementById("scan-button");
	scanButton.title = "Re-checks every file now." + (Sources.supported
		? " The first time, pick art/sprites/characters, so boxes show tags drawn in Aseprite but not exported yet."
		: " Reading .aseprite files needs the File System Access API (Brave: brave://flags/#file-system-access-api).");
	scanButton.addEventListener("click", async () => {
		await Sources.connect();
		await refresh(true);
	});
	await Sources.restore();
	await refresh(true);
	global.addEventListener("focus", () => refresh(false));

	const grid = document.getElementById("grid");
	grid.addEventListener("mouseover", (event) => {
		const thumbnail = event.target.closest(".thumbnail[data-frames]");
		if (thumbnail && (!playing || playing.thumbnail !== thumbnail)) startPlayback(thumbnail);
	});
	grid.addEventListener("mouseout", (event) => {
		if (playing && !playing.thumbnail.contains(event.relatedTarget)) stopPlayback();
	});
	wireViewer(grid);
	// toggle doesn't bubble. Renders set `open` too; only a change the viewer
	// made differs from isOpen, and only those are remembered.
	grid.addEventListener("toggle", (event) => {
		const section = event.target;
		if (section.matches && section.matches("details.variants")) {
			variantView.open[section.open ? "add" : "delete"](section.dataset.character);
			saveVariantView();
			return;
		}
		if (section.matches && section.matches("details.moveset")) {
			openMovesets[section.open ? "add" : "delete"](section.dataset.character);
			saveMovesets();
			return;
		}
		if (!section.matches || !section.matches("details.character")) return;
		const id = section.dataset.character;
		if (section.open === isOpen(id)) return;
		if (!openCharacters) openCharacters = new Set(nextUpId ? [nextUpId] : []);
		if (section.open) openCharacters.add(id);
		else openCharacters.delete(id);
		saveOpen();
	}, true);
	const setAllOpen = (open) => {
		openCharacters = new Set(open ? data.characters.map((character) => character.id) : []);
		saveOpen();
		for (const section of grid.querySelectorAll("details.character")) section.open = open;
	};
	document.getElementById("open-all").addEventListener("click", () => setAllOpen(true));
	document.getElementById("close-all").addEventListener("click", () => setAllOpen(false));
	document.addEventListener("click", (event) => {
		const jump = event.target.closest("[data-jump]");
		if (jump) showVariants(jump.dataset.jump);
		const noteButton = event.target.closest(".note-button");
		if (!noteButton) return;
		event.preventDefault();  // inside a <summary> the click would also open/close the row
		Notes.edit(noteButton.closest("[data-note-target]"));
	});
	document.getElementById("notes-button").addEventListener("click", () => {
		if (Notes.status === "unsupported") global.alert(document.getElementById("notes-button").title);
		else if (Notes.status === "on") Notes.edit(document.getElementById("board-title"));
		else Notes.connect();
	});
	document.getElementById("note-dialog").addEventListener("close", (event) => {
		if (event.target.returnValue === "save") Notes.save(document.getElementById("note-text").value);
		if (event.target.returnValue === "delete") Notes.save("");
	});
	await Notes.restore();
}

start();

})(typeof window !== "undefined" ? window : globalThis);
