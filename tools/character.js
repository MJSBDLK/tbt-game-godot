// tools/character.js — find and print every document that describes a character.
//
// Read-only: docs print verbatim, so a brief or sheet can change format freely.
// It parses only the ranking, the class trees and whether a class has a schedule.
// Staleness guard: tools/character_test.js. Hand-maintained state: tools/aliases.json.
//
// Usage:
//   node tools/character.js <name>                     doc map for one character
//   node tools/character.js <name> --dump              print every doc, in reading order
//   node tools/character.js <name> --dump brief sheet  only named sections
//   node tools/character.js --list                     roster, ranking order, with doc status
//
// Sections: brief sheet data meta tree classes
'use strict';

const fs = require('fs');
const path = require('path');

const PROJECT_ROOT = path.resolve(__dirname, '..');
const UNITS_DIR = path.join(PROJECT_ROOT, 'data', 'characters');
const BRIEFS_DIR = path.join(PROJECT_ROOT, 'tools', 'art_dashboard', 'notes', 'briefs');
const SHEETS_DIR = path.resolve(PROJECT_ROOT, '..', 'tbt-game-unity', 'Assets', 'Docs', 'Characters');
const TREES_DIR = path.join(PROJECT_ROOT, 'data', 'classes', 'trees');
const POOL_DIR = path.join(PROJECT_ROOT, 'data', 'classes', 'pool');
const RANKING_FILE = path.join(PROJECT_ROOT, 'tools', 'art_dashboard', 'ranking.js');
const ALIASES_FILE = path.join(__dirname, 'aliases.json');

const SECTION_ORDER = ['brief', 'sheet', 'data', 'meta', 'tree', 'classes'];
const IGNORED_BRIEFS = new Set(['template.md']);
const IGNORED_SHEETS = new Set(['template.js', 'all_characters.js']);

const norm = (s) => s.toLowerCase().trim();
const stem = (file) => file.replace(/\.[^.]+$/, '');
const rel = (p) => path.relative(PROJECT_ROOT, p);
const exists = (p) => Boolean(p) && fs.existsSync(p);
const readJson = (p) => JSON.parse(fs.readFileSync(p, 'utf8'));

function stems(dir, ext) {
	if (!fs.existsSync(dir)) return [];
	return fs
		.readdirSync(dir)
		.filter((f) => f.endsWith(ext) && fs.statSync(path.join(dir, f)).isFile())
		.map((f) => stem(f))
		.sort();
}

// Canonical roster: top-level <id>.json files in data/characters/.
// Subfolders (alpha/) hold variants and are not roster entries.
function roster() {
	return stems(UNITS_DIR, '.json');
}

function loadAliases() {
	const raw = readJson(ALIASES_FILE);
	return { aliases: raw.aliases || {}, sheets: raw.sheets || {} };
}

function resolveName(query) {
	const q = norm(query);
	const ids = roster();
	if (ids.includes(q)) return q;
	const underscored = q.replace(/\s+/g, '_');
	if (ids.includes(underscored)) return underscored;
	const { aliases, sheets } = loadAliases();
	if (aliases[q]) return aliases[q];
	for (const [id, file] of Object.entries(sheets)) {
		if (stem(norm(file)) === q) return id;
	}
	return null;
}

function rankingList() {
	try {
		const src = fs.readFileSync(RANKING_FILE, 'utf8');
		const match = src.match(/ART_DASHBOARD_RANKING\s*=\s*\[([\s\S]*?)\]/);
		if (!match) return [];
		return [...match[1].matchAll(/"([^"]+)"/g)].map((m) => m[1]);
	} catch {
		return [];
	}
}

function treeClassEntries(treeFile) {
	const tree = readJson(treeFile);
	const entries = [{ className: tree.base, draftName: null, depth: 0 }];
	const walk = (node, depth) => {
		for (const p of node.promotions || []) {
			entries.push({ className: p.class, draftName: p.draft ? p.draft.name : null, depth });
			walk(p, depth + 1);
		}
	};
	for (const p of tree.promotions || []) walk(p, 1);
	return entries;
}

// An empty `class` is the project's draft placeholder (see the "draft" test in
// class_tree_test.js): a class in the making, in the tree only, no pool file yet.
function classStatus(entry) {
	const { className, draftName, depth } = entry;
	if (!className) {
		return { className, draftName, depth, isDraft: true, file: null, hasSchedule: false };
	}
	const poolFile = path.join(POOL_DIR, className + '.json');
	if (!exists(poolFile)) {
		return { className, draftName: null, depth, isDraft: false, file: null, hasSchedule: false };
	}
	return {
		className,
		draftName: null,
		depth,
		isDraft: false,
		file: rel(poolFile),
		hasSchedule: 'schedule' in readJson(poolFile),
	};
}

function docMap(id) {
	const { sheets } = loadAliases();
	const briefFile = path.join(BRIEFS_DIR, id + '.md');
	const sheetFile = sheets[id] ? path.join(SHEETS_DIR, sheets[id]) : null;
	const dataFile = path.join(UNITS_DIR, id + '.json');
	const metaFile = path.join(UNITS_DIR, id + '.js');
	const treeFile = path.join(TREES_DIR, id + '.json');
	const classes = exists(treeFile) ? treeClassEntries(treeFile).map((e) => classStatus(e)) : [];
	const ranked = rankingList();
	const rankPos = ranked.indexOf(id);
	return {
		id,
		sections: {
			brief: { file: exists(briefFile) ? rel(briefFile) : null },
			sheet: { file: exists(sheetFile) ? rel(sheetFile) : null },
			data: { file: exists(dataFile) ? rel(dataFile) : null },
			meta: { file: exists(metaFile) ? rel(metaFile) : null },
			tree: { file: exists(treeFile) ? rel(treeFile) : null },
			classes,
		},
		rank: rankPos === -1 ? null : { position: rankPos + 1, of: ranked.length },
	};
}

