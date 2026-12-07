<!-- NOTE FOR AI AGENTS: Move Naming Conventions
This game uses a specific naming style for moves that is simple, nonpretentious, and borders on ironically simple.

TONE GUIDELINES:
- Simple and direct (usually 1-2 words)
- Functional/descriptive - the name tells you what the move does
- Nonpretentious - no flowery fantasy language ("Guard Break" not "Radiant Celestial Cleave of the Eternal Dawn")
- Bordering on ironically simple - people might go "wait, 'Bonk'? seriously?" but we're NOT going full comedy/cringe
- Can sound cool as long as it doesn't violate the above rules ("Singularity" works because it's still just descriptive)
- This is a fun idiosyncrasy of the game that matches the protagonist's character, not a joke
- Descriptions: no kid gloves, but a notch short of clinical gore. Name the effect, not the anatomy ("A quick cut that keeps bleeding.")

GOOD EXAMPLES: Bonk, Klunk, Zap, Singularity, Guard Break, Snap Freeze, Dropkick
BAD EXAMPLES: Supreme Devastating Ultra Punch, Blade of Eternal Shadows, Mega Death Strike 9000

Think: what would a practical person call this move? What's the most straightforward name that still sounds decent?
-->

# Moves & Passives

Every move and passive idea in one place: what's shipped, what's spec'd, what's
only a name. Consolidated from move-list.md, the design-side BasicMoveBank.json,
scratch/moves_and_passives_needed.md and the move-template stubs — all four are
gone; nothing was dropped.

Reading a row:
- `[shipped — Elem/Dmg pN rN, rider]` is live in data/moves/basic_move_bank.json
  (passives: a handler in PassiveRegistry). The live file wins over anything
  written here; "early spec" notes are ideas the build didn't take.
- A bare `pN` is the old design-bank power tier (3 / 7 / 11 / 13 = weak / mid /
  strong / heavy). A number, not a promise.
- No tag = a name and nothing else.
- `→ Class` = the class tree that claims it (.claude/todo.md class sketches).
- `(needs X)` = a mechanic from the list below.

JSON field reference: the `MoveData` and `PassiveData` class headers.

## Rules

- **North star: low complexity, high depth.** Each effect reads in one line;
  the depth comes from how effects combine. Every turn should offer an
  interesting choice. Plain number changes (+2 defense, +20% damage, a
  Fortified stack) have their role, but we've leaned on them too hard. Prefer
  effects that change what's worth doing: where to stand, who to hit first,
  when to act. Press and Haul (position), Pry (strip a slot) and Grudge (who
  takes the kill) are the shape. For a new move or passive, name the decision
  it creates, for its owner or the opponent; "bigger numbers" needs a reason.
- **A condition stacked on a condition has to read at a glance** and set up
  interesting situations. "Repeat a move on the same foe, only while
  unboosted, for a boost" didn't.
- **An early move is never a strict downgrade** of a later move in its family
  (Zap vs Shock, Scorch vs Blaze). It needs a niche, however narrow, where
  it's the better pick: more uses, more accuracy, more range, a different
  rider, a different shape.
- **Move uses are a tactical resource.** Effects that hand uses back
  (an ally refill, a refund) need a strong reason; running a move dry should
  stay a real cost.
- A move has ONE element. A "dual-typed" idea becomes that element plus the
  other type's status as its secondary, Scald style: Fire→Burn, Cold→Freeze,
  Electric→Shocked, Air→Hasted, Plant→Rooted, Occult→Vulnerable,
  Gravity→Gravity, Void→Void.
- A passive's JSON entry is names + descriptions only. It does nothing until a
  handler is registered by name in PassiveRegistry — step 2 of 2.

## Mechanics no move can use yet

Each needs parser + combat support before the moves that want it can ship.

- **Move priority** — attacks before the opponent unless theirs also has
  priority: the Cold priority move. Riposte is the inverse (always moves last).
- **Lifesteal** — Siphon.
- **Pass-through** — on hit the attacker moves to the tile behind the target:
  Stampede, Razor Wing. The needs list also wanted "an attack which swaps the
  user's position with the tile behind it"; Switcheroo (shipped, "for testing")
  swaps with the target instead.
- **Self-reposition** — Soar (up to 3 tiles, free), Whirlicopter (3 tiles in
  one direction, healing the tiles beneath).
- **Terrain statuses** — data/terrain_data.json names nine (Rain, Scorch, Flood,
  Snow, Wind, Tornado, Electric, GravityWell, Distortion) but the engine only
  reads per-terrain immunity lists; nothing applies one to a tile. Wanted by
  Sunflower's rain clause, Pod, Soar's ignore clause, and two immunity passives.
- **Indirect damage** as a category — for the immunity passive.
- **Free attack on approach** — Zone Control. Vigil's VigilWatch is the
  piece, but it only answers the AI's walks.
- **Give** — `steal` in reverse: the user's buff slot moves to the target. Favor.
- **Split payload** — one unit in the area takes one effect, the rest another.
  Decimate.
- **Caster-free self-cast status** — a self-cast AoE whose flat status skips
  the caster (today it lands on the caster too; Roar dodges it with a
  conditional). Upheaval.
- One needs-list line was never finished: "attack which …". Kept so it isn't
  mistaken for a deletion.

## Moves

### Air/Physical
+ Peck — p3 acc100, knockback 1. Only units with beaks.
+ Big Beak — p6 acc85. More brutal pecking move from a creature with a large beak. Only units with *large* beaks.
+ Razor Wing — p5 acc80. Flies through the target: if the tile behind is free the attacker moves there and the hit applies Bleed. Units with wings. (needs pass-through)
+ Swoop — [shipped] Air/Physical p5 r2 acc85. "A diving pass with the cutlass, off the
  carpet." Out of a reach-1 foe's counter. Choice: hit from where it can't
  hit back. → Pirate (Pica, 9)

### Air/Special
+ Compressed Air — [shipped — Air/Special p4 r2, Hasted 30% self, displace 1 self] — (early spec: knockback 1) // Ernesto et al, basic air attack
+ Cyclone — [shipped — Air/Special p8 r2] — respec wanted: acc85, displace 3 (Constitution contest). Her
  first big push: clear a foe off a point, or into a wall. Tempest's
  bigger one is Tornado. → Pirate (Pica, 19)
+ Gust — [shipped — Air/Special p3 r2 acc95, displace 1 `sideways`, save:
  the user's Special against the target's Con + Str, ties push] Pushes the
  target 1 tile sideways: after the target, the aim moves to the two tiles
  beside it, each previewed; Back returns to the targets. The AI and counters
  take the open side. Weak on purpose (RQD): both sides level, so Pica blows
  over about the bottom third of the cast at any level (11 of 37 on expected
  stats at 5, 7 and 12: casters and critters; of the demo cast, Napdawg, the
  Keener and the Healer Goblin). The margin is the playtest knob. "An offhand flick of wind." Spread wide: any Air
  caster. Choice: move a foe off a lane or a choke point. → Pirate (Pica, 7)
+ Snatch — [shipped] Air/Special p2 r2 acc90, takes the target's buff (onHit `steal`,
  as Shake Down). "A flick of wind, and it's hers." Shake Down's steal from
  2 tiles off. → Pirate (Pica, 4)
+ Lashing Vortex
+ Tailwind — [shipped] Support r1 ally (not self): blows the ally 2 tiles away from the
  user (displace 2). "A gust at a friend's back." Haul and Pull Back pull;
  this pushes. Choice: pop a friend out of a pocket. → Pirate (Pica, 16)
+ Updraft — [shipped — Air/Support r1 ally (not self), Aloft 2 stacks
  (replaces the ally's buff), 8 uses] Until the end of its next turn, the
  ally moves like a flier, over walls, water and volcanoes: GridManager reads
  an Aloft unit as Air. It stays up while over ground it can't stand on, so
  it's never dropped in a lake (watch for hopping water to water in
  playtest). "Wind under a friend's feet." Choice: a shortcut the map didn't
  offer. → Pirate (Pica, 11)
+ Vacuum — p11, pull then knockback 2 — net 1-tile pull.
+ Vortex — p7, splash radius 1 at 50% damage.
+ Whirlwind
+ Soar — Support, self, range 3. Repositions the unit up to 3 spaces away, ignoring terrain statuses of any terrain traversed. Fliers only. (needs self-reposition)

### Chivalric/Physical
+ Charge — p11, knockback 2.
+ Deft Blow // Weak attack, buff agility (priority move?)
+ Guard Break — [shipped — Chivalric/Physical p5 r1, Vulnerable 30%] // pure damage/ignores all modifiers/debuffs enemy defenses
+ Joust — p3
+ Lance — [shipped — Chivalric/Physical p7 r2] — (early spec: ignores 30% of defense)
+ Rend — p13
+ Rush
+ True Shot // ranged attack

### Chivalric/Special
+ Challenge
+ Knight's Honor
+ Wrath
+ Vigilance
+ Fortify — [shipped — Chivalric/Support p0 r0, Fortified 100% self] // Plants the feet and braces for incoming damage.
+ Vigil — [shipped — Chivalric/Support r0 self, VIGIL 1 stack, takes the buff
  slot, 8 uses] On watch until the user's next turn. The first foe that ends
  a move within reach of the user's assigned move takes a swing of it before
  it acts (VigilWatch, after the AI's walk). "Kneels at the planted sword and
  keeps watch." The pick is Assign, before the cast, and it sets the reach:
  Sling watches 3 tiles but hits weakly. Choice: guard a lane
  instead of attacking; for foes, go around or take the swing. Zone Control is
  the always-on version for a later tier. → Page (Ogre Squire, 11)

### Cold/Physical
+ Cold Hands — p3
+ Crystallize
+ Frost Bite // literal biting move
+ Ice Pick — p7, ignores 30% of defense.
+ Shatter — p11
+ (unnamed priority move) — p4 r1 acc100, 15 uses. Attacks before the opponent unless their move also has priority. (needs move priority)

### Cold/Special
+ Coolant — [shipped — Cold/Special p3 r1 acc90, Freeze 20%, area `["1 1 1"]`] // hoses down the foe in front and the two beside it → Technician (Ernesto, 16)
+ Freeze — p7
+ Glacier — [shipped — Cold/Special p9 r1, Freeze 30%]
+ Permafrost — p11
+ Snap Freeze — [shipped — Cold/Special p5 r2, Freeze 50%]
+ (unnamed) — p9 r1 acc100, 10 uses. No effect written down yet.

### Electric/Physical
+ Direct Current — p7
+ ESD — p3, electrostatic discharge.

### Electric/Special
+ Alternating Current
+ Arc Lightning — p11, chain lightning magnitude 3.
+ Arc Weld // applies burn status
+ Overload — [shipped — Robo/Special p9 r1, Shocked 60%]
+ Shock — [shipped — Electric/Special p6 r2, Shocked 50%]
+ Short Circuit
+ Voltage Surge
+ Zap — [shipped — Electric/Special p3 r2, Shocked 90%] — (early spec: p7) // the cheap, near-sure rattle: weak damage, 30 uses. Shock is the damage version → Napdawg, Ernesto
+ Thunder Bolt — [shipped — Electric/Special p9 r3] // A long-range bolt of lightning. No frills.

### Fire/Physical
+ Plasma — p11, chain lightning magnitude 2. // Applies ChainLightning status
+ Plasma Cutter — p7, ignores 50% of defense. Robo/Engineer. // Robo/Engineer -
+ Weld — p3
+ Torch — [shipped — Fire/Physical p4 r1 acc90, ignores 50% of defense, Burn 30%] // a cutting torch: beats Flame Strike on armored foes → Technician (Ernesto, 2)
+ Flame Strike — [shipped — Fire/Physical p8 r1, Burn 50%] // A fiery physical attack that may burn the target.
+ Poker — [shipped] Fire/Physical p2 r1 acc90, Burn 100%. "A hot iron. He's done this
  before." Burn cuts physical attack, so it's the answer to a bruiser, not a
  damage move. Choice: weaken the hitter or hurt the target. → Bandit (7)
+ Brandish — [shipped] Fire/Physical p3 r1 acc90, displace 1 (Constitution contest, like
  Shove), Burn 30%. "A torch waved in the face. People back off from fire."
  Choice: clear a foe off a tile or off a wounded friend. → Bandit (14)

### Fire/Special
+ Blaze — [shipped — Fire/Special p11 r2, Burn 40%]
+ Immolate — p11
+ Inferno
+ Scorch — [shipped — Fire/Special p5 r2, Burn 30%]

### Gentry/Physical
+ Backstab — [shipped — Gentry/Physical p9 r1]
+ Disarm — [shipped] p3 r1 acc90, Void 50%. Flicks the weapon away: one of the target's moves is locked.
+ Epée — [shipped] p6 r1 acc90, ignores 50% of defense. A rapier: it gets through armor, so the user's strength barely matters.
+ En Garde
+ Feint — [shipped — Gentry/Physical p4 r1, Focused 40% self]
+ Fisticuffs — p3
+ Flintlocks
+ Flourish
+ Lunge
+ Riposte — p11. Always moves second; critical damage if the enemy misses. (needs move priority)

### Gentry/Special
+ Conspire
+ Extort — [shipped] p5 r2 acc90, takes the target's buff for the user (Shake Down's steal). A flip of the fingers. Choice: don't buff anyone in his reach.
+ Leverage
+ Maneuver
+ Negotiate
+ Provoke
+ Scheme
+ Subversion — [shipped] Support r2, a foe and every foe next to it: Subversion 2 stacks, 8 uses. Choice: spread out or take it. Area `diamond(1)`.
+ Favor — Support r2 ally (not self): gives the user's buff to the ally, stacks and all. Extort a foe's buff, Favor it to a champion. (needs give)
+ Upheaval — Support r0 aoe2 foes: Rooted 1 stack, 8 uses. The ground rises around the user. Choice: stand beyond 2 tiles or come all the way in. (needs caster-free self-cast status)
+ Decimate — Support r0 aoe2 allies: one picked at random loses 25% of its max HP, the rest are Rallied 3 stacks; 5 uses. The Roman punishment. (needs split payload)
+ Retreat — Support r3 ally (not self): the user and the ally swap tiles, 8 uses. Finish him in one turn or he puts a man in his spot.
+ Focus — [shipped — Gentry/Support p0 r0, Critical 100% self] // A breath of concentration. Sharpens the user's next strike.

### Heraldic/Physical
+ Advance
+ Charge
+ March — [shipped — Heraldic/Physical p5 r1, Rallied 30% self]
+ Flank — p7 // +50% for side attack, +100% for backstab
+ Phalanx
+ Press — [shipped — Heraldic/Physical p5 r1 acc85, shoves the target 1 tile unless its constitution matches the user's (margin 0)] // Leans in and shoves the line back a step. Bounce Out's margin 1 would let a Grunt move only a third of the roster.
+ Swarm — [shipped — Heraldic/Physical p3 r1 acc95, Bugle 50%] // Low damage; Bugle makes the target take +1 from every Heraldic hit (DamageCalculator.bugle_bonus).
+ Trample
+ Volley — [shipped — Heraldic/Physical p6 r3] // coordinated ranged attack
+ Pummel — [shipped — Heraldic/Physical p5 r1 acc80, 3 hits] // Bugle's +1 lands on every hit: Bugle a foe, then Pummel it.
+ Wedge

### Heraldic/Special
+ Bugle // applies Bugle in AoE
+ Sacrifice
+ Standard // Buffs nearby friendlies, increased buff for heraldic types
+ Battle Cry — [shipped — Heraldic/Support p0 r0, Rallied 100% self] // A rousing shout that bolsters the user's resolve.

### Gravity/Physical
+ Crush
+ Impact — [shipped — Gravity/Physical p9 r1]
+ Meteor
+ Meteorite — p11
+ Slam
+ Spatial Collapse // Heavy damage to single enemy
+ Mass Drive — [shipped — Gravity/Physical p5 r1, displace 2] // A wall of leaden force. Whatever it hits, hits the next thing over.
+ Shockwave — [shipped — Gravity/Physical p4 r1, displace 1] // A flat slab of force that bowls over the whole rank.
+ Switcheroo — [shipped — Gravity/Physical p1 r1, displace 1 self] // Tap and trade — the universe briefly loses track of who was where. For testing.

### Gravity/Special
+ Anchor — [shipped — Gravity/Special p3 r2 acc90, Rooted 100%] // Pins the target in place for a turn: the basic gravity hold. The shoves (Mass Drive, Slingshot, Grav Hook) are the stronger gravity control.
+ Gravitate
+ Gravity Well — [shipped — Gravity/Special p5 r2, Gravity 50%] // Low damage, crowd control
+ Lash — p7
+ Orbit — [shipped — Gravity/Special p2 r2, displace 1]
+ Pull — p3, movement/repositioning.
+ Singularity — p11 // Low damage, wide AoE crowd control - heavy damage at epicenter
+ Tether
+ Yank
+ Grav Hook — [shipped — Gravity/Special p3 r3, displace 2] // A tether of collapsing space that reels the target in.
+ Slingshot — [shipped — Gravity/Special p3 r2, displace 3] // Flings the target along a gravity assist — clean over anyone in the way.

### Monster/Physical
+ Scratch — [shipped — Monster/Physical p3 r1 acc95, displace 1 self away from
  the target] // A panicked swipe of the claws, then a scramble back. The first
  Monster move, Slash's recoil on claws. Choice: no counter from a reach-1 foe,
  but room for it to follow. → Herbalist (Goblin Healer, 2)
+ Mob — [shipped — Monster/Physical p2 r1 acc95, Bugle 100%] // Goes in with
  the crowd and marks the target for the pile-on. The real Bugle, from a
  Monster move: Swarm hits harder and Bugles half the time, Mob always does.
  Choice: Bugle takes the debuff slot, so it's Mob or Poison on a foe.
  → Herbalist (Goblin Healer, 9)

### Occult/Physical
+ Leech — [shipped — Occult/Physical p6 r1]
+ Pinprick — p3
+ Rust
+ Siphon — p7, lifesteal 50% of damage dealt; drains stats/resources. (needs lifesteal)
+ Wither — [shipped — Occult/Special p4 r2, Vulnerable 50%]

### Occult/Special
+ Bleed
+ Blight
+ Blood Magic
+ Haunt
+ Hemorrhage — p11
+ Hex — p7 // Apply random status
+ Jinx
+ Locusts
+ Omen
+ Screech — p3
+ Sigil
+ Wail
+ Shriek of the Damned — [shipped — Occult/Support p0 r0 aoe5, delayed chain_lightning_strike] // A scream from somewhere no one living should have stood. The marked are struck by chain lightning one turn later — cleanse the mark to defuse it. The brave do not flinch, and are passed over.

### Plant/Physical
+ Club — [shipped — Simple/Physical p5 r1] — (stub note: low power so the unit relies on its own strength — maybe it should also apply a status)
+ Ensnare
+ Root — [shipped — Plant/Special p5 r2, Rooted 50%] — (early spec: Physical p3)
+ Strangle — [shipped — Plant/Physical p9 r1, Rooted 40%]
+ Thorns
+ Vines — p7. Early-game workhorse Plant damage move — the name stays, plain is the tone (may need a more specific name later). Vine Lash (shipped) is the closest existing.

### Plant/Special
+ Acid — p11
+ Photosynthesis
+ Sap — p3, drains/weakens.
+ Spores — p7
+ Wilt
+ Sunflower — ranged beam, medium power, Burn secondary (the Scald rule) → Pyracantha. Huge power cut while the user stands on a Rain tile. (needs terrain statuses)
+ Whirlicopter — Support, late game, 2–3 uses: repositions the user 3 tiles in one direction, healing the tiles beneath (units on them, or a healing plant terrain status — ties to Pod) → Samara. "OP as fuck" by design. Has its own todo entry. (needs self-reposition)
+ Pod — applies a plant-based terrain status; shape TBD → Plant Healer. (needs terrain statuses)
+ Vine Lash — [shipped — Plant/Special p4 r1, Rooted 30%] // Lashing vines that may root the target in place.
+ Bloom — [shipped — Plant/Support p0 r0, Regen 100% self] // Calls forth a brief regenerative bloom around the user.

### Robo/Physical
+ Bulldoze — [shipped — Robo/Physical p4 r1 acc90, displace 2, no save] // the arm drives out and moves anything. Bounce Out keeps the wall slam; Shove keeps the uses and accuracy. → Technician (Ernesto, 14)
+ Backhand — [shipped — Robo/Physical p8 r1] — (early spec: knockback 1) // Ernesto's robo-fist, hits the space in front and two adjacent cells with reduced damage.

### Robo/Special
+ Laser — [shipped — Robo/Special p4 r3, Focused 30% self] — (early spec: ignores 20% of defense) // basic robotic attack
+ Deploy Turret // Ernesto's toolbox. Sets down a powerful turret but disables ALL special moves (for the rest of the battle? while it's active?). Max one deployment.
+ Turret attack — p7, ignores 30% of defense; fires a laser from the deployed turret. // fires a laser out of a turret

### Simple/Physical
+ Bonk — [shipped — Simple/Physical p3 r1] // Default/basic attack with infinite uses
+ Shove — [shipped — Simple/Physical p2 r1 acc95, displace 1, constitution contest like Press] // basic early crowd control: more uses and accuracy than Bounce Out or Bulldoze → Technician (Ernesto, kit)
+ Dropkick — [shipped] Simple/Physical p9 r1 acc85, Vulnerable 1 turn on the user
  (onHit `selfEffect`, like Arm Twist). "Both feet, all in. He lands on his
  back." Choice: the big hit that leaves him open to the reply. → Bandit (19)
+ Shank — [shipped] Simple/Physical p3 r1 acc95, Bleed 50%. "A dirty stab that starts
  the bleeding." Spread wide: the early move most bladed enemies learn.
  Choice: open a wound or hit harder with something else. → Bandit (kit)
+ Boot Knife — [shipped] Simple/Physical p3 r2 acc90, a hit frees the user
  from Rooted (onHit.selfCleanse). "A knife from the boot, thrown. Handy when
  someone has you pinned." Narrow. Dead weight until he's Rooted, then his way out.
  → Bandit (kit)
+ Shiv — [shipped] Simple/Physical p2 r1 acc100, Vulnerable 40%. "Quick and sure. Softens
  a target up." Choice: the sure hit that sets up an ally's bigger one.
  → Bandit (2)
+ Jagged Blade — [shipped — Simple/Physical p4 r1 acc85, Bleed 100%] // A
  serrated edge. The wound won't close on its own. Cut's harder, shakier twin
  (p2 acc95). → Bandit (11), Herbalist (Goblin Healer, extra)
+ Elbows — [shipped — Simple/Physical p3 r0 aoe1 foes, self-cast: hits every foe next to the user, no counters] // Throws his elbows around when he's crowded.
+ Arm Twist — [shipped — Simple/Physical p3 r1 acc90, Rooted 100% on the target and 1 stack on the user (onHit `selfEffect`)] // Twists an arm and holds on; neither of them goes anywhere.
+ Toss — [shipped — Simple/Physical p2 r1 acc90, displace 2 toward the user, fall_through: lands on the user's far side, or nowhere] // Pulls one foe through the line, alone among the user's friends.
+ Shake Down — [shipped — Simple/Physical p4 r1 acc90, takes the target's buff for the user, stacks and all (onHit `steal`)] // Hired muscle collects.
+ Hook — design bank p7; the stub says p2 acc75, 30% Rooted on hit — the ogre's hook hand, any unit with a hook. → shipped as Hook Swipe ("a raking hook that can snag the target in place").
+ Klunk — [shipped — Simple/Physical p7 r1] // overhead fist slam
+ Slash — [shipped] Simple/Physical p3 r1 acc95, on hit the user steps 1 tile back
  (Compressed Air's self-recoil), so a foe with reach 1 can't counter. "A
  quick slash, then a step back out of reach." Choice: deny the counter, but
  give the foe room to follow. → Skulk (Ma'am, kit)
+ Hamstring — [shipped] Simple/Physical p2 r1 acc90, Rooted 100%, 8 uses. "A low cut at
  the legs. The target can't move on its next turn." Choice: which foe must
  not move next turn; 8 uses make it a pick, not a habit. → Skulk (Ma'am, 2)
+ Gouge — [shipped] Simple/Physical p3 r1 acc90, Shocked 60%. "Goes for the eyes. The
  target may struggle to aim." It takes the foe's one debuff slot, so it's
  Hamstring or Gouge on any given foe. → Skulk (Ma'am, 11)
+ Cut — [shipped] Simple/Physical p2 r1 acc95, Bleed 100%: the first move to apply
  Bleed (First Aid already cleanses it). "A quick cut that keeps bleeding."
  Choice: cut and leave; the foe's side spends a turn on it, or it bleeds.
  → Skulk (Ma'am, 19)
+ Stab — [shipped] Simple/Physical p6 r1 acc90, crit 20%. "The knife finds the gap."
  Gives up a status for the crit. Choice: Stab for damage, Shank for the wound.
  → Bandit (9)
+ Throttle
+ Prod — [shipped — Simple/Physical p3 r2 acc85] // A poke from the far end of a pole: reach without power. Any spear or polearm unit.
+ Pick — [shipped — Simple/Physical p4 r1 acc90, ignores 30% of defense] // A miner's pick through the gaps. First user of `defensePierce`, which Ice Pick, Epée, Plasma Cutter, Turret attack and Monomolecular Edge can use now (early Lance and Laser specs had it too).
+ Hatchet — [shipped — Simple/Physical p5 r2 acc80] // Thrown end over end. Any unit with a throwing axe.
+ Pry — [shipped — Simple/Physical p4 r1 acc90, strips the target's buff (cleanse "Buff")] // A pick levered under the target's guard.
+ Uppercut — [shipped — Simple/Physical p5 r1, Critical 25% self]
+ Stampede — p5 acc70. If the tile behind the target is free the attacker moves there and the move auto-crits. For large bois who could plausibly trample things. (needs pass-through)
+ Clobber — p7 acc85. Simple, devastating. Brute-force units get it, but it's probably too powerful for early game.
+ Tummy Bounce → shipped as Bounce Out (p2 displace 1 in the stub; the belly body-check for large bois with a large gut — RQD wanted a better name than "tummy").
+ Hook Swipe — [shipped — Simple/Physical p3 r1, Rooted 40%] // A raking hook that can snag the target in place.
+ Colossus Punch — [shipped — Simple/Physical p11 r1, Shocked 100%] // A massive wind-up haymaker. Often misses — but on impact, the blow rattles the target senseless.
+ Haymaker — [shipped — Simple/Physical p11 r1 acc50, Shocked 100%] // A wild wind-up swing. Often misses, but a hit leaves the target rattled. Colossus Punch's numbers under a name a smaller fighter can carry.
+ Sledge — [shipped — Simple/Physical p10 r1 acc85] // Haymaker's opposite: Max gambles, Ernesto lands it. Haymaker keeps the extra power and the Shocked. → Technician (Ernesto, 19)
+ Bounce Out — [shipped — Simple/Physical p4 r1, displace 2] // A belly-first body check that bounces the target away — into a wall, if one obliges. Stout foes stand their ground.
+ Megaton Punch — [shipped — Simple/Physical p50 r1] // A devastating blow. For testing only.
+ Pound — [shipped — Simple/Physical p6 r1 acc85, 2 hits, crit 10% each hit] // The anvil hammer, twice. Any hammer unit.
+ Hurl — [shipped — Simple/Physical p6 r2 acc70] // The hammer, thrown. Anything heavy thrown.
+ Maul — [shipped — Simple/Physical p6 r1 acc80, 3 hits, Subversion 20% each hit] // Crude blows that crack armor.
+ Tantrum — [shipped — Simple/Physical p9 r0 acc85 aoe1 all, 3 hits, each on a random unit next to the user (randomTargets), no counters, clip "tantrum"] // An outburst. Clear your friends off him first.
+ Shield Bash — [shipped] Simple/Physical p2 r1 acc95, Challenged 100% for a turn: the
  target's next attack has to come at the user. "A shield to the face. Now
  it's looking at him." Spread wide: any unit with a shield. Choice: drag a
  hitter off a wounded friend. → Page (Ogre Squire, kit)
+ Sling — [shipped] Simple/Physical p2 r3 acc90. "A stone from the sling." Reach
  without power. Spread wide: any slinger. Choice: chip in without leaving
  his post. → Page (Ogre Squire, 7)
+ Fend — [shipped] Simple/Physical p2 r2 acc90, displace 1 (Constitution contest, like
  Shove). "Holds a foe off at the pole's length." A polearm move. Choice: keep
  a foe off a friend. → Page (Ogre Squire, 9)
+ Chop — [shipped] Simple/Physical p8 r1 acc75. "A big overhead chop. He's still
  learning to land it." Choice: the big hit or the sure one. → Page (Ogre
  Squire, 19)
+ Sand — [shipped] Simple/Physical p1 r2 acc95, Shocked 60%. "A fistful of sand, from
  up on the carpet." Unfair. Choice: blunt the one chasing her.
  → Pirate (Pica, 2)

### Simple/Special
+ Covering Fire // enemies in AoE suffer accuracy penalty, chance for damage if they move
+ Focus — [shipped — Gentry/Support p0 r0, Critical 100% self]
+ Fortify — [shipped — Chivalric/Support p0 r0, Fortified 100% self]
+ Klaxon
+ Sharpen // Buff Attack
+ Thump Chest — Support, self. Unit beats his chest to apply a buff to himself — possibly other units in the area, not thought through; ideas wanted. Battle Cry (shipped) may cover it.
+ Sidearm — [shipped — Simple/Special p4 r3, Focused 30% self] // A practiced shot from a service pistol. Reliable at range.
+ Double Tap — [shipped] Simple/Special p4 r3 acc90, 2 hits: they split one hit's
  damage, and each rolls its own hit and crit. "Two quick shots from the
  service pistol." Sidearm stays the one sure shot with Focused; Double Tap
  is two rolls against a foe that dodges. → Skulk (Ma'am, 7)
+ Pull Back — [shipped] Support r3 ally (not self): the ally moves 2 tiles toward the
  user (Grav Hook's pull on a friend), 8 uses. "Orders an ally to fall back to
  the user." Haul keeps its niche: an ally already alongside. Choice: who to
  pull out, and where she stands to be the safe spot. → Skulk (Ma'am, 4)
+ First Aid — [shipped — Simple/Support p2 r1, heals, cleanses Bleed] // Patches up a wounded ally and stems any bleeding.
+ Steady — [shipped — Simple/Support p0 r1, cleanses Chain_Lightning/Shocked] // A firm hand and a steadying word. Grounds out lightning marks and settles rattled nerves.
+ Dazzle — [shipped — Simple/Special p2 r1 acc95, Shocked 40%] // A lantern flashed in the face.
+ Lantern — [shipped — Simple/Support p0 r0 aoe1 allies, Focused 2 stacks on the user and allies alongside] // Holds the lantern high.
+ Rummage — [shipped — Simple/Support p0 r0 self, one of: heal 20% max HP, Fortified 2, Focused 2 (onHit `oneOf`)] // You get what you find in the pack.
+ Brace — [shipped — Simple/Support p0 r1 ally (not self), Fortified 2 stacks] // A shoulder behind an ally. The first move that buffs someone else.
+ Haul — [shipped — Simple/Support p0 r2 ally (not self), pulls the ally 1 tile toward the user; an ally already alongside is dragged with them, both stepping 1 tile back (push_chain; jams if the user's back is blocked)] // Drags an ally out of trouble.
+ Staredown — [shipped — Simple/Support p0 r2 foe, Challenged 3 stacks (two bound turns), 8 uses like Roar] // A staredown is usually enough. Cast clip: the belly slap.
+ Cover — [shipped — Simple/Support p0 r1 ally (not self), Covered 1 stack (replaces the ally's buff): until the user's next turn, single-target attacks on that ally hit the user while they stand alongside] // Paid protection.
+ Roar — [shipped — Simple/Support p0 r0 aoe2] // A challenge bellowed across the field. Nearby foes are rattled — but the brave hear an invitation.
+ Lighten — [shipped — Simple/Support p0 r1 ally or self, clears the debuff slot (cleanse "Debuff"), 8 uses] // A glowing stone, touched to a friend. Cast clip: the stone.
+ Burden — [shipped — Simple/Support p0 r1 foe, Gravity 3 stacks, 8 uses] // A glowing stone that weighs a foe down. Takes the one debuff slot, so it fights Maul's Subversion.
+ Lift — [shipped — Simple/Support p0 r1 ally (not self), Toss's throw on a friend: 2 toward the user, fall_through] // Sets a friend down on the user's far side.
+ Parley — [shipped — Simple/Support r2 foe, onHit `pact`, 8 uses] Until the
  user's next turn, the user and that foe can't aim single-target moves at
  each other (area moves still land). The user holds the Pact, so it takes
  her buff slot. "Talks terms, rather too well for a
  pirate." Choice: shelve one threat to deal with another. → Pirate (Pica,
  14)
+ Lob — [shipped — Simple/Special p3 r3 acc85, Poison 50%] // A flask of
  something nasty, lobbed. The first move to apply Poison. Narrow: flask
  throwers. Choice: Poison ticks for four turns but takes the foe's one debuff
  slot. → Herbalist (Goblin Healer, kit)
+ Fumes — [shipped — Simple/Special p2 r2 acc90, area diamond(1) on friends and
  foes, Poison 40%, 8 uses] // A flask that bursts into a green cloud. Lob's
  grenade: less reach, a crowd. Choice: where it lands so the cloud misses
  friends. → Herbalist (Goblin Healer, 11)
+ Poultice — [shipped — Simple/Support p0 r1 ally or self, Regen 4 stacks, 15
  uses] // Chewed herbs, slapped on the wound. Bloom's Regen, on someone else.
  Choice: Regen takes the buff slot, so it's Poultice, Tonic or Charm on an
  ally. → Herbalist (Goblin Healer, 4)
+ Tonic — [shipped — Simple/Support p0 r1 ally (not self), one of Rallied 2,
  Hasted 2 or Fortified 2, each `replaces` (onHit `oneOf`), 15 uses] // He's
  fairly sure what's in it. Choice: it pushes out the ally's buff, a gamble on
  anyone already buffed. → Herbalist (Goblin Healer, 7)
+ Charm — [shipped — Simple/Support p0 r1 ally (not self), Warded 1 stack, 15
  uses] // A lucky charm, tied on. The next debuff someone else aims at the ally
  fails and spends it (StatusEffectSystem); it takes the buff slot. Choice:
  who's about to be cursed. → Herbalist (Goblin Healer, 14)
+ Splash — [shipped — Simple/Support p2 r2, heals a diamond(1) on friends and
  foes, 8 uses] // A healing tincture, thrown. Healing a foe pays no XP.
  Choice: patch a cluster from range, unless a foe stands in it.
  → Herbalist (Goblin Healer, 16)
+ Cure-All — [shipped — Simple/Support p13 r1 ally or self, heals and clears the
  debuff slot, 2 uses] // It actually works. Nobody knows why, him least of
  all. A full heal early on. Choice: which crisis gets one of the two.
  → Herbalist (Goblin Healer, 19)
+ Antidote — [shipped — Simple/Support p0 r1 ally or self, clears Poison and
  Burn, 30 uses] // A swig of something bitter. Lighten clears any debuff but
  has 8 uses; First Aid already clears Bleed. → Herbalist (Goblin Healer, extra)

### Void/Physical
+ Blink
+ Collapse
+ Dissolve — p11
+ Null Zone // AoE, removes effects off all passives and injuries
+ Tear — p7
+ Void Fissure // Pure Damage/Ignores Defense
+ Shear — p6

### Void/Special
+ Distort — p7
+ Erase — [shipped — Void/Special p8 r2]
+ Flicker
+ Fizzle
+ Roil
+ Silence
+ Void Touch — [shipped — Void/Special p4 r1, Void 40%] // A touch that disrupts the target's abilities.

### Obsidian/Physical
+ Impenetrable
+ Mass Shift — [shipped — Obsidian/Physical p7 r1]
+ Monomolecular Edge — p11, ignores 100% of defense.
+ Phase Shift

### Obsidian/Special
+ Dark Energy — [shipped — Obsidian/Special p11 r2]
+ Matter Reconstruct
+ Nano Mesh

## Passives

### Index — by trigger and by payoff

Names only; the rows below hold the specs. A new passive sharing a trigger
AND a payoff with one listed here is likely a duplicate: read those rows
before proposing it. Add every new passive to both lists when it lands.

**When it fires**
- Owner attacks: first attack each turn — Impetuous, Impulsive. On a foe that's
  debuffed — Fight Dirty; below half HP — Ruthless, Cutthroat; weak to it —
  Studied; an ally already hit — Follow Through; out of reach of it — Catch
  Me. After any attack — Moonwalk.
- Owner misses: Temper, Salty, Petulant, Slapdash (a ranged attack).
- Owner crits: Gloat, Splurge.
- Owner drops a foe: Press On, Waste Not, Greed, Stride, Gloat.
- Owner is attacked or hit: Big Gut, Still Standing, Swagger, Thick Skin,
  Wary, Flippant, Low Profile, Bellows, Entourage, Pious, Runt (by a bigger
  foe), Underdog (countered by a bigger foe), Slippery (the first attack each
  enemy turn), Skittish (a hit it survives).
- Owner is missed: Footwork, Pickpocket (by a melee attack).
- Owner counters: Fencing Lessons.
- Owner falls: Dead Weight.
- An ally attacks: Dutiful.
- An ally is attacked: Protector, Lookout, Earnest, Stabilize (a hit that would
  drop it).
- Owner heals: Triage (an ally below half HP).
- Someone falls nearby: Shaken, Grudge, Sadist.
- Turn start: Regenerator, Jury Rig, Stolon, Anti-Gravity, Sticky Fingers,
  Thrill (with 2+ foes next to the owner).
- Turn end: Hang Back (if the owner didn't attack).
- Battle start: Swagger, Prepared.
- A foe moves near: Stonewall, Tag Along, Zone Control.
- Owner's HP: Panic (below half), Turgor (above 80%), Still Standing (full).
- Who stands near (auras): Close Ranks, Loner, Outburst, Competitive, Glib,
  Uncouth, Grounding, Discipline, Dread, Stellar, Jury Rig, Backbone.
- A status aimed at the owner: Level Head, Hardy, Grateful, Blame, Maximum,
  Cavalier, Anti-Gravity, Bravery, Airborne.
- Movement and terrain: Ghost, Pathfinder, Reckless, Fieldcraft, On Duty,
  Extendo, Scamper.
- Every move choice: Capricious.
- Every roll: Reliable, Clover.

**What it does**
- More damage: Impetuous, Temper, Fight Dirty, Cutthroat, Follow Through,
  Bellows, Splurge. An extra hit: Outburst.
- Accuracy: Impulsive, Reliable, Clover, Uncouth (others, down), Low Profile
  (foes, down), Underdog (bigger foes' counters, down), Slippery (every swing
  after the first, down). Can't miss: Ruthless, Studied.
- Crits: banks one — Salty, Prepared; bigger — Splurge; blocks them — Wary;
  a chance on counters — Fencing Lessons.
- Toughness: Close Ranks, Loner, Glib, Competitive, Turgor, Thick Skin,
  Still Standing, Flippant, Pious (Occult), Backbone (allies borrow his
  Defense), Stabilize (an ally left at 1 HP). Less of it: Runt (bigger foes
  hit harder).
- Healing: Regenerator, Jury Rig, Stolon, Hang Back (the owner), Triage (his
  heals, doubled). Move uses back: Waste Not.
- A buff on the owner: Press On, Swagger, Greed, Pickpocket, Sticky Fingers
  (all three stolen), Slippery (its own boost).
- Blocks or eases a status: Shocked — Level Head, Grounding (allies).
  Challenged — Level Head, Discipline (allies). Debuffs shorter — Hardy,
  Anti-Gravity. Stats can't drop below base — Maximum, Stellar. Can't be
  buffed or debuffed — Cavalier. Buffs longer — Grateful. Brave — Bravery,
  Dread (allies). Rooted — Airborne.
- A status on foes: Shocked — Sadist. Challenged — Grudge, Gloat, Catch Me.
  Rooted — Dead Weight.
- A status on own side (flaws): Shaken (self), Petulant (an ally).
- Redirects: Protector (ranged shots onto the owner), Entourage (attacks off
  the owner onto an ally), Blame (debuffs onto an ally), Earnest (swaps in and
  takes an ally's attack), Slapdash (a missed throw onto a unit next to the
  target).
- A free swing: Lookout, Zone Control, Dutiful (joins an ally's attack).
- The owner moves: Moonwalk, Footwork, Stride, Tag Along, Panic, Ghost,
  Pathfinder, Runt (through bigger foes), Earnest, Thrill (farther), Skittish
  (away from a hit), Scamper (diagonally). Held in place: On Duty.
- Foes move or stop: Big Gut, Stonewall.
- Terrain counts for more: Reckless (both ways), Fieldcraft (bonuses only).
  More reach: Extendo.
- Limits the owner: Capricious, Panic.

### Shipped (handler in PassiveRegistry)

Anti-Gravity, Bellows, Big Gut, Bravery, Capricious, Close Ranks, Competitive,
Dead Weight, Extendo, Flippant, Follow Through, Ghost, Glib, Gloat, Grateful,
Grounding, Grudge, Hardy, Impetuous, Impulsive, Jury Rig, Loner, Lookout, Low
Profile, Moonwalk, On Duty,
Outburst, Panic, Pathfinder, Press On, Protector, Regenerator, Reliable,
Shaken, Stellar, Still Standing, Stonewall, Tag Along, Temper, Thick Skin,
Wary, Waste Not, Triage, Hang Back, Skittish, Slapdash, Stabilize, Scamper, Slippery,
Fight Dirty, Level Head, Ruthless, Airborne, Thrill, Salty, Cutthroat, Greed, Studied, Petulant, Pious,
Discipline, Footwork, Fieldcraft, Stride, Sadist, Uncouth, Splurge, Swagger,
Sticky Fingers, Pickpocket, Fencing Lessons, Catch Me.
Maximum is a stat-calc rule, not a handler, and an endgame ability with very narrow distribution: keep it off early schedules.
Descriptions live in data/passives.json.

+ Close Ranks — +25% defense while next to an ally (stat aura; rounded down, at least 1, Loner's rule) → Grunt, Ernesto.
+ Temper — after a miss, the next swing +20% damage and -15 accuracy
  (Unit.missed_last_swing).
+ Hardy — debuffs land one stack lighter, never below one: most wear off a turn
  sooner. A tough-common-folk passive; spread it wide.
+ Grudge — when an ally within 3 tiles falls to a hit, takes CHALLENGED from the
  killer so the AI goes after them. Enemy side only.
+ Wary — hits on the owner never crit; a banked crit stays banked.
+ Loner — +25% agility (of its own, rounded down, at least 1) while no ally is
  within 2 tiles.
+ Shaken — when an ally within 3 tiles falls to a hit, SHOCKED 1 stack. Either side.
+ Press On — dropping a foe gives FORTIFIED 1 stack.
+ Pathfinder — terrain costing more than 1 costs 1 less, never below 1
  (GridManager._scaled_tile_cost). Overlaps the open agility terrain-cost idea.
+ Stonewall — a foe that steps next to the owner stops there; one starting
  there may walk away (zone of control in GridManager's range and paths).
  Stops movement, deals nothing: Zone Control's free attack is the other idea.
+ Big Gut — a foe that lands a melee hit on the owner is bounced 1 tile back
  (constitution save, margin 1, as Bounce Out). Once per exchange, after the
  counters, so it never costs the owner a counter.
+ Still Standing — from full HP, a hit that would drop the owner leaves it at
  1. Chip first, then the big hit; bonus hits count as chip.
+ On Duty — the flaw with a niche: the owner never ends up more than N tiles
  from where its turn began, walking or by any push, pull or throw (it stops at
  the line, no collision). Kiteable, but can't be dragged from a door or
  knocked off a ledge. N = 1 (OnDutyPassive.LEASH_TILES); at 3 no single
  displacement reaches the line and the niche vanishes.
+ Dead Weight — when the owner falls, by any cause, foes next to it are
  ROOTED for a turn.
+ Thick Skin — foes land one hit per attack on the owner, whatever their
  athleticism lead. A multi-hit move still lands all its hits: Thick Skin
  stops speed, not the volley.
+ Gloat — when the owner crits or drops a foe, foes within 2 tiles take
  CHALLENGED from it for a turn. Challenged binds player units too: a
  challenged unit's single-target attacks can only go to the challenger.
+ Outburst — with 2+ foes next to the owner, its multi-hit moves land one more
  hit (DamageCalculator.volley_hits). Crowding it feeds it.
+ Grateful — buffs land on the owner one stack heavier, up to the buff's cap,
  so they last a turn longer. Hardy's mirror. Covered holds one stack, so
  Cover gains nothing.
+ Panic — below half HP the owner moves 1 tile farther but can't use support
  moves (they show locked). Read live, so it follows HP mid-turn.
+ Tag Along — when a foe that started its walk next to the owner ends it out
  of reach, the owner steps into the tile it left. Committed walks only (not
  shoves, not an undone move); not when Rooted or Frozen or the tile is taken.
  Watch it in playtest: it may read as confusing.
+ Moonwalk — after the owner attacks a foe, hit or miss, kill or not, it
  backs 1 tile straight away from it, or from where it fell (after the
  counters and Big Gut; not when the tile behind is taken). Adds to a move's
  own recoil: Compressed Air plus Moonwalk is 2 tiles back. Kiting: Anchor a
  foe, swing, back off.
+ Follow Through — +20% damage against a foe an ally already attacked this
  turn (Unit.attacked_this_turn_by; only exchanges an ally started, not
  counters, splash or self-casts). Max swings, Moonwalk backs him off,
  Ernesto steps into the gap. → Technician (Ernesto, kit)
+ Lookout — once per enemy turn, a foe that hits an ally next to the owner
  (both surviving) takes a swing of the owner's counter move, if in range. It
  plays as its own short exchange after the foe's closes; nothing counters it.
  → Technician (Ernesto, 8)
+ Grounding — allies next to the owner can't be Shocked, from any source; the
  owner itself isn't covered. → Technician (Ernesto, 15)
+ Capricious — can't use the same move twice in a row. Wanted, not built: Void
  can't lock its moves, the obscure upside of a flaw (it was going to switch
  anyway).
+ Triage — the owner's heals on an ally below half HP heal double (modify_heal,
  so the preview shows it). Choice: heal the scratch now, or wait for half and
  heal twice as much, if they live that long. → Herbalist (Goblin Healer, kit)
+ Hang Back — a turn the owner ends without a damaging move heals it 25% of max
  HP; heals and other support casts aren't attacks (on_turn_end). Choice:
  throw something or stay fresh; it keeps him above Panic's line.
  → Herbalist (Goblin Healer, 3)
+ Skittish — when a hit leaves the owner standing, it steps 1 tile straight
  away from the attacker (Big Gut's hook, after the counters; not when the tile
  is taken). Choice: hard to pin in melee, but every hit pulls him off his
  patients. → Herbalist (Goblin Healer, 5)
+ Slapdash — a single-target swing the owner misses from 2+ tiles lands on a
  random unit next to the target instead, friends included, as a sure hit
  (CombatExchange._stray_hit). A drawback with a niche. Choice: throw into a
  crowd of foes, never at a foe next to a friend. → Herbalist (Goblin Healer, 8)
+ Stabilize — once per battle, an ally within 2 tiles of the owner that a hit
  would drop is left at 1 HP, after every other modifier (Still Standing saves
  first). Choice, for foes: finish them twice; for him, where to stand.
  → Herbalist (Goblin Healer, 17)
+ Scamper — the owner can step diagonally, even through the gap between two
  units standing corner to corner; a diagonal step costs its tile like any
  other. Zones of control and reach stay orthogonal. Choice: a corner in the
  enemy line is his way in or out. → Herbalist (Goblin Healer, 20)
+ Fight Dirty — the owner's physical hits deal +50% to a foe carrying a
  debuff. Choice: disable first, or hit the foe a crewmate already rattled.
  → Skulk (Ma'am, 3)
+ Level Head — Challenged and Shocked don't land on the owner. Choice: taunts
  and rattles are wasted on her, so she's the one to send at a Roar unit.
  Grounding's status check, turned on the owner. → Skulk (Ma'am, 8)
+ Ruthless — the owner's hits on a foe below half HP can't miss. Choice: the
  crew chips, she finishes; foes pull their wounded out of her reach.
  → Skulk (Ma'am, 10)
+ Airborne — Rooted doesn't land on the owner. Choice: she's the one to send
  against hooks, holds and vines. → Pirate (Pica, 8)
+ Thrill — with 2 or more foes next to the owner at the start of its turn, it
  moves 2 tiles farther. Choice: dive in on purpose for the big escape; for
  foes, kill her there or don't crowd her. → Pirate (Pica, 13)
+ Salty — when the owner misses, it banks a crit, as Focus does: its next
  damaging hit does double. Temper's miss flag (Unit.missed_last_swing).
  Temper is the small, immediate version; Salty waits for the hit. Choice, for
  foes: his miss is a warning, so get clear before his next swing.
  → Bandit (5)
+ Cutthroat — +25% damage against a foe below half HP. Ruthless's damage twin.
  Choice: pull the wounded out of his reach. → Bandit (8)
+ Greed — when the owner drops a foe, it takes that foe's buff, stacks and all
  (Shake Down's steal, on Press On's kill hook). Choice: don't let him finish
  a buffed unit. → Bandit (15)
+ Studied — the owner's hits on a weakness (super effective) can't miss.
  Choice: read the type chart; wide coverage is what makes it pay.
+ Petulant — after the owner misses, an ally next to it is SHOCKED for a turn.
  Fights Entourage: the men it hides behind are the ones it takes it out on.
+ Pious — the owner's resistance to Occult counts twice. Choice: he's the one
  to send at the occultists. → Page (Ogre Squire, 10)
+ Slippery — after the first foe attacks the owner on an enemy turn, hit or
  miss, it gets the Slippery boost until its next turn, replacing the boost it
  held: every later swing at it loses 25 accuracy (the combat scene's hit %
  shows it). The penalty is the boost's, so a thief who steals it is the
  slippery one. Choice, for foes: who swings first, since only the first gets
  full odds. Built; unverified in play. → Pirate (Pica, 15)
+ Stride — after the owner drops a foe on its own turn, it moves again with
  what's left of its movement (Fire Emblem's Canto, gated on the kill). Pick a
  tile and it walks there; any other choice ends its turn where it stands.
  Choice: the kill that opens a way out. Wanted wide on mounted units. The AI
  doesn't stride. → Skulk (Ma'am, 13), Pirate (Pica, 20)
+ Discipline — allies within 2 tiles of the owner can't be Challenged. Level
  Head's crew-side twin; Shocked stays Grounding's. Grounding's ally shield
  with a 2-tile reach. → Skulk (Ma'am, 15)
+ Footwork — when a foe's melee swing misses the owner, it steps 1 tile away
  from the attacker (Moonwalk's step, on a dodge), which ends the attacker's
  follow-up swings, and her own melee counter with them. A missed counter
  doesn't count. Choice, for foes: don't swing at her with a shaky move.
  → Skulk (Ma'am, 17)
+ Fieldcraft — terrain bonuses on the owner count half again as much;
  penalties stay as they are. Reckless's upside without its downside. Choice:
  where she stands. → Skulk (Ma'am, 20)
+ Sadist — when a foe falls to a hit within 3 tiles of the owner, every foe
  within 2 tiles of where it fell is SHOCKED for a turn. Shaken's mirror.
  Choice: pull wounded units away from it. → Princeling (Napdawg, 8),
  Bandit (3)
+ Uncouth — every unit next to the owner, friend or foe, has -10 accuracy; two
  Uncouth neighbours are still -10. A hit-chance rule, so the preview shows
  it. Choice: where he stands. Alone among foes he's hard to hit; packed in
  with allies he drags them down. → Bandit (10)
+ Splurge — the owner's crits do triple damage, then it's BROKE: half damage
  until its next attack is over (a support cast doesn't spend it). BROKE takes
  the debuff slot, replacing what's there. Feast and famine. Choice: when to
  cash the crit; foes strike back while he's broke. → Bandit (17)
+ Swagger — the owner starts each battle Rallied 4 stacks; the first exchange
  that lands a hit on it knocks the rest off, after the counters. Once: an
  ally's Rally later stays. Choice, for foes: hit him first, with anything.
  → Bandit (20)

+ Sticky Fingers — at the start of the owner's turn, if it has no buff, it
  takes the buff of a unit next to it: a foe first, then an ally; ties go to
  the first neighbour checked, north, east, south, west. Choice: park a
  buffed foe away from her, or a buffed friend beside her to hand it over.
  → Pirate (Pica, kit)
+ Pickpocket — when a melee attack misses the owner, it takes the attacker's
  buff. Choice, for foes: don't swing at her with a buffed unit unless it's
  sure to hit. → Pirate (Pica, 3)
+ Fencing Lessons — the owner's counters have a 30% chance to crit (skill
  scales it like a move's crit; Wary blocks it): the noble training slips out
  when she's cornered. Choice, for foes: don't corner her
  carelessly. → Pirate (Pica, 10)
+ Catch Me — a foe the owner hits from outside that foe's reach (no move it
  could aim at her from where it stands) is Challenged by her for a turn: it
  has to come after her. Her own attack's first hit, not a counter. Slippery
  is the escape: the bait gets full odds, everyone after it -25. Choice: draw
  the dangerous one off her friends. → Pirate (Pica, 17)

+ Runt — foes bigger than the owner (higher Constitution) deal +25% damage to
  it, but it moves through their tiles: slips between their legs. A damage
  rule, so the preview shows it. A drawback with a niche. Choice: worth
  equipping when a big unit holds a choke point. → Page (Ogre Squire, 3)
+ Dutiful — once per the owner's side's turn, when an ally attacks a foe within
  the owner's reach and both stand, the owner joins in with a swing (Lookout's
  short exchange, on offense; the two share one swing a turn). Choice: line
  attacks up so he can join. → Page (Ogre Squire, 5)
+ Underdog — a counter from a foe bigger than the owner (higher Constitution)
  gets -25 accuracy: a sure 95 becomes a risky 70. The forecast shows it.
  Choice: send him at the big ones, at a risk, not for free.
  → Page (Ogre Squire, 15)
+ Earnest — once per enemy turn, when an ally within 2 tiles is attacked by a
  single-target move, the owner trades places with it and takes the attack,
  even when it'll drop him. The forecast doesn't predict it. Earnest to a
  fault. Choice: for foes, bait him off his post; for his side, who stands
  near him. → Page (Ogre Squire, 17)
+ Backbone — allies next to the owner use its Defense when it's higher than
  theirs (levelled Defense, buffs aside); of two Backbones, the stronger
  gives. Grows with his stats. Choice: put the fragile ones beside him.
  → Page (Ogre Squire, 20)

### In data/passives.json, no handler yet

+ Cavalier — attacking stats cannot be buffed or debuffed by moves
+ Reckless — increased terrain bonuses and penalties
+ Zone Control — enemies that move within this unit's attack range trigger an
  immediate free attack (needs free attack on approach)

### Wanted — the needs list

+ Immune to specific terrain status effects (needs terrain statuses)
+ Immune to ALL terrain status effects (needs terrain statuses)
+ Immune to indirect damage (needs indirect damage as a category)
+ Recovers HP when displaced — playtest, thinking 25% to start
+ Recovers HP at the start of each turn — shipped as Regenerator (8%, not the
  6.25% first written)
+ +30% move damage, spends 10% HP when attacking, can't use support moves
+ Lowers the enemy's physical attack when moving to an adjacent space
+ Physical attacks from adjacent spaces against this unit have a chance to
  cause … (the line was never finished)
+ 10% chance to heal each adjacent unit's status at the end of each turn
+ Recovers HP when ending its turn without attacking — playtest, 25% to start;
  shipped as Hang Back (support casts don't count as attacking)
+ Heals status effects when healing on a healing tile
+ Ignores the enemy's stat buffs (Cavalier is the mirror: own attacking stats
  can't be buffed or debuffed)
+ When hit by a move of type X, gains a resistance to X until the player's next
  turn, whereupon the passive is disabled for the rest of the fight
+ [Ernesto] ranged attacks hit everything between him and the target for
  reduced damage (including friendly units?)

### Wanted — Princeling (Napdawg)

+ Entourage — while an ally stands next to the owner, single-target attacks
  on it hit that ally instead (the one nearest the attacker). Area moves get
  through. Choice: peel its men off first, or bring an area move. Cover's
  redirect, read from the target's side.
+ Blame — a debuff aimed at the owner lands on an ally next to it instead.
  Entourage's twin for statuses (needs a status redirect hook).
+ Dread — allies within 2 tiles of the owner count as brave (CombatPredicates.
  is_brave): Roar challenges them instead of rattling them, Shriek passes them
  over. Narrow.

### Wanted — Skulk (Ma'am)

+ Prepared — the owner starts each battle with a crit banked, as if it had
  used Focus. Choice: who takes the opener. A candidate for Ma'am's tier 3
  (Hitman, shared with the Thief's tree).

### Wanted — Plant Healer tree (Lawrence's list)

+ Turgor — DEF and RES up while above 80% HP → Taproot. Turgor pressure: a
  hydrated plant is rigid, a wilted one is limp. A conditional stat modifier
  like Maximum; the stat recompute must also fire on HP change (today it runs
  on turn start, movement and defeat only).
+ Stolon — if this unit starts its turn on a Plant tile, every Plant tile
  within 3 spaces heals player units on it 10% per turn → Taproot. A turn-start
  handler like Regenerator plus a terrain query. "Plant tile" = terrain_type
  Plant / VolcanicPlant (Plant units already get +20% attack and move cost 1
  there).
+ Clover — boosts all dice rolls → Bulb pool. Rolls the engine makes: hit,
  crit, status chance, friendly fire, level-up growths. Decide whether "all"
  reaches growths — that would make it a growth passive as well as a combat one.
