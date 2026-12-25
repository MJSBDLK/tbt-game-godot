// The page's only DOM helper: build an element in one expression.
"use strict";

(function (ns) {

// element("button", {class: "tool", onclick: handler, disabled: false}, ["Brush"])
// `text` sets the text, `on<event>` listens, false/undefined attributes are
// left off, and children may be nodes, strings, or null (skipped).
function element(tag, properties = {}, children = []) {
	const node = document.createElement(tag);
	for (const [key, value] of Object.entries(properties)) {
		if (key === "class") node.className = value;
		else if (key === "text") node.textContent = value;
		else if (key.startsWith("on")) node.addEventListener(key.slice(2), value);
		else if (value !== false && value !== undefined && value !== null) node.setAttribute(key, value === true ? "" : value);
	}
	for (const child of [].concat(children)) if (child !== null && child !== undefined && child !== false) node.append(child);
	return node;
}

// A part of a texture as a small square picture: `region` {x, y, width,
// height} of it, trimmed to its ink when `trim` is set, fitted to `pixels`
// (whole multiples when it's small enough to grow, so pixel art stays crisp).
function thumbnail(texture, region, pixels, trim) {
	const canvas = element("canvas", { width: pixels, height: pixels });
	if (!texture) return canvas;
	let { x, y, width, height } = region;
	if (trim) {
		const sheet = texture.pixels();
		let [minX, minY, maxX, maxY] = [Infinity, Infinity, -1, -1];
		for (let row = y; row < Math.min(y + height, sheet.height); row++) {
			for (let column = x; column < Math.min(x + width, sheet.width); column++) {
				if (sheet.data[(row * sheet.width + column) * 4 + 3] === 0) continue;
				minX = Math.min(minX, column);
				maxX = Math.max(maxX, column);
				minY = Math.min(minY, row);
				maxY = Math.max(maxY, row);
			}
		}
		if (maxX < 0) return canvas;
		[x, y, width, height] = [minX, minY, maxX - minX + 1, maxY - minY + 1];
	}
	const fit = Math.min(pixels / width, pixels / height);
	const scale = fit >= 1 ? Math.floor(fit) : fit;
	const context = canvas.getContext("2d");
	context.imageSmoothingEnabled = scale < 1;
	context.drawImage(texture.image, x, y, width, height, (pixels - width * scale) / 2, (pixels - height * scale) / 2, width * scale, height * scale);
	return canvas;
}

// Frame 0 of a character's idle strip (square frames).
function unitThumbnail(project, characterId, pixels = 32) {
	const character = project.characters.find((candidate) => candidate.id === characterId);
	const texture = character && project.textures.get(character.sprite);
	const canvas = thumbnail(texture, texture ? { x: 0, y: 0, width: texture.height, height: texture.height } : null, pixels, true);
	canvas.className = "unit-thumbnail";
	return canvas;
}

ns.Dom = { element, thumbnail, unitThumbnail, byId: (id) => document.getElementById(id) };

})(globalThis.MapEditor = globalThis.MapEditor || {});
