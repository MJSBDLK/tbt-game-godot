# Enemy AI: the plan layer

Answers the design brief (`.claude/ai-design-brief.md` in the `rqd--ai`
worktree). Step 1 is built on `rqd--ai-plans`, in this worktree, uncommitted.
Steps 2 to 7 are designed, not built. Lines marked **RQD:** need your call.

## The finding that changes the order

The brief expected a trickle. Measured, the bigger problem is a stall: the
`rqd--ai` enemies never engage a squad that holds still.

Mission 1 with its real lineup, your three never moving, four enemy phases:

| | `rqd--ai` | `rqd--ai-plans` |
|---|---|---|
| Ma'am (16 HP) | untouched | 2 HP after phase 1, down in phase 2 |
| Max (21 HP) | untouched | down in phase 3 |
| Ernesto (22 HP) | untouched | 17 HP after phase 4 |
| The three chargers | parked outside your reach | on your squad from phase 1 |

(The map was launched on its own, so your three are at their dev-launch
levels, not the campaign's. They never act; only their counters answer.)

- **Why it stalls.** Your reach (walk plus arm) is 7 to 9 tiles; theirs is 5
  or 6. Closing is worth 3 HP a turn, and a step into your reach costs 8 to
  16. By its own sums, each unit is right to stop short, every turn.
- **Step up to them and most back away.** One of yours next to their line:
  five of six leave, and the reckless Bandit swings. Grunts fight only when
  3 tiles of movement can't get them clear.
- **The trickle exists, for reckless rolls only.** Mission 3, phase 1: one
  Bandit goes in alone and eats the counter (14 HP to 7).
- **Thinking cost** at mission 3's scale (14 enemies, 5 of yours, all near
  contact, this laptop; a Deck is about 2 to 3 times slower):

  | | before | now |
  |---|---|---|
  | One unit's turn | 40 to 54 ms | 12.5 ms at worst |
  | The side's plan | none | 89 ms a phase, a unit a frame: 14 ms at worst, then one 30 ms frame |

So "gather, then strike" is the first thing the next layer has to do. The
rest of the brief builds on it.

## Step 1 (built): the side plans once a phase

`EnemyPlan` (`scripts/ai/enemy_plan.gd`); its header is the map. Every unit
still chooses for itself on the real board. The plan weighs and narrows. It
never scripts a move.

- **Pack, stance, commit, mark, order.** Spelled out in the header: who
  goes in together, when they cross your reach, whom they collapse on, and
  who acts first. Units still act one at a time on the real board, so later
  ones see what earlier ones did.
- **Shared danger** (`EnemyTactics._risk`). One of yours swings once, so
  its hit is split among every enemy it could pick: those in its reach, and
  the committed still to arrive. Dying costs more by the odds that enough
  of yours pick the same unit. The hit is worked out on the terrain of the
  tile the unit would stand on.
- **Personality bends it.** Reckless never waits and is never part of the
  pack. Cautious joins a strike one phase late. Ruthless follows the mark
  hardest (its finisher weight multiplies the share). The five presets'
  weights are untouched.
- **Orders stay in force.** An unroused holder and a guard with a living
  ward are outside the pack and never commit.
- **Cues** (`TurnManager._announce_plan`). `MARKED` over the unit a new mark
  falls on, `FORM UP` over the front of a pack that starts massing, and
  `CHARGE` when a massing pack goes. Each holds 36 frames (0.6 s). Nothing
  is said when nothing changed.

How this answers the brief:

| Question | Step 1's answer |
|---|---|
| 1. What a plan is | A stance and a mark. It steers three ways: a score term (the assist, the shared danger), a filter like the orders (commit), and acting order. |
| 2. Acting order | Kill, soften, swing, walk. |
| 3. Movement | Gathering is built. The rest is steps 2, 3 and 5. |
| 4. Goals | The mark replaces "nearest foe" for the committed. Roles are step 4. |
| 5. Danger | Shared hits, death odds, terrain at the stand. What's left is under step 6. |
| 6. Intent | The three callouts. A lasting icon needs your call (below). |
| 7. Playtest | The watch list below. |

