# Art board

`index.html` in this folder, opened straight from disk (bookmark it): every
character's art, what's done, and what's next. Notes left on the board live in
`notes/`. The game-side facts come from `game_data.js`, written by
`game_data_generator.gd` (its header says when to re-run it); the rules
themselves are `board_logic.js`.

`class_trees.html` (the top bar's "Class trees") is the class tree editor:
each unit's promotion tree, drawn as a tree, saved straight into the game's
`data/classes/` (its README is the format). Connect it once to that folder,
the same way as notes. Rules: `class_tree_logic.js`
(`node --test tools/art_dashboard/class_tree_test.js`).

## What each character needs

| Character asset                                  | If missing, the game shows          | Needed for |
|--------------------------------------------------|-------------------------------------|------------|
| Idle still frame, pivot checked                  | nothing: the unit can't appear      | orange     |
| Idle animation                                   | the still (all the game plays today)| orange     |
| Line art + square portrait crop                  | a crop of the sprite's head         | orange     |
| Melee clip, if any move hits from 1 tile         | its ranged clip, else the nudge     | yellow     |
| Ranged clip, if any move hits from 2+ tiles      | its melee clip, else the nudge      | yellow     |
| Physical/special clip per reach its moves use    | the same reach's other-kind clip    | green      |
| cast, if it has support moves                    | its melee clip, then ranged (open*) | green      |
| hurt / dodge / death                             | a code-drawn flash or fade          | green      |
| Crit clip per reach its moves use                | the normal attack clip              | extra      |
| 92×92 pixel portrait                             | the line-art crop                   | retired    |
+ Red = short of orange: no idle animation or no line art (a still alone
  stays red; so does `placeholder_unit.png`). Orange = idle animation + line
  art, short of yellow. Yellow = good enough, ships in alpha. Green = done.
  Extra = its own box on the board, never counted: nothing plays crits yet.
  Two reaches in code: 1 tile = melee, 2+ = ranged. "Its moves" = the whole
  basePoolMoves, not the 4 equipped, so a swap never changes a color. A plain
  `melee`/`ranged` clip covers both kinds: each kind has its own box, and the
  plain clip fills it dimmed with an "= Melee" badge (counts; draw its own
  only if it should look different).
+ Layout: one collapsible row per character. Closed = a pip per box, so rows
  line up like a grid; open = the boxes grouped by the color that needs them.
  First visit opens the next-up character; after that the board remembers.
+ Class variants (not needed for alpha, never counted): the character redrawn
  for each class its tree promotes into, mostly recolors. Each variant needs
  every box, because a recolor shows in every clip. Its files are
  `<id>_<class>` (`spaceman_jetpack.aseprite`, `art/lineart_fullres/spaceman_jetpack.png`).
  A missing box shows, dimmed, the art of the class it promotes from
  ("= Squire"). The trees are `data/classes/trees/<id>.json` (a character
  with none has nothing designed past its class); each slot's `art` says
  how that variant gets made. The board has a collapsible "Class trees"
  panel (every character's tree, undesigned slots dashed, then trees for
  units with no character yet, like Harold's Bugler, with their notes) and,
  in each open row, a collapsible copy of that character's tree. Click a
  class to see its boxes.
+ Background: last in an open row, collapsed, what's written about the
  character to animate from: its in-game service record, class tree notes,
  brief (`notes/briefs/<id>.md`) and character sheet
  (`data/characters/<characterId>.js`). A character with nothing written has
  no dropdown. It comes through `game_data.js`, so edits show after regenerating.
+ Characters are keyed by their JSON file name (`spaceman`, `maam`), never
  `characterId`. JSON files are never renamed: saves store their paths.
+ The board tracks the renames: any file whose declared path isn't the
  convention path shows up with its target name, and drops off once renamed.
  Renames happen in Aseprite (tags + file names); the exporter rebuilds file
  names from tags, so renaming a PNG gets undone.
+ Unused line art (battle chicken's, etc.) isn't flagged. Mounts are concept art.
+ Placeholders: art that's in the game but not good enough yet (none right
  now) is listed in `tools/art_dashboard/placeholders.js` with the reason.
  The box shows it with a red "placeholder" badge and the reason, and it
  doesn't count toward a color.
+ Drawn, not exported: a tag in the character's `.aseprite` with no PNG yet.
  The box shows a purple "export" badge and a half-full pip, and doesn't count
  until it's exported (the game reads only PNGs). The page can only read the
  `.aseprite` files once "Scan now" is pointed at `art/sprites/characters`
  (read-only, asked once per session); `aseprite_tags.js` reads the tags the
  way the exporter does. "Scan now" also re-checks every file, for a board
  left open on another screen; alt-tabbing back re-checks too.
+ Every checked box shows a keyframe: attacks and reactions their hit frame
  (the exporter's marker, else the middle frame), idle its first frame, line
  art its portrait crop. Frame count comes live from the strip's width ÷
  height (every character canvas is square), so a fresh export shows without
  waiting on regenerated data. Hovering a box plays the clip; clicking it
  opens it full size: a clip plays its whole canvas (Space pauses, arrows
  step frames), line art shows whole, and ← → (or ‹ Previous, Next ›) go
  through every character's line art in board order, without closing it.
  "Hide landmarks" (L) shows just the art, until the page reloads.
  It redraws when you alt-tab back, so it can stay open beside Aseprite
  while you export.
+ Landmarks: line art's full view has a panel for three points, the eyes,
  the chin and the floor, that every portrait crop is worked out from. Click
  the art to place the lit point; drag a point to move it. The floor starts
  measured (the lowest ink; a page photo has none, so click it). "Face
  turned" says where the face points (not where the eyes glance): a turned
  face's eyes sit off the middle of the head, so the crop shifts back onto
  the head. A fourth step, "Height to", is optional: for a pose the head
  doesn't measure (hunched, crouched, sitting, floating), the line where
  its head would be standing straight on the floor line; for a creature,
  wherever its height reaches. A floater's floor stays the ground, where
  its shadow falls, so it keeps its hover in the lineup. "Crop size" is for
  a character the usual framing doesn't suit; dragging the square on the
  art moves it (with no step lit; Shift keeps it on one axis), for a hat or
  hair that meets its edge: no one eye line suits every head. Each change saves at once,
  beside the PNG as `<name>.landmarks.json`, after `art/lineart_fullres` is
  picked once (read and write). With that folder picked, a line-art box
  missing any of the three shows a blue "mark" badge.
  The game doesn't read landmarks yet: "In the game now" is still the hand
  crop, and the framing is a draft (`PORTRAIT_FRAMING` in board_logic.js).
  The file, in fractions of the art's width and height (`top`, Height to,
  only once placed; `crop_scale` only when it isn't 1; `crop_offset`, the
  dragged square's move in its own side lengths, only once dragged;
  `height`, in inches, once the lineup sets it):
  ```json
  {"eyes": [0.5664, 0.278], "chin": [0.537, 0.332], "floor": 0.873, "top": 0.21, "facing": "left", "crop_scale": 1.25, "crop_offset": [0, 0.08], "height": 68}
  ```
+ Lineup (a panel above the rows): every character whose line art has its
  eyes, chin and floor placed, on one floor at one scale, by height. How
  tall the drawing stands comes from the points: floor to the top of the
  head, one eyes-to-chin length above the eyes, so hats and hair don't
  count; or to its Height to line, when it has one. A dashed tick on each
  shows which (yellow: Height to). Drag a character up or down to change
  its height, or type it under them (6'3", 6.5 or 75); it saves into the
  landmarks file. No height yet: it stands faded at 5'8". Click one to move
  its points; line art without them waits in a row of names underneath.
  Over everyone, the draft dialogue screen (`DIALOGUE_SCREEN` in
  board_logic.js): its top edge hangs just under Ernesto's chin, so his
  face is off the top (his running gag). Anyone whose chin would sit low is
  raised until it clears the dialog box by `chinClearance`; the floor is
  off screen, so only their size says they're short. Three views (the board
  remembers which): "Heights only" hides the screen and every marker (eye
  ticks, height ticks, the ruler), to see if the art's proportions feel
  right side by side; "Under the screen" keeps everyone on the floor beneath
  it; "As in dialogue" draws the short raised, over a dashed line for what
  they'd stand on. A raise so big their feet would show over the box is
  flagged "stand it on a box". Canon heights so far: Ernesto 7'0", Grasker
  6'0". The game doesn't read heights yet.
+ *Open question for RQD (todo.md # Claude): your old row said "nothing, use
  particles on map"; the code plays the melee clip (Ernesto/Keener/Spaceman/
  Grasker swing for Exhale today). Which is right?
