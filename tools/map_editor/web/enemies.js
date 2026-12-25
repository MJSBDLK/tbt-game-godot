// The Enemies layer: the dials of the mission's encounter plan, the readout
// of what the squad will meet, and hand edits on the board (click an enemy
// to edit it, drag to move it, click empty ground to add one).
//
// All the thinking is core/encounter.js; this file turns clicks into its
// calls and each call into one undo step (app.commit). A dial regenerates
// the unpinned enemies at once, so the board IS the preview.
"use strict";

(function (ns) {

const { Encounter, MapScene, TerrainRules, Project, Io, Dom } = ns;
const { element, unitThumbnail } = Dom;
const { keyOf, cellOf } = MapScene;

const ORDER_WORDS = {
	charge: "Charge: comes at the squad from turn 1",
	hold: "Hold: waits until someone steps in its reach",
	guard: "Guard: stays beside the one it guards",
};
const STRENGTH_WORDS = { "-2": "much weaker", "-1": "weaker", 0: "even", 1: "stronger", 2: "much stronger" };

let app = null;
let panel = null;
// A slider is mid-drag: refresh the numbers around it, never rebuild it.
let adjusting = false;
let live = {};
let warnings = [];
let lastCharacter = "";
let drag = null;

const mission = () => app.state.project.manifest[Project.manifestKey(app.state.scene.path)] || null;
const storedPlan = () => (mission() || {}).encounter || null;
const workingPlan = () => {
	const { project, scene } = app.state;
	return storedPlan() ? Encounter.normalize(storedPlan(), project) : Encounter.defaultPlan(project, scene);
};
const enemies = () => Encounter.current(app.state.project, app.state.scene);
const enemyAt = ([x, y]) => enemies().find((enemy) => enemy.x === x && enemy.y === y) || null;
const nameOf = (id) => (app.state.project.characters.find((character) => character.id === id) || { name: id || "Random" }).name;
const signed = (value) => (value > 0 ? `+${value}` : value < 0 ? `−${Math.abs(value)}` : "0");

function attach(hooks) {
	app = hooks;
}

// Every character's map sprite, fetched behind the first paint.
async function opened(state) {
	const sprites = state.project.characters.map((character) => character.sprite).filter(Boolean);
	if (sprites.every((path) => state.project.textures.has(path))) return;
	Io.loadTextures(state.project.io, sprites, state.project.textures).then(() => {
		app.view.redraw();
		if (state.layer === "enemies" && panel) render(panel, state);
	});
}

// After anything changed: which enemies are pinned, where the selected one
// can walk this turn, and the panel if it's showing.
function sync(state) {
	const plan = storedPlan();
	state.pinnedEnemies = plan ? new Set((plan.pinned || []).map(([x, y]) => keyOf(x, -y))) : null;
	const selected = state.selectedEnemy ? enemyAt(cellOf(state.selectedEnemy)) : null;
	if (!selected) state.selectedEnemy = null;
	state.enemyReach = null;
	if (selected && state.layer === "enemies") {
		const { project, scene } = state;
		const character = project.characters.find((candidate) => candidate.id === selected.character);
		const costs = TerrainRules.travelCosts(state.grid, project.rules, TerrainRules.playArea(scene, project.tileset),
			character ? character.type : "", [state.selectedEnemy]);
		const move = character ? character.move : project.squadMove;
		state.enemyReach = [...costs.entries()].filter(([, cost]) => cost <= move).map(([key]) => cellOf(key));
	}
	if (state.layer !== "enemies" || !panel) return;
	if (adjusting) refreshNumbers();
	else render(panel, state);
}

// ------------------------------------------------------------ the plan ----

// Regenerate from the plan with `patch` on top. `dial` names the control,
// so one drag of a slider is one undo step.
function changePlan(patch, dial) {
	const { project, scene } = app.state;
	const plan = Encounter.normalize({ ...workingPlan(), ...patch }, project);
	const result = Encounter.generate(project, scene, plan);
	warnings = result.warnings;
	const step = Encounter.write(project, scene, result.enemies, plan);
	app.commit(step.changes, step.lineup, dial ? `encounter:${dial}` : "");
}

// One hand edit (Encounter.place / move / remove), as one undo step.
function handEdit(run) {
	try {
		const step = run(app.state.project, app.state.scene);
		warnings = [];
		app.commit(step.changes, step.lineup);
		return true;
	} catch (error) {
		app.setStatus(error.message, true);
		return false;
	}
}

function describe(plan) {
	const list = enemies();
	const summary = Encounter.summary(app.state.project, app.state.scene, list);
	const whole = Math.round(plan.strength);
	const word = plan.strength === whole ? STRENGTH_WORDS[whole] : `${STRENGTH_WORDS[Math.floor(plan.strength)]} to ${STRENGTH_WORDS[Math.ceil(plan.strength)]}`;
	return {
		count: `${plan.count}`,
		groups: `${plan.groups}`,
		strength: summary.levels ? `${word} (${signed(Math.round(summary.levels.average * 10) / 10)} lv)` : word,
		aggression: `${summary.orders.charge} charge, ${summary.orders.hold + summary.orders.guard} wait`,
		distance: summary.firstContact !== null ? `contact turn ${summary.firstContact}` : plan.distance <= 0.25 ? "close" : plan.distance >= 0.75 ? "far" : "mid-map",
		summary,
	};
}

function refreshNumbers() {
	const text = describe(workingPlan());
	for (const [dial, node] of Object.entries(live.values || {})) node.textContent = text[dial];
	if (live.readout) live.readout.replaceChildren(...readout(text.summary));
}

function dial(plan, text, id, label, title, minimum, maximum, step) {
	const value = element("span", { class: "value", text: text[id] });
	live.values[id] = value;
	const input = element("input", {
		id: `dial-${id}`, type: "range", min: minimum, max: maximum, step, value: plan[id], title,
		oninput: (event) => {
			adjusting = true;
			changePlan({ [id]: Number(event.target.value) }, id);
		},
		onchange: () => {
			adjusting = false;
			render(panel, app.state);
		},
	});
	return element("label", { class: "dial", title }, [element("span", { class: "name", text: label }), input, value]);
}

function rosterEditor(plan) {
	const { project } = app.state;
	const setWeight = (id, weight) => {
		const roster = { ...plan.roster };
		if (weight > 0) roster[id] = weight;
		else delete roster[id];
		changePlan({ roster });
	};
	const chips = Object.entries(plan.roster).map(([id, weight]) => element("div", { class: "chip", title: `${nameOf(id)}: ${weight} share(s) of the enemy` }, [
		unitThumbnail(project, id, 24),
		element("span", { class: "who", text: nameOf(id) }),
		element("button", { type: "button", text: "−", title: weight === 1 ? "Drop from the roster" : "Fewer", onclick: () => setWeight(id, weight - 1) }),
		element("span", { class: "weight", text: `×${weight}` }),
		element("button", { type: "button", text: "+", title: "More", disabled: weight >= 9, onclick: () => setWeight(id, weight + 1) }),
	]));
	// The game's own enemy pool first: those are the ones built to be fought.
	const others = project.characters.filter((character) => !(character.id in plan.roster))
		.sort((left, right) => (right.id in project.enemyPool) - (left.id in project.enemyPool) || left.name.localeCompare(right.name));
	const add = element("select", {
		id: "roster-add", title: "Add a character to the roster",
		onchange: (event) => event.target.value && setWeight(event.target.value, 1),
	}, [element("option", { value: "", text: "Add to the roster…" }), ...others.map((character) => element("option", { value: character.id, text: `${character.name} (${character.type})` }))]);
	return element("div", { class: "roster" }, [...chips, add]);
}

function leaderEditor(plan) {
	const { project } = app.state;
	return element("div", { class: "leader" }, [
		element("label", {}, ["Leader", element("select", {
			id: "leader-select", title: "One enemy who holds the back of the deepest group, a rank above the rest",
			onchange: (event) => changePlan({ leader: event.target.value }),
		}, [element("option", { value: "", text: "None" }), ...project.characters.map((character) =>
			element("option", { value: character.id, selected: character.id === plan.leader, text: character.name }))])]),
		element("label", {}, ["Guards", element("input", {
			id: "guards-input", type: "number", min: 0, max: 6, value: plan.guards, disabled: !plan.leader,
			title: "Enemies ordered to stay beside the leader",
			onchange: (event) => changePlan({ guards: Number(event.target.value) }),
		})]),
	]);
}

function readout(summary) {
	const rows = summary.lines.map((line) => element("li", { text: line }));
	if (summary.arrivals.length > 0) {
		const most = Math.max(...summary.arrivals.map((arrival) => arrival.count));
		const lastTurn = summary.arrivals[summary.arrivals.length - 1].turn;
		const bars = [];
		for (let turn = 1; turn <= lastTurn; turn++) {
			const count = (summary.arrivals.find((arrival) => arrival.turn === turn) || { count: 0 }).count;
			bars.push(element("div", { class: "arrival", title: `Enemy turn ${turn}: ${count} can strike a squad that hasn't moved` }, [
				element("div", { class: "bar", style: `height: ${Math.round((count / most) * 28)}px` }),
				element("span", { text: String(turn) }),
			]));
		}
		rows.push(element("li", { class: "arrivals" }, [element("span", { class: "caption", text: "Chargers arriving, by enemy turn" }), element("div", { class: "bars" }, bars)]));
	}
	for (const warning of warnings) rows.push(element("li", { class: "warning", text: warning }));
	return rows;
}

// ---------------------------------------------------- the selected enemy ----

function enemyCard(enemy) {
	const { project, scene } = app.state;
	const at = [enemy.x, enemy.y];
	const set = (fields) => handEdit(() => Encounter.place(project, scene, at, fields));
	const wards = [...new Set(enemies().filter((other) => other !== enemy && other.character).map((other) => other.character))];
	const option = (value, text, selected) => element("option", { value, text, selected });
	const levels = (range) => (range.low === range.high ? signed(range.low) : `${signed(range.low)} to ${signed(range.high)}`);
	return element("div", { class: "enemy-card" }, [
		element("div", { class: "head" }, [
			unitThumbnail(project, enemy.character, 32),
			element("div", { class: "title" }, [element("b", { text: nameOf(enemy.character) }), element("div", { text: `at (${enemy.x}, ${-enemy.y})` })]),
			element("button", { type: "button", text: "Remove", title: "Remove this enemy (or right-click it)", onclick: () => handEdit(() => Encounter.remove(project, scene, at)) }),
		]),
		element("label", {}, ["Who", element("select", {
			id: "enemy-who",
			onchange: (event) => {
				lastCharacter = event.target.value;
				set({ character: event.target.value });
			},
		}, [option("", "Random (the game's pool)", !enemy.character), ...project.characters.map((character) =>
			option(character.id, `${character.name} (${character.type}, move ${character.move})`, character.id === enemy.character))])]),
		element("label", {}, ["Order", element("select", {
			id: "enemy-order", disabled: !enemy.character, title: enemy.character ? "" : "A random enemy always charges",
			onchange: (event) => set(event.target.value === "guard" ? { order: "guard", guard: enemy.guard || wards[0] } : { order: event.target.value }),
		}, Encounter.ORDERS.map((order) => element("option", { value: order, text: ORDER_WORDS[order], selected: order === enemy.order, disabled: order === "guard" && wards.length === 0 })))]),
		enemy.order === "guard" ? element("label", {}, ["Guards whom", element("select", {
			id: "enemy-ward", onchange: (event) => set({ guard: event.target.value }),
		}, wards.map((id) => option(id, nameOf(id), id === enemy.guard)))]) : null,
		element("label", {}, ["Level", element("select", {
			id: "enemy-bucket", onchange: (event) => set({ bucket: event.target.value }),
		}, ["", ...Encounter.BUCKETS].map((bucket) => {
			return option(bucket, `${bucket || "Any"}  (${levels(Encounter.levelOffsets(project, bucket))})`, bucket === (enemy.bucket || ""));
		}))]),
		element("p", { class: "hint", text: "Levels are counted from the squad's median. The tint on the board is where it can walk in one turn." }),
		storedPlan() ? element("label", { class: "toggle" }, [element("input", {
			id: "enemy-pinned", type: "checkbox", checked: enemy.pinned,
			onchange: (event) => set({ pinned: event.target.checked }),
		}), "Pinned: re-rolls and dials leave it alone"]) : null,
	]);
}

// -------------------------------------------------------------- panel ----

function render(target, state) {
	panel = target;
	const focused = document.activeElement && panel.contains(document.activeElement) ? document.activeElement.id : "";
	const { project, scene } = state;
	const plan = workingPlan();
	const text = describe(plan);
	const list = enemies();
	const pinned = list.filter((enemy) => enemy.pinned).length;
	const selected = state.selectedEnemy ? enemyAt(cellOf(state.selectedEnemy)) : null;
	live = { values: {}, readout: element("ul", { class: "readout" }, readout(text.summary)) };

	const presets = element("div", { class: "presets" }, Object.entries(Encounter.PRESETS).map(([id, preset]) => {
		const preview = Encounter.withPreset(plan, id, project, scene);
		const active = Boolean(storedPlan()) && ["count", "strength", "aggression"].every((field) => preview[field] === plan[field]);
		return element("button", {
			type: "button", class: active ? "active" : "", text: preset.label,
			title: `${preview.count} enemies, levels ${STRENGTH_WORDS[Math.round(preset.strength)]}, ${Math.round(preset.aggression * 100)}% charging`,
			onclick: () => changePlan(preview),
		});
	}));

	const pinNote = !storedPlan() && list.length > 0
		? `The ${list.length} already here were placed by hand: they stay put, and the dials add to them.`
		: pinned > 0 ? `${pinned} pinned (the yellow marks): the dials leave them alone.` : "";

	panel.replaceChildren(...[
		selected ? enemyCard(selected) : null,
		presets,
		element("div", { class: "dials" }, [
			dial(plan, text, "count", "Enemies", "How many in all, pinned ones included", Math.max(pinned, 0), 24, 1),
			dial(plan, text, "groups", "Groups", "How many clusters they stand in", 1, 6, 1),
			dial(plan, text, "strength", "Strength", "Their levels against the squad's", -2, 2, 0.5),
			dial(plan, text, "aggression", "Aggression", "How many charge from turn 1; the rest hold until the squad steps in reach", 0, 1, 0.05),
			dial(plan, text, "distance", "Distance", "How far from the squad they start", 0, 1, 0.05),
		]),
		element("h3", { text: "Roster" }),
		rosterEditor(plan),
		leaderEditor(plan),
		element("div", { class: "reroll" }, [
			element("button", { type: "button", class: "primary", text: "Re-roll", title: "Another arrangement of the same plan", onclick: () => changePlan({ seed: Math.floor(Math.random() * 1000000) }) }),
			element("span", { class: "seed", text: `seed ${plan.seed}` }),
			pinned > 0 ? element("button", { type: "button", text: "Unpin all", title: "Hand every enemy over to the dials", onclick: () => changePlan({ pinned: [] }) }) : null,
		]),
		pinNote ? element("p", { class: "hint", text: pinNote }) : null,
		element("h3", { text: "What the squad meets" }),
		live.readout,
		element("p", { class: "legend", text: "▶ charge   ■ hold   ◆ guard" }),
	].filter(Boolean));
	if (focused && document.getElementById(focused)) document.getElementById(focused).focus();
}

// -------------------------------------------------------------- board ----

function down(cell, event) {
	const { state } = app;
	const { project, scene } = state;
	const enemy = enemyAt(cell);
	if (event.button === 2) {
		if (enemy) handEdit(() => Encounter.remove(project, scene, cell));
		return;
	}
	if (enemy) {
		state.selectedEnemy = keyOf(...cell);
		if (enemy.character) lastCharacter = enemy.character;
		drag = { from: cell };
	} else if (Encounter.canStand(project, scene, ...cell)) {
		const character = lastCharacter || Object.keys(workingPlan().roster)[0] || Object.keys(project.enemyPool)[0] || "";
		if (handEdit(() => Encounter.place(project, scene, cell, { character }))) state.selectedEnemy = keyOf(...cell);
	} else state.selectedEnemy = null;
	sync(state);
	app.view.redraw();
}

function move(cell) {
	if (!drag) return;
	const { state } = app;
	const moved = cell[0] !== drag.from[0] || cell[1] !== drag.from[1];
	const allowed = !enemyAt(cell) && Encounter.canStand(state.project, state.scene, ...cell);
	state.preview = moved ? { cells: [cell], brush: null, erase: !allowed } : null;
	app.view.redraw();
}

function up(cell) {
	if (!drag) return;
	const { state } = app;
	const from = drag.from;
	drag = null;
	state.preview = null;
	if (cell[0] !== from[0] || cell[1] !== from[1]) {
		if (!enemyAt(cell) && Encounter.canStand(state.project, state.scene, ...cell)
			&& handEdit(() => Encounter.move(state.project, state.scene, from, cell))) {
			state.selectedEnemy = keyOf(...cell);
			sync(state);
		}
	}
	app.view.redraw();
}

ns.EnemyPanel = { attach, opened, sync, render, down, move, up };

})(globalThis.MapEditor = globalThis.MapEditor || {});