Tests: `tests/unit/test_enemy_plan.gd` (19) and four more in
`test_enemy_tactics.gd`. The whole suite passes: 2175 of 2175.

## Your calls

1. **RQD: mission 1 now hurts on turn 1.** Its three chargers start within
   a step of your reach, so they strike in the first enemy phase. Move them
   back in the manifest, make them `hold`, or keep it?
2. **RQD: the callout words.** `MARKED`, `FORM UP`, `CHARGE`. Each pauses
   the phase 36 frames, two at most in one phase.
3. **RQD: a lasting mark.** An icon over the marked unit that stays through
   your next turn, so you can pull that unit back or bait with it. I'd do
   it: it makes the plan something you play against. Needs Lawrence.
4. **RQD: two presets gained a line each.** Reckless has
   `"waits_for_the_pack": false`. Cautious has `"trails_the_charge": true`.
   Is that their description, or new behaviour you'd want named apart?
5. **RQD: how long a pack waits.** 2 turns of walking (`PACK_HORIZON_TURNS`).
   Higher means bigger waves and a slower start.
6. **RQD: does easy also break the wave?** See Difficulty.
7. **RQD: holders wake one at a time.** A holder joins when one of yours
   enters its own reach. Should a group wake together?
8. **RQD: keep the probes?** `tools/diag/ai_probe/` holds the dry-run probe
   and a headless run of a real enemy phase. They are the evidence above.

## Next steps

Each stands alone, in the order I'd build them.

### Step 2: surround, and don't feed a chokepoint

- **Seen:** walkers head for the mark's own tile by a route that ignores
  bodies. A unit behind the crowd thinks it has arrived, and idles.
- **Rule:** a walker's goal is the free tiles it could swing at the mark
  from. A unit that settles claims its tile, so the next heads for another
  side. No free tile left: no commitment. It takes the next foe or stays
  out of reach, so it never queues in a corridor to be shot.
- **Seam:** `EnemyPlan.goal_for` returns tiles, not a unit.
  `GridManager.get_approach_cost_field_to_nearest` already takes several.
  Ranged units get their distance from the same rule (their free tiles are
  2 out).
- **Tests:** three units end on three sides of one foe. With the mark at a
  corridor's end, the second unit stays out of reach. A unit shut out of
  the mark heads for the next foe.
- **Cost:** one route flood per claimed tile, about 6 ms each here. Cap it
  at 8 a phase.

### Step 3: the plan as a scored choice

- **Rule:** today "strike when the pack is at the line" is a rule. Make it
  a choice among candidates: `FORM_UP`, and `STRIKE` on each of the three
  best marks. Score each by the pack's summed best options, and take one
  within the difficulty margin. This is your "assess multiple strategies
  and pick the most advantageous". An outmatched pack then holds its ground
  and makes you come.
- **Tests:** a pack that would lose the exchange keeps forming up. A pack
  that wins it strikes. Margin 0 always takes the best plan.
- **Cost:** one scoring pass per candidate, about 10 ms each here. Four
  candidates at most.
- **Not proposed: bait.** It needs a guess at your reply, which is
  lookahead, and that's decided against.

### Step 4: roles, on top of personality

- **Rule:** a role says where "closer" points, and nothing else.
  Personality stays the weights, the order stays the leash, the plan stays
  the timing.
  - Fighter: the mark. Today's behaviour.
  - Support (a heal or ally move is most of its kit): the tiles its support
    reaches the most hurt ally from, and it trails the charge.
  - Skirmisher (best hit from 2 or more): the far edge of its own reach.
    Step 2 gives most of this.
  - Bodyguard (the guard order): stands between its ward and the nearest
    foe, where today anywhere within 2 tiles will do.
- **RQD: where a role comes from.** I'd derive it from the kit, with an
  override per spawn in the manifest, like orders.
- **Per-map objectives later** use the same seam: an objective is a set of
  goal tiles for the side (hold these, reach those) or a fixed mark.
