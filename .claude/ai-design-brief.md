# Brief: enemy AI, the next layer (plans, movement, goals)

For a design session. RQD playtests the current AI on 2026-12-07 and wants
the next layer designed by then: "its capabilities to assess which plays
might be advantageous, how to move around the map intelligently, plan
goals." Earlier, in RQD's words: "assess multiple strategies and pick the
most advantageous one, or pick from the top X picks at random, where X
depends on the difficulty."

## The game, as the AI sees it

Grid tactics in the Fire Emblem mould. Player phase, then enemy phase; each
unit walks, then acts once. Units carry 4 moves (Pokémon-style), and a
defender swings back with its armed move when the attacker is in its range
(the counter). Terrain multiplies attack, defense and dodge per elemental
type (`data/terrain_data.json`). Statuses, shoves and swaps, and passives
that redirect or protect (Entourage, Cover, Vigil, CHALLENGED) are common.
Allies walk through allies; foes block (Ghost excepted). Integer grid,
Y-up. The demo's only win condition is a rout.

Demo scale: 3 missions, 6 / 6 / 14 enemies against 3 / 4 / 5 player units,
maps 22×14 to 24×29. Enemies: Grunt, Bandit, Traveller, Squash, Thumps, and
Napdawg (a support boss). Kits are in `data/design/moves-and-passives.md`.
Who stands where is in `data/missions/mission_manifest.json` ("enemies").

## What exists

Branch `rqd--ai`, worktree `../tbt-game-godot--ai` (commits 20b8e6a, d4efc8c).
The class headers are the documentation; read them first.

- `scripts/ai/action_value.gd`: what one action is worth, in HP, from the
  same forecast the player's preview reads. It covers damage, kill chance,
  statuses (a per-stack table), heals, cleanses, the counter it draws, and
  area victims.
- `scripts/ai/enemy_tactics.gd`:
  - `options_for(unit, personality)` returns every (stand, move, target)
    option, scored as aggression × (damage + approach) + finisher × kill +
    support × support − caution × risk. It stages the unit on each stand
    (logic only) and puts it back.
  - `danger_map` turns ThreatCalculator into expected damage per cell.
  - `approach` is the walking turns saved toward the nearest foe, by the
    terrain route field.
  - `pick(options, margin)` is the selection seam: the best option, or any
    option within a margin of it.
- `scripts/ai/enemy_personality.gd` with `data/ai/personalities.json`:
  - Weights: steady, reckless, cautious, ruthless, loyal.
  - Each enemy rolls from a small pool in its character JSON at spawn, and
    the roll is saved.
- `scripts/combat/enemy_ai.gd`: one enemy's turn.
  - `choose()` runs options_for, then the map's order, then pick.
  - The orders: CHARGE; HOLD (stays put until a foe is inside its danger
    zone); GUARD (stays within 2 tiles of its ward).
- The enemy phase (TurnManager): each enemy takes its whole turn in turn, in
  spawn order, on the real board. Later units see earlier results, so focus
  fire emerges from real HP.
- Tests: `tests/unit/test_enemy_tactics.gd`, `test_mission_lineups.gd`.
  - Run one file:
    `godot-4 --headless --path . -s addons/gut/gut_cmdln.gd -gdir=res://tests/unit -gselect=<file stem> -gexit 2>&1 | tee <log>`
    (snap Godot: pipe through tee, don't redirect to /tmp).
  - Run `godot-4 --headless --path . --import` after adding a class_name.

## Where it's weak (the next layer's job)

These are expectations; the playtest confirms or kills them.

- **Every unit plans alone.** Nothing makes units wait for each other, so they
  likely trickle into the player's line one at a time. They don't surround,
  flank, hold a chokepoint together, or screen a weak ally (GUARD's leash
  is the only exception).
- **Everyone converges on the nearest foe.** Approach is toward the nearest
  foe (or the challenger), so the whole side heads for the same one. No
  other goal exists.
- **Acting order isn't chosen.** It's spawn order: the softener doesn't
  reliably go before the finisher, and the front line doesn't reliably clear
  the way for the back.
- **The danger model is crude.**
  - Every foe's best hit counts at every cell it reaches, but a foe attacks
    once per turn.
  - Allies' bodies don't block the foes' paths.
  - Terrain defense at the candidate stand isn't counted: the map is built
    with the unit at its starting tile.
- **Not valued yet:** displacement, giving a buff away (Favor), crits, zone
  control, and protecting allies.

## Constraints

- **Readable at a glance.** The player has to be able to call roughly what
  the enemy will do. Variety is good but coarse. A plan has to read as a plan
  ("they're surrounding Max", "they're holding the bridge"). Any effect
  that comes from an AI choice needs a cue the player sees (number, icon,
  callout), or playtesters read it as nothing. Propose how intent shows.
- **No cheating.** Use expected values from the player's own forecast. No
  peeking at rolls, nothing the player can't see.
- **Seeded randomness only.** Gameplay randomness goes through `GameRng` (seeded
  and saved), never `randf()`.
- **Difficulty is the pick margin** (it exists; a difficulty setting doesn't
  yet). An easy AI should make plausible picks, not dumb ones. Say what it
  gives up first.
- **Personality still matters.** A plan layer shouldn't flatten everyone into
  one optimiser: reckless joins the charge, cautious waits for the opening.
  Map orders (CHARGE/HOLD/GUARD) stay in force.
- **Performance budget: Steam Deck.** Thinking must stay invisible beside each
  unit's 0.3 s think delay. Bound any team search, and measure.
- **Low complexity, high depth.** Simple rules that combine, rather than
  special cases.
- **Project rules** (`CLAUDE.md`, `.claude/guide.md`): GDScript, full names, a
  GUT test plus asserts at fragile points for anything new, class headers as
  docs, no history in comments, files under ~1000 lines.

## Decided, don't reopen

- HP as the currency, expected values, and no lookahead past the danger map.
- Difficulty as a score margin rather than "top X".
- Small personality pools with coarse differences, shown on the unit (that
  display waits on a UI split).
- Orders and lineups live in the mission manifest.

## Questions to answer

1. What is a team plan (focus a target, hold a line, gather then strike,
   protect the ward, bait), how are candidates generated and scored, and how
   does the chosen plan steer each unit? Options include a score term, a
   filter like the orders, or acting order.
2. Acting order within the phase.
3. Movement:
   - Gather instead of trickle.
   - Flank and surround.
   - Use terrain.
   - Don't feed a chokepoint.
   - Fall back to heal.
   - Stay in a supporter's range.
4. Goals beyond the nearest foe, including roles (the healer behind the front,
   ranged units keeping distance) and per-map objectives later.
5. A better danger model, at an affordable cost.
6. How intent reads to the player.
7. What RQD should watch for in tomorrow's playtest to confirm or refute
   the weaknesses above.

## Deliverable

- **A design in `.claude/ai-plans.md`**, written for RQD: a short planning doc
  of pointers and decisions, not a narrative. Stage it into steps that can
  each be built alone, each with the tests that would prove it. Mark
  anything that needs RQD's call.
- **Building is optional.** If step 1 is clear, build it on its own branch:
  `git worktree add ../tbt-game-godot--ai-plans -b rqd--ai-plans rqd--ai`.
  Include GUT tests and keep the suite green. Don't edit
  `../tbt-game-godot--ai` directly.
- **Commit only when RQD asks**, and run /spry before committing.
