---
name: play-game
description: Plays the actual game from a terminal through tools/play/play.js - starts a campaign or one map, reads the board as text, moves units, attacks, ends turns, handles level-ups, recruits and results. Use when asked to play or playtest the game, try a mission, map, move, passive or balance change in a real battle, reproduce a gameplay bug, or check that a change works in play. Not for editing maps (map-editor) or for how something looks.
---

# Play the game (CLI)

`node tools/play/play.js help` is the reference. It drives the real game: your
orders press what a player would press, so what you meet is what players meet.

In a VS Code terminal, prefix with `env -u LD_LIBRARY_PATH`. In OMP, `start`
needs `pty: true` (the Godot snap can't launch otherwise), or, without a pty,
`subprocess.run([...])` from `eval` Python. The other commands run anywhere.

## Loop

1. `start` (a new campaign), or `start --map test_map_02 --no-tutor` for one
   battle. Add `--seed 7` when you may need the same game again. One game runs
   per checkout: `stop` it when you're done.
2. Every answer ends with `>` lines: what the game is waiting for. Answer that.
3. On your turn: `options <unit>` (where it can walk, who it can hit from
   where), `forecast <the order>` when the odds matter, then `act <the order>`.
   One `act` is a unit's whole turn. The enemy goes by itself once everyone has
   acted, or on `end`.
4. `look` redraws the map; `danger` counts the enemies that reach each cell.

Capital letters on the map are yours, small ones are enemies. A refused order
changes nothing and says what would work.

## Playing well enough to learn something

- Kill or stay out of reach. A unit that ends its turn in reach of three
  enemies usually falls. Check `danger x,y` before you commit a frail one.
- A foe counters with its armed move, at that move's range: hit from outside it.
  On its own turn it may use any of its moves; `unit <enemy>` lists them.
- Not every enemy comes to you. Some hold until you're in reach.
- Attacking arms the move you used, so it decides your own next counter.
  `act <unit> arm <move> wait` changes it without attacking.
- Between missions, spend StatUps and bonus XP, and seat the new recruit.

## Reporting a playtest

Play to a result, then tell RQD, in plain words and with the seed:

- What happened: won or lost, turns against par, who fell and to what.
- What confused you. You read the game with fresh eyes: a move whose
  description didn't match what it did, a tutor line that misled, a number you
  couldn't explain. Quote it.
- Where a choice felt forced or pointless.
- Bugs: the exact orders that led there. `STUCK` and "Errors from the game" are
  always bugs; the whole output is in `.godot/play.log`.

You are not a stand-in for a person on difficulty or fun, and you can't see the
screen: say nothing about looks, timing or feel.

## Changing the CLI

`scripts/agent/agent_link.gd`'s header is the map. After a change, run
`node --test tools/play/tests/play_test.js` and GUT `test_agent_commands`, then
play a turn.
