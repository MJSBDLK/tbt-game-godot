// What's wrong with a map, found here instead of in a battle. Each finding
// is {level, message, cells}: "error" is something the game asserts on or
// plays wrong, "warning" something it tolerates but probably isn't meant,
// "note" just worth knowing. `cells` are the tilemap cells to point at;
// messages name positions on the game grid, like the manifest does.
//
// What the game does with each case is in scripts/grid/tilemap_grid_builder.gd
// (spawns, boundary), scripts/managers/battle_scene.gd (who spawns) and
// scripts/managers/mission_catalog.gd (the lineup's asserts).
"use strict";

(function (ns) {

const { MapScene, TerrainRules, Project } = ns;
const { keyOf } = MapScene;

const ORDERS = ["charge", "hold", "guard"];
const at = (x, y) => `(${x}, ${-y})`;

function check(project, scene) {
	const { tileset, rules, manifest, characters } = project;
	const findings = [];
	const report = (level, message, cells = []) => findings.push({ level, message, cells });

	for (const layer of MapScene.LAYERS) {
		const dangling = TerrainRules.pieces(scene, layer, tileset).filter((piece) => !piece.tile);
		if (dangling.length > 0) {
			report("error", `${dangling.length} cell(s) on the ${layer} layer use a tile that isn't in the tileset any more: repaint them`,
				dangling.map((piece) => [piece.x, piece.y]));
		}
	}

	const grid = TerrainRules.grid(scene, tileset, rules);
	if (grid.size === 0) {
		report("error", "No floor painted: the terrain layer is empty");
		return findings;
	}
	const { players, enemies, boundary } = TerrainRules.spawns(scene, tileset);
	const area = TerrainRules.playArea(scene, tileset);
	if (!boundary) report("warning", "No boundary: the game plays the whole painted floor, margins included");
	else if (boundary.maxX - boundary.minX < 2 || boundary.maxY - boundary.minY < 2) {
		report("warning", "The boundary is under 3 cells across: are some Boundary stamps missing?");
	}

	for (const type of new Set([...grid.values()].map((cell) => cell.terrain))) {
		if (rules.isKnown(type)) continue;
		const cells = [...grid.values()].filter((cell) => cell.terrain === type).map((cell) => [cell.x, cell.y]);
		report("error", `Terrain "${type}" has no rules in terrain_data.json: the game makes those ${cells.length} cell(s) impassable`, cells);
	}

	const floorless = [];
	for (const piece of TerrainRules.pieces(scene, "modifier", tileset)) {
		for (let row = 0; row < piece.height; row++) {
			for (let column = 0; column < piece.width; column++) {
				if (!grid.has(keyOf(piece.x + column, piece.y + row))) floorless.push([piece.x + column, piece.y + row]);
			}
		}
	}
	if (floorless.length > 0) report("warning", `${floorless.length} modifier cell(s) have no floor under them, so they change nothing in play`, floorless);

	// Who the lineup puts where: the manifest's "enemies", keyed by cell.
	const mission = manifest[Project.manifestKey(scene.path)];
	if (!mission) report("note", "Not in the mission manifest: it has no name, par or lineup, and its enemies come from the random pool");
	if (project.campaign && !project.campaign.includes(scene.path)) {
		report("note", "Not in the campaign (CAMPAIGN_MISSIONS in scripts/ui/start_screen.gd): to play it, run the scene from Godot");
	}
	const lineup = new Map();
	for (const entry of (mission && mission.enemies) || []) {
		const position = Array.isArray(entry.at) && entry.at.length === 2 ? [entry.at[0], -entry.at[1]] : null;
		if (!position) {
			report("error", `A lineup entry for "${entry.character}" has no "at": [x, y]`);
			continue;
		}
		const where = at(...position);
		const order = entry.order || "charge";
		if (lineup.has(keyOf(...position))) report("error", `Two lineup entries stand at ${where}`, [position]);
		lineup.set(keyOf(...position), entry);
		if (!characters.some((character) => character.id === entry.character)) {
			report("error", `Lineup at ${where}: no character "${entry.character}" in data/characters`, [position]);
		}
		if (!ORDERS.includes(order)) report("error", `Lineup at ${where}: unknown order "${order}"`, [position]);
		if ((order === "guard") !== Boolean(entry.guard)) {
			report("error", `Lineup at ${where}: a guard names whom it guards, and only a guard does`, [position]);
		} else if (entry.guard && !mission.enemies.some((other) => other.character === entry.guard)) {
			report("warning", `Lineup at ${where} guards "${entry.guard}", who isn't in this lineup`, [position]);
		}
		if (!enemies.some((spawn) => spawn.x === position[0] && spawn.y === position[1])) {
			report("warning", `Lineup names ${entry.character} at ${where}, but no enemy spawn is painted there`, [position]);
		}
	}

	if (players.length === 0) report("error", "No player spawns");
	if (enemies.length === 0) report("error", "No enemy spawns");
	const typeOf = (id) => (characters.find((character) => character.id === id) || { type: "" }).type;
	const checkSpawn = (spawn, label, unitType) => {
		const cell = grid.get(keyOf(spawn.x, spawn.y));
		const where = at(spawn.x, spawn.y);
		if (!cell) report("error", `${label} spawn at ${where} has no floor under it`, [[spawn.x, spawn.y]]);
		else if (!TerrainRules.inBox(area, spawn.x, spawn.y)) report("error", `${label} spawn at ${where} is outside the boundary`, [[spawn.x, spawn.y]]);
		else if (!rules.walkable(cell.terrain, unitType)) {
			report("error", `${label} spawn at ${where} stands on ${cell.terrain}, which ${unitType || "a ground unit"} can't walk`, [[spawn.x, spawn.y]]);
		} else return true;
		return false;
	};
	const playerKeys = players.filter((spawn) => checkSpawn(spawn, "Player", "")).map((spawn) => keyOf(spawn.x, spawn.y));

	const unlisted = [];
	for (const spawn of enemies) {
		const entry = lineup.get(keyOf(spawn.x, spawn.y));
		if (!entry) unlisted.push([spawn.x, spawn.y]);
		const unitType = entry ? typeOf(entry.character) : "";
		if (!checkSpawn(spawn, entry ? `${entry.character}'s` : "Enemy", unitType) || playerKeys.length === 0) continue;
		const reach = TerrainRules.travelCosts(grid, rules, area, unitType, [keyOf(spawn.x, spawn.y)]);
		if (!playerKeys.some((key) => reach.has(key)) && (!entry || (entry.order || "charge") === "charge")) {
			report("warning", `The enemy at ${at(spawn.x, spawn.y)} can't walk to any player spawn`, [[spawn.x, spawn.y]]);
		}
	}
	if (lineup.size > 0 && unlisted.length > 0) {
		report("warning", `${unlisted.length} enemy spawn(s) aren't in the lineup: the game fills them from the random pool`, unlisted);
	}
	return findings;
}

const worst = (findings) => (findings.some((finding) => finding.level === "error") ? "error"
	: findings.some((finding) => finding.level === "warning") ? "warning" : "ok");

ns.Validate = { check, worst, ORDERS };

})(globalThis.MapEditor = globalThis.MapEditor || {});
