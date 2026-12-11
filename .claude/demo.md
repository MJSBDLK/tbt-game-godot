# Pre-alpha demo

The current milestone. It replaces [alpha.md](alpha.md) and
[migration.md](migration.md) as the plan: both stopped tracking in February,
and most of what they list as pending is built.

## Scope (RQD 2026-12-06)

- **For:** friends and family first, then itch.io. The point is feedback.
- **Length:** 4 to 6 missions (RQD 2026-12-06). The squad starts at 3 (Ma'am,
  Ernesto, Max) and earns one recruit per mission until it's 6, then plays a
  mission or two at full strength.
- **Platforms:** PC only (Linux and Windows). Mobile is tempting, but it's
  feature creep for this build.
- **No story, but a tutor.** The robot speaks straight to the player, not to
  the squad, and explains the game. No animation: her visor brightens and
  dims as she talks (Lawrence: a visor layer, noted on the art board). The
  rest of Lawrence's dialogue-scene art goes in the next build.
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
   `StartScreen.RECRUIT_POOL` and `BattleScene.enemy_spawn_pool`. Still to
   do:
   - **Animated idles on the map.** Done: IdleLoop plays each unit's `idle0`
     strip on its sidecar timings, and a unit that has acted holds still.
     The combat stage still stands on frame 0. The fidgets (`idle1` and up)
     stay unplayed.
   - **Per-map lineups.** Done: who stands on each enemy spawn,
     and their order (charge, hold, guard), is in `mission_manifest.json`.
     Map 3 fields 14 enemies against your 5 (about 2.8 each, against the
     ~1.5 estimate): the playtest decides whether to thin it.
   - **Maps and levels.** The campaign is already `test_map_01`–`03`.
     `CampaignManager.CHARACTER_START_LEVELS` puts Ma'am at 11.
   - **The end card.** `campaign_complete_screen` becomes "thanks for
     playing", plus where to send feedback.
4. **Kits for the cast.** Done: every demo character is live on its
   schedule.
   - **The AI pass.** Enemies score every option (EnemyTactics) and fight by
     a personality rolled from a small pool, so they cast their support
     moves too. The side plans its phase (EnemyPlan: mass, mark, go in
     together). Next steps and RQD's open calls: `.claude/ai-plans.md`.
5. **Onboarding.** With no story, the missions, the robot and the UI do the
   teaching. Friends and family will have RQD to ask. Itch players won't.
   - **The curriculum comes first:** it sets the map count, each map's
     shape, the recruit order, and what the robot says when (the dialogue
     system's spec).
   - **Mission 1:** a small map. It teaches select, move, attack and end
     turn; reading the forecast; and counters.
   - **Enemy roles stay hidden** (RQD leaning): the player reads intent from
     what enemies do. Revealing them stays open as a possible mechanic.
   - **The robot tutor.** A first version is in: Tutor, TutorLessons and
     DialoguePanel; her words are `data/tutor/lessons.json`. RQD's open
     calls: todo "Onboarding: the robot tutor".
   - Todo §2 ("What can I click?"), and the robot note in todo ("the sexy
     robot will appear over the screen").
6. **Playtest and tune.** Pacing (measure the ~1.5 kills per unit estimate),
   the low stat caps, Bonk (a slot, or always available?), and the todo §3
   eyeball queue.

## Out of scope for this build

Mobile, story dialogue and cutscenes, the objectives system, tier-2 schedules
(Learnset has no rhythm past 20), and new classes or characters.
