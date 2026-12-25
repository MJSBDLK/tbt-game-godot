// The slice of Godot's text resource format (.tres / .tscn) the map editor
// reads: `[tag key=value ...]` section headers and the `key = value` lines
// under them. Every property keeps its character range, so a caller can
// splice one line and leave the rest of the file byte-for-byte alone.
"use strict";

(function (ns) {

// Where a value that starts at `from` ends: the first newline outside any
// string or bracket. Godot wraps long arrays and dictionaries over lines.
function valueEnd(text, from) {
	let depth = 0;
	let inString = false;
	for (let index = from; index < text.length; index++) {
		const character = text[index];
		if (inString) {
			if (character === "\\") index++;
			else if (character === "\"") inString = false;
		} else if (character === "\"") inString = true;
		else if (character === "(" || character === "[" || character === "{") depth++;
		else if (character === ")" || character === "]" || character === "}") depth--;
		else if (character === "\n" && depth <= 0) return index;
	}
	return text.length;
}

// `name="X" type="TileMapLayer" unique_id=12` → {name: "X", type: ..., unique_id: 12}
function parseAttributes(source) {
	const attributes = {};
	let index = 0;
	while (index < source.length) {
		while (index < source.length && /\s/.test(source[index])) index++;
		const equals = source.indexOf("=", index);
		if (equals < 0) break;
		const key = source.slice(index, equals).trim();
		let end = equals + 1;
		let depth = 0;
		let inString = false;
		for (; end < source.length; end++) {
			const character = source[end];
			if (inString) {
				if (character === "\\") end++;
				else if (character === "\"") inString = false;
			} else if (character === "\"") inString = true;
			else if (character === "(" || character === "[") depth++;
			else if (character === ")" || character === "]") depth--;
			else if (/\s/.test(character) && depth <= 0) break;
		}
		attributes[key] = parseValue(source.slice(equals + 1, end));
		index = end;
	}
	return attributes;
}

// Every section of the file, in order:
//   {tag, attributes, start, headerEnd, end, properties: [{key, raw, start, end}]}
// `start`/`end` are character offsets; a property's range covers its whole
// line, newline included. `headerEnd` is just past the header's newline.
function parseSections(text) {
	const sections = [];
	let current = null;
	let index = 0;
	while (index < text.length) {
		let lineEnd = text.indexOf("\n", index);
		if (lineEnd < 0) lineEnd = text.length;
		const line = text.slice(index, lineEnd);
		if (line.startsWith("[") && line.trimEnd().endsWith("]")) {
			if (current) current.end = index;
			const inner = line.trimEnd().slice(1, -1);
			const space = inner.search(/\s/);
			current = {
				tag: space < 0 ? inner : inner.slice(0, space),
				attributes: space < 0 ? {} : parseAttributes(inner.slice(space + 1)),
				start: index,
				headerEnd: Math.min(lineEnd + 1, text.length),
				end: text.length,
				properties: [],
			};
			sections.push(current);
			index = lineEnd + 1;
			continue;
		}
		const equals = line.indexOf(" = ");
		if (current && equals > 0) {
			const end = valueEnd(text, index + equals + 3);
			current.properties.push({
				key: line.slice(0, equals),
				raw: text.slice(index + equals + 3, end),
				start: index,
				end: Math.min(end + 1, text.length),
			});
			index = end + 1;
			continue;
		}
		index = lineEnd + 1;
	}
	return sections;
}

function splitArguments(source) {
	const parts = [];
	let depth = 0;
	let inString = false;
	let start = 0;
	for (let index = 0; index < source.length; index++) {
		const character = source[index];
		if (inString) {
			if (character === "\\") index++;
			else if (character === "\"") inString = false;
		} else if (character === "\"") inString = true;
		else if (character === "(" || character === "[" || character === "{") depth++;
		else if (character === ")" || character === "]" || character === "}") depth--;
		else if (character === "," && depth === 0) {
			parts.push(source.slice(start, index));
			start = index + 1;
		}
	}
	if (source.slice(start).trim() !== "") parts.push(source.slice(start));
	return parts;
}

// A raw value as JavaScript: strings, numbers, booleans and null as
// themselves; `Name(a, b)` as {type: "Name", args: [a, b]}. Anything else
// (arrays, dictionaries) comes back as the raw text.
function parseValue(raw) {
	const source = raw.trim();
	if (source === "true") return true;
	if (source === "false") return false;
	if (source === "null") return null;
	if (source.startsWith("\"") && source.endsWith("\"")) {
		return source.slice(1, -1).replace(/\\(.)/g, (_, escaped) => (escaped === "n" ? "\n" : escaped === "t" ? "\t" : escaped));
	}
	if (/^-?\d+(\.\d+)?(e-?\d+)?$/.test(source)) return Number(source);
	const call = /^(&?[A-Za-z_]\w*)\(([\s\S]*)\)$/.exec(source);
	if (call) return { type: call[1], args: splitArguments(call[2]).map(parseValue) };
	return source;
}

function property(section, key) {
	const found = section.properties.find((entry) => entry.key === key);
	return found ? parseValue(found.raw) : undefined;
}

ns.GodotText = { parseSections, parseValue, property };

})(globalThis.MapEditor = globalThis.MapEditor || {});
