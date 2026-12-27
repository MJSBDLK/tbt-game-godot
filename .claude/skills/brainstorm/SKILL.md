---
name: brainstorm
description: Brainstorms a character's moves and passives with RQD, starting from their character brief, then lands the agreed kit as their class's schedule. Use when user says "/brainstorm", "/brainstorm <character>", "brainstorm <character>", or wants to design a character's or class's kit, moves, passives or schedule.
---

# Brainstorm a kit

A conversation with RQD, not a report. In: his character brief, free-form
answers to `tools/art_dashboard/notes/briefs/template.md`. Out: a class
schedule (`data/classes/README.md`; rules: §9 of
`data/design/class-and-promotion.md`). Characters are keyed by their JSON file
name in `data/characters/`. Several names = one session that compares kits.

The job is fit: a kit RQD reads and says "that's him". A shipped, well-specced
move the character would never use is a miss, however legal. Steps 3 and 4 are
where that's won.

## 0. No character named

`node tools/character.js --list`: the roster in ranking order with brief,
sheet, tree and class status. A brief's ✓ only means the file exists. Open the
front runners with `node tools/character.js <id>` (says whether the base class
has a `schedule` yet) and `--dump brief` (filled, or thin: sections empty).
Suggest the first ranked one that's filled with no schedule. Stop.

## 1. Read

- `node tools/character.js <id> --dump`: brief, sheet, data, tree and classes
  in reading order (map mode without `--dump` shows what exists first).
  The brief is RQD's newest word on them; where the older, longer sheet
  disagrees, the brief wins. Brief missing or thin: step 2. If the output is
  cut off, dump by section: `--dump brief sheet`, then `--dump data tree classes`.
- §9, and the header, Rules and "Mechanics no move can use yet" of
  `data/design/moves-and-passives.md`.

Look up, don't read whole: `data/moves/basic_move_bank.json` (castable, keyed by
name; field reference in the `MoveData` header), `data/passives.json` +
`PassiveRegistry` (a passive needs a handler to do anything), the wishlist
(`grep` a name before inventing it), and other classes' schedules (`grep` the
name in `data/classes/pool/`) for who else learns it.

## 2. Fill the gaps

No brief, or an empty section this class needs (a support class with no "help
or hinder"): ask that question in chat, one or two at a time. Save his answers
into `briefs/<id>.md` in the template's shape, in his words. Skip what he left
blank on purpose.

## 3. Read the character, before the catalog

Before opening the move bank or another class's schedule, write five lines
from the brief and sheet alone. They open the proposal, so RQD can correct the
read as well as the picks.

- **Is:** the handful of words the brief uses for them.
- **Isn't:** traits a stock soldier or hero kit would hand them that the brief
  rules out. "Honest" rules out tricks; "simple-minded" rules out schemes.
  "What would they never do?", the reactions and "How do they move?" are
  where these hide.
- **Body:** size, build, strength. Some moves need a body: tiny Napdawg can't
  shove anyone.
- **Job:** which of the brief's jobs they do (hit hard, take hits, set up,
  wreck plans, patch up), and which they don't.
- **Not yet:** what the tree saves for later. Tier 1 is them at the start of
  the game, so no types or powers that only arrive with a promotion (Squash's
  Plant typing waits for tier 3), and none of the growth the sheet places
  later in the story.

## 4. Propose

The five lines, then one table: the kit, then the lists dealt onto levels by
the tier-1 rhythm in §9 (tiers 2-3: list order only, their rhythm isn't laid
out).

| Lv | Move / passive | Spec | From the brief |

Find candidates from the read, not the catalog: for each brief answer, ask
what they'd do in a fight, then find the move or passive that does it, or
name a new one. Every row passes all six checks, or it's cut:

1. **Quote.** "From the brief" is their own words, copied from the brief (or
   the sheet), and it's the reason for the pick. A quote that has to be
   stretched to fit, or a paraphrase dressed as a quote, means the pick is
   wrong.
2. **Name.** A passive named for a trait (Bravery, Petulant, Loner) tells the
   player who this is. Use it only when the trait is in **Is**, never when
   it's in **Isn't**. One line deep in the sheet doesn't make a headline trait.
   The effect has to be the trait in action: Earnest on "can't miss after a
   miss" was a good name on an unrelated effect. The name sets the size too:
   a flaw word (Runt) promises a drawback with a niche, not a strong effect.
3. **Body.** Read the move's description, not just its name. Does it need a
   body or a power they don't have?
4. **Not yet.** Nothing from the **Not yet** line.
5. **Job.** It does a job they do. A support move on a fighter needs a brief
   answer that says they help that way.
6. **Duplicate.** A new passive: find its trigger and its payoff in the
   Passives index of `moves-and-passives.md` and read only the rows those two
   lines name. Sharing both is a duplicate; reuse that passive or change one.
   A near-copy of a trait's effect is a cue to find a different shape for the
   trait, not to settle for the nearest existing passive.
   A new move: grep its secondary's status name (Rooted, Bleed) in the Moves
   section. Status names don't drift, so the grep is enough.

- An `(open)` row beats filler. When nothing passes for a slot, leave it open
  with what it wants ("a goofy self-reposition") and ask. RQD would rather fill
  three gaps than cut eight rows.
- Reuse before inventing, when the move fits. Say whether a new move should
  spread wide (Shank: most bladed enemies) or stay narrow. Borrowing from
  another class's schedule: say whose. Most rows from one or two other kits
  means you've rebuilt that character, not this one.
- Spec: `Element/Kind pN rN accN, secondary` for moves; trigger then effect
  for passives. Mark `(needs X)` for a mechanic the engine lacks.
- The north star (Rules): name the choice each passive and secondary creates.
  A kit that's mostly number changes is the wrong shape; rework before showing it.
- Enemies field a random 4 of what they've learned (§9), so each move has to
  work without the others.
- The clip each move plays: melee (reach 1), ranged (2+), cast (Support), as
  `UnitAnimationResolver` decides. Flag a clip the character has no art for:
  that's Lawrence's queue.
- Numbers: damage is attack + power - defense, so power matters most early;
  keep it conservative. Hit is one roll, so 95 reads as sure and 80 as risky.
  Skill scales a secondary's chance by (1 + skill/100). Uses come from power
  (`Move.calculate_max_uses_from_power`).

## 5. Iterate

He answers in loose notes. Keep what he approved, rework the rest, never bring
back a cut idea. Each round is one updated table, not a new essay.

A cut with a reason about the character ("he doesn't do that") corrects the
read: add it to **Isn't**, flag any kept row it also catches, and save his
words into the brief under the section it corrects, so the next session
starts with it.

## 6. Land it, only when he says so

- The class file's `schedule`: kit, then moves and passives in learning order.
- Each new move or passive: a row in `moves-and-passives.md` under its
  element/kind, in the doc's row format. The schedule says who learns it.
  The art board reads an unbuilt move's clip from that row (the heading's
  kind, a leading `Support`, `rN`), so write them. Each new passive also
  goes into both lists of the Passives index.
- One line in the tree's `notes`: why the kit is what it is.
- Regenerate the art board, which lists the kit and draws its needs from it:
  `godot-4 --headless --path . -s tools/art_dashboard/game_data_generator.gd`.
- Then `node --test tools/art_dashboard/class_tree_test.js`,
  `node --test tools/character_test.js`, and GUT `test_class_trees`,
  `test_art_dashboard_data` and `test_passive_index`.
  Building moves and handlers is separate work. Don't commit.
