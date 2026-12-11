## Single source of truth for all game enums.
## Usage: Enums.ElementalType.FIRE, Enums.DamageType.PHYSICAL, etc.
class_name Enums


# =============================================================================
# ELEMENTAL TYPE SYSTEM
# =============================================================================
# The ElementalType enum is the SINGLE SOURCE OF TRUTH for valid types.
# The TYPE CHART must be updated SEPARATELY when adding/removing/renaming types.
# The TypeChart uses STRING-BASED storage (not enum indices) to prevent
# data corruption when enum values change order.

enum ElementalType {
	NONE,
	AIR,
	CHIVALRIC,
	COLD,       # Freezing, ice-based attacks
	ELECTRIC,
	FIRE,
	GENTRY,
	GRAVITY,
	HERALDIC,
	OCCULT,
	PLANT,
	ROBO,
	SIMPLE,
	VOID,
	OBSIDIAN,   # Enemies only, highly resistant to almost everything
	MONSTER,    # Weak to Plant/Heraldic, resists Void; strong vs Simple, weak vs Chivalric/Gentry/Heraldic
	BEAST,      # Weak to Monster; strong vs Simple
}

enum DamageType {
	PHYSICAL,
	SPECIAL,
	SUPPORT,
}

enum EffectCategory {
	BUFF,
	DEBUFF,
}

enum InjurySeverity {
	MINOR,  # 1 slot, 4 battles to recover
	MAJOR,  # 2 slots, 8 battles to recover
}

## How an injury affects the unit. Each value maps to a code path in InjurySystem.
enum InjuryMechanic {
	STAT_PCT,         # -X% to a single stat (Burn Scar, Frostbite, Concussion, ...)
	MAX_HP_PCT,       # -X% maxHP (Wound)
	MOVE_DISTANCE,    # -N move distance, min 1 (Broken Bone)
	HEALING_REDUCED,  # -X% healing received (Laceration)
	LUCK_PCT,         # -X% LUCK on every roll the unit makes (Curse)
	TURN_SKIP_CHANCE, # X% chance to skip turn (PTSD)
	FRIENDLY_FIRE,    # X% chance per attack to retarget a random ally in range (Corruption)
	MOVE_LOCK,        # N random move/passive locked each turn (Bends)
	HIDE_HEALTH,      # Hides health bar above threshold (Hypoesthesia)
	REMOVE_TYPE,      # Removes elemental type(s) (Crystallization)
}

enum StatusEffectType {
	NONE = 0,
	# --- Buffs ---
	BELLOWS,          # Stacking fire damage buff, gained when a unit with the Bellows passive takes air damage
	# (CRITICAL removed — crit is a pipeline damage event now, not a status. See CritEffect.)
	RALLIED,          # +% strength
	FORTIFIED,        # +% defense
	HASTED,           # +% agility
	FOCUSED,          # +% skill
	REGEN,            # Heal-over-time
	# --- Debuffs ---
	BLEED,            # DoT, damage over time
	BUGLE,            # Take +1 damage from heraldic moves
	BURN,             # DoT, lower attack
	CHAIN_LIGHTNING,  # Marked for a delayed strike; splashes .5 to adjacent (ScheduledEffects)
	CHALLENGED,       # Single-target attacks can only go to the challenger (source_unit), either side
	FREEZE,           # Immobilized, can't act
	GRAVITY,          # -% agility
	POISON,           # DoT, damage over time
	ROOTED,           # Stops movement
	SHOCKED,          # -% skill
	SUBVERSION,       # -% defense
	VOID,             # Locks a random move per stack
	VULNERABLE,       # -% resistance
	# Appended, not filed under Buffs, so the values above never shift.
	COVERED,          # Buff: attacks on this unit hit its bodyguard (source_unit) instead
	WARDED,           # Buff: the next debuff aimed at this unit fails, spending it (Charm)
	SLIPPERY,         # Buff: swings at this unit lose accuracy (DamageCalculator.SLIPPERY_ACCURACY)
	BROKE,            # Debuff: half damage until its holder's next attack is over (Splurge)
	ALOFT,            # Buff: moves like a flier (Updraft); GridManager reads it as Air
	PACT,             # Buff: it and its partner (source_unit) can't aim at each other (Parley)
	VIGIL,            # Buff: on watch, swings at the first foe that walks into reach (VigilWatch)
}

enum TerrainStatus {
	NONE = 0,
	DEPLETED = 1,  # e.g. a burned forest
	DISTORTION,    # Void effect
	FLOOD,
	FOG,           # Conceals position
	RAIN,
	SCORCH,
	SINGULARITY,   # Black hole
	TORNADO,
	WIND_NORTH,
	WIND_EAST,
	WIND_SOUTH,
	WIND_WEST,
	ZAP,           # e.g. electrified water
}


# =============================================================================
# CHARACTER SYSTEM
# =============================================================================

