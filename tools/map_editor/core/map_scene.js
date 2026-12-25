// A battle map: scenes/battle/maps/<name>.tscn, read and written in place.
// The .tscn is the ONLY map format. The editor has none of its own, so
// Godot, the game and this tool always agree on what a map is.
//
// A map holds four painted layers, each a Map from "x,y" to a cell
// {source, atlasX, atlasY, alternative}. Coordinates here are TILEMAP cells
// (y grows south), exactly as the .tscn stores them; the game grid flips y
// (grid_y = -cell_y), and anything shown to a person uses the game grid
// (gridOf / cellOf below).
//
// Saving splices only the `tile_map_data` line of each layer that changed.
// A map opened and saved untouched is byte-for-byte the same file, and
// everything else in the scene (camera, scripts, anything added in Godot)
// is never rewritten.
"use strict";

(function (ns) {

const { parseSections, parseValue } = ns.GodotText;

// Layer name here → node name under TilemapBuilder (TilemapGridBuilder's
// default paths).
const LAYER_NODES = {
	terrain: "TerrainTileLayer",
	modifier: "ModifierTileLayer",
	decoration: "DecorationTileLayer",
	spawn: "SpawnTileLayer",
};
const LAYERS = Object.keys(LAYER_NODES);

// tile_map_data: a uint16 format version, then 12 bytes a cell, all little
// endian int16: x, y, source, atlas x, atlas y, alternative.
const HEADER_BYTES = 2;
const CELL_BYTES = 12;

const keyOf = (x, y) => `${x},${y}`;
const cellOf = (key) => key.split(",").map(Number);
// Game-grid position of a tilemap cell, and back: the y flip.
const gridOf = (x, y) => [x, -y];

function bytesOfValue(value) {
	if (!value || value.type !== "PackedByteArray") return new Uint8Array(0);
	if (typeof value.args[0] === "string") {
		const binary = atob(value.args[0]);
		return Uint8Array.from(binary, (character) => character.charCodeAt(0));
	}
	return Uint8Array.from(value.args);
}

function decodeCells(bytes) {
	const cells = new Map();
	const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
	for (let offset = HEADER_BYTES; offset + CELL_BYTES <= bytes.length; offset += CELL_BYTES) {
		cells.set(keyOf(view.getInt16(offset, true), view.getInt16(offset + 2, true)), {
			source: view.getInt16(offset + 4, true),
			atlasX: view.getInt16(offset + 6, true),
			atlasY: view.getInt16(offset + 8, true),
			alternative: view.getInt16(offset + 10, true),
		});
	}
	return cells;
}

// Cells in reading order (north to south, west to east), so the same map
// always encodes to the same bytes.
function encodeCells(cells) {
	const entries = [...cells.entries()].map(([key, cell]) => [cellOf(key), cell]);
	entries.sort((left, right) => left[0][1] - right[0][1] || left[0][0] - right[0][0]);
	const bytes = new Uint8Array(HEADER_BYTES + entries.length * CELL_BYTES);
	const view = new DataView(bytes.buffer);
	entries.forEach(([[x, y], cell], index) => {
		const offset = HEADER_BYTES + index * CELL_BYTES;
		view.setInt16(offset, x, true);
		view.setInt16(offset + 2, y, true);
		view.setInt16(offset + 4, cell.source, true);
		view.setInt16(offset + 6, cell.atlasX, true);
		view.setInt16(offset + 8, cell.atlasY, true);
		view.setInt16(offset + 10, cell.alternative || 0, true);
	});
	let binary = "";
	for (const byte of bytes) binary += String.fromCharCode(byte);
	return btoa(binary);
}

function sameCells(left, right) {
	if (left.size !== right.size) return false;
	for (const [key, cell] of left) {
		const other = right.get(key);
		if (!other || other.source !== cell.source || other.atlasX !== cell.atlasX || other.atlasY !== cell.atlasY
			|| (other.alternative || 0) !== (cell.alternative || 0)) return false;
	}
	return true;
}

function layerSection(sections, layer) {
	return sections.find((section) => section.tag === "node"
		&& section.attributes.name === LAYER_NODES[layer] && section.attributes.type === "TileMapLayer");
}

// {path, text, layers: {terrain, modifier, decoration, spawn}, dirty: Set}
// `dirty` names the layers whose cells no longer match `text`.
function parse(text, path) {
	const sections = parseSections(text);
	const scene = { path: path || "", text, layers: {}, dirty: new Set() };
	for (const layer of LAYERS) {
		const section = layerSection(sections, layer);
		const data = section && section.properties.find((entry) => entry.key === "tile_map_data");
		scene.layers[layer] = data ? decodeCells(bytesOfValue(parseValue(data.raw))) : new Map();
	}
	if (!layerSection(sections, "terrain")) {
		throw new Error(`${path || "This scene"} has no TerrainTileLayer: not a battle map`);
	}
	return scene;
}

// The scene text with every dirty layer's cells written back.
function serialize(scene) {
	let text = scene.text;
	for (const layer of LAYERS) {
		if (!scene.dirty.has(layer)) continue;
		const sections = parseSections(text);
		const header = sections[0];
		if (header.attributes.format !== 4) {
			throw new Error(`${scene.path} is scene format ${header.attributes.format}; open and save it in Godot 4.8 first`);
		}
		const cells = scene.layers[layer];
		const line = cells.size > 0 ? `tile_map_data = PackedByteArray("${encodeCells(cells)}")\n` : "";
		let section = layerSection(sections, layer);
		if (!section) {
			if (cells.size === 0) continue;
			text = withLayerNode(text, sections, layer);
			section = layerSection(parseSections(text), layer);
		}
		const existing = section.properties.find((entry) => entry.key === "tile_map_data");
		// Edited and then undone: the file's own line (in Godot's cell order) stays.
		if (sameCells(cells, existing ? decodeCells(bytesOfValue(parseValue(existing.raw))) : new Map())) continue;
		// Godot writes tile_map_data first in the node, and omits it when empty.
		const [start, end] = existing ? [existing.start, existing.end] : [section.headerEnd, section.headerEnd];
		text = text.slice(0, start) + line + text.slice(end);
	}
	return text;
}

// A map made before the decoration layer existed has no node for it: add
// one after the last painted layer, wired to the same tileset.
function withLayerNode(text, sections, layer) {
	const siblings = LAYERS.map((name) => layerSection(sections, name)).filter(Boolean);
	const last = siblings[siblings.length - 1];
	const tileSet = last.properties.find((entry) => entry.key === "tile_set");
	const node = `[node name="${LAYER_NODES[layer]}" type="TileMapLayer" parent="${last.attributes.parent}"]\n`
		+ (tileSet ? `tile_set = ${tileSet.raw}\n` : "") + "\n";
	return text.slice(0, last.end) + node + text.slice(last.end);
}

// Godot's text form of a resource id: base 34, letters a to y then digits 0 to 8.
function uidText(id) {
	let remaining = BigInt.asUintN(63, BigInt(id));
	let text = "";
	while (remaining > 0n) {
		const digit = Number(remaining % 34n);
		text = (digit < 25 ? String.fromCharCode(97 + digit) : String(digit - 25)) + text;
		remaining /= 34n;
	}
	return "uid://" + text;
}

const pascalCase = (name) => name.split(/[^A-Za-z0-9]+/).filter(Boolean)
	.map((word) => word[0].toUpperCase() + word.slice(1)).join("");

// An empty map scene, the node tree scripts/editor/tilemap_setup_wizard.gd
// builds. `uids` are the resources it wires: {scene, battleScene,
// gridBuilder, tileset, cameraController}, each "uid://...".
function template(name, uids) {
	const layerNodes = LAYERS.map((layer) =>
		`[node name="${LAYER_NODES[layer]}" type="TileMapLayer" parent="TilemapBuilder"]\ntile_set = ExtResource("3_tileset")\n`).join("\n");
	return `[gd_scene format=4 uid="${uids.scene}"]

[ext_resource type="Script" uid="${uids.battleScene}" path="res://scripts/managers/battle_scene.gd" id="1_battle"]
[ext_resource type="Script" uid="${uids.gridBuilder}" path="res://scripts/grid/tilemap_grid_builder.gd" id="2_builder"]
[ext_resource type="TileSet" uid="${uids.tileset}" path="res://resources/battle_tileset.tres" id="3_tileset"]
[ext_resource type="Script" uid="${uids.cameraController}" path="res://scripts/managers/camera_controller.gd" id="4_camera"]

[node name="${pascalCase(name)}" type="Node2D"]
script = ExtResource("1_battle")

[node name="TilemapBuilder" type="Node2D" parent="."]
script = ExtResource("2_builder")

${layerNodes}
[node name="Camera2D" type="Camera2D" parent="."]
script = ExtResource("4_camera")
`;
}

// The cell rectangle {minX, minY, maxX, maxY} holding every cell of the
// given layers, or null when they're all empty.
function bounds(scene, layers = LAYERS) {
	let box = null;
	for (const layer of layers) {
		for (const key of scene.layers[layer].keys()) {
			const [x, y] = cellOf(key);
			if (!box) box = { minX: x, minY: y, maxX: x, maxY: y };
			box.minX = Math.min(box.minX, x);
			box.minY = Math.min(box.minY, y);
			box.maxX = Math.max(box.maxX, x);
			box.maxY = Math.max(box.maxY, y);
		}
	}
	return box;
}

ns.MapScene = { LAYERS, LAYER_NODES, keyOf, cellOf, gridOf, parse, serialize, template, uidText, bounds, decodeCells, encodeCells };

})(globalThis.MapEditor = globalThis.MapEditor || {});
