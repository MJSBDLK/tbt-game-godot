// How the page reaches the game's files (the `io` core/project.js asks for).
// Two ways in, one shape out:
//   - served by `mapedit.js serve`: the local server's /api (any browser);
//   - opened from disk (file://): the project folder, picked once, through
//     the File System Access API (Chrome, Edge; Brave behind
//     brave://flags/#file-system-access-api).
// The picked folder is remembered in IndexedDB; the browser still asks once
// a session, on a click, before the page may use it again.
"use strict";

(function (ns) {

function httpIo() {
	const request = async (endpoint, path, options) => {
		const response = await fetch(`/api/${endpoint}?path=${encodeURIComponent(path)}`, options);
		if (!response.ok) throw new Error(`${path}: ${await response.text()}`);
		return response;
	};
	return {
		label: "local server",
		readText: async (path) => (await request("read", path)).text(),
		readBytes: async (path) => new Uint8Array(await (await request("read", path)).arrayBuffer()),
		list: async (path) => (await request("list", path)).json(),
		writeText: async (path, text) => {
			await request("write", path, { method: "PUT", headers: { "X-Map-Editor": "1" }, body: text });
		},
	};
}

function folderIo(root) {
	const directory = async (path) => {
		let handle = root;
		for (const part of path.split("/").filter(Boolean)) handle = await handle.getDirectoryHandle(part);
		return handle;
	};
	const file = async (path, create) => {
		const split = path.lastIndexOf("/");
		return (await directory(path.slice(0, Math.max(split, 0)))).getFileHandle(path.slice(split + 1), { create });
	};
	return {
		label: `folder "${root.name}"`,
		readText: async (path) => (await (await file(path, false)).getFile()).text(),
		readBytes: async (path) => new Uint8Array(await (await (await file(path, false)).getFile()).arrayBuffer()),
		list: async (path) => {
			const names = [];
			for await (const name of (await directory(path)).keys()) names.push(name);
			return names;
		},
		writeText: async (path, text) => {
			const writable = await (await file(path, true)).createWritable();
			await writable.write(text);
			await writable.close();
		},
	};
}

const HANDLE_KEY = "project";

function database() {
	return new Promise((resolve, reject) => {
		const request = indexedDB.open("tbt-map-editor", 1);
		request.onupgradeneeded = () => request.result.createObjectStore("handles");
		request.onsuccess = () => resolve(request.result);
		request.onerror = () => reject(request.error);
	});
}

async function storedFolder() {
	try {
		const store = (await database()).transaction("handles").objectStore("handles");
		return await new Promise((resolve) => {
			const request = store.get(HANDLE_KEY);
			request.onsuccess = () => resolve(request.result || null);
			request.onerror = () => resolve(null);
		});
	} catch (error) {
		return null;
	}
}

// What the page can do right now, without a click:
//   {io}                    ready (served, or the folder is still granted)
//   {needsFolder, remembered}   wait for a click, then call pickFolder
//   {unsupported}           opened from disk in a browser with no folder access
async function connect() {
	if (location.protocol.startsWith("http")) return { io: httpIo() };
	if (typeof showDirectoryPicker !== "function") return { unsupported: true };
	const remembered = await storedFolder();
	if (remembered && (await remembered.queryPermission({ mode: "readwrite" })) === "granted") return { io: folderIo(remembered) };
	return { needsFolder: true, remembered };
}

// On a click: the remembered folder again, else the picker. null when the
// person backs out; throws when the folder isn't the game project.
async function pickFolder(remembered) {
	let handle = remembered;
	if (!handle || (await handle.requestPermission({ mode: "readwrite" })) !== "granted") {
		try {
			handle = await showDirectoryPicker({ id: "tbt-map-editor", mode: "readwrite" });
		} catch (error) {
			if (error.name === "AbortError") return null;
			throw error;
		}
	}
	try {
		await handle.getFileHandle("project.godot");
	} catch (error) {
		throw new Error(`"${handle.name}" has no project.godot: pick the game's folder (tbt-game-godot)`);
	}
	try {
		(await database()).transaction("handles", "readwrite").objectStore("handles").put(handle, HANDLE_KEY);
	} catch (error) {
		// A private window can't remember; the folder still works this session.
	}
	return folderIo(handle);
}

// A texture for the canvas: {width, height, image, pixels()}. `pixels` reads
// the RGBA back (core/draw_list.js casts shadows from it), once.
async function loadTexture(io, path) {
	const image = await createImageBitmap(new Blob([await io.readBytes(path)], { type: "image/png" }));
	let pixels = null;
	return {
		width: image.width,
		height: image.height,
		image,
		pixels() {
			if (!pixels) {
				const canvas = new OffscreenCanvas(image.width, image.height);
				const context = canvas.getContext("2d", { willReadFrequently: true });
				context.drawImage(image, 0, 0);
				pixels = { width: image.width, height: image.height, data: context.getImageData(0, 0, image.width, image.height).data };
			}
			return pixels;
		},
	};
}

// Every texture in `paths` into `textures`; a missing file is skipped (the
// piece draws as nothing and the findings say why).
async function loadTextures(io, paths, textures) {
	await Promise.all(paths.filter((path) => !textures.has(path)).map(async (path) => {
		try {
			textures.set(path, await loadTexture(io, path));
		} catch (error) {
			console.warn(`Map editor: couldn't load ${path}`, error);
		}
	}));
}

ns.Io = { connect, pickFolder, loadTextures, folderIo };

})(globalThis.MapEditor = globalThis.MapEditor || {});
