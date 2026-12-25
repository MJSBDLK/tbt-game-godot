// Enemy placement by dial instead of by hand. A PLAN is a handful of numbers
// (how many, in how many groups, how strong, how eager, how far away, drawn
// from which roster); generate() turns a plan into enemies on a map, and
// summary() says in facts what the squad will meet.
//
// The game keeps an enemy in two places, and write() keeps them in step:
//   - an Enemy stamp on the map's spawn layer: where, and the level bucket
//     (CampaignManager.enemy_level_for);
//   - an entry in the mission manifest's "enemies": who, and the order
//     (MissionCatalog.lineup_for; EnemyAI.within_orders).
// The plan itself is stored beside the lineup as the mission's "encounter",
// a key the game never reads, so a map reopens with its dials where they were.
//
// Two promises the dials depend on:
//   - Same plan, same map → same enemies. Nothing here draws from a running
//     random stream: every "random" choice is noise(seed, what it's for).
//   - A small change is a small change. Enemies are dealt in a fixed order,
//     so one more enemy adds one and moves nobody; more aggression flips
//     holders to chargers one at a time, the nearest group first.
// Pinned enemies (placed or edited by hand) are never touched by a re-roll.
"use strict";

(function (ns) {

const { MapScene, TerrainRules, Tileset, Ops, Project } = ns;
const { keyOf } = MapScene;

// The spawn stamps' level buckets, weakest first. A plan deals the first
// five; the last two are for a leader, or a hand edit.
const BUCKETS = ["VeryLow", "Low", "Normal", "High", "VeryHigh", "Miniboss", "Boss"];
const ORDERS = ["charge", "hold", "guard"];
// Movement points from the nearest deploy slot inside which nothing is
// placed: a squad member's own first move.
const SAFE_GAP = 4;
const GOLDEN_STEP = 0.6180339887498949;
const SILVER_STEP = 0.41421356237309515;

// The presets size the enemy against the deploy slots; everything else on
// the plan (roster, seed, leader, pins) is left as it is.
const PRESETS = {
	easy: { label: "Easy", perSlot: 1, strength: -1, aggression: 0.3 },
	normal: { label: "Normal", perSlot: 1.5, strength: 0, aggression: 0.5 },
	hard: { label: "Hard", perSlot: 2, strength: 0.5, aggression: 0.7 },
	brutal: { label: "Brutal", perSlot: 2.5, strength: 1.5, aggression: 0.9 },
};

// A number in [0, 1) from the seed and what the number is for.
function noise(seed, ...purpose) {
	let state = (seed | 0) ^ 0x9e3779b9;
	for (const value of purpose) {
		state = Math.imul(state ^ (value | 0), 0x85ebca6b);
		state ^= state >>> 13;
		state = Math.imul(state, 0xc2b2ae35);
		state ^= state >>> 16;
	}
	return (state >>> 0) / 4294967296;
}

const fraction = (value) => value - Math.floor(value);
const clamp = (value, low, high) => Math.min(high, Math.max(low, value));
const missionOf = (project, scene) => project.manifest[Project.manifestKey(scene.path)] || null;

// The enemies on the map now, lineup order first:
//   [{x, y, character, order, guard, bucket, pinned}]
// x, y are tilemap cells. `character` is "" for a stamp the lineup doesn't
// name (the game fills it from its random pool); `bucket` is "" for the
// plain Enemy stamp. Without a plan every enemy is hand-placed, so pinned.
function current(project, scene) {
	const mission = missionOf(project, scene);
	const plan = mission && mission.encounter;
	const pinned = plan ? new Set((plan.pinned || []).map(([x, y]) => keyOf(x, -y))) : null;
	const stamps = new Map(TerrainRules.spawns(scene, project.tileset).enemies.map((spawn) => [keyOf(spawn.x, spawn.y), spawn]));
	const enemies = [];
	const add = (spawn, entry) => enemies.push({
		x: spawn.x, y: spawn.y,
		character: entry ? String(entry.character || "") : "",
		order: entry && ORDERS.includes(entry.order) ? entry.order : "charge",
		guard: entry && entry.guard ? String(entry.guard) : "",
		bucket: spawn.difficulty || "",
		pinned: pinned ? pinned.has(keyOf(spawn.x, spawn.y)) : true,
	});
	for (const entry of (mission && mission.enemies) || []) {
		if (!Array.isArray(entry.at)) continue;
		const key = keyOf(entry.at[0], -entry.at[1]);
		if (!stamps.has(key)) continue;
		add(stamps.get(key), entry);
		stamps.delete(key);
	}
	for (const spawn of stamps.values()) add(spawn, null);
	return enemies;
}

// A plan with every field present and in range.
function normalize(plan, project) {
	const known = new Set(project.characters.map((character) => character.id));
	const roster = {};
	for (const [id, weight] of Object.entries(plan.roster || {})) {
		if (known.has(id) && Number(weight) > 0) roster[id] = clamp(Math.round(Number(weight)), 1, 9);
	}
	const number = (value, fallback) => (Number.isFinite(Number(value)) ? Number(value) : fallback);
	return {
		seed: Math.abs(Math.round(number(plan.seed, 1))) % 1000000,
		count: clamp(Math.round(number(plan.count, 6)), 0, 60),
		groups: clamp(Math.round(number(plan.groups, 2)), 1, 6),
		strength: clamp(Math.round(number(plan.strength, 0) * 2) / 2, -2, 2),
		aggression: clamp(Math.round(number(plan.aggression, 0.5) * 20) / 20, 0, 1),
		distance: clamp(Math.round(number(plan.distance, 0.5) * 20) / 20, 0, 1),
		roster,
		leader: known.has(plan.leader) ? plan.leader : "",
		guards: clamp(Math.round(number(plan.guards, 0)), 0, 6),
		pinned: (plan.pinned || []).filter((at) => Array.isArray(at) && at.length === 2).map(([x, y]) => [x, y]),
	};
}

// Where a map with no plan starts: the game's own random pool as the
// roster, and whoever is on the map already kept, pinned.
function defaultPlan(project, scene) {
	const enemies = current(project, scene);
	const slots = TerrainRules.spawns(scene, project.tileset).players.length;
	const count = Math.max(enemies.length, Math.round(slots * PRESETS.normal.perSlot));
	return normalize({
		seed: 1, count, groups: count >= 9 ? 3 : 2, strength: 0, aggression: 0.5, distance: 0.5,
		roster: project.enemyPool, leader: "", guards: 0,
		pinned: enemies.map((enemy) => MapScene.gridOf(enemy.x, enemy.y)),
	}, project);
}

function withPreset(plan, presetId, project, scene) {
	const preset = PRESETS[presetId];
	if (!preset) throw new Error(`No preset "${presetId}" (${Object.keys(PRESETS).join(", ")})`);
	const slots = Math.max(1, TerrainRules.spawns(scene, project.tileset).players.length);
	const count = Math.max(plan.pinned.length, Math.round(slots * preset.perSlot));
	return normalize({ ...plan, count, groups: count >= 9 ? 3 : 2, strength: preset.strength, aggression: preset.aggression }, project);
}

// The enemies a plan puts on a map: the pinned ones as they stand, then the
// dealt ones, {enemies, groups, warnings}. `groups` are the cells the groups
// gather around, nearest the squad first. Nothing is written.
function generate(project, scene, rawPlan) {
	const plan = normalize(rawPlan, project);
	const { tileset, rules } = project;
	const { seed } = plan;
	const grid = TerrainRules.grid(scene, tileset, rules);
	const area = TerrainRules.playArea(scene, tileset);
	const players = TerrainRules.spawns(scene, tileset).players;
	const pinnedKeys = new Set(plan.pinned.map(([x, y]) => keyOf(x, -y)));
	const kept = current(project, scene).filter((enemy) => pinnedKeys.has(keyOf(enemy.x, enemy.y))).map((enemy) => ({ ...enemy, pinned: true }));
	const result = { enemies: kept, groups: [], warnings: [] };
	let toPlace = Math.max(0, plan.count - kept.length);
	if (toPlace === 0) return result;
	if (players.length === 0) {
		result.warnings.push("Paint the player spawns first: enemies are placed by how far they stand from the squad");
		return result;
	}

	// Where an enemy may stand: ground the squad can walk to, outside the
	// safe gap, with no other stamp on it.
	const depth = TerrainRules.travelCosts(grid, rules, area, "", players.map((spawn) => keyOf(spawn.x, spawn.y)));
	const taken = new Set(kept.map((enemy) => keyOf(enemy.x, enemy.y)));
	for (const piece of TerrainRules.pieces(scene, "spawn", tileset)) {
		if (!piece.tile || piece.tile.spawnFaction !== "Enemy") taken.add(piece.key);
	}
	const open = [];
	for (const [key, cost] of depth) {
		if (cost < SAFE_GAP || taken.has(key)) continue;
		const cell = grid.get(key);
		open.push({ key, x: cell.x, y: cell.y, depth: cost, terrain: cell.terrain });
	}
	open.sort((left, right) => left.y - right.y || left.x - right.x);
	if (open.length === 0) {
		result.warnings.push("No room for enemies: every cell the squad can reach is within its first move");
		return result;
	}
	const free = new Set(open.map((cell) => cell.key));

	// The groups gather in a band of the map, by distance from the squad:
	// the `distance` dial slides the band from the squad's doorstep to the far
	// end. Each group takes its own depth in the band, apart from the others,
	// somewhere with room around it.
	const nearest = Math.min(...open.map((cell) => cell.depth));
	const span = Math.max(...open.map((cell) => cell.depth)) - nearest || 1;
	const bandLow = nearest + plan.distance * 0.6 * span;
	const bandHigh = bandLow + 0.4 * span;
	const diagonal = Math.hypot(area.maxX - area.minX + 1, area.maxY - area.minY + 1);
	const roomAround = (cell) => {
		let room = 0;
		for (let dy = -2; dy <= 2; dy++) {
			for (let dx = Math.abs(dy) - 2; dx <= 2 - Math.abs(dy); dx++) if (free.has(keyOf(cell.x + dx, cell.y + dy))) room++;
		}
		return room / 13;
	};
	const groupCount = Math.min(plan.groups, toPlace);
	const centres = [];
	for (let group = 0; group < groupCount; group++) {
		const target = bandLow + ((group + 0.5) / groupCount) * (bandHigh - bandLow);
		let best = null;
		let bestScore = -Infinity;
		for (const cell of open) {
			const apart = centres.length === 0 ? 0.5
				: Math.min(0.5, Math.min(...centres.map((centre) => Math.hypot(centre.x - cell.x, centre.y - cell.y))) / diagonal);
			const score = -3 * Math.abs(cell.depth - target) / span + 2 * apart + 0.5 * roomAround(cell) + 0.6 * noise(seed, cell.x, cell.y, 1);
			if (score > bestScore) {
				best = cell;
				bestScore = score;
			}
		}
		centres.push(best);
	}
	centres.sort((left, right) => left.depth - right.depth);
	result.groups = centres.map((centre) => ({ x: centre.x, y: centre.y }));
	const walkFrom = centres.map((centre) => TerrainRules.travelCosts(grid, rules, area, "", [centre.key]));
	const members = centres.map(() => 0);
	const deepest = centres.length - 1;

	const typeOf = (id) => (project.characters.find((character) => character.id === id) || { type: "" }).type;
	// The best free cell by `score` (lowest wins) that `character` can stand on.
	const claim = (character, score) => {
		let best = null;
		let bestScore = Infinity;
		for (const cell of open) {
			if (!free.has(cell.key) || !rules.walkable(cell.terrain, typeOf(character))) continue;
			const cellScore = score(cell);
			if (cellScore < bestScore) {
				best = cell;
				bestScore = cellScore;
			}
		}
		if (best) free.delete(best.key);
		return best;
	};

	// Who comes next: always the roster entry furthest behind its share, so
	// any number of enemies is in proportion and one more never reshuffles.
	const leaderId = plan.leader;
	let roster = Object.entries(plan.roster).filter(([id]) => id !== leaderId);
	if (roster.length === 0) {
		roster = Object.entries(project.enemyPool).filter(([id]) => id !== leaderId);
		result.warnings.push("The roster is empty: drawing from the game's random pool");
	}
	const totalWeight = roster.reduce((sum, [, weight]) => sum + weight, 0);
	const dealt = roster.map(() => 0);
	let dealtTotal = 0;
	const nextCharacter = () => {
		dealtTotal++;
		let pick = 0;
		let behind = -Infinity;
		roster.forEach(([, weight], index) => {
			const deficit = (weight / totalWeight) * dealtTotal - dealt[index] + 0.05 * noise(seed, index, 5);
			if (deficit > behind) {
				pick = index;
				behind = deficit;
			}
		});
		dealt[pick]++;
		return roster[pick][0];
	};
	// Levels spread a bucket either side of `strength`, and lean harder the
	// deeper the group stands.
	const bucketFor = (group, member) => {
		const lean = centres.length > 1 ? group / (centres.length - 1) - 0.5 : 0;
		const spread = fraction(noise(seed, group, 6) + member * SILVER_STEP) - 0.5;
		return BUCKETS[clamp(Math.round(2 + plan.strength + lean + spread), 0, 4)];
	};
	const place = (cell, fields) => result.enemies.push({ x: cell.x, y: cell.y, guard: "", pinned: false, ...fields });
	const outOfRoom = () => result.warnings.push(`Room for only ${result.enemies.length} of ${plan.count} enemies`);

	// The leader holds the back of the deepest group, guards between it and
	// the squad. A pinned enemy of the leader's kind IS the leader.
	let leader = leaderId ? kept.find((enemy) => enemy.character === leaderId) || null : null;
	if (leaderId && !leader) {
		const cell = claim(leaderId, (candidate) => {
			const walk = walkFrom[deepest].get(candidate.key);
			return walk === undefined || walk > 2 ? Infinity : -candidate.depth - 0.5 * noise(seed, candidate.x, candidate.y, 7);
		}) || claim(leaderId, (candidate) => -candidate.depth);
		if (cell) {
			place(cell, { character: leaderId, order: "hold", bucket: "Miniboss", group: deepest });
			leader = cell;
			members[deepest]++;
			toPlace--;
		}
	}
	if (leader) {
		for (let guard = 0; guard < plan.guards && toPlace > 0; guard++) {
			const character = nextCharacter();
			const cell = claim(character, (candidate) => {
				const steps = Math.abs(candidate.x - leader.x) + Math.abs(candidate.y - leader.y);
				return steps > project.guardReach ? Infinity : candidate.depth + noise(seed, candidate.x, candidate.y, 8);
			});
			if (!cell) {
				result.warnings.push(`Room for only ${guard} guard(s) beside the leader`);
				break;
			}
			place(cell, { character, order: "guard", guard: leaderId, bucket: bucketFor(deepest, members[deepest]), group: deepest });
			members[deepest]++;
			toPlace--;
		}
	}

	// The rank and file, one at a time to whichever group has the fewest.
	// How bold each is depends on its group (nearer groups charge first) and
	// its place in it, so `aggression` turns them one by one.
	for (let slot = 0; slot < toPlace; slot++) {
		let group = 0;
		for (let other = 1; other < centres.length; other++) {
			if (members[other] < members[group] || (members[other] === members[group] && noise(seed, slot, other, 3) < noise(seed, slot, group, 3))) group = other;
		}
		const member = members[group]++;
		const character = nextCharacter();
		const boldness = (group + fraction(noise(seed, group, 4) + member * GOLDEN_STEP)) / centres.length;
		const order = boldness < plan.aggression ? "charge" : "hold";
		// Someone holding ground picks ground worth holding.
		const cell = claim(character, (candidate) => {
			const walk = walkFrom[group].get(candidate.key);
			if (walk === undefined) return Infinity;
			const type = typeOf(character);
			const cover = order === "hold" ? rules.defense(candidate.terrain, type) + rules.avoid(candidate.terrain, type) - 2 : 0;
			return walk + 1.5 * noise(seed, candidate.x, candidate.y, 2) - 3 * cover;
		});
		if (!cell) {
			outOfRoom();
			break;
		}
		place(cell, { character, order, bucket: bucketFor(group, member), group });
	}
	return result;
}

// The mission's manifest entry, made if the map has none yet.
function ensureMission(project, scene) {
	const key = Project.manifestKey(scene.path);
	if (!project.manifest[key]) {
		const words = Project.baseName(scene.path).split("_").filter(Boolean);
		project.manifest[key] = {
			display_name: words.map((word) => word[0].toUpperCase() + word.slice(1)).join(" "),
			par_turns: project.missionDefaults.parTurns,
			dawdle_turns: project.missionDefaults.dawdleTurns,
			objectives: [],
			enemies: [],
		};
	}
	return project.manifest[key];
}

// Put `enemies` on the map and in the lineup, and store `plan` (null: the
// mission keeps no plan). Returns one undoable step:
//   {changes, lineup: {before, after}}
// `changes` are the spawn layer's cells (Ops.applyChanges), `lineup` the
// mission's manifest entry either side.
function write(project, scene, enemies, plan) {
	const key = Project.manifestKey(scene.path);
	const before = project.manifest[key] ? structuredClone(project.manifest[key]) : null;
	const mission = ensureMission(project, scene);
	const { editing } = project;
	const brushFor = (bucket) => Tileset.findBrush(editing.groups.spawn, bucket ? `Enemy:${bucket}` : "Enemy");

	const wanted = new Map(enemies.map((enemy) => [keyOf(enemy.x, enemy.y), enemy]));
	const stamps = TerrainRules.spawns(scene, project.tileset).enemies;
	const changes = Ops.erase(scene, editing, "spawn", stamps.filter((spawn) => !wanted.has(keyOf(spawn.x, spawn.y))).map((spawn) => [spawn.x, spawn.y]));
	const standing = new Map(stamps.map((spawn) => [keyOf(spawn.x, spawn.y), spawn.difficulty || ""]));
	for (const bucket of ["", ...BUCKETS]) {
		const cells = enemies.filter((enemy) => (enemy.bucket || "") === bucket && standing.get(keyOf(enemy.x, enemy.y)) !== bucket).map((enemy) => [enemy.x, enemy.y]);
		if (cells.length > 0) changes.push(...Ops.paint(scene, editing, "spawn", brushFor(bucket), cells));
	}

	mission.enemies = enemies.filter((enemy) => enemy.character).map((enemy) => {
		const entry = { at: MapScene.gridOf(enemy.x, enemy.y), character: enemy.character, order: enemy.order };
		if (enemy.order === "guard") entry.guard = enemy.guard;
		return entry;
	});
	if (plan) {
		mission.encounter = { ...normalize(plan, project), pinned: enemies.filter((enemy) => enemy.pinned).map((enemy) => MapScene.gridOf(enemy.x, enemy.y)) };
	} else delete mission.encounter;
	return { changes, lineup: { before, after: structuredClone(mission) } };
}

// Whether an enemy may be put at a cell: playable floor, and no deploy slot
// or boundary corner already stamped there (the spawn layer holds one stamp
// a cell).
function canStand(project, scene, x, y) {
	if (!scene.layers.terrain.has(keyOf(x, y)) || !TerrainRules.inBox(TerrainRules.playArea(scene, project.tileset), x, y)) return false;
	const stamp = TerrainRules.pieceCovering(scene, "spawn", project.tileset, x, y);
	return !stamp || (Boolean(stamp.tile) && stamp.tile.spawnFaction === "Enemy");
}

// One edit by hand, as the step write() returns. `change` gets the enemies
// (current()) to alter in place. With a plan on the mission, its count
// follows the edit, so the next re-roll keeps the same number.
function edit(project, scene, change) {
	const mission = missionOf(project, scene);
	const plan = mission && mission.encounter ? normalize(mission.encounter, project) : null;
	const enemies = current(project, scene);
	const edited = change(enemies) || enemies;
	if (plan) plan.count = edited.length;
	return write(project, scene, edited, plan);
}

// Put an enemy at a cell, or change the one there: `fields` are any of
// {character, order, guard, bucket, pinned}. A hand edit pins.
function place(project, scene, [x, y], fields = {}) {
	if (fields.character && !project.characters.some((character) => character.id === fields.character)) {
		throw new Error(`No character "${fields.character}" in data/characters`);
	}
	if (fields.order !== undefined && !ORDERS.includes(fields.order)) throw new Error(`Unknown order "${fields.order}" (${ORDERS.join(", ")})`);
	if (fields.bucket && !BUCKETS.includes(fields.bucket)) throw new Error(`Unknown level bucket "${fields.bucket}" (${BUCKETS.join(", ")})`);
	return edit(project, scene, (enemies) => {
		let enemy = enemies.find((candidate) => candidate.x === x && candidate.y === y);
		if (!enemy) {
			if (!canStand(project, scene, x, y)) throw new Error(`No enemy can stand at (${x}, ${-y}): it needs playable floor and no other spawn stamp`);
			enemy = { x, y, character: "", order: "charge", guard: "", bucket: "Normal" };
			enemies.push(enemy);
		}
		Object.assign(enemy, { pinned: true }, fields);
		if (enemy.order !== "guard") enemy.guard = "";
		else if (!enemy.guard) throw new Error("A guard names whom it guards");
	});
}

function remove(project, scene, [x, y]) {
	return edit(project, scene, (enemies) => enemies.filter((enemy) => enemy.x !== x || enemy.y !== y));
}

function move(project, scene, [fromX, fromY], [toX, toY]) {
	return edit(project, scene, (enemies) => {
		const enemy = enemies.find((candidate) => candidate.x === fromX && candidate.y === fromY);
		if (!enemy) throw new Error(`No enemy at (${fromX}, ${-fromY})`);
		if (enemies.some((other) => other.x === toX && other.y === toY) || !canStand(project, scene, toX, toY)) {
			throw new Error(`No enemy can stand at (${toX}, ${-toY})`);
		}
		Object.assign(enemy, { x: toX, y: toY, pinned: true });
	});
}

// GDScript's roundi: halves away from zero.
const roundAway = (value) => Math.sign(value) * Math.floor(Math.abs(value) + 0.5);

// A bucket's levels against the squad's median level: {low, high, middle}.
// CampaignManager._bucket_band: the band is `levelReach` either side of the
// median, the five named buckets are its fifths, Miniboss and Boss the two
// fifths above. The plain stamp ("") draws from the whole band.
function levelOffsets(project, bucket) {
	const reach = project.levelReach;
	const index = BUCKETS.indexOf(bucket);
	if (index < 0) return { low: -reach, high: reach, middle: 0 };
	// Fifths of the band counted from its low edge, kept in whole numbers
	// until the last division so a bucket's edge doesn't drift off a half.
	const edge = (fifths) => (reach * (2 * fifths - 5)) / 5;
	return { low: roundAway(edge(index)), high: roundAway(edge(index + 1)), middle: edge(index + 0.5) };
}

// What the squad will meet, in facts (no invented difficulty score):
//   count, slots, perSlot      enemies against deploy slots
//   characters [[id, n]]       who, most numerous first
//   orders {charge, hold, guard}
//   levels {low, high, average}  against the squad's median level
//   arrivals [{turn, count}]   the enemy turn each charger can first strike a
//                              squad that never left its deploy slots
//   firstContact, stranded     the earliest such turn; chargers with no way in
//   farthestWalk               squad turns to walk to the farthest enemy
//   lines                      all of it as sentences
function summary(project, scene, enemies = current(project, scene)) {
	const { tileset, rules, characters } = project;
	const grid = TerrainRules.grid(scene, tileset, rules);
	const area = TerrainRules.playArea(scene, tileset);
	const players = TerrainRules.spawns(scene, tileset).players;
	const result = {
		count: enemies.length, slots: players.length, perSlot: players.length ? enemies.length / players.length : 0,
		characters: [], orders: { charge: 0, hold: 0, guard: 0 }, levels: null,
		arrivals: [], firstContact: null, stranded: 0, farthestWalk: null, lines: [],
	};
	if (enemies.length === 0) {
		result.lines.push("No enemies on this map.");
		return result;
	}

	const tally = new Map();
	for (const enemy of enemies) {
		const who = enemy.character || "random";
		tally.set(who, (tally.get(who) || 0) + 1);
		result.orders[enemy.order]++;
	}
	result.characters = [...tally.entries()].sort((left, right) => right[1] - left[1]);

	const offsets = enemies.map((enemy) => levelOffsets(project, enemy.bucket));
	result.levels = {
		low: Math.min(...offsets.map((offset) => offset.low)),
		high: Math.max(...offsets.map((offset) => offset.high)),
		average: offsets.reduce((sum, offset) => sum + offset.middle, 0) / offsets.length,
	};

	const byTurn = new Map();
	for (const enemy of enemies) {
		if (enemy.order !== "charge") continue;
		const character = characters.find((candidate) => candidate.id === enemy.character);
		const reach = TerrainRules.travelCosts(grid, rules, area, character ? character.type : "", [keyOf(enemy.x, enemy.y)]);
		let cost = Infinity;
		for (const player of players) {
			for (const [dx, dy] of [[1, 0], [-1, 0], [0, 1], [0, -1]]) cost = Math.min(cost, reach.get(keyOf(player.x + dx, player.y + dy)) ?? Infinity);
		}
		if (cost === Infinity) result.stranded++;
		else {
			const turn = Math.max(1, Math.ceil(cost / (character ? character.move : project.squadMove)));
			byTurn.set(turn, (byTurn.get(turn) || 0) + 1);
		}
	}
	result.arrivals = [...byTurn.entries()].sort((left, right) => left[0] - right[0]).map(([turn, count]) => ({ turn, count }));
	result.firstContact = result.arrivals.length > 0 ? result.arrivals[0].turn : null;

	if (players.length > 0) {
		const depth = TerrainRules.travelCosts(grid, rules, area, "", players.map((spawn) => keyOf(spawn.x, spawn.y)));
		const walks = enemies.map((enemy) => depth.get(keyOf(enemy.x, enemy.y))).filter((cost) => cost !== undefined);
		if (walks.length > 0) result.farthestWalk = Math.ceil(Math.max(...walks) / project.squadMove);
	}

	const signed = (value) => (value > 0 ? `+${value}` : value < 0 ? `−${Math.abs(value)}` : "0");
	const { lines, orders, levels } = result;
	lines.push(players.length > 0
		? `${result.count} enemies against ${result.slots} deploy slots (${result.perSlot.toFixed(1)} each)`
		: `${result.count} enemies, and no deploy slots yet`);
	lines.push(`Who: ${result.characters.map(([id, count]) => `${id} ×${count}`).join(", ")}`);
	lines.push(`Orders: ${ORDERS.filter((order) => orders[order] > 0).map((order) => `${orders[order]} ${order}`).join(", ")}`);
	lines.push(`Levels: ${signed(levels.low)} to ${signed(levels.high)} against the squad's median, ${signed(Math.round(levels.average * 10) / 10)} on average`);
	if (result.firstContact !== null) {
		lines.push(`First contact: enemy turn ${result.firstContact} if the squad waits (${result.arrivals.map((arrival) => `turn ${arrival.turn}: ${arrival.count}`).join(", ")})`);
	} else if (orders.charge === 0) lines.push("Nobody charges: the squad picks every fight");
	if (result.stranded > 0) lines.push(`${result.stranded} charging enemy(ies) can't walk to the squad at all`);
	if (result.farthestWalk !== null) lines.push(`Farthest enemy: a ${result.farthestWalk}-turn walk for the squad at move ${project.squadMove}`);
	return result;
}

ns.Encounter = {
	BUCKETS, ORDERS, PRESETS, SAFE_GAP, noise, current, normalize, defaultPlan, withPreset, generate,
	ensureMission, write, canStand, place, remove, move, levelOffsets, summary,
};

})(globalThis.MapEditor = globalThis.MapEditor || {});
