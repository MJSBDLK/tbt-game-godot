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

1. **Land schedules.** Done: `5098674` on rqd--main.
2. **Exports.** `export_presets.cfg` builds Linux (about 218 MB) and Windows
   (about 254 MB) into `export/`, which git ignores. Both exported, and the
   Linux build ran headless without missing-file errors, so fonts and the
   palette load.
   - **Windowed smoke test, part done.** The first build drew every letter
     wrong: UIManager read the raw `.ttf`, which an export doesn't ship. That
     is fixed, and both pixel fonts gained the French accents. RQD confirmed
     the letters in the rebuilt build. Still to check: play one battle; save,
     quit and load; check where the save lands in user://.
   - **Later:** trim the editor-only addons from the pack (the AsepriteWizard
     docks ship today), upload to itch with butler, and add a feedback
     channel.
3. **Cast and missions.** RQD set the cast on 2026-12-06 from the art board's
   top 12:
   - **Start:** Ma'am, Ernesto and Max.
   - **Recruits:** the Ogre Squire, Pica and the Healer Goblin.
   - **Enemies:** the Bandit, Grunt, Traveller, Squash, Thumps and Napdawg.
     The Bugler, Keener and Ogre will likely join, depending on which
     animations are ready.

   The cast is wired into `SquadManager.DEFAULT_ROSTER_PATHS`,
   `StartScreen.RECRUIT_POOL` and `BattleScene.enemy_spawn_pool` on
   rqd--demo-kits. RQD's first build came from rqd--main, whose pool still
   spawns enemies that aren't ready (the Ogre, Berzerker, both Buglers, the
   Phoenix, Ice Archer, Knight, Pierre, the Urchin...). Fixed once the branch
   lands. Still to do:
   - **Animated idles on the map.** All 12 demo characters have a looping
     `idle0` strip (2–8 frames, timings in the sidecar), but the map stands
     each unit on frame 0. The map needs its own looping idle player; the
     clip tail's idle restore has to resume it, and the call-to-action
     silhouette has to hold a frame while it runs (its header flags this).
     The fidgets (`idle1` and up) stay unplayed.
   - **Per-map lineups.** Each map gets its own enemies in place of the
     global random pool.
   - **Maps and levels.** The campaign is already `test_map_01`–`03`.
     `CampaignManager.CHARACTER_START_LEVELS` puts Ma'am at 11.
   - **The end card.** `campaign_complete_screen` becomes "thanks for
     playing", plus where to send feedback.
4. **Kits for the cast.** Every demo character goes live on its schedule.
   Every entry is already spec'd in data/design/moves-and-passives.md; only
   the build is missing.

   **Built:** batch 1 (24 data moves and 11 passives on existing hooks), then
   Ma'am's last four. She's live on her schedule. What's left, with the level
   each is learned at:
   - **Pica:** Sticky Fingers (kit), Pickpocket (3), Gust (7), Fencing
     Lessons (10), Updraft (11), Parley (14), Catch Me (17), Stride (20).
   - **Bandit:** Boot Knife (kit), Sadist (3), Uncouth (10), Splurge (17),
     Swagger (20).
   - **Napdawg:** Entourage (kit), Favor (7), Sadist (8), Blame (10),
     Upheaval (11), Decimate (16), Retreat (19), Dread (20).
   - **Ogre Squire:** Runt (3), Dutiful (5), Vigil (11), Underdog (15),
     Earnest (17), Backbone (20).

   Build order from here: the Bandit, Pica, the Ogre Squire, then Napdawg.
   Underdog and Fencing Lessons need to know a swing is a counter: the swing
   already carries a `counter` flag (Footwork), so it only needs to reach the
   hit context. Uncouth is an aura that reaches foes, and today's auras
   reach only allies.
5. **Onboarding.** With no story, mission 1 and the UI do the teaching: a
   small first map, and todo §2 ("What can I click?"). Friends and family will
   have RQD to ask. Itch players won't.
6. **Playtest and tune.** Pacing (measure the ~1.5 kills per unit estimate),
   the low stat caps, Bonk (a slot, or always available?), and the todo §3
   eyeball queue.

## Out of scope for this build

Mobile, dialogue and cutscenes, the objectives system, tier-2 schedules
(Learnset has no rhythm past 20), and new classes or characters.
