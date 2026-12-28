# UI Style Guide

Source of truth for the visual language of TBT Game. Decisions here override defaults
elsewhere.

Status labels:
- **LOCK** — fixed unless the user explicitly reopens it.
- **NEEDS REVIEW** — Lawrence hasn't formed an opinion yet because he needs to see the
  thing in context. The way to unblock is to put a build/mockup in front of him, not
  to brainstorm more options. Don't paralyze on these — pick a reasonable default,
  ship it, surface it for review.
- **TBD** — actually undecided in principle; flag with the user before designing around it.

Distilled from `ui-style-guide-questionnaire.md` (Lawrence + RQD answers, 2026-04 → 2026-05).
The questionnaire stays in the repo as the conversational source; this doc is the rule
sheet.

---

## 1. Resolution & Scaling

- Reference resolution: **640×360**, integer scaling only (2x, 3x, 4x).
- Layout: 140px left panel / 360px center / 140px right panel.
- Steam Deck is the primary handheld target.
- No fractional pixel positioning anywhere in gameplay UI.
- **Exceptions**:
  - High-res portraits render at native resolution and require filtering (probably
    bilinear; other spatial scalers under evaluation).
  - User-facing zoom mode toggle (`integer` vs `nearest neighbor`) is planned.

---

## 2. Color Palette

Use `GameColorPalette` (named families × 11 shades each). The palette is also browsable
via the colors demo scene (F6).

### General rules
- **Always reach for palette colors.** Never hardcode hex values in scripts/scenes.
  If a needed shade doesn't exist, add it to the palette rather than inlining it.
- **Reserved / avoid**: any auto-named family after `Eggplant` (e.g. "GPL Ramp 22").
  `Hay` is named but unused — leave it alone for now.
- Both Lawrence and RQD must be using the named-palette version; if a teammate sees
  raw "GPL Ramp NN" names, they're on the wrong palette file.

### Faction colors

| Faction | Family       |
|---------|--------------|
| Player  | Azure        |
| Enemy   | Red          |
| Neutral | Teal / Green |
| Ally    | Yellow Orange |

### Background & panels
- Default panel bg: `#302d27` @ 85% opacity (`HUD_PANEL_BACKGROUND`).
- All HUD panels (unit preview, terrain preview, combat preview, action menu) use the
  same bg unless explicitly overridden.

### Semantic colors — **LOCK (RQD 2026-08-03)**

The four-voice set, in `GameColors` (`TEXT_SUCCESS` / `TEXT_DANGER` /
`TEXT_INFO` / `TEXT_WARNING` + `_GLOW` pairs):

| Role    | Fill                      | Glow            |
|---------|---------------------------|-----------------|
| Success | Green 6                   | Green 3         |
| Danger  | Red 5                     | Red 2           |
| Info    | YellowOrange 7 `#f5cd65`  | YellowOrange 4  |
| Warning | YellowOrange 6 `#e2ad37`  | Red 4           |

- **Info is deliberately yellow, not blue** — azure + gold is the house harmony
  ("that yellow paired with azure just reads so damned well" — RQD).
- **Three golds, told apart by halo temperature**: secondary (Magenta 4, violet),
  info (own-ramp, warm), warning (Red 4, hot). The glow pairing is the semantic
  differentiator; fills sit one ramp step apart as belt-and-suspenders.
- **Status text IS the warning voice** — it inherits warning's pairing (fill
  shifts YO 7 → YO 6). Migration of loose usages onto the four names rides the
  screen-by-screen intermission ports, not a big-bang sweep.
- **Family collisions are venue-disambiguated** (same doctrine as danger-red vs
  enemy-red): the warm family also serves ally faction and the HERALDIC element —
  element color lives on chips/glyphs/move identity, semantic color in UI text.
- **Callout-venue rule**: warm gold floating over the board means a MOVE NAME.
  Semantic warnings floating over units use the danger pair or white — never the
  warning gold, so a Heraldic move announcement can't be misread as a warning.

---

## 3. Typography

All text in HUD panels uses `GlowLabel` (custom Label with `glow_color`).

### Color pairings
| Use                  | Text                         | Glow                          |
|----------------------|------------------------------|-------------------------------|
| Primary text         | Azure 9 (`#dbf3ff`)          | Azure 5 (`#4c8cbb`)           |
| Secondary text       | YellowOrange 8               | Magenta 4                     |
| Success / buffs      | Green 6                      | Green 3                       |
| At class cap         | Cyan 7 (`TEXT_AT_CAP`)       | Cyan 4                        |
| Danger / debuffs     | Red 5                        | Red 2                         |
| Inert menu entry     | Gray 7 (`MENU_TEXT_INERT`)   | Gray 3                        |
| Inert menu sub-line  | YellowOrange 5               | YellowOrange 2                |
| Status text          | YellowOrange 7 (`#f5cd65`)   | Red 4 (`#8e2518`)             |

- **Cap is not success.** "At the class cap" and "boosted by an effect" were
  both Green 6 and a playtester read them as one thing. Cap shares Cyan 7 with
  the full end of the health ramp — both mean "full".
- **Inert bare-text entries dim, they don't go dark.** A glass button carries
  "disabled" in its border; bare menu text has none, so the label goes neutral
  gray with a faint halo, and its sub-line steps down with it. Dimmed azure was
  auditioned and read as pressable beside the lit entries.

Status-specific accents (current set; see §4 for the full per-effect rule):
- Burn = Orange 6 `#c98d47`
- Poison = Purple 6 `#8772ab`
- Buff (generic) = Blue 6 `#6d74a5`
- Debuff (generic) = Magenta 5 `#9e5d9f`
- Status icon background (default): `#40230a`

**NEEDS REVIEW** — pairings aren't finalized. Lawrence will iterate once he sees them
in context.

### Primary vs secondary
No hard rule, but the convention is: **primary** for names/titles/headers; **secondary**
for the supporting info underneath.

### Font sizes
- **Default UI text size: 8px.** Use 8 unless there's a reason not to.
- Hard-floor: 8. In a pinch, text remains legible down to ~5px — use that only when
  squeezed.

### Where to use GlowLabel
**Every label inside a panel is a GlowLabel.** Plain `Label` is reserved for
out-of-panel debug/devtools.

---

## 4. Panel Components

### Move chips
- `ColorRect` with fill shader (`fill_percent`, `fill_color`, `empty_color`).
- Element-typed colors (Fire = Orange, Electric = Yellow, etc.).
- Row contents (Lawrence review 2026-07-19): element icon, then **damage-type icon**
  (`move_type_icons_10x10` — trial slot beside the element on the LEFT, revert clause
  "if it's ugly we'll move it back"), move name, uses pinned to the right edge.
