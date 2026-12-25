---
name: map-editor
description: Builds, edits, checks and pictures battle maps and their enemy lineups through the map editor's CLI (tools/map_editor/mapedit.js). Use when asked to make or change a map, paint terrain/modifiers/decorations/spawns, place or tune enemies or difficulty on a map, check a map for problems, or screenshot a map or the editor page. Never hand-edit a map .tscn's tile_map_data or a mission's "enemies" list.
---

# Map editor (CLI)

`node tools/map_editor/mapedit.js help` is the reference: every command, edit
op and encounter dial. The page (`tools/map_editor/index.html`) runs the same
core; `tools/map_editor/README.md` is the person's guide, `core/index.js` the
code map. In a VS Code terminal, prefix with `env -u LD_LIBRARY_PATH`.

Positions are game-grid cells: x east, y NORTH (the manifest's `"at"`). A
multi-cell piece is placed by its north-west cell.

## Loop

1. **Look**: `maps`, then `show <map>` (terrain as text, spawns, lineup) and
   `info <map>` (what's painted on each layer, findings). `palette` lists the
   brushes by layer and what each piece does to the terrain.
2. **Edit**: `apply <map> --ops '<json list>'` (`--dry-run` first when
   unsure). Ops: paint, rect, fill, erase, clear, boundary, enemy. Autotile
   sheets fit their own edges; never pick tile coordinates. `new <name>
   --size WxH` starts a map (floor, margin and boundary included).
3. **Enemies**: `encounter <map> [dials]` prints the proposal and its readout;
   add `--write` to keep it. No dials = the readout of what's there. The
   stored plan is the starting point, so pass only the dial that changes.
   Hand-placed enemies are pinned and survive (`--unpin` releases them);
   single tweaks go through `apply` with an `"enemy"` op.
4. **Check**: `validate <map>` must show no ERROR. Read the WARNINGs: a
   charging enemy that can't reach the squad is usually a mistake.
5. **See it**: `render <map> <out.png>` (the map; `--plain` = as the game
   draws it), then Read the PNG. `shot <map> <out.png> --layer enemies` is the
   editor PAGE in a headless browser, for checking the tool itself.

## Tuning difficulty

Change one dial, read the readout, repeat: enemies per deploy slot, level
offsets against the squad's median, and the enemy turn each charger arrives
are the numbers that move. Presets (`--preset easy|normal|hard|brutal`) set
count, strength and aggression from the deploy slots. The same plan always
gives the same enemies; `--reroll` or `--seed` gives another arrangement.
Report the readout to RQD in plain words, never as a made-up score.

## Rules that bite

- Modifier layer = gameplay (the piece's terrain REPLACES the floor's);
  decoration layer = looks only. Same brushes, different layer.
- A map needs floor under everything, a boundary, player spawns, enemy
  spawns. Paint floor a couple of cells past the boundary: the game's edge
  fade falls there.
- The editor writes map scenes and `data/missions/mission_manifest.json`,
  nothing else. A map joins the campaign only via `CAMPAIGN_MISSIONS` in
  `scripts/ui/start_screen.gd` (ask before editing it).
- New art isn't registered here: that's the Godot-side checklist in
  `data/design/terrain_modifiers_and_decorations.md`.
- After changing anything under `tools/map_editor/`:
  `node --test "tools/map_editor/tests/*_test.js"`.
