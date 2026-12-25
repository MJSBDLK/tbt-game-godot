// Draws a map's blit lists (core/draw_list.js) into RGBA pixels, for the
// CLI's `render`. The page does the same with a canvas (web/view.js); this
// is the version with no browser, so a map can be looked at from a terminal
// or by an agent.
"use strict";

const fs = require("fs");
const path = require("path");
const png = require("./png.js");

// The project's textures, decoded: path → {width, height, data, pixels()}.
function loadTextures(root, texturePaths) {
	const textures = new Map();
	for (const texturePath of texturePaths) {
		const image = png.decode(fs.readFileSync(path.join(root, texturePath)));
		textures.set(texturePath, { ...image, pixels: () => image });
	}
	return textures;
}

function canvas(width, height, background) {
	const data = new Uint8ClampedArray(width * height * 4);
	for (let index = 0; index < data.length; index += 4) data.set([...background, 255], index);
	return { width, height, data };
}

function blend(target, x, y, red, green, blue, alpha) {
	if (x < 0 || y < 0 || x >= target.width || y >= target.height || alpha <= 0) return;
	const index = (y * target.width + x) * 4;
	const data = target.data;
	data[index] = red * alpha + data[index] * (1 - alpha);
	data[index + 1] = green * alpha + data[index + 1] * (1 - alpha);
	data[index + 2] = blue * alpha + data[index + 2] * (1 - alpha);
}

// One blit, `scale` screen pixels per world pixel, with world (originX,
// originY) at the target's top-left. A shadow draws as black at its alpha,
// whatever colour the mask was painted in (the game's modulate).
function blit(target, textures, item, originX, originY, scale) {
	const texture = textures.get(item.texture);
	if (!texture || !texture.data) return;
	for (let row = 0; row < item.sh; row++) {
		for (let column = 0; column < item.sw; column++) {
			const sourceX = item.sx + column;
			const sourceY = item.sy + row;
			if (sourceX < 0 || sourceY < 0 || sourceX >= texture.width || sourceY >= texture.height) continue;
			const from = (sourceY * texture.width + sourceX) * 4;
			const alpha = (texture.data[from + 3] / 255) * item.alpha;
			if (alpha <= 0) continue;
			const [red, green, blue] = item.shadow ? [0, 0, 0] : texture.data.subarray(from, from + 3);
			const left = Math.round((item.dx + column - originX) * scale);
			const top = Math.round((item.dy + row - originY) * scale);
			for (let offsetY = 0; offsetY < scale; offsetY++) {
				for (let offsetX = 0; offsetX < scale; offsetX++) blend(target, left + offsetX, top + offsetY, red, green, blue, alpha);
			}
		}
	}
}

// A rectangle in world pixels: filled, or (with `outline` set) its border.
function rectangle(target, box, color, originX, originY, scale, outline = 0) {
	const [red, green, blue, alpha] = color;
	const left = Math.round((box.x - originX) * scale);
	const top = Math.round((box.y - originY) * scale);
	const width = Math.round(box.width * scale);
	const height = Math.round(box.height * scale);
	for (let y = top; y < top + height; y++) {
		for (let x = left; x < left + width; x++) {
			const onBorder = x < left + outline || x >= left + width - outline || y < top + outline || y >= top + height - outline;
			if (outline === 0 || onBorder) blend(target, x, y, red, green, blue, alpha);
		}
	}
}

module.exports = { loadTextures, canvas, blit, rectangle, encode: png.encode, decode: png.decode };
