// The map editor's shared core, for Node: the CLI (../mapedit.js) and the
// tests. The page loads the same files, in the same order, as plain script
// tags in ../index.html (tests/core_test.js pins the two lists together).
//
// Each file adds one object to globalThis.MapEditor and reads the ones
// before it from there: no bundler, and the page runs from file://, where
// browsers refuse ES modules.
//
//   godot_text     .tres / .tscn text → sections and values
//   tileset        battle_tileset.tres → the brushes a map can be painted with
//   map_scene      a map .tscn ⇄ four layers of cells (the only map format)
//   autotile       which tile of a Webtyler sheet each painted cell shows
//   terrain_rules  what the paint means in play: terrain, walkability, spawns
//   ops            every edit (paint, erase, fill, boundary), undoable
//   draw_list      what the map looks like, following the game's renderer
//   project        loading the game's files, saving maps and the manifest
//   encounter      enemy placement from a plan of dials, and what it adds up to
//   validate       what's wrong with a map before the game finds out
"use strict";

const FILES = ["godot_text", "tileset", "map_scene", "autotile", "terrain_rules", "ops", "draw_list", "project", "encounter", "validate"];
for (const file of FILES) require(`./${file}.js`);

module.exports = Object.assign(globalThis.MapEditor, { FILES });
