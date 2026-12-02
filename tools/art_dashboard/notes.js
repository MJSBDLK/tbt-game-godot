// Notes left on the art board, one JSON file each in tools/art_dashboard/notes
// (file names and shape: notes/README.md). Never required: they need the
// File System Access API and that folder picked once (folders.js).
// dashboard.js marks what can take a note (data-note-target, data-note-label)
// and calls decorate() after drawing, to give each a ✎.
"use strict";

(function (global) {

const { supported, rememberedFolder, connectFolder, hasFile } = global.ArtBoardFolders;
let element = null;  // dashboard.js's, from wire()

const Notes = {
	folder: null,
	notes: new Map(),  // file name → note
	editing: null,

	async restore() {
		if (!supported) return this.setStatus("unsupported");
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

// The ✎ buttons, the top bar's Notes button and the note dialog; then the
// folder picked last time, if the browser still allows it.
function wire(dashboardElement) {
	element = dashboardElement;
	document.addEventListener("click", (event) => {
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
	return Notes.restore();
}

global.ArtBoardNotes = { wire, decorate: () => Notes.decorate() };

})(window);