enum CharacterClass {
	# Tier 1
	SPACEMAN,
	MERCENARY,
	SQUIRE,
	NOBLE,
	ENGINEER,
	PIRATE,
	FIGHTER,
	ENIGMA,
	SKULK,    # Sneaky militia type
	DUELIST,  # Ranged precision specialist (pistols, lunges); high SKL/AGL, light DEF
	MAGE,
	HEAVY,
	GRUNT,
	KEENER,   # Occult wailer — a keener is a professional funeral mourner
	BANDIT,
	PRINCELING,  # A young or petty prince (Napdawg)
	TECHNICIAN,  # Ernesto's starting class; Engineer is his tier 2
	JEZAIL,      # The desert sniper; a jezail is a long-barrelled Afghan musket
	THIEF,
	# Tier 2
	JETPACK,
	HARDCASE,
	KNIGHT,
	# Tier 3
	EVA,
	TOPDOG,
	VOID_KNIGHT,
}

# Class metadata the game reads today: tier (stat caps) and display name.
# Promotion trees are per unit, in data/classes/ (ClassTrees), not here.
const CLASS_INFO: Dictionary = {
	CharacterClass.SPACEMAN:    { "tier": 1, "display_name": "Spaceman" },
	CharacterClass.MERCENARY:   { "tier": 1, "display_name": "Mercenary" },
	CharacterClass.SQUIRE:      { "tier": 1, "display_name": "Squire" },
	CharacterClass.NOBLE:       { "tier": 1, "display_name": "Noble" },
	CharacterClass.ENGINEER:    { "tier": 1, "display_name": "Engineer" },
	CharacterClass.PIRATE:      { "tier": 1, "display_name": "Pirate" },
	CharacterClass.FIGHTER:     { "tier": 1, "display_name": "Fighter" },
	CharacterClass.ENIGMA:      { "tier": 1, "display_name": "Enigma" },
	CharacterClass.SKULK:       { "tier": 1, "display_name": "Skulk" },
	CharacterClass.DUELIST:     { "tier": 1, "display_name": "Duelist" },
	CharacterClass.MAGE:        { "tier": 1, "display_name": "Mage" },
	CharacterClass.HEAVY:       { "tier": 1, "display_name": "Heavy" },
	CharacterClass.GRUNT:       { "tier": 1, "display_name": "Grunt" },
	CharacterClass.KEENER:      { "tier": 1, "display_name": "Keener" },
	CharacterClass.BANDIT:      { "tier": 1, "display_name": "Bandit" },
	CharacterClass.PRINCELING:  { "tier": 1, "display_name": "Princeling" },
	CharacterClass.TECHNICIAN:  { "tier": 1, "display_name": "Technician" },
	CharacterClass.JEZAIL:      { "tier": 1, "display_name": "Jezail" },
	CharacterClass.THIEF:       { "tier": 1, "display_name": "Thief" },
	CharacterClass.JETPACK:     { "tier": 2, "display_name": "Jetpack" },
	CharacterClass.HARDCASE:    { "tier": 2, "display_name": "Hardcase" },
	CharacterClass.KNIGHT:      { "tier": 2, "display_name": "Knight" },
	CharacterClass.EVA:         { "tier": 3, "display_name": "EVA" },
	CharacterClass.TOPDOG:      { "tier": 3, "display_name": "Topdog" },
	CharacterClass.VOID_KNIGHT: { "tier": 3, "display_name": "Void Knight" },
}

# Specialization enum — commented out pending redesign as free-form ±10% stat picks
# at class levels 2 and 3, rather than named archetypes.
#enum Specialization {
#	NONE,
#	TANK,
#	WALL,
#	GLASS_CANNON,
#	SCOUT,
#	BERSERKER,
#}

enum RewardType {
	STAT_UP,
	MOVE,
	PASSIVE,
}

enum SupportLevel {
	NONE,
	C,
	B,
	A,
}


## Per-spawn-tile enemy strength bucket, inside the band of levels enemies come
## from. DEFAULT = anywhere in the band, mostly its middle. The five named
## buckets are its fifths; the two boss tiers sit above it. See
## CampaignManager.enemy_level_for().
enum EnemyDifficulty {
	DEFAULT,
	VERY_LOW,
	LOW,
	NORMAL,
	HIGH,
	VERY_HIGH,
	MINIBOSS,
	BOSS,
}


## String-keyed lookup for parsing the spawn_difficulty custom data on tiles.
## Keys must match the strings written into battle_tileset.tres.
const SPAWN_DIFFICULTY_BY_NAME: Dictionary = {
	"VeryLow": EnemyDifficulty.VERY_LOW,
	"Low": EnemyDifficulty.LOW,
	"Normal": EnemyDifficulty.NORMAL,
	"High": EnemyDifficulty.HIGH,
	"VeryHigh": EnemyDifficulty.VERY_HIGH,
	"Miniboss": EnemyDifficulty.MINIBOSS,
	"Boss": EnemyDifficulty.BOSS,
}


