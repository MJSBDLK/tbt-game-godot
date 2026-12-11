## Template configuration for status effect types.
## All effects use a unified stack model — there is no separate "duration" field.
## Stacks tick down according to tick_trigger. Effect persists while stacks > 0.
class_name StatusEffectData
extends RefCounted


var effect_type: String = ""
var category: Enums.EffectCategory = Enums.EffectCategory.DEBUFF
var description: String = ""

# Stat effect (% of unmodified stat per stack). 0 if not a stat-affecting effect.
# Stat name uses CharacterData field names: "strength", "defense", "agility", etc.
var affected_stat: String = ""
var pct_per_stack: float = 0.0  # e.g. -10.0 for -10% per stack

# Damage-over-time. dot_damage_per_stack > 0 means the effect ticks DoT each tick.
# Currently the runtime caches the damage value at apply time using caster level.
var dot_damage_per_stack: int = 0  # 0 = not a DoT

# Heal-over-time. hot_heal_per_stack > 0 means the effect heals on each tick.
# Mutually exclusive with dot_damage_per_stack.
var hot_heal_per_stack: int = 0  # 0 = not a HoT

# Stack behavior
var max_stacks: int = 4
var default_apply_stacks: int = 1  # how many stacks a "generic" application adds
var tick_trigger: String = "turn_start"  # "turn_start" | "turn_end" | "on_attack"

# Display
var abbrev_name: String = ""  # Short display name for HUD chips (≤10 chars)
var icon_path: String = ""    # Path to 6x6 icon in art/sprites/ui/status_effect_icons_6x6_v2/


