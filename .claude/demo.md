# Pre-alpha demo

The current milestone. It replaces [alpha.md](alpha.md) and
[migration.md](migration.md) as the plan: both stopped tracking in February,
and most of what they list as pending is built.

## Scope (RQD 2026-12-06)

- **For:** friends and family first, then itch.io. The point is feedback.
- **Length:** 3 missions. RQD plays it through to judge the length. It can
  grow, but to no more than 6.
- **Platforms:** PC only (Linux and Windows). Mobile is tempting, but it's
  feature creep for this build.
- **No story.** Lawrence's dialogue-scene art goes in the next build.
- **Win condition:** rout only, using the implicit "Eliminate the enemy". The
  objective-authoring decision (todo §1) waits for a later build.

## Order

1. **Land schedules.** The work is done and green on `rqd--schedules`. It's
   waiting for RQD's OK to commit, merge and push.
2. **Exports.** The presets in `export_presets.cfg` build Linux and Windows
   into `export/` (git-ignored). Godot 4.7.2 mono export templates need
   installing first. A smoke test passes when the built game:
   - shows its fonts and palette (both are read as raw files; see the preset's
     include filter);
   - plays one battle;
   - saves, quits and loads;
   - writes its save to the expected user:// folder.

   Itch upload (butler) and a feedback channel come once a build runs.
3. **Cast and missions.** RQD set the cast on 2026-12-06 from the art board's
   top 12:
   - **Start:** Ma'am, Ernesto and Max.
   - **Recruits:** the Ogre Squire, Pica and the Healer Goblin.
   - **Enemies:** the Bandit, Grunt, Traveller, Squash, Thumps and Napdawg.
     The Bugler, Keener and Ogre will likely join, depending on which
     animations are ready.

   Still to do:
   - **Wire the cast.** Update `SquadManager.DEFAULT_ROSTER_PATHS`,
     `StartScreen.RECRUIT_POOL` and `BattleScene.enemy_spawn_pool`.
   - **Per-map lineups.** Each map gets its own enemies in place of the
     global random pool.
   - **Maps and levels.** The campaign is already `test_map_01`–`03`.
     `CampaignManager.CHARACTER_START_LEVELS` puts Ma'am at 11.
   - **The end card.** `campaign_complete_screen` becomes "thanks for
     playing", plus where to send feedback.
4. **Kits for the cast.** Every demo character goes live on its schedule.
   Every entry is already spec'd in data/design/moves-and-passives.md; only
   the build is missing. Shared entries are counted once:

   | Who | Class | Unbuilt | New after the rows above |
   |---|---|---|---|
   | Ma'am | Skulk | 13 | 13 |
   | Pica | Pirate | 15 | 13 (Slash, Stride shared) |
   | Bandit | Bandit | 16 | 14 (Slash, Hamstring shared) |
   | Napdawg | Princeling | 14 | 13 (Sadist shared) |
   | Ogre Squire / Knight | Page | 11 | 11 |

   The starting squad comes first, since the player uses them every turn.
   Anyone left out of the cast keeps the placeholders and doesn't appear.
5. **Onboarding.** With no story, mission 1 and the UI do the teaching: a
   small first map, and todo §2 ("What can I click?"). Friends and family will
   have RQD to ask. Itch players won't.
6. **Playtest and tune.** Pacing (measure the ~1.5 kills per unit estimate),
   the low stat caps, Bonk (a slot, or always available?), and the todo §3
   eyeball queue.

## Out of scope for this build

Mobile, dialogue and cutscenes, the objectives system, tier-2 schedules
(Learnset has no rhythm past 20), and new classes or characters.
