# Class & Promotion System

**Status: design doc, nothing implemented.** The `Enums.CharacterClass` list exists;
everything else described here is unbuilt. Written 2026-08-05 from an RQD design
session.

This doc is the source of truth for the class/tier/promotion system. It
**supersedes** the scattered class references in
[character-system.md](character-system.md) — specifically its "class evolution
paths" language, "Retention on Reclass," and the `Class Level 2/3: choose +10% /
−10%` specialization model, which describes a different promotion design than the
one below. Those sections should be pruned when this lands.

Markers: **[DECIDED]** RQD call · **[PROVISIONAL]** adopted as the working
answer, expected to move once it's been played · **[RECOMMENDED]** proposal
awaiting RQD · **[OPEN]** genuinely undecided.

---

## 1. The level scale

**[DECIDED] Levels run 1–60, continuously. Tiers are bands on that one scale:**

| Tier | Levels |
|---|---|
| 1 (base class) | 1–20 |
| 2 (first promotion) | 21–40 |
| 3 (second promotion) | 41–60 |

**[DECIDED] Promotion does NOT reset level.** A unit that promotes at 21 is level
21, not level 1. This is a deliberate divergence from Fire Emblem, where classing
up resets to level 1 and the game needs an "internal level" concept to compare
across tiers.

**[DECIDED] Promotion is forced** at the tier boundary. An eligibility variant —
stay in the lower-tier class past 20, become *eligible* to promote from 21 — was
considered and **tabled**, but may be revisited.

**[OPEN]** Whether level 0 exists. Current thinking is no. Not load-bearing.

### Why the continuous scale matters mechanically

Because level is continuous and never resets, **level is directly comparable
across the entire roster** with no normalization. A level-35 unit and a level-12
unit can be compared by subtraction. That property is what lets the XP formula
stay simple (§4), and it's lost the moment anything else gets folded into the
comparison.

---

## 2. Promotion is a choice

**[DECIDED] At each tier boundary the player picks a class**, and classes are not
uniform upgrades. Each carries a package:

- Stat modifiers — **which may be negative**
- Access to passives
- Elemental typing (potentially changing the unit's type-chart position)
- Presumably: growth-rate changes, stat caps, move-pool access

**[DECIDED] Some classes trade raw stats for utility** — a net stat *penalty* in
exchange for strong passives or a valuable typing.

**[DECIDED] Every tree is a full binary tree: 7 classes per unit.** One base
class, two tier-2 choices, and two tier-3 choices under each (Bugler's shape,
§8). No linear trees: Spaceman → Jetpack → EVA and Squire → Knight → Void
Knight are incomplete, four classes short each.

**[DECIDED] Less commonly, both branches reach the same tier-3 class**: a
middle ground either path arrives at, making a 6-class tree (RQD, Ernesto's
draft). At most one tier-3 class is shared, or the choice at 21 stops
mattering for where the unit ends up.

**[DECIDED] Classes are a shared pool; trees are per unit.** A class (name,
tier, stat mods, passives) is defined once and can appear in many
units' trees. Each unit has its own tree drawing from the pool, so two units
that start as the same class may diverge at 21, or not (RQD's example, names
not real: Unit 1 Soldier → Commando or Legionnaire; Unit 2 Soldier →
Legionnaire or Elite Mercenary). So a class doesn't decide what it promotes
into: the unit's tree does.

**[DECIDED] Typing belongs to the unit's class, not the class.** Each slot in
a unit's tree sets its own typing: Ernesto's Colossus is Simple/Robo, the Ice
Archer's Colossus is mono Cold (RQD). The tree's base typing is the design for
the unit's starting class; its character JSON's types are what plays today.

**[DECIDED] Passives are the class's, at set levels, overridable per unit.**
Classes generally share their passives at specific levels, and a unit's tree
can override them (RQD). Not in data/classes yet.

**[PROVISIONAL] A unit keeps what its tier-2 class taught it.** Moves and
passives a class grants at its levels stay after the next promotion, so a
shared tier-3 class plays differently by the road taken: the Ogre Squire's
Void Knight through Squire has no spells, through Apprentice it keeps the
Apprentice's (RQD). Same art, two units.

### The consequence that drives everything else

**Stat total stops being a proxy for unit power.** A stat-penalty class with a
great typing and two strong passives can beat a stat-jump class outright. Any
system that tries to measure "how strong is this unit" from its numbers will be
measuring the wrong quantity.

This is why level — not stats, not tier — is the only sound key for the XP
economy (§4).

---

## 3. What exists today

The classes the game knows are [Enums.CharacterClass](../../scripts/core/enums.gd);
each unit's comes from `currentClass` in its JSON. Each class has a row of stat
ceilings in [ClassStatCaps](../../scripts/units/class_stat_caps.gd), and
`test_stat_caps` fails on a class without one.

**The trees and the class pool live in `data/classes/`** (its README is the
format; `ClassTrees` reads it, and `tests/unit/test_class_trees.gd` checks it),
edited in the class tree editor, `tools/art_dashboard/class_trees.html`. The
art board draws them, undesigned slots dashed. Nothing in the game reads the
trees yet.

Still absent: any other class data (no granted passives or growth mods), any
promotion trigger or eligibility check, and the class-choice screen.

`CharacterData.tier` exists as a stored `@export` defaulting to 1, and is
currently stubbed at 1 for every character.

### The caps now BIND, and that is a live balance change

Worth stating loudly because it is easy to miss: the old flat table (HP 100,
everything else 50) was **unreachable** — no unit could ever hit it, so
`is_at_stat_cap()` was permanently false and every cap-aware code path was
dormant. Class caps are reachable by design, which turns three dormant systems
on at once:

- **Growth rolls now skip capped stats** ([character_data.gd
  `process_level_up`](../../scripts/units/character_data.gd)) — a levelled unit
  can now roll "nothing" on a maxed stat.
- **bEXP growths now concentrate.** `process_bexp_level_up` draws its 3 growths
  from uncapped stats only, so a unit with maxed stats gets *better* value per
  bEXP level. This is the "feel smart" play from §4 finally having something to
  act on.
- **Promotion acquires a purpose.** A tier-1 Mage caps DEF at 9; the only way
  past it is the next tier.

**The sharpest edge to watch:** low caps bind *early*. A Mage starts at DEF 5
against a cap of 9, so four growth points end its DEF progression — plausibly
around level 10, halfway through tier 1. That is the intended shape (mages are
meant to stay papery) but it is the number most likely to feel bad first.

### Content scope, stated plainly

**3 tier-2 classes for 15 tier-1 classes.** With 7 classes per tree (§2), each
unit's tree holds **6 promoted classes**, drawn from the shared pool (§2), so
the pool is smaller than 6 × units by however much trees overlap. Each class
needs stat mods, granted passives, typing, growths, caps and a name. The art
is per unit: each one is redrawn in every class its tree reaches, **6
variants per unit**, 60 for the top ten of the art board. **[DECIDED] Class variants are mostly palette swaps** (RQD to Lawrence,
2026-10-11: "too much art for one person"). This is the largest content
commitment in the project.

The 15 base classes in `Enums.CharacterClass` predate the tree sketches,
which give units their own base classes (the Goblin Healer is a Herbalist,
the Plant Cultist a Cultist, though both are "Mage" in their JSON). Because
trees are per unit, `promotes_to` on `CLASS_INFO` is the wrong home for them:
they live in `data/classes/trees/`, one file per unit.

---

## 4. Interaction with the XP economy

Doctrine lives in [.claude/mission_objectives.md](../../.claude/mission_objectives.md)
"XP Economy"; this section covers only what the class system changes.

### [DECIDED] A level always costs 100 XP

Flat, at every level, in every tier. Catch-up comes from scaling **XP gain**, never
the XP requirement and never a purchase price.

### [DECIDED] Delete `TIER_LEVEL_BOOST`

[CombatXpCalculator](../../scripts/combat/combat_xp_calculator.gd) currently
computes `internal_level = level + (tier − 1) × 20` and keys the differential off
it. That construct exists **because FE resets level on promotion** — it's a
normalization device for a discontinuous scale.

Under a continuous scale it is redundant, and applying it double-counts. With
`raw = base + target_internal − attacker_internal`, clamped to [1, 100], and a
kill worth `BASE_HIT_XP + KILL_BONUS = 30`:

| Attacker | Internal | vs a Lv 20 enemy | Kill XP |
|---|---|---|---|
| Lv 20, tier 1 | 20 | 30 + 20 − 20 | **30** |
| Lv 21, tier 2 | 41 | 30 + 20 − 41 | **9** |

A single level-up cuts kill XP by 70% at an arbitrary threshold, and again at 41.
The player would experience promotion as an invisible punishment.

**Under a continuous scale, `internal_level` should simply be `level`.** Remove
`TIER_LEVEL_BOOST` and the `_internal_level()` indirection with it. It is
currently dormant (tier is stubbed at 1 everywhere), so this is safe to do at any
time — but it **must** happen before tier is ever derived from level, or the cliff
goes live.

Also prune the stale intent comment at
[character_data.gd:30](../../scripts/units/character_data.gd#L30) — *"so promoting
effectively bumps your XP cost"* — which describes FE's model, not this one.

### [RECOMMENDED] Build choice must never affect XP rate

A stated rule, not an emergent accident: **class choice changes what a unit does,
never how fast it grows.**

If the stat-penalty utility class also leveled faster as implicit compensation,
players would optimize for the leveling quirk rather than for what the class
actually does — and it would be a hidden rule, which this project's XP doctrine
explicitly rejects ("the FERD sin was hiding it").

Keeping XP keyed purely to level makes promotion a **pure build decision**.

### [DECIDED] No separate diminishing-returns system

A tier-based XP requirement (the "tier 2 needs 150 XP" idea) is **rejected** —
inelegant, and unnecessary because the award formula already decays. Diminishing
returns live in XP *gain*, and nowhere else.

### [PROVISIONAL] The award formula and its dials

> **Locked in as the working answer 2026-08-05. The proof is in the playtest** —
> every number below is a named dial expected to move, `k` most of all. What's
> settled is the *shape*; the values are a starting position, not a result.

**The formula, in plain words:** start from a base award, then double it for every
`k` levels the enemy is above you — or halve it for every `k` levels you're above
them.

```
xp = base × 2 ^ ((their_level − your_level) / k)
```

| Dial | Starting value | Meaning |
|---|---|---|
| `base` (kill) | 80 | An even fight pays this |
| `base` (hit, no kill) | ~27 | Same ratio to the kill award as today's 10 : 30 |
| `k` | 15 | Levels of gap that double (or halve) the award |
| floor | 1 | "You did something" |
| ceiling | none | Naturally bounded — see below |

**Why exponential and not the difference formula it replaces.** Three families
were compared (difference `base + their_lv − your_lv`, ratio
`base × their_lv ÷ your_lv`, and exponential). All three pay the base for an even
fight at any level, so none of them differ on on-level pacing. They differ
entirely in off-level behavior:

- **Difference** decays linearly and floors hard — a great wall against
  overlevelling, but it structurally *cannot* jackpot. Its natural maximum is 89
  XP for the single most extreme kill in the game, under one level.
- **Ratio** jackpots absurdly (a Lv 1 killing a Lv 60 earns 18 levels) and never
  stalls — an overlevelled unit still gains a level every ~10 kills forever,
  deleting the soft cap.
- **Exponential** does both: a tunable jackpot, and true asymptotic decay.

**The deciding argument was the funnel** (§5). At squad mean 25 with base 80:

| Your level | Difference | **Exponential k=15** |
|---:|---:|---:|
| 10 (rookie) | 95 | **160** |
| 25 (on par) | 80 | 80 |
| 40 (carry) | 65 | **40** |

A rookie is riskier to field, gets fewer kills, and may take an injury. The
difference formula's **1.5× premium doesn't cover that**; exponential's **4×**
does, and the player works it out in one mission without being told. RQD's
requirement was that bringing underlevelled units should be the *fun* way to play,
not a nudged one — that requires the steeper curve.

**No ceiling is safe here.** Because levels stop at 60, the formula is bounded by
the level range itself: the most extreme kill possible (Lv 1 kills Lv 60) tops out
around 1200 XP. An arbitrary clamp like `[1, 1000]` would be a fake limit doing
nothing the range doesn't already do. `MAX_XP = 100` should go — under the old
difference formula it never bound anyway (natural max 89).

**The floor turns out to be decorative too** (found on implementation,
2026-08-06). At `k = 15` the steepest decay the level range permits — a Lv 60
farming Lv 1 — still pays **5 XP** on a kill and 2 on a chip hit. `MIN_XP = 1` is
never reached by any legal matchup; it's a safety rail, not a live rule.

That's worth knowing because it reframes what "the carry stalls" means: not zero,
but **~20 kills per level** at the extreme. Real diminishing returns rather than a
wall — which is the softer of the two readings and probably the right one. If a
future `k` ever makes `MIN_XP` actually bind, that is the signal the curve got
steep enough to read as punishment.

### Shipped 2026-08-06

Everything marked DECIDED above is now in the code: `TIER_LEVEL_BOOST` and
`_internal_level()` deleted, `MAX_XP` retired, hit/kill awards on
`base × 2^(gap/15)` with `HIT_BASE_XP = 27` / `KILL_BASE_XP = 80`, and bEXP
flattened to `BEXP_LEVEL_COST = 100`. Pinned by `tests/unit/test_combat_xp.gd`,
which asserts the *shape* (an even fight pays base at any level; one `k` of gap
doubles or halves; the rookie premium clears 3×; tier can't move the award) rather
than the dial values — so a tuning pass doesn't become a test-fixing pass.

**Survival XP deliberately stayed on the difference formula.** The exponential
exists to make player *choices* pay — field the rookie, pick that target — and
being attacked is not a choice, so the funnel argument doesn't reach it. Combined
with its cap at 3× base, the award is too small and too tightly bounded for the
family to matter. Recorded here so it doesn't read as an oversight later.

### [PROVISIONAL] Pacing target

**~20 levels per 10 missions, for *every* unit in the squad** — conditional on the
player using bEXP well and bringing underlevelled units. That's the *skilled*
pace, not the floor; the gap between naive and skilled play is where the funnel
lives.

Two consequences fall out of it:

- **The campaign is ~30 missions** to traverse Lv 1 → 60 at 2 levels/mission. The
  tier bands land near missions 10 and 20 — roughly one tier per act. The pace
  target and the level bands (§1) were set independently and happen to agree.
- **The income split.** At 8 deployed and 12 enemies (~1.5 kills/unit), base 80
  yields ~1.5 levels/mission from combat, leaving ~0.5 levels for bEXP to close —
  about **400 pooled bEXP per mission**, roughly 2× current income. That makes
  bEXP about a quarter of progression: enough that ignoring it visibly costs you,
  without making combat feel unrewarding.

### What the playtest has to answer

The values above are guesses with arithmetic behind them, not measurements. Watch:

- **Actual levels/unit/mission** vs the 2.0 target — the whole model rests on
  ~1.5 kills per deployed unit, which is an estimate.
- **Does the funnel actually pull?** Do players bring rookies without being told?
  If not, `k` comes down (steeper premium).
- **Does the carry stall too hard?** k=15 means a Lv 40 unit at squad mean 25
  earns half the base. If that reads as punishment rather than diminishing
  returns, `k` goes up.
- **Is the jackpot fun or silly?** A Lv 1 landing a boss kill gains ~4.5 levels at
  k=15. Watch whether that feels like a triumph or an exploit.
- **bEXP's share** — if 400/mission feels like the pool is doing the work, shift
  income back toward combat by raising `base`.

---

## 5. The supersquad problem

**The design goal:** don't incentivize building a small invincible squad of a
handful of units while the rest of the roster rots on the bench.

**[RECOMMENDED] The class system is the answer — not the XP curve.**

XP diminishing returns is a weak lever here. Concentration stays optimal whenever
deployment slots < roster and per-map XP is finite; slowing the leveling just
slows the supersquad, it doesn't make spreading *better*. It taxes the symptom.

What actually breaks a supersquad is **being unable to field the same eight**, or
**that eight losing**. Three systems push that way, two of them already shipped:

| Lever | Status | Mechanism |
|---|---|---|
| Injury attrition | shipped | Injuries persist, occupy slots, recover over N battles; overflow is permadeath. Running the same squad forces bench time. |
| Level-gap XP scaling | shipped (formula changing, §4) | Underlevelled units earn multiples of what the carry earns — 4× at the k=15 starting value. |
| **Class + type diversity** | **unbuilt** | Classes carry typings and passives; eight identical juggernauts have coverage holes a composed six doesn't. |

The third is the real answer, because it makes narrow squads **lose fights**
rather than merely level slowly — and it turns the counter into encounter and map
design rather than spreadsheet friction.

### Enemy levels scale to the whole roster, not the deployed squad

`CampaignManager.pick_enemy_level` draws within two levels of the median level of
`SquadManager.get_active_roster()` — **every roster member, benched or not**.

**[PROVISIONAL] The median and the fixed ±2** (RQD 2026-12-09: "let's try that!").
A draw as wide as the roster sent a level 13 Thumps at a level 1 Max. Spawn-tile
tags (`Enums.EnemyDifficulty`) cut the same band into fifths, with the two boss
tags just above it. Built: `CampaignManager.enemy_level_for`.

This turns out to help the funnel, and it's worth not "fixing" by accident.
Benching rookies doesn't raise enemy levels, because they still pull the median
down. So a player who hoards low-level units and fields only carries faces
low-level enemies *and* earns almost nothing from them (a Lv 40 carry against Lv
15 enemies is deep in the decay). The only way to convert a low squad median into
progression is to deploy the units who benefit from it. Switching this to
the deployed squad's median would invert the incentive — benching would raise enemy levels
and pay the carry *more*.

**[OPEN]** Mild exploit: hoarding unlevelled recruits suppresses enemy levels
campaign-wide, trading progression for easy maps. Self-limiting, but worth
watching in playtest.

**[OPEN]** Injury tuning is the dial that decides how much rotation pressure
actually exists. Rare injuries or short recoveries mean weak pressure. Measurable
in the 2-mission playtest loop.

**[OPEN]** Deployment-slot growth over the campaign as a fourth lever — more slots
later means needing more leveled units. More direct and more legible than any XP
math, and it generates narrative.

---

## 7. StatUp allocation

**[PROVISIONAL — RQD 2026-08-05, "needs playtesting, not set in stone"]**

- **Each pip is +10%** of the stat's `level_stat` (base + growth).
- **4 pips maximum per stat** → **+40%** ceiling on any one stat.
- **10 pips total at L60** (one every 6th level).
- Percentage is computed against `level_stat`, **not** the running total, and
  **rounded once on the final sum**. That matters: `round(7 × 0.40) = 3` but
  `4 × round(7 × 0.10) = 4`, so per-press rounding would silently inflate every
  low stat. Points are the stored state; the displayed stat is derived.

### The engine does not do this yet

[stat_allocation.gd](../../scripts/units/stat_allocation.gd) ships:

| | Spec | Code |
|---|---|---|
| Mode | percentage | `MODE = Mode.FLAT` — the percentage branch exists but is off |
| Per pip | +10% | `PCT_PER_POINT = 0.0625` (6.25%) |
| Max per stat | +40% | +25% |
| Per-stat cap | 4 | `PER_STAT_CAP = 4` ✓ |
| Pool at L60 | 10 | `POOL_AT_MAX_LEVEL = 10` ✓ |

The revamp is a mode flip plus one constant, but it is **not** a no-op: FLAT
gives every stat +1 per point (HP +2 via `HP_FLAT_PER_POINT`), so switching
changes every unit's allocated stats. Existing saves store *points*, not the
derived values, so they re-derive correctly — that's the payoff of the
serialize-facts-not-objects rule.

### Why percentage, and the concern that comes with it

RQD's worry: **most characters will want to dump pips into DEF and RES.**
Percentage was chosen partly to blunt that, and it does — but it's worth being
precise about *how*, because it isn't the obvious way.

Percentage doesn't make DEF less attractive. It makes DEF **scale with the unit
already investing in it**:

| Unit | DEF | +40% | flat +4 would give |
|---|---:|---:|---:|
| glass cannon | 3 | **4** (+1) | 7 (+4) |
| mid | 8 | **11** (+3) | 12 (+4) |
| tank | 20 | **28** (+8) | 24 (+4) |

Under flat, four pips would **more than double** a glass cannon's DEF — every
unit could buy their way out of being fragile, and archetypes collapse toward the
middle. Percentage preserves the spread: the tank gets tankier, the mage stays
made of paper. **That's the real win, and it's an identity argument rather than a
balance one.**

The dumping concern therefore survives — percentage doesn't stop a *tank* from
maxing DEF, it makes it better. Two things to watch in playtest:

- **DEF/RES vs the damage formula.** Damage is `(atk + might) − def`, so DEF
  subtracts linearly and every point is permanently worth one damage on every
  incoming hit. Offense competes for the same pips but only pays when attacking.
- **ATH may quietly beat both.** Multi-hit is a **ratio cliff** — 2×/3×/4× the
  defender's ATH gives 2/3/4 hits
  ([damage_calculator.gd](../../scripts/combat/damage_calculator.gd)
  `calculate_attack_count`). +40% ATH is worth nothing most of the time and
  *doubles your damage* when it tips you over 2.0×. A threshold that steep tends
  to dominate allocation advice once players find it.

Kept as-is for now per RQD; both are tuning questions, not design ones.

---

## 8. Promotion trees

### Bugler **[DECIDED]**

The tree itself: `data/classes/trees/bugler.json` (no unit yet).

```
Bugler             Heraldic            tier 1
├─ Herald          Heraldic            tier 2
│  ├─ King of Arms Heraldic            tier 3   loadout swaps (below)
│  └─ Banneret     Heraldic/Chivalric  tier 3
└─ Envoy           Heraldic/Gentry     tier 2
   ├─ Ambassador   Heraldic/Gentry     tier 3
   └─ Spy          Gentry              tier 3   concealment (below)
```

- **Bugler is a new base class.** It isn't in `Enums.CharacterClass` yet; the two
  bugler characters are `Noble` today, typed Chivalric and Gentry.
- **Uneven on purpose.** Envoy gains Gentry at tier 2; Herald stays pure Heraldic
  until Banneret. The branches have different strengths: the player picks for
  the squad, or for the art.
- **Spy drops Heraldic**: the spy takes off the herald's tabard.
- **Names come from real heraldry.** Pursuivant → herald → king of arms was the
  officers' ladder; kings of arms granted arms and never fought. A banneret was
  a knight promoted on the field for valor. Envoys and trumpeters carried
  messages between armies and were suspected of spying.
- **Harold** is the named recruitable Bugler (Lawrence may veto). Enemy buglers
  stay unnamed.
- **Art.** Lawrence's Gentry bugler is the Envoy and his Chivalric bugler the
  Banneret. Bugler, Herald, King of Arms, Ambassador and Spy need designs.

Both tier-3 passives need mechanics that don't exist. They are designed but not
scheduled: post-alpha, and feature creep until then.

**King of Arms: loadout swaps.** An ally adjacent to the King of Arms may swap
moves and passives and still act. Adjacency is the cost: without a
move-after-acting passive, the ally ends its turn next to him. Player-only:
never given to enemies, so the AI never has to use it. Needs a battle-side
version of the Manage Units loadout editor (`UnitWorkbench`).

**Spy: concealment.** A general mechanic other abilities can use too (the
unused `FOG` terrain status says "Conceals position").
- Enemies can't see or target a concealed unit. Attacking breaks cover. Area
  attacks still hit it.
- Enemies who are canonically very situationally aware get a passive that
  reveals concealed units.
- Re-hiding needs distance from enemies and a tile that gives cover. The
  passive puts a Disguise move in the third move slot. Disguising takes the
  turn, so a disguised Spy can't attack: it's a toggle.
- Player-only. Enemies may "cheat" with their own version, e.g. jumping out of
  bushes, but never run the Spy rules. One such cheat, the impostor hiding in
  the player's own squad: future-ideas.md.

## 9. What each level teaches

**[DECIDED] Every level gives something** (RQD 2026-11-05): a new move, a new
passive, or a StatUp, every level from 2 to 60. "That's the dopamine factory:
every mission you get a handful of new toys to play/experiment with."

**[DECIDED] Level 1 is a starting kit:** about 2 moves and 1 passive, varying
by unit.

**[DECIDED] Tier 1 alternates move and passive; every 6th level is a StatUp
instead** (§7's pip, which takes that level's slot):

- Moves: 2, 4, 7, 9, 11, 14, 16, 19
- Passives: 3, 5, 8, 10, 13, 15, 17, 20
- StatUps: 6, 12, 18

By 20 that's 10 moves, 9 passives and 3 StatUps, kit included. Tiers 2 and 3
aren't laid out yet.

**[OPEN] The rhythm.** Alternating (above) is RQD's first cut; also on the
table are move-move-passive (13 moves, 6 passives by 20) and a passive every
5th level (14 and 5; clashes with the StatUp at 30 and 60). RQD sees merits in
all three.

**[DECIDED] Classes are authored as ranked lists, not levels:** the kit (2
moves, 1 passive), then moves in learning order and passives in learning
order. The rhythm is one global rule that deals the lists onto levels, so
changing it touches no class. Lists run long enough for the hungriest rhythm
(12 moves, 8 passives past the kit); what a rhythm leaves over is the
second-pass extras below. A unit's override swaps an item in a list.

**[DECIDED] A class teaches on a 20-level schedule**, one entry per level of
its tier band, so a unit's 7 classes are 7 schedules. The class owns its
schedule and a unit's tree can override entries (§2). What a class taught
stays after the next promotion (§2, provisional).

**[OPEN] What a schedule entry is** (RQD 2026-11-05, three ideas, wider
consequences not yet thought through):
- *Fixed:* each level names its move or passive, like Pokémon's learnsets.
- *Draw one:* each level names only its kind (move, passive, StatUp) and the
  unit learns a random unlearned one from the class's bank. Every playthrough
  differs, and the player makes do: it rewards creative thinking.
- *Pick one of 3–4:* the same draw, but the player chooses. More control
  over the build.

All three need the same per-class list of moves and passives; they differ in
order and in who picks.

**[DECIDED] Design order** (RQD 2026-11-05): author every schedule as if
*fixed* first. A second pass then asks, per unit, "which moves and passives
outside the schedule would fit this character?" Those extras are what the
bank models draw from beyond the schedule.

**[DECIDED] Moves and passives are shared, with wide and narrow
distribution.** Shank is the model: an early move most bladed enemies learn.
How wide a move is = how many schedules name it. The schedules are the only
record (no "bladed" tag on units to keep in sync), so the class tree editor
needs a "who learns this" view to check a move's spread.

**[DECIDED] Bonk is the fallback, not a lesson.** Every unit has it, like
Pokémon's Struggle, and no schedule lists it. May be renamed.

**[DECIDED] Enemies field a random loadout** from everything their level has
taught: a random 4 moves, and random passives up to their slot count. Two
level-12 Bandits can play differently. Enemies are basic, tier 1 most of all:
their schedules lean on basic moves and passives.

**[PROVISIONAL] Passive slots open by level: one at the start, then at 10,
20 and 30** (RQD 2026-12-08: "Maybe 10->20->30?", being tried). Slots stay
locked early so enemies don't overwhelm a new player, and one rule covers both
sides: an enemy fields a passive for every slot its level has. The sheet keeps
four rows and locks the rest ("Opens at 10"). Built: `Learnset.PASSIVE_SLOT_LEVELS`.

**[DECIDED] A schedule goes live once it's all built** (RQD 2026-12-06): a
character learns from its class's schedule only when every move in it is in
the bank and every passive has a handler; until then it keeps its JSON's
placeholder pools. Characters that share a base class share its schedule
(Berzerker and Grasker learn Squash's Fighter list, the Ogre Thumps' Heavy).
A level-up that teaches something says so on the level-up panel (LEARNED
lines). Built: `scripts/units/learnset.gd`.

## 6. Open questions

- **Promotion sets** — per base class, or shared pools? (§3; drives the 30–45
  content number.)
- **Reclassing** — can a unit change class *within* a tier after promoting, or is
  the pick permanent? `character-system.md` assumed reclassing was possible and
  that passives are retained across it; that predates this design and needs a
  ruling.
- **Stat caps per class**, and what happens when a promotion's stat modifiers
  would push a unit past a cap.
- **The class-choice screen.** Promotion at 21 and 41 is the biggest choice moment
  in the progression loop — a dopamine beat in the same family as the level-up
  screen, and deserving the same "not a text dump" budget. Where does it live in
  the post-mission chain, and does it interrupt or queue?
- **Do enemies promote?** Auto-leveled enemies currently get levels but no class
  progression; a level-45 enemy implies tier 3.
- **Stat-penalty class legibility** — how does the UI communicate "this class is
  worse on paper but better in play" at the moment of choosing?
- **Eligibility variant** (tabled): promote-when-you-choose from 21 rather than
  forced. If it ever returns, note that any tier-linked XP rule would immediately
  become a trap — delaying promotion would be mathematically optimal. Another
  reason §4's "level is the only key" matters.
