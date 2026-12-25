// What a map looks like, as a list of blits: which rectangle of which
// texture lands where, in what order. The page draws the list onto a canvas
// and the CLI onto a PNG, so both show the same picture, and that picture
// follows the game's own renderer:
//
//   scripts/grid/terrain_sprite_renderer.gd   (bodies, shadows, row sorting)
//   scripts/units/unit_shadow.gd              (project_silhouette, the sun)
//
// Kept in step with them by hand: when the renderer changes how a piece or a
// shadow is drawn, change it here too. The numbers (shadow opacity, the
// sun's length, squash and lean) are NOT copied: `knobs` is read from
// scripts/core/art_variables.gd at load (Project.load).
//
// Positions are world pixels: cell (x, y) covers [x*size, y*size) on both
// axes, y growing south, exactly as the TileMapLayers sit in the scene.
"use strict";

(function (ns) {

const { TerrainRules } = ns;

// Sorting slots inside one board row: scripts/core/z_index_calculator.gd.
const SLOT = { terrainEffects: 2, bodies: 3, shadows: 4 };
// An autotile sheet's blocks, in atlas rows under the painted body tile
// (art/sprites/tilesets/modifier_autotiles/README.md).
const SHADOW_BLOCK_ROWS = 4;
const SPILL_BLOCK_ROWS = 8;
const SHEET_ROWS_WITH_SHADOWS = 12;

// Godot rounds halves away from zero; Math.round rounds them up.
const roundAway = (value) => Math.sign(value) * Math.floor(Math.abs(value) + 0.5);

// A sprite's own pixels cast onto the ground east of it, for art with no
// authored shadow: TerrainSpriteRenderer.generate_cast_shadow. `pixels` is
// {width, height, data} (RGBA bytes). Returns {width, height, data, anchorX,
// anchorY}, a black mask whose top-left sits at the anchor measured from the
// sprite's centre, or null when nothing casts.
function generateCast(pixels, knobs) {
	const { width, height, data } = pixels;
	const solid = (x, y) => data[(y * width + x) * 4 + 3] / 255 > knobs.ALPHA_SOLID_THRESHOLD;
	let feetRow = -1;
	for (let y = height - 1; y >= 0 && feetRow < 0; y--) {
		for (let x = 0; x < width; x++) {
			if (solid(x, y)) {
				feetRow = y + 1;
				break;
			}
		}
	}
	if (feetRow < 0) return null;
	const pivotX = roundAway(width / 2);
	const cast = [];
	let lowX = Infinity;
	let lowY = Infinity;
	let highX = -Infinity;
	let highY = -Infinity;
	for (let y = 0; y < height; y++) {
		for (let x = 0; x < width; x++) {
			if (!solid(x, y)) continue;
			// A rigid quarter turn about the feet (up becomes east), squashed, then leaned.
			const castY = Math.floor((x - pivotX) * knobs.SHADOW_SQUASH);
			const castX = Math.floor((feetRow - y - 1) * knobs.SHADOW_LENGTH) + roundAway(castY * knobs.SHADOW_LEAN);
			cast.push(castX, castY);
			lowX = Math.min(lowX, castX);
			lowY = Math.min(lowY, castY);
			highX = Math.max(highX, castX);
			highY = Math.max(highY, castY);
		}
	}
	const castWidth = highX - lowX + 1;
	const castHeight = highY - lowY + 1;
	const originX = roundAway(width / 2 + lowX);
	const originY = roundAway(feetRow + lowY + knobs.TERRAIN_SHADOW_NUDGE_Y);
	const mask = new Uint8ClampedArray(castWidth * castHeight * 4);
	for (let index = 0; index < cast.length; index += 2) {
		const maskX = cast[index] - lowX;
		const maskY = cast[index + 1] - lowY;
		// Never onto the caster's own pixels: the shadow sorts above bodies.
		const spriteX = originX + maskX;
		const spriteY = originY + maskY;
		const underCaster = spriteX >= 0 && spriteX < width && spriteY >= 0 && spriteY < height && solid(spriteX, spriteY);
		mask[(maskY * castWidth + maskX) * 4 + 3] = underCaster ? 0 : 255;
	}
	return { width: castWidth, height: castHeight, data: mask, anchorX: originX - width / 2, anchorY: originY - height / 2 };
}

// The generated shadow of `path`, made once and kept in `textures` beside
// the art it came from. `textures` maps a project path to
// {width, height, pixels()}; a made shadow is stored as {width, height,
// data, anchorX, anchorY} under the returned key.
function castTexture(textures, path, knobs) {
	const key = `cast:${path}`;
	if (!textures.has(key)) {
		const source = textures.get(path);
		const made = source && source.pixels ? generateCast(source.pixels(), knobs) : null;
		textures.set(key, made || { width: 0, height: 0, empty: true });
	}
	return textures.get(key).empty ? null : key;
}

// The map as {terrain, pieces, spawn}: three lists of blits
//   {layer, texture, sx, sy, sw, sh, dx, dy, alpha, shadow}
// each already in drawing order. `pieces` is the modifier and decoration
// layers together, sorted the way the game sorts them. Draw terrain, then
// pieces, then (in an editor) spawn.
function build(scene, tileset, rules, textures, knobs) {
	const size = tileset.tileSize;
	const lists = { terrain: [], pieces: [], spawn: [] };

	for (const layer of ["terrain", "spawn"]) {
		for (const piece of TerrainRules.pieces(scene, layer, tileset)) {
			if (!piece.tile) continue;
			lists[layer].push({
				layer, texture: piece.source.texture, alpha: 1, shadow: false,
				sx: piece.cell.atlasX * size, sy: piece.cell.atlasY * size, sw: size, sh: size,
				dx: piece.x * size, dy: piece.y * size,
			});
		}
	}

	// Row 0 is the front (southern) row of the play area; rows count north.
	const area = TerrainRules.playArea(scene, tileset);
	const frontCellY = area ? area.maxY : 0;
	const zOf = (southCellY, slot) => (99 - Math.max(0, Math.min(99, frontCellY - southCellY))) * 10 + slot;
	const shadowSlot = knobs.SHADOWS_FALL_ON_NEIGHBORS ? SLOT.shadows : SLOT.terrainEffects;
	const ink = knobs.SHADOW_INK_ALPHA;
	let sequence = 0;
	const add = (item, z) => lists.pieces.push({ alpha: 1, shadow: false, ...item, z, sequence: sequence++ });

	// Modifier first, decoration second: at equal depth the later one is on top.
	for (const layer of ["modifier", "decoration"]) {
		for (const piece of TerrainRules.pieces(scene, layer, tileset)) {
			const texture = piece.tile && textures.get(piece.source.texture);
			if (!texture) continue;
			const path = piece.source.texture;
			const southCellY = piece.y + piece.height - 1;
			const castsShadow = rules.castsShadow(piece.name);

			if (piece.source.tiles.size > 1) {
				// One tile of an autotile sheet, its shadows in the blocks below it.
				const region = { texture: path, sx: piece.cell.atlasX * size, sy: piece.cell.atlasY * size, sw: size, sh: size };
				add({ layer, ...region, dx: piece.x * size, dy: piece.y * size }, zOf(southCellY, SLOT.bodies));
				if (castsShadow && texture.height >= SHEET_ROWS_WITH_SHADOWS * size) {
					add({ layer, ...region, sy: region.sy + SHADOW_BLOCK_ROWS * size, dx: piece.x * size, dy: piece.y * size, alpha: ink, shadow: true },
						zOf(southCellY, shadowSlot));
					add({ layer, ...region, sy: region.sy + SPILL_BLOCK_ROWS * size, dx: (piece.x + 1) * size, dy: piece.y * size, alpha: ink, shadow: true },
						zOf(southCellY, shadowSlot));
				}
				continue;
			}

			// A sprite: the whole PNG, centred on its footprint.
			const centerX = piece.x * size + (piece.width * size) / 2;
			const centerY = piece.y * size + (piece.height * size) / 2;
			const left = centerX - texture.width / 2;
			const top = centerY - texture.height / 2;
			if (castsShadow) {
				const authored = path.replace(/\.png$/, "_shadow.png");
				const authoredTexture = textures.get(authored);
				if (authoredTexture) {
					add({
						layer, texture: authored, sx: 0, sy: 0, sw: authoredTexture.width, sh: authoredTexture.height,
						dx: centerX - authoredTexture.width / 2, dy: centerY - authoredTexture.height / 2, alpha: ink, shadow: true,
					}, zOf(southCellY, shadowSlot));
				} else {
					const castKey = castTexture(textures, path, knobs);
					if (castKey) {
						const cast = textures.get(castKey);
						add({
							layer, texture: castKey, sx: 0, sy: 0, sw: cast.width, sh: cast.height,
							dx: centerX + cast.anchorX, dy: centerY + cast.anchorY, alpha: ink, shadow: true,
						}, zOf(southCellY, shadowSlot));
					}
				}
			}
			if (piece.height > 1 && !rules.occludesSolid(piece.name)) {
				// One strip a footprint row, each sorted at its own row. The
				// north strip keeps everything above the footprint.
				const overhang = (texture.height - piece.height * size) / 2;
				for (let row = 0; row < piece.height; row++) {
					const bandTop = row === 0 ? 0 : overhang + row * size;
					const bandBottom = row === piece.height - 1 ? texture.height : overhang + (row + 1) * size;
					add({ layer, texture: path, sx: 0, sy: bandTop, sw: texture.width, sh: bandBottom - bandTop, dx: left, dy: top + bandTop },
						zOf(piece.y + row, SLOT.bodies));
				}
			} else {
				add({ layer, texture: path, sx: 0, sy: 0, sw: texture.width, sh: texture.height, dx: left, dy: top }, zOf(southCellY, SLOT.bodies));
			}
		}
	}
	lists.pieces.sort((left, right) => left.z - right.z || left.sequence - right.sequence);
	return lists;
}

// Every texture a map can need: each tileset source's, plus its authored
// shadow when the file exists (`exists(path)`).
function texturePaths(tileset, exists) {
	const paths = new Set();
	for (const source of tileset.sources.values()) {
		if (!source.texture) continue;
		paths.add(source.texture);
		const shadow = source.texture.replace(/\.png$/, "_shadow.png");
		if (source.tiles.size === 1 && exists(shadow)) paths.add(shadow);
	}
	return [...paths];
}

// The pixel rectangle {x, y, width, height} a list of blits covers.
function extent(items) {
	let box = null;
	for (const item of items) {
		const right = item.dx + item.sw;
		const bottom = item.dy + item.sh;
		if (!box) box = { minX: item.dx, minY: item.dy, maxX: right, maxY: bottom };
		box.minX = Math.min(box.minX, item.dx);
		box.minY = Math.min(box.minY, item.dy);
		box.maxX = Math.max(box.maxX, right);
		box.maxY = Math.max(box.maxY, bottom);
	}
	return box ? { x: box.minX, y: box.minY, width: box.maxX - box.minX, height: box.maxY - box.minY } : null;
}

ns.DrawList = { build, generateCast, texturePaths, extent };

})(globalThis.MapEditor = globalThis.MapEditor || {});