function dangling() {
	const ids = new Set(roster());
	const { sheets } = loadAliases();
	const claimedSheets = new Set(Object.values(sheets).map((f) => stem(norm(f))));
	const out = [];
	for (const f of (fs.existsSync(BRIEFS_DIR) ? fs.readdirSync(BRIEFS_DIR).sort() : [])) {
		if (f.endsWith('.md') && !IGNORED_BRIEFS.has(f) && !ids.has(stem(f))) {
			out.push('brief  ' + rel(path.join(BRIEFS_DIR, f)));
		}
	}
	for (const f of (fs.existsSync(SHEETS_DIR) ? fs.readdirSync(SHEETS_DIR).sort() : [])) {
		if (f.endsWith('.js') && !IGNORED_SHEETS.has(f) && !claimedSheets.has(stem(norm(f)))) {
			out.push('sheet  ' + rel(path.join(SHEETS_DIR, f)));
		}
	}
	return out;
}

function levenshtein(a, b) {
	const dp = [];
	for (let i = 0; i <= a.length; i++) dp.push([i]);
	for (let j = 0; j <= b.length; j++) dp[0][j] = j;
	for (let i = 1; i <= a.length; i++) {
		for (let j = 1; j <= b.length; j++) {
			dp[i][j] = Math.min(
				dp[i - 1][j] + 1,
				dp[i][j - 1] + 1,
				dp[i - 1][j - 1] + (a[i - 1] === b[j - 1] ? 0 : 1)
			);
		}
	}
	return dp[a.length][b.length];
}

function closeMatches(query) {
	const q = norm(query);
	return roster()
		.filter((id) => id.includes(q) || levenshtein(q, id) <= 2)
		.slice(0, 5);
}

function printDangling() {
	const lines = dangling();
	if (!lines.length) return;
	console.log('  dangling — unattributed docs; fix tools/aliases.json or the tests fail');
	for (const l of lines) console.log('    ' + l);
}

function printMap(map) {
	console.log(`${map.id} — ${map.rank ? `rank ${map.rank.position} of ${map.rank.of}` : 'not in ranking'}`);
	for (const name of SECTION_ORDER) {
		if (name === 'classes') {
			if (!map.sections.classes.length) {
				console.log('  classes  (no tree)');
				continue;
			}
			for (const c of map.sections.classes) {
				const pad = '  '.repeat(c.depth);
				if (c.isDraft) {
					console.log(`  classes  ${pad}${c.draftName ? `draft: ${c.draftName}` : 'unnamed'} — not a pool class yet`);
					continue;
				}
				const status = c.hasSchedule ? 'schedule ✓' : 'no schedule';
				console.log(`  classes  ${pad}${c.className} — ${status}${c.file ? '' : ' (pool file missing)'}`);
			}
			continue;
		}
		const file = map.sections[name].file;
		console.log(`  ${name.padEnd(8)} ${file || '(none)'}`);
	}
	printDangling();
}

function dumpFile(abs) {
	console.log(`\n=== ${path.relative(PROJECT_ROOT, abs)} ===\n`);
	process.stdout.write(fs.readFileSync(abs, 'utf8') + '\n');
}

function printDump(map, wanted) {
	const order = SECTION_ORDER.filter((n) => !wanted.length || wanted.includes(n));
	for (const name of order) {
		if (name === 'classes') {
			// Both branches of a tree can end in one shared class: print it once.
			const files = new Set(map.sections.classes.map((c) => c.file).filter(Boolean));
			for (const file of files) dumpFile(path.resolve(PROJECT_ROOT, file));
			continue;
		}
		const file = map.sections[name].file;
		if (file) dumpFile(path.resolve(PROJECT_ROOT, file));
	}
	printDangling();
}

function printList() {
	const ranked = rankingList();
	const ids = roster();
	const order = [
		...ranked.filter((id) => ids.includes(id)),
		...ids.filter((id) => !ranked.includes(id)),
	];
	console.log(`roster — ${ids.length} characters (${ranked.length} ranked)`);
	for (const id of order) {
		const m = docMap(id);
		const mark = (n) => {
			if (n === 'classes') return m.sections.classes.length ? '✓' : '·';
			return m.sections[n].file ? '✓' : '·';
		};
		const rank = m.rank ? String(m.rank.position).padStart(2) : '—';
		console.log(
			`  ${rank}  ${id.padEnd(20)} brief${mark('brief')} sheet${mark('sheet')} data${mark('data')} meta${mark('meta')} tree${mark('tree')} class${mark('classes')}`
		);
	}
	printDangling();
}

function main(argv) {
	const args = argv.slice(2);
	if (args.includes('--list')) {
		printList();
		return 0;
	}
	const dump = args.includes('--dump');
	const positionals = args.filter((a) => !a.startsWith('--'));
	const sections = positionals.filter((a) => SECTION_ORDER.includes(a));
	const query = positionals.find((a) => !SECTION_ORDER.includes(a));
	if (!query) {
		console.log('usage: node tools/character.js <name> [--dump [sections...]] | --list');
		console.log('sections: ' + SECTION_ORDER.join(' '));
		return 2;
	}
	const id = resolveName(query);
	if (!id) {
		console.log(`unknown character: ${query}`);
		const near = closeMatches(query);
		if (near.length) console.log('did you mean: ' + near.join(', '));
		return 1;
	}
	const map = docMap(id);
	if (dump) printDump(map, sections);
	else printMap(map);
	return 0;
}

module.exports = {
	roster,
	resolveName,
	docMap,
	dangling,
	loadAliases,
	rankingList,
};

if (require.main === module) {
	process.exit(main(process.argv));
}