# Map editor

`index.html` in this folder: paint a battle map and place its enemies. It
works on the game's own files in place (the map scenes in
`scenes/battle/maps/`, and each map's enemy lineup in
`data/missions/mission_manifest.json`), so there is nothing to export and
Godot can open the same map at any time.

## Opening it

- **Chrome or Edge:** open `index.html` straight from disk (bookmark it),
  click "Connect the game folder" and pick `tbt-game-godot`. The browser asks
  again once per session.
- **Any other browser** (Firefox, Safari, Brave): run
  `node tools/map_editor/mapedit.js serve` in the game's folder and open the
  address it prints. Works on Mac and Linux alike; nothing to install but Node.

## Painting

| Layer (key)     | What goes on it                                                        |
|-----------------|------------------------------------------------------------------------|
| Terrain (1)     | The floor. Sheets made with Webtyler shape their own edges as you paint |
| Modifiers (2)   | Pieces that change the terrain under them: a tree is cover, a wall blocks |
| Decorations (3) | The same pieces, for looks only                                         |
| Spawns (4)      | The squad's deploy slots, and the boundary of the playable map          |
| Enemies (5)     | Who the enemy fields, where, and how hard (below)                       |

- Tools: Brush (B), Box (R), Fill (F), Erase (E), Pick (I). Right-drag erases
  with any tool; Alt-click picks what's under the cursor. Ctrl+Z / Ctrl+Shift+Z,
  Ctrl+S. G toggles the grid, T the walkability tint, 0 fits the map.
- The palette is the game's tileset (`resources/battle_tileset.tres`), read
  live. New art still gets registered in Godot the usual way
  (`data/design/terrain_modifiers_and_decorations.md`); reload the page and
  it's in the palette.
- **This cell** (right side) says how the cell under the cursor plays: the
  terrain it ends up as, who can walk it and at what cost, its cover.
- **Findings** lists what the game would trip on (a spawn on water, an enemy
  that can't reach the squad, a lineup that names nobody). Click one to go there.
- Save rewrites only the layers that changed. If the map changed on disk
  since it was opened (saved from Godot meanwhile), Save stops instead of
  overwriting it.

## Enemies

The Enemies layer places a whole lineup from a few dials, and every change
shows on the board at once:

- **Easy / Normal / Hard / Brutal** set the first three dials from the number
  of deploy slots.
- **Enemies, Groups**: how many, and in how many clusters.
- **Strength**: their levels against the squad's (the spawn stamps' level buckets).
- **Aggression**: how many charge from turn 1; the rest hold their ground
  until the squad steps into reach. The nearest group turns first.
- **Distance**: from the squad's doorstep to the far end of the map.
- **Roster**: who shows up, by share. **Leader** and **Guards**: one enemy
  holding the back, a rank above the rest, with bodyguards.
- **Re-roll**: another arrangement of the same plan.

Click an enemy to change who it is, its order or its level; drag it to move
it; click empty ground to add one; right-click removes. An enemy touched by
hand is pinned (yellow mark): the dials and re-rolls leave it alone. A map
whose enemies were placed before the dials existed starts with all of them
pinned.

"What the squad meets" is the readout: enemies per deploy slot, who, orders,
levels against the squad's median, and the turn each charger arrives if the
squad stands still. Facts to tune by, not a score.

Saved as: an Enemy stamp per enemy on the map (where, and the level bucket),
the mission's `"enemies"` list in the manifest (who, and the order), and the
dials themselves under `"encounter"` beside it, which the game never reads.

A map plays in the campaign once it's listed in `CAMPAIGN_MISSIONS`
(`scripts/ui/start_screen.gd`); until then, run its scene from Godot.

## From a terminal

`node tools/map_editor/mapedit.js help` lists everything. The same code as
the page, on the same files:

```
node tools/map_editor/mapedit.js maps
node tools/map_editor/mapedit.js show test_map_03
node tools/map_editor/mapedit.js render test_map_03 /tmp/map.png
node tools/map_editor/mapedit.js new mission_04 --size 20x11
node tools/map_editor/mapedit.js apply mission_04 --ops '[{"op": "rect", "layer": "terrain", "brush": "Water", "from": [-2, 5], "to": [-1, -5]}]'
node tools/map_editor/mapedit.js encounter mission_04 --preset hard --leader napdawg --guards 2 --write
node tools/map_editor/mapedit.js validate
```

Positions are game-grid cells, x east and y north, as in the manifest.

## Tests

`node --test "tools/map_editor/tests/*_test.js"`: the core against the real
maps (autotiling must match what Godot painted), enemy placement, the local
server's write guards, and the page itself driven in a headless browser.
Tests that save do it in a throwaway copy.

## How it's built

`core/index.js` is the map of the code. The editor keeps no copy of any game
rule: terrain rules, shadow knobs, level bands, the enemy pool and the
campaign list are read from the game's own files when it opens
(`core/project.js` names each one). If one of those moves, the editor stops
with a message naming it.

Not in it yet: mission objectives, copy and paste, and registering new art
into the tileset (Godot does that).