static func get_default_configs() -> Dictionary:
	var configs: Dictionary = {}

	# =========================================================================
	# BUFFS
	# =========================================================================

	var bellows := StatusEffectData.new()
	bellows.effect_type = "BELLOWS"
	bellows.category = Enums.EffectCategory.BUFF
	bellows.abbrev_name = "Bellows"
	bellows.description = "Fire moves deal +25% damage per stack. Gained when a unit with the Bellows passive takes air-type attack damage."
	bellows.max_stacks = 4
	bellows.default_apply_stacks = 1
	bellows.icon_path = "res://art/sprites/ui/status_effect_icons_6x6_v2/bellows_0000.png"
	configs["BELLOWS"] = bellows

	# CRITICAL removed — crit is now a one-time damage event resolved in the combat
	# pipeline (CritEffect), not a status/boost. Setup moves (Focus, Uppercut) bank
	# it via Unit.pending_crit instead of applying a status.

	var rallied := StatusEffectData.new()
	rallied.effect_type = "RALLIED"
	rallied.category = Enums.EffectCategory.BUFF
	rallied.abbrev_name = "Rallied"
	rallied.description = "Increases strength."
	rallied.affected_stat = "strength"
	rallied.pct_per_stack = 10.0
	rallied.max_stacks = 4
	rallied.default_apply_stacks = 4
	rallied.icon_path = "res://art/sprites/ui/status_effect_icons_6x6_v2/rallied_0000.png"
	configs["RALLIED"] = rallied

	var fortified := StatusEffectData.new()
	fortified.effect_type = "FORTIFIED"
	fortified.category = Enums.EffectCategory.BUFF
	fortified.abbrev_name = "Fortify"
	fortified.description = "Increases defense."
	fortified.affected_stat = "defense"
	fortified.pct_per_stack = 10.0
	fortified.max_stacks = 4
	fortified.default_apply_stacks = 4
	fortified.icon_path = "res://art/sprites/ui/status_effect_icons_6x6_v2/fortified_0000.png"
	configs["FORTIFIED"] = fortified

	var hasted := StatusEffectData.new()
	hasted.effect_type = "HASTED"
	hasted.category = Enums.EffectCategory.BUFF
	hasted.abbrev_name = "Hasted"
	hasted.description = "Increases agility."
	hasted.affected_stat = "agility"
	hasted.pct_per_stack = 10.0
	hasted.max_stacks = 4
	hasted.default_apply_stacks = 4
	hasted.icon_path = "res://art/sprites/ui/status_effect_icons_6x6_v2/hasted_0000.png"
	configs["HASTED"] = hasted

	var focused := StatusEffectData.new()
	focused.effect_type = "FOCUSED"
	focused.category = Enums.EffectCategory.BUFF
	focused.abbrev_name = "Focus"
	focused.description = "Increases skill (accuracy)."
	focused.affected_stat = "skill"
	focused.pct_per_stack = 10.0
	focused.max_stacks = 4
	focused.default_apply_stacks = 4
	focused.icon_path = "res://art/sprites/ui/status_effect_icons_6x6_v2/focused_0000.png"
	configs["FOCUSED"] = focused

	var regen := StatusEffectData.new()
	regen.effect_type = "REGEN"
	regen.category = Enums.EffectCategory.BUFF
	regen.abbrev_name = "Regen"
	regen.description = "Heals each turn."
	regen.hot_heal_per_stack = 1  # placeholder; runtime recomputes from caster level
	regen.max_stacks = 4
	regen.default_apply_stacks = 4
	regen.icon_path = "res://art/sprites/ui/status_effect_icons_6x6_v2/regen_0000.png"
	configs["REGEN"] = regen

	# Cover's mark. source_unit is the bodyguard; MoveTargeting.resolve_actual_target
	# sends single-target attacks to them while they stand next to this unit.
	# 1 stack, cast on the bodyguard's turn: gone when that side's next turn starts.
	var covered := StatusEffectData.new()
	covered.effect_type = "COVERED"
	covered.category = Enums.EffectCategory.BUFF
	covered.abbrev_name = "Covered"
	covered.description = "Attacks on this unit hit its bodyguard instead."
	covered.max_stacks = 1
	covered.default_apply_stacks = 1
	covered.icon_path = "res://art/sprites/ui/status_effect_icons_6x6_v2/covered_0000.png"
	configs["COVERED"] = covered

	# Charm's ward. StatusEffectSystem.apply_status_effect_by_name spends it on
	# the next debuff someone else aims at this unit. 1 stack, cast on the
	# charmer's turn: it guards through the other side's phase, then lapses.
	var warded := StatusEffectData.new()
	warded.effect_type = "WARDED"
	warded.category = Enums.EffectCategory.BUFF
	warded.abbrev_name = "Warded"
	warded.description = "The next debuff aimed at this unit fails, and the charm is spent."
	warded.max_stacks = 1
	warded.default_apply_stacks = 1
	warded.icon_path = "res://art/sprites/ui/status_effect_icons_6x6_v2/warded_0000.png"
	configs["WARDED"] = warded

	# Handed out by the Slippery passive (as Bellows hands out Bellows). The
	# penalty is the boost's, in DamageCalculator.hit_chance_pct, so a thief who
	# steals it is the slippery one. 1 stack: gone when the holder's side starts
	# its next turn.
	var slippery := StatusEffectData.new()
	slippery.effect_type = "SLIPPERY"
	slippery.category = Enums.EffectCategory.BUFF
	slippery.abbrev_name = "Slippery"
	slippery.description = "Swings at this unit lose 25 accuracy."
	slippery.max_stacks = 1
	slippery.default_apply_stacks = 1
	slippery.icon_path = "res://art/sprites/ui/status_effect_icons_6x6_v2/slippery_0000.png"
	configs["SLIPPERY"] = slippery

	# Updraft's borrowed flight: GridManager's terrain key reads Air while it's
	# held. 2 stacks, cast on the holder's own side: through its next turn.
	# StatusEffectSystem keeps it up while it's over ground it couldn't stand on.
	var aloft := StatusEffectData.new()
	aloft.effect_type = "ALOFT"
	aloft.category = Enums.EffectCategory.BUFF
	aloft.abbrev_name = "Aloft"
	aloft.description = "Moves like a flier, over walls, water and volcanoes. Stays up while it's over ground it can't stand on."
	aloft.max_stacks = 2
	aloft.default_apply_stacks = 2
	aloft.icon_path = "res://art/sprites/ui/status_effect_icons_6x6_v2/aloft_0000.png"
	configs["ALOFT"] = aloft

	# Parley's pact, held by the user; source_unit is the foe it's with.
	# MoveTargeting.can_target refuses single-target moves between the two.
	# 1 stack: gone when the user's side starts its next turn.
	var pact := StatusEffectData.new()
	pact.effect_type = "PACT"
	pact.category = Enums.EffectCategory.BUFF
	pact.abbrev_name = "Pact"
	pact.description = "It and the foe it parleyed with can't attack each other."
	pact.max_stacks = 1
	pact.default_apply_stacks = 1
	pact.icon_path = "res://art/sprites/ui/status_effect_icons_6x6_v2/pact_0000.png"
	configs["PACT"] = pact

	# Vigil's watch, spent by VigilWatch on the first foe that walks into reach.
	# 1 stack, cast on the holder's own side: gone when its next turn starts.
	var vigil := StatusEffectData.new()
	vigil.effect_type = "VIGIL"
	vigil.category = Enums.EffectCategory.BUFF
	vigil.abbrev_name = "Vigil"
	vigil.description = "On watch: the first foe that ends a move within reach of its assigned move takes a swing of it."
	vigil.max_stacks = 1
	vigil.default_apply_stacks = 1
	vigil.icon_path = "res://art/sprites/ui/status_effect_icons_6x6_v2/vigil_0000.png"
	configs["VIGIL"] = vigil

	# =========================================================================
	# DEBUFFS
	# =========================================================================

	var burn := StatusEffectData.new()
	burn.effect_type = "BURN"
	burn.category = Enums.EffectCategory.DEBUFF
	burn.abbrev_name = "Burn"
	burn.description = "Reduces strength and deals damage each turn."
	burn.affected_stat = "strength"
	burn.pct_per_stack = -10.0
	burn.dot_damage_per_stack = 1  # placeholder; runtime recomputes from caster level
	burn.max_stacks = 4
	burn.default_apply_stacks = 4
	burn.icon_path = "res://art/sprites/ui/status_effect_icons_6x6_v2/burn_0000.png"
	configs["BURN"] = burn

	var poison := StatusEffectData.new()
	poison.effect_type = "POISON"
	poison.category = Enums.EffectCategory.DEBUFF
	poison.abbrev_name = "Poison"
	poison.description = "Deals damage each turn."
	poison.dot_damage_per_stack = 1
	poison.max_stacks = 4
	poison.default_apply_stacks = 4
	poison.icon_path = "res://art/sprites/ui/status_effect_icons_6x6_v2/poison_0000.png"
	configs["POISON"] = poison

	var bleed := StatusEffectData.new()
	bleed.effect_type = "BLEED"
	bleed.category = Enums.EffectCategory.DEBUFF
	bleed.abbrev_name = "Bleed"
	bleed.description = "Deals damage each turn."
	bleed.dot_damage_per_stack = 1
	bleed.max_stacks = 3
	bleed.default_apply_stacks = 3
	bleed.icon_path = "res://art/sprites/ui/status_effect_icons_6x6_v2/bleed_0000.png"
	configs["BLEED"] = bleed

	var rooted := StatusEffectData.new()
	rooted.effect_type = "ROOTED"
	rooted.category = Enums.EffectCategory.DEBUFF
	rooted.abbrev_name = "Rooted"
	rooted.description = "Cannot move."
	rooted.max_stacks = 2
	# 1 stack = 1 lost turn (StatusEffectSystem.process_control_locks). Was 2 as a
	# band-aid for the old decrement-before-gate bug; now that the bug's fixed, 1
	# keeps existing root moves at their prior effective duration.
	rooted.default_apply_stacks = 1
	rooted.icon_path = "res://art/sprites/ui/status_effect_icons_6x6_v2/rooted_0000.png"
	configs["ROOTED"] = rooted

	var freeze := StatusEffectData.new()
	freeze.effect_type = "FREEZE"
	freeze.category = Enums.EffectCategory.DEBUFF
	freeze.abbrev_name = "Freeze"
	freeze.description = "Cannot move or act."
	freeze.max_stacks = 2
	# 1 stack = 1 lost turn (move + action). See ROOTED note above.
	freeze.default_apply_stacks = 1
	freeze.icon_path = "res://art/sprites/ui/status_effect_icons_6x6_v2/freeze_0000.png"
	configs["FREEZE"] = freeze

	var gravity := StatusEffectData.new()
	gravity.effect_type = "GRAVITY"
	gravity.category = Enums.EffectCategory.DEBUFF
	gravity.abbrev_name = "Gravity"
	gravity.description = "Reduces agility."
	gravity.affected_stat = "agility"
	gravity.pct_per_stack = -10.0
	gravity.max_stacks = 3
	gravity.default_apply_stacks = 3
	gravity.icon_path = "res://art/sprites/ui/status_effect_icons_6x6_v2/gravity_0000.png"
	configs["GRAVITY"] = gravity

	var void_effect := StatusEffectData.new()
	void_effect.effect_type = "VOID"
	void_effect.category = Enums.EffectCategory.DEBUFF
	void_effect.abbrev_name = "Void"
	void_effect.description = "Locks a random move or passive per stack."
	void_effect.max_stacks = 4
	void_effect.default_apply_stacks = 1
	void_effect.icon_path = "res://art/sprites/ui/status_effect_icons_6x6_v2/void_0000.png"
	configs["VOID"] = void_effect

	var subversion := StatusEffectData.new()
	subversion.effect_type = "SUBVERSION"
	subversion.category = Enums.EffectCategory.DEBUFF
	subversion.abbrev_name = "Subvert"
	subversion.description = "Reduces defense."
	subversion.affected_stat = "defense"
	subversion.pct_per_stack = -10.0
	subversion.max_stacks = 3
	subversion.default_apply_stacks = 3
	subversion.icon_path = "res://art/sprites/ui/status_effect_icons_6x6_v2/subversion_0000.png"
	configs["SUBVERSION"] = subversion

	var vulnerable := StatusEffectData.new()
	vulnerable.effect_type = "VULNERABLE"
	vulnerable.category = Enums.EffectCategory.DEBUFF
	vulnerable.abbrev_name = "Vuln."
	vulnerable.description = "Reduces resistance to special attacks."
	vulnerable.affected_stat = "resistance"
	vulnerable.pct_per_stack = -10.0
	vulnerable.max_stacks = 3
	vulnerable.default_apply_stacks = 3
	vulnerable.icon_path = "res://art/sprites/ui/status_effect_icons_6x6_v2/vulnerable_0000.png"
	configs["VULNERABLE"] = vulnerable

	var shocked := StatusEffectData.new()
	shocked.effect_type = "SHOCKED"
	shocked.category = Enums.EffectCategory.DEBUFF
	shocked.abbrev_name = "Shocked"
	shocked.description = "Reduces accuracy."
	shocked.affected_stat = "skill"
	shocked.pct_per_stack = -10.0
	shocked.max_stacks = 2
	shocked.default_apply_stacks = 2
	shocked.icon_path = "res://art/sprites/ui/status_effect_icons_6x6_v2/shocked_0000.png"
	configs["SHOCKED"] = shocked

	var bugle := StatusEffectData.new()
	bugle.effect_type = "BUGLE"
	bugle.category = Enums.EffectCategory.DEBUFF
	bugle.abbrev_name = "Bugle"
	bugle.description = "Takes extra damage from heraldic moves."
	bugle.max_stacks = 3
	bugle.default_apply_stacks = 3
	bugle.icon_path = "res://art/sprites/ui/status_effect_icons_6x6_v2/bugle_0000.png"
	configs["BUGLE"] = bugle

	var chain_lightning := StatusEffectData.new()
	chain_lightning.effect_type = "CHAIN_LIGHTNING"
	chain_lightning.category = Enums.EffectCategory.DEBUFF
	chain_lightning.abbrev_name = "Chain L."
	chain_lightning.description = "Marked for a lightning strike that arcs — one extra arc per stack. Cleanse to defuse."
	chain_lightning.max_stacks = 4
	chain_lightning.default_apply_stacks = 1
	# The mark is a scheduled-strike telegraph (Shriek of the Damned), NOT a
	# per-turn ticker — it must survive the victim's own turn start so the
	# strike (which fires on the CASTER's phase) finds it. Consumed by
	# ScheduledEffects when the strike lands, or defused by cleanse.
	chain_lightning.tick_trigger = "none"
	chain_lightning.icon_path = "res://art/sprites/ui/status_effect_icons_6x6_v2/chain_lightning_0000.png"
	configs["CHAIN_LIGHTNING"] = chain_lightning

	var challenged := StatusEffectData.new()
	challenged.effect_type = "CHALLENGED"
	challenged.category = Enums.EffectCategory.DEBUFF
	challenged.abbrev_name = "Chal."
	challenged.description = "Can only aim attacks at the challenger."
	challenged.max_stacks = 3
	challenged.default_apply_stacks = 3
	challenged.icon_path = "res://art/sprites/ui/status_effect_icons_6x6_v2/challenged_0000.png"
	configs["CHALLENGED"] = challenged

	# Left by the Splurge passive after a crit. The halving is the status's, in
	# DamageCalculator.calculate_damage, so it follows whoever holds it. Spent
	# when its holder's next attack is over (CombatExchange.run), not by turns.
	var broke := StatusEffectData.new()
	broke.effect_type = "BROKE"
	broke.category = Enums.EffectCategory.DEBUFF
	broke.abbrev_name = "Broke"
	broke.description = "Deals half damage until its next attack is over."
	broke.max_stacks = 1
	broke.default_apply_stacks = 1
	broke.tick_trigger = "on_attack"
	broke.icon_path = "res://art/sprites/ui/status_effect_icons_6x6_v2/broke_0000.png"
	configs["BROKE"] = broke

	return configs
