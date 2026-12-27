// tools/character_test.js — the staleness guard for tools/character.js.
//
// Run: node --test tools/character_test.js
//
// Two directions, both must hold:
//   1. every name, alias and sheet the tool knows leads to a real character and file;
//   2. every brief and sheet on disk belongs to a character.
// Fails means: a rename, a new character, a moved doc, or a stale alias.
// Fix tools/aliases.json or the docs — not this test.
'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const character = require('./character.js');

const SHEETS_DIR = path.resolve(__dirname, '..', '..', 'tbt-game-unity', 'Assets', 'Docs', 'Characters');
const NO_SHEETS = fs.existsSync(SHEETS_DIR) ? false : 'no Unity repo beside this checkout';

test('roster is non-trivial', () => {
	const ids = character.roster();
	assert.ok(ids.length >= 30, `expected at least 30 characters, got ${ids.length}`);
});

test('every roster id resolves to itself', () => {
	for (const id of character.roster()) {
		assert.equal(character.resolveName(id), id);
	}
});

test('every alias and sheet entry points at a real roster id', () => {
	const { aliases, sheets } = character.loadAliases();
	const ids = new Set(character.roster());
	for (const [alias, target] of Object.entries(aliases)) {
		assert.ok(ids.has(target), `alias "${alias}" points at unknown id "${target}"`);
	}
	for (const id of Object.keys(sheets)) {
		assert.ok(ids.has(id), `sheet entry for unknown id "${id}"`);
	}
});

test('every sheet entry is a file on disk', { skip: NO_SHEETS }, () => {
	for (const id of Object.keys(character.loadAliases().sheets)) {
		assert.ok(character.docMap(id).sections.sheet.file, `${id}: its sheet in tools/aliases.json is missing`);
	}
});

test('every class a tree names has a pool file', () => {
	for (const id of character.roster()) {
		for (const entry of character.docMap(id).sections.classes) {
			if (entry.isDraft) continue; // a class in the making; no pool file expected
			assert.ok(entry.file, `${id}: pool class without a file: ${entry.className}`);
		}
	}
});

test('every brief and sheet on disk belongs to a character', () => {
	assert.deepEqual(character.dangling(), []);
});

test('ranking parses and the squad is ranked', () => {
	const ranked = character.rankingList();
	assert.ok(ranked.length >= 30, `expected at least 30 ranked entries, got ${ranked.length}`);
	for (const id of ['maam', 'ernesto', 'spaceman']) {
		assert.ok(ranked.includes(id), `squad member "${id}" missing from ranking`);
	}
});