- **Tests:** a healer ends behind the front and within reach of the hurt
  one. A guard stands on the foe's side of its ward. A Bandit with Boot
  Knife stops 2 out.

### Step 5: pull back to heal

- **Rule:** under a third of its HP, a unit is released from the strike,
  and its goal becomes the nearest ally with a heal. The existing death
  cost does the backing off. Few demo enemies heal (the Traveller's First
  Aid is the one I saw), so this is small.
- **Tests:** a hurt unit steps back into the healer's reach, and the healer
  then heals it.

### Step 6: what the scorer still can't see

Each is a small addition to `ActionValue` or `EnemyTactics`, with a test.

- **Shoves and pulls:** worth the change in what allies still to act can
  deal the victim (the plan already holds those reads).
- **Favor:** the buff's worth on whoever gets it.
- **Crits:** add the crit's expected damage, from the chance the forecast
  shows.
- **Whom you'd pick:** today your hit is split evenly across the crowd.
  Weight it by what you'd deal each.
- **Its own body as a wall:** your reach is worked out before the unit
  moves, so standing in a gap protects nobody yet.

### Step 7: thinking cost, if a Deck shows it

- Your units' reach is worked out again on every enemy's turn (about 8 ms
  of the 12). Keep it for the phase, and redo it when a body moves.
- Split the 30 ms deciding frame in two.

## Difficulty

The margin already covers the plan: the mark is picked with it too.

- **What a wider margin gives up, in order:** the better tile, then which
  of two near-equal targets (so focus loosens), then the mark itself.
- **What it never gives up:** a likely kill, its orders, or the wave.
  Commitment is applied before the pick.
- **RQD: a second dial.** Easy could also stop waiting (a pack horizon of
  0). That brings back the trickle, the classic easy opponent, and it reads
  at a glance. Hard keeps the whole plan and a small margin.

## Watch tomorrow

On `rqd--ai` first. One mission is enough to see the stall.

1. Hold still out of their reach for three turns. Do they come? Predicted:
   they park about 9 tiles out.
2. Step one unit up to their line. Who swings? Predicted: the reckless
   Bandit, and Grunts that can't get clear. The rest leave.
3. A lone Bandit running in to die. That's a reckless roll, and the only
   trickle there is.
4. Does a Shiv land before the big hit or after it? Spawn order decides.
5. Do roused holders fight or walk away?
6. Do Napdawg's guards stay put when you poke them?
7. Mission 3: a hitch as each enemy starts its turn.

Then the same seven on `rqd--ai-plans`, plus:

8. Does massing read as a plan or as dithering? The `FORM UP` callout is
   the only cue.
9. When `MARKED` appears, do most swings go at that unit?
10. Two callouts of 36 frames each: too slow?
11. Is turn 1 of mission 1 too hard now (call 1)?

## Known gaps in step 1

- When the mark drops mid-phase, the rest go by their own sums until the
  next phase.
- A unit behind a crowded mark can idle (step 2).
- A unit with Retreat may swap out of a strike. It's a move, and moves are
  never filtered.
- A swap's danger is worked out on the terrain of the tile it leaves.
- The crowd count can run high: a committed unit counts for every one of
  yours whose reach it could enter.
- A pack of only cautious units strikes one phase late.
- The plan isn't saved. After a load the side plans afresh: the mark is
  forgotten, and a cautious unit waits its phase again.

## Looking inside

- Turn on `DebugConfig.ai`. Each enemy phase logs
  `AI plan: STRIKE; pack [...]; mark ...; order [...]`, then each unit's top
  three options with their parts.
- The dry-run probe: real characters on an open field, choices only.
  `godot-4 --headless --path . -s addons/gut/gut_cmdln.gd -gdir=res://tools/diag/ai_probe -gexit 2>&1 | tee <log>`
- A real enemy phase, headless:
  `godot-4 --headless --path . -s tools/diag/ai_probe/enemy_phase_smoke.gd -- --map=test_map_01 --phases=4 2>&1 | tee <log>`