- **Range + target scheme go on-chip** (kept for new-player value) but range must sit
  SEPARATED from uses — two number pairs side by side misread. Representation —
  **LOCK (RQD 2026-07-19): scheme + digits.** A 10×10 faction-colored glyph
  (`TargetSchemeGlyph`, runtime-drawn until Lawrence authors sprites: crosshair =
  single, an area move's picture (see Glyph growth); bone = hostile, teal =
  friendly — mark the unusual, not the usual) plus a "1-N" range band in the **mini 5px font** (NotJamPixel5,
  bottom-aligned — LOCK, RQD 2026-07-19: annotation, not stat; the size split keeps
  range from pairing with uses' digits). A fixed-width name column keeps the
  scheme/range columns aligned down the menu. Reach strip = runner-up, kept in the
  mockup for reference.
- **Glyph growth is an explicit option (RQD 2026-07-19)**: little X marks inside the
  footprint may designate the damaged cells (which also notates donuts: footprint
  minus epicenter). An X needs a ≥3×3 px cell — at 2×2 cells degrade to center
  dots — so an X-marked diameter-3 blast is ~11 px and diameter-5 is ~19 px. When
  fidelity needs it, the glyph outgrows 10×10 and the CHIP EXPANDS to fit: wider
  first, then the two-line layout. The grid preview stays the truth for anything
  the glyph abbreviates. **Built (area shapes)**: X = full cell, dot = splash
  cell, up to 5×3 cells (`TargetSchemeGlyph`); a bigger picture draws as its
  solid silhouette (2 px per cell while it fits 10 px, else 1 px), tiers left
  out. Awaiting Lawrence's eyes in the F6 gallery.
- **Glyph ink contrast (revised twice 2026-07-26, same-day passes)**: the chip
  shader draws the glyph ink as **ONE color** — the faction's standard cut
  (bone Eggshell 8 / teal Teal 6) unless EITHER side's RESTING body is too
  close to read (< 1.5:1), in which case the whole glyph goes **"all the way
  to white" = index 10 of the ELEMENT's own ramp** (Lawrence's spec) — the
  same ramp the backlight climbs and the shadow descends, so every color on
  a chip derives from one ramp. Only a light FILL can trigger it (standard
  and ramp-10 both clear every empty by ≥2.9:1). Two rejected shapes on the
  record: dark cut per side (Lawrence: "weird when the dividing line runs
  through it", a 9.2:1 mid-glyph seam; recover 9dd28fc) and bleach per side
  (RQD: "center of the target brighter than the edges" — banding across the
  crosshair's disjoint cells; recover 65f9118). Legibility over light fills
  rides the glyph's dark ramp shadow (Gray 10 vs its Gray 5 shadow ≈ 3.9:1).
  Awaiting Lawrence's eyes on Piston/Dynamo in the F6 gallery; revisit when
  real scheme sprites land.
- **Glyph shadow — LOCK (Lawrence 2026-07-20, depth 2026-07-26)**: the shadow is
  the occluded body color pushed down its own ramp, never a black overlay, split
  per pixel across the usage divider (rendered in the chip's fill shader). Depth
  matches the HTML mockup's pop: **~30% of the body's luminance**. Ramp steps
  aren't perceptually uniform, so that's **2 steps on the fill / 1 on the empty**
  (per-element depth column in `GameColors._MOVE_CHIP_RAMPS`; Gray's dense top
  gives ROBO a 3). Off-the-bottom clamps to the ramp floor — Obsidian's empty IS
  Blue 0, so its shadow vanishes there: you can't darken black. Rest and full
  backlight are exact GPL entries (eyedropper-safe); mid-fade interpolates, same
  as the body.
- Full move details live in the **long-press tooltip** (§14 "Detail tooltips") — the
  chip is a mnemonic, not the spec sheet.
- Depleted moves grey out (folds into the §14 disabled tier at action-menu adoption).
- Hover/click feedback: **built** — the §14 vocabulary via `MoveChipButton`
  (ramp-step backlight, snapping cursor brackets, assigned border-ramp orbit,
  press response, deny).

### Status chips (unit preview panel)
- `ColorRect` + 6×6 icon + abbreviated name + turns-remaining label.
- Up to 4 chips in a `GridContainer`.
- **Per-effect color rule**: each of the 15 status effects gets its own color, generally
  tied to the inflicting element (e.g. Freeze = Cyan, Shocked = Yellow, Void = Eggplant).
  Do **not** group all DoTs / all CC under one shared color.
- **Chip background varies by status type**: a very dark version of the status color, or
  a custom secondary color. The current uniform `#40230a` background is a placeholder.
- Status effects to color (full list, for reference):
  - DoT/damage: Burn, Poison, Bleed, Chain Lightning
  - Movement impair: Rooted, Freeze, Gravity
  - Debuff/weaken: Vulnerable, Wither, Subversion, Shocked
  - Aggro/taunt: Challenged, Bugle
  - Buff: Critical
  - Lockout: Void

### Passive chips
- Same shape as status chips: `ColorRect` + abbreviated name.
- **No icon, no turn timer.** Different color set from status chips.

### On-map status icons (above units)
- 6×6 px icons, max 4 per unit, 2px gap.
- 4×1 pip bar underneath shows remaining turns. **White = filled.** The "dark gray =
  empty" treatment is not implemented and probably not needed — pips just disappear.
- No background/outline currently. Mockup added clutter; revisit only if read against
  certain tiles becomes a problem.

---

## 5. Health Bars

- 11-step color ramp from critical red (0%) to full teal (100%).
- Background tracks a darker version of the same ramp.
- HP text uses a GlowLabel matching the ramp color.
- **Snapped to nearest step** — do not interpolate smoothly between ramp colors. Never
  use a color outside the palette; if a new step is needed, add it to the palette.
- Current bar height/thickness is correct.
- **NEEDS REVIEW**: damage preview zone (gray pulsing section) — Lawrence to eyeball
  in-game and call.

---

## 6. Combat Preview Panel

- Two-column layout (attacker top, defender bottom).
- Shows DMG, HIT, multiplier, element icons. The multiplier is type
  effectiveness × STAB (2026-09-10 — STAB was applied silently before);
  its colour tier follows the TYPE stage alone, so yellow "x1.2" = STAB on a
  neutral matchup, orange "x1.2" = a type edge without STAB.
- Move name + type icon at top.
- **Largely done**, only small tweaks expected from here.

### Multiplier number colors — **LOCK**
- High multiplier → red
- Mid multiplier → yellow
- x0 (immune) → teal
- Note: the *values* are being rebalanced from 2.0/4.0 to ~1.2/1.44 (separate todo);
  the **color tiers do not change** with the rebalance.

---

## 7. Action Menu

- Right panel (140px).
- **ADOPTED into §14 (2026-07-19, Lawrence: "cramped but organized")**: the action
  menu, system menu, and options Close button are real `InteractiveButton` /
  `MoveChipButton` components — the hand-rolled styles (and the Gray 2/3 line
  below) are gone. Focus is the menu cursor — and **default selection is a
  cursor-model courtesy (InputSource, 2026-07-29)**: menus open focused on the
  first item only when controller/keyboard is driving; under mouse/touch they
  open quiet and the first directional press summons the cursor. `InputSource`
  (autoload) tracks which model drove last — presses always flip it, mouse
  jitter (<4px) and stick drift (<0.5) never do, and consumers sample at
  boundaries (menu open, focus adoption) rather than live-swapping — that
  combination is what makes prompt flicker structurally impossible. The "> "
  assigned prefix became parked brackets, which then became the **orbit**
  (marker hunt revival, in-engine trial 2026-07-26 — see §14 "Assigned
  marker"); deny surfaces via `DenyTooltip`. The
  system menu's End Turn dropped its magenta accent (magenta = special damage);
  its CTA is **wired (2026-07-29)**: an "Auto End Turn" Options toggle (default
  ON = the long-standing hand-off) lets the phase WAIT when off — End Turn then
  wears the converging rings for the spent phase (all units acted). TurnManager
  emits `player_phase_spent` for that state. Options toggle pills stay
  hand-rolled — the vocabulary has no toggle/segmented design yet (future §14
  extension). **Options sliders wear the pill palette (2026-09-10, TBD —
  Lawrence to eyeball)**: track = the unlit pill, fill up to the knob = the lit
  pill (gold rim = "the current value"), knob = a 5×9 px gold-rimmed plate
  (near-white rim under hover/focus), 6 px track. Placeholder until a real
  slider design joins the vocabulary; `OptionsMenuPanel._dress_slider`.
- ~~Default button: Gray 2 bg @ 30%, Gray 7 border. Hover: Gray 3 @ 50%.~~
- **Disabled / out-of-range handling**:
  - Out-of-range attacks are **hidden**, not shown disabled.
  - Depleted moves are **grayed out** in place (press-for-why since adoption).
- **Grid live-paint (2026-07-30)**: a chip holding attention — focus under the
  cursor model, hover under pointer, the same two channels the backlight
  answers to — paints its move's reach footprint on the actual grid ("the chip
  is a mnemonic, the board is the truth"). Depleted and locked chips paint too:
  range is a fact of the move, not an affordance. Truth =
  `MoveTargeting.get_reach_tiles` (ball of effective range, own tile only for
  self-targetable moves, Extendo's bonus ring gated by reach — exactly
  `can_target`'s geometry). View = `GridManager.display_move_range_preview` on
  its own decal layer (`ThreatOverlayRenderer`, `PREVIEW_*` styles) —
  deliberately NOT `Tile.set_color`, which the movement-range tint still owns
  while the action menu is open. **Paint color = the move's intent (RQD
  2026-07-30, "the generally agreed upon color codes"): red = damaging, green
  = healing, blue = neither** (`heals` wins over base_power — a heal's power
  is its heal amount). Placeholder colors @export'd for Lawrence's restyle;
  the damage red is rosier than the army-zone red so a pinned enemy zone and
  a hovered attack don't read identical. Cursor-driven opens paint the first
  chip immediately; quiet opens paint on first hover/adoption. All grid
  overlay decals (army zone, pins, live-paint) wear the **projection-static
  trial** (RQD/Lawrence 2026-07-30): the portraits' glass static + scanlines
  reformulated for tint decals — `shaders/overlay_static.gdshader`, tuned in
  `resources/overlay_static.tres`, reduce-motion freezes the flicker but
  keeps the texture. Awaiting the in-game eyeball before it's a keep.

### Selected/active button — superseded by §14
- Was locked as "pulsing border glow + slow rotational shimmer, reconsider if it
  reads as noisy" — the reconsider clause fired in the border-vocabulary mockup
  review (Lawrence, 2026-07-08: too smooth/busy for the pixel style).
- Current lead treatment: **bracket corner ticks** — see §14 for the full state
  vocabulary, alternates, and the open final pick.
- Hover treatment is likewise governed by §14 (backlight), not the Gray 3 line above.

- **NEEDS REVIEW**: overall satisfaction with the default button look — Lawrence to
  weigh in once he uses it.

---

## 8. Damage Popups

- Text rises from unit position, fades out.
- Color by damage amount: low = primary, mid = warning, high = danger.
- Critical hits get a brightened danger color.
- Background/outline: Gray 1 @ 97.5% opacity (in addition to the standard glow).
- **Heal popups**: green text + a small "green plus" with particle effect (not yet built).
- **NEEDS REVIEW**: standardized popup font size — pick a default and let Lawrence
  react in-game.

---

## 9. Phase Transition Overlay

- CIELAB-luminance-matched colors per faction (text + accent + glow triple).
- **Total banner time: ~3 seconds** as a non-intrusive default. May tighten further —
  it should feel snappy.
- **NEEDS REVIEW**: final treatment sign-off from Lawrence (in-game).

---

## 10. Spacing & Margins

- **No strict golden rules yet — vibes-driven.**
- ~13px panel-internal margin reads well on the unit detail panel, but eats ~20% of a
  small panel's real estate; smaller panels can go tighter.
- **NEEDS REVIEW**: chip-to-chip gap, panel-section gap, hard-floor minimums.
  Eyeball-driven; Lawrence will call values once we have a stable layout in front of him.

---

## 11. Icon Standards

| Icon                   | Size          | Status     |
|------------------------|---------------|------------|
| Elemental type         | 10×10         | Locked     |
| Move type (Phys/Spec/Sup) | 10×10      | Locked     |
| Terrain attribute      | 10×10         | Locked     |
| Status effect          | 6×6           | Locked     |
| Injury                 | 10×10         | Locked     |
| Portrait (large)       | 96×96         | Not final  |
| Portrait (medium)      | 64×64 (TBC)   | Not final  |
| Portrait (small)       | 32×32         | Not final  |

### Filtering
- **Pixel icons**: `TEXTURE_FILTER_NEAREST`, always.
- **High-res portraits**: filtering enabled; final algorithm TBD (probably bilinear,
  other spatial scalers under evaluation).

---

## 12. Things That Bug Lawrence

**NEEDS REVIEW** — Lawrence to flag pain points / bad pairings / redesign-before-alpha
candidates as he plays through builds. Empty for now is expected.

---

## 13. Things NOT to Touch

- Nothing is 100% set in stone — but **icon and font sizes** would be a giant pain to
  redesign around. Treat them as load-bearing.
- **Intentional-looking-arbitrary**: HUD chip borders are 1px, rounded 2. Godot's
  default AA makes this fit the design exactly; nudging it even slightly breaks the
  look. Lawrence can override; nobody else.

---

## 14. Interactivity Affordance — Border Vocabulary

Live mockup: `data/design/mockups/border-vocabulary.html` (open in any browser;
sliders tune every rate). Decisions dated 2026-07-15 unless noted. Mockup hex values
are placeholders to be mapped onto `GameColorPalette` ramps at build time.

**The contract — LOCK (RQD)**: a lit border means "you can press this"; unlit means
furniture. Text glow (GlowLabel) is typography and carries NO interactivity meaning —
the affordance channel is the border/background only. Motion carries meaning by
*category*: none = normal, converging = "the game suggests this next," traveling =
"you are here."

**Scarcity rules — LOCK**: at most ONE call to action and ONE selection on screen, so
at most two things ever animate at once. Attention order (squint test):
disabled < static < idle < selected < call to action.

### States
- **Static** (panels, labels): flat dark border, never moves.
- **Notice** (panels, labels): flat VIOLET border, never moves — "look here, it's
  not a button." See the NOTICE entry under the motion states below.
- **Interactive idle**: steady lit border (azure family). Never pulses — the light
  alone carries the contract.
- **Focus/hover** — **NEEDS REVIEW (Lawrence)**: backlight — button background lifts
  toward the azure glow over **2/15 s (~8 frames)** in **4 discrete shades** (stepped
  palette ramp, both directions); border brightens. Replaces the shine sweep Lawrence
  flagged as too hifi; ¼ s tried and felt too slow (RQD 2026-07-15). On touch this state barely exists; press response does the
  work. On controller this is the traveling focus.
- **Disabled**: darkest tier, steady; pressing it surfaces the reason (tap-for-why).
  Gameplay-level rules stay per §7 (out-of-range hidden, depleted grayed).
- **Selected** — **LOCKED direction (RQD 2026-07-15; Lawrence to final-confirm)**:
  **bracket corner ticks** — hot-white, grown from the border's own corners, snap
  between exactly 2 positions (in / 1 game px out, no easing) at **1.25 Hz**. The
  button itself does NOT recolor: purple was retired from selection semantics
  ("kill your darlings") — the shape is the whole signal, which also means it
  survives reduce-motion as parked white ticks. **Brackets render on DISABLED
  items too (fixed 2026-07-30)**: "you are here" is a fact about the cursor,
  not an affordance of the item — the old `not disabled` draw gate made the
  cursor vanish on depleted/locked chips, reading as dead arrow keys.
  **Chip clip fix (2026-07-31, found via the AMP badge)**: MoveChipButton's
  no-spill `clip_contents` sat on the button itself and swallowed these
  brackets (they draw 2-3px outside the rect) on every chip since the chip
  was born — backlight and orbit sit inside the rect, so only the cursor
  vanished. The clip now lives on a content wrapper; chrome never clips.
  **The vocabulary extends to the BOARD (2026-07-31)**: during attack
  targeting, arrows walk a target cursor across the valid targets and it
  wears these same brackets on the TILE (`TargetCursorRenderer` — same arm
  length, same 1.25 Hz snap phase as the menus, so board and menu cursors
  blink in lockstep). CURSOR model only — mouse hover keeps its tile tint
  and the OS pointer; brackets follow focus, never hover. Entry mirrors the
  menus: cursor-driven entry adopts the nearest target immediately, pointer
  entry stays quiet until the first arrow press; accept confirms, and while
  the cursor model drives, the parked mouse position stops fighting for
  hover (next real mouse motion reclaims it).
  **FE free cursor (2026-07-31)**: outside targeting the same brackets roam
  the WHOLE grid during the map-view states — arrows step tile-by-tile
  (hold-to-repeat: 0.35 s delay, then 12.5 steps/s, timer-driven so d-pads
  repeat like keyboards), accept carries exact click semantics (select a
  unit, drop a waypoint, accept again to march, inspect an enemy), and the
  camera glides minimally when the cursor nears the view edge
  (`CameraController.ensure_point_visible`). The cursor IS the hover: terrain
  readout and the unit-info hotkey follow it. Handoffs: menus and AI phases
  retire it (their own "you are here" takes over; only one may exist),
  cursor-driven re-entry re-adopts immediately, a new player phase summons it
  onto the first ready unit, and real mouse motion doffs it. One renderer
  serves both board cursors — they never coexist. Runner-up kept in the mockup:
  *marquee orbit* — two diametrically opposed highlights traveling the border at a
  FIXED px/s (default 50), azure ramp so tails melt into the lit border; ramp
  **LOCKED**: core = step = **3 game px** (footprint 3/9/15/21 — bands read too
  obviously above 3). Retired: whole-button magenta recolor, quiet (color-only),
  orbit-once (both depended on the recolor). **Revival (RQD 2026-07-26)**: the
  orbit is no longer a selection candidate — it returned as the **assigned
  marker** on move chips, now built in-engine (see "Assigned marker" below;
  mockup's marker hunt holds the static runner-ups).
- **Magenta/purple accent — job found, de facto (2026-07-19): SPECIAL damage.**
  The shipped `special_d` move-type icon is a magenta sparkle, and the
  phys/spec/support trio now rides on move chips as well as the detail panel,
  equipment picker, and combat preview — making magenta the color of special
  damage. Semantic, never a state, so it can't collide with selection or the
  amber CTA monopoly. Still do NOT reuse it for selection or a pressable call to
  action. The one sanctioned BORDER use is **NOTICE** (below, 2026-08-21) —
  border channel only, static, never at glyph level.
- **Call to action**: converging rings — spawn dim a few game px out, shrink onto the
  border, which catches the light as they land. Motion *toward* = "come here";
  in-place pulse is explicitly rejected (reads as selected/idle).
  **Motion-parked CTA as a static mark (RQD 2026-08-16)**: the CTA's reduce-motion
  form — amber/INFO-gold ring + glyph, no rings — is legal on its own where the
  rings would be too much but the button IS "the game suggests this next." First
  use: the bEXP row's CONFIRM (`BexpSpendPanel`), gold once anything is staged.
  Same scarcity rule (one CTA on screen), same monopoly on the hue.
  **Two tiers, formalized (RQD 2026-08-21)**: the **rings are for "this is
  literally the only thing left to do"** — End Turn when every unit has acted is
  the canonical case. Anything that is merely *the suggested next step among
  several* wears the **motion-parked form** (gold ring + glyph, no rings): bEXP
  CONFIRM already does; the hint bar's "Move here" button (playtest toggle,
  `Settings.move_confirm_mode`) does. The rings are too attention-grabbing to
  spend on a suggestion.
  **Silhouette CTA — TBD (RQD 2026-09-25, eyeball-gated)**: the same rings cut to
  a unit's outline instead of a rect (`SilhouetteCallToAction`) — spawn 6 px out,
  step in on the button's stepping, land on the art's edge pixels. Plays in
  BURSTS — 3 passes of 0.5 s, each starting halfway through the last so rings
  overlap, 1 s rest, repeat (RQD 2026-09-26) — for as long
  as its question is up; all four are Lawrence's knobs
  (`ArtVariables.UNIT_CALL_TO_ACTION_*`). First use: the End Turn warning points
  at every unit that can still act. **Sanctioned exception to scarcity**:
  several units ring at once, because it's one invitation and the board is
  paused under a modal question while it runs — don't copy it onto anything the
  player can play around.
- **NOTICE — "the game is pointing at this; it is NOT a button" (RQD 2026-08-21,
  `GameColors.NOTICE_BORDER`)**: a **violet, STATIC 1 px border** on a non-pressable
  element whose content just changed or matters next. Purple comes back for this
  role because it is the one border hue that never meant pressable (azure =
  pressable, gold = wants pressing, white ticks = you are here, red = undo), and
  violet already carries "secondary/soft" via the secondary voice's halo. Two
  guardrails: (1) **border channel only** — magenta at glyph level stays SPECIAL
  damage; the two never swap channels; (2) **no steady motion** — converging is
  CTA, traveling is selection; a moving violet border would re-muddy both. One
  NOTICE on screen. First use: the hint bar's planning step ("Select the marker
  again to move") — not the rings (not the only action), not the traveling border
  (the unit already holds the selection), not pressable (a lit border would
  promise a press). Ramp step (Magenta 4–6) is Lawrence's to eyeball; 5 shipped.
- **Discard / undo action = DANGER-voice ring** (RQD 2026-08-16, first use: the bEXP
  row's RESET). Red 5 ring + glyph, Red 2 glow — the universal undo mark, and the one
  voice orthogonal to both azure (pressable) and gold (CTA). Deliberately not WARNING:
  that's a second gold, and two golds one gap apart is the "they look the same"
  problem again. Billing falls out of the palette: gold CONFIRM > red RESET > azure
  increments. Same row also groups by proximity — an extra gap either side of the
  ± cluster (`ACTION_GROUP_GAP`) — so the two stage-ops read as a different family
  before color registers.
- **Press response — LOCK**: 1 game px downward shift + brightness flash. No scaling,
  ever (integer pixel grid). Pairs with the input-layer tap ring.

### Assigned marker — IN-ENGINE TRIAL (RQD 2026-07-26; Lawrence to eyeball)
The assigned move wears the **orbit**: two diametrically opposed highlights
traveling the chip's border ring at **50 px/s** (`ORBIT_SPEED_PX_PER_SECOND`,
the tinker knob), each a white core with shade steps down the **border's own
ramp — Gray 10/9/8/7**, tail landing exactly on the skin border's code color
(Gray 7). That's the selection-era melt-into-the-frame trick transplanted:
azure tails melted into the lit azure border, gray tails melt into the gray
frame. (Recolored 2026-07-29 from the first bone Eggshell cut, which matched
the *mockup's* warm `#7a766b` border — the engine's border was never warm.
Note the RENDERED border is body-tinted: the shader's edge blend mixes the
1px ring with the fill/empty beneath it, so it reads dual-shade on screen;
the orbit melts to the border's *code* color, accepted.) Locked geometry
carries over from the selection-era marquee: core = step = **3 game px**.
Not azure — that's interactivity's color, and assignment is a *fact*, so the
marker rides the depleted grey tier unchanged and ignores `disabled`.
**Parked brackets RETIRED with this**: brackets mean only "you are here,"
and the cursor landing on the assigned chip snaps brackets over a
still-running orbit (two motions composing — judge in the F6 gallery:
F. Lance live, Spark depleted). Venues (2026-07-29): **action menu + unit
preview readout** — the old display-venue ban existed because parked
brackets read as "selected" there, which the orbit can't; an armed move is
public info anyway (combat preview reads `defender.assigned_move`). The
**detail panel opts out** — it inspects the roster, it doesn't arm moves.
Reduce-motion parks both highlights at their
spawn points (two static dashes on opposite edges). Static runner-up
candidates (edge bar / underline / pip) stay in the mockup's marker hunt if
the orbit muddles in practice. Corner geometry: radius-2 pixel ring, one
diagonal pixel per corner; the 21px tail wraps corners and floods the short
edges — flagged for the eyeball, not pre-judged.

### Detail tooltips — CORE, LOCK (RQD + Lawrence 2026-07-19)
One gesture across every input opens "tell me more" on a move chip (and later,
anything with a detail body): **long press (touch) = right click (mouse) =
Back or R3 (controller — playtest which)**. Content = the move detail panel's
data, with explanations. This is what lets the chip stay a mnemonic — the
tooltip is the spec sheet, so nobody is *required* to navigate menus to play.
- Long-press duration: Settings slider, **200–800 ms in 50 ms steps, default
  200 ms**. The 200 ms floor is a softlock guard: below a hold the player can
  reliably execute, ordinary taps start reading as long-presses and pressing
  becomes impossible.
- Distinct from press-for-why (deny): deny answers "why not," this answers
  "what is it." Same styled-tooltip visual family.
- **BUILT 2026-07-21** as `MoveTooltip` + chip/panel wiring. Every trigger is a
  HOLD — the card lives while the hold lives, release dismisses. One card on
  screen; opening it clears any deny (and vice versa). Card = full name in the
  element's chip text scheme + PWR/ACC/RNG/USES (detail-pane formats) +
  targeting in words + secondary effect + description.
- Per venue ("don't confuse the player", RQD 2026-07-21):
  - **Action menu**: all three inputs. A matured touch hold CANCELS the
    in-flight press, so releasing after a peek never casts. Works on disabled
    chips (a depleted move's spec is exactly what you want to read); a quick
    tap on one still denies.
  - **Unit preview**: touch long-press ONLY. Chips are display-only and
    mouse-transparent — mouse/grid-cursor over the panel hovers the tiles
    beneath, which flips the panel to the far side (the existing info-panel
    dodge IS the M&K/controller answer). Touch presses on chips are consumed
    so the tap-through doesn't dismiss the panel mid-hold.
  - **Unit detail**: no-op (`peek_enabled = false`) — the detail pane beside
    the chips is the card's content, live and larger.
- Controller mapping: `tooltip_peek` = hold Y, as long as the touch hold
  (Settings.tooltip_hold_ms). A tap keeps Y's other meaning (unit info).

### Sound
Crispy, RE1 / OG Deus Ex direction — sharp attack, dead-fast decay, mid-band.
Mockup synth blips are placeholder shapes (hover ~2.4 kHz / 25 ms tick; press ~900 Hz
+ noise transient; deny = low double-knock). Direction approved; real samples are
Lawrence's.

### Implementation rules
- One global clock (autoload tween or shared shader `time` uniform) drives all border
  animation — the UI breathes as one, and reduce-motion is a single kill switch
  (`Settings.ui_motion_enabled`; every state keeps its color, loses its motion).
  It stops loops and shake; one-shot feedback always plays.
- All motion is stepped/quantized to game pixels or discrete shades — nothing glides.
- Marquee = perimeter-distance shader (or dashed Line2D loop); backlight = StyleBox
  bg-color tween quantized to 4 steps.

### Menus venue — **LOCK (RQD 2026-08-03, main-menu redesign)**

Full-screen menu screens (main menu; the intermission screens as they're
redesigned) may drop the lit-border box for **free-floating glow-text entries**
(`MainMenuEntry`). Defensible bend of the lit-border contract: on such a screen
everything is pressable, and both marks that matter still render —

- **Corner ticks = "you are here"** on the aimed entry (hover under the pointer
  model, focus under the cursor model — `InteractiveButton.bracket_tick_rects`
  is still the one geometry source).
- **One aim, one model**: the last-used input model owns the mark
  (`InputSource`); the other model's mark doesn't render, so mouse and
  controller can never mark two entries at once (the Black Mesa menu bug).
  First nav press SUMMONS the cursor at the hovered entry (or the default
  action), and only steps on the next press.
- **The default action wears the lit-border box** — one bordered primary
  among bare-text entries (`is_default_action`; border steps idle→focus
  when aimed, same ramp as InteractiveButton). Converging rings were tried
  here first and RETIRED (RQD round 9): a "rings yield to aim" rule
  flickered on every mouse pass through inter-entry dead space. Rings
  remain the CTA mark in non-menu venues (End Turn), where nothing yields.
- Two-line entries carry context ("Mission 1, Turn 2") in the semantic INFO
  voice on the second line.
- **No subtitle under a title lockup — ever** (RQD doctrine, any title context).

---

## Maintenance

- Keep this doc lined up with the questionnaire. When Lawrence answers a TBD, fold the
  decision in here and leave the questionnaire entry as-is for archive.
- Cross-reference from `CLAUDE.md` so agents read this before touching UI work.