# =============================================================================
# UNIT & FACTION
# =============================================================================

enum UnitFaction {
	PLAYER,
	ENEMY,
	NEUTRAL,
	ALLY,
}


# =============================================================================
# INPUT & GAME STATE
# =============================================================================

enum InputState {
	DEFAULT,
	UNIT_SELECTED,
	MOVEMENT_PLANNING,
	ACTION_MENU_OPEN,
	ATTACK_TARGETING,
	UNIT_DETAIL,
	DIALOGUE,         # The tutor is speaking and the game waits (Tutor)
	PAUSED,
	BATTLE_RESULT,    # End-of-mission result overlay is up
	POST_MISSION_REPORT,  # Post-mission chain is up (banner → BattleResultPanel)
	RECRUITING,       # Recruit picker is up between missions
	# The mid-battle level-up reveal (LevelUpStatPanel) is up and holding for
	# the player's press. Pushed mid combat sequence by
	# UIManager.show_level_up_celebration — on either faction's turn.
	LEVEL_UP_CELEBRATION,
}

# Map-interactive states — info panels (unit info, terrain info) only show when
# current_state is in this set. Inverted gate so new modal states default to
# suppressing info panels rather than having to remember to update a blocklist.
const MAP_VIEW_STATES: Array[InputState] = [
	InputState.DEFAULT,
	InputState.UNIT_SELECTED,
	InputState.MOVEMENT_PLANNING,
]

enum TurnPhase {
	PLAYER_PHASE,
	ENEMY_PHASE,
	BATTLE_END,
}

## An enemy's order from the map (mission_manifest.json "enemies"); EnemyAI.choose
## applies it. Saves store the int, so keep the values in place.
enum AIBehaviorType {
	CHARGE,           # Fights by its personality alone
	GUARD,            # Stays near the ally it guards (EnemyAI.GUARD_REACH)
	HOLD,             # Stays put until a foe steps into its danger zone
}

enum TargetType {
	SINGLE,           # Enemy unit (default attack target)
	SELF,             # Caster only
	AOE,              # Area-of-effect on enemy faction
	ALLY,             # Same faction as caster, including self
	ALLY_NOT_SELF,    # Same faction as caster, excluding self
}


# =============================================================================
# OVERLAY & UI
# =============================================================================

enum OverlayTintType {
	NONE,
	VICTORY,
	DEFEAT,
	MENU,
}


# =============================================================================
# DECORATIONS
# =============================================================================

enum DecorationType {
	TREE,       # Blocks movement and vision, provides defense
	ROCK,       # Blocks movement, provides some defense
	GRASS,      # Cosmetic ground cover
	BUSH,       # Blocks vision, minor defense
	RUINS,      # Strong defense, blocks movement
	FLOWER,     # Pure cosmetic
	MUSHROOM,   # Potential for special effects
	CRYSTAL,    # Sci-fi decoration, potential mana effects
	SCRAP,      # Post-apocalyptic clutter
	PILLAR,     # Architectural elements
}

enum DecorationCategory {
	NATURAL,        # Trees, grass, rocks
	ARCHITECTURAL,  # Ruins, pillars, structures
	MYSTICAL,       # Crystals, magical elements
	INDUSTRIAL,     # Scrap, machinery
	ORGANIC,        # Mushrooms, flowers, plants
}

enum DecorationRenderPriority {
	GROUND = 0,      # Grass, flowers, low ground cover
	LOW = 3,          # Bushes, small rocks
	MEDIUM = 6,       # Medium rocks, ruins
	HIGH = 10,        # Trees, tall structures
	VERY_HIGH = 15,   # Towers, large ruins, special structures
}


# =============================================================================
# HELPER FUNCTIONS
# =============================================================================

static func get_class_tier(character_class: CharacterClass) -> int:
	if CLASS_INFO.has(character_class):
		return CLASS_INFO[character_class]["tier"]
	return 1


static func get_class_display_name(character_class: CharacterClass) -> String:
	if CLASS_INFO.has(character_class):
		return CLASS_INFO[character_class]["display_name"]
	return "Unknown"


static func elemental_type_to_string(type: ElementalType) -> String:
	return ElementalType.keys()[type]


static func string_to_elemental_type(type_name: String) -> ElementalType:
	var upper := type_name.to_upper()
	for key in ElementalType.keys():
		if key == upper:
			return ElementalType[key]
	return ElementalType.NONE


static func get_damage_type_icon(damage_type: DamageType) -> String:
	match damage_type:
		DamageType.PHYSICAL: return "res://art/sprites/ui/move_type_icons_10x10/physical.png"
		DamageType.SPECIAL: return "res://art/sprites/ui/move_type_icons_10x10/special_d.png"
		DamageType.SUPPORT: return "res://art/sprites/ui/move_type_icons_10x10/support.png"
		_: return ""
