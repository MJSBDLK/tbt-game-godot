## Maps passive names to their CombatEffect handlers. Passives ARE CombatEffect
## handlers (see .claude/todo-archive.md "Combat Effect Pipeline" Phase 2) — the same
## type the move/affliction effects use, so a unit's passives can be gathered
## into the per-hit combat pipeline alongside the move's own effects.
##
## Handlers are STATELESS, shared singletons (one instance per passive name). All
## per-hit state lives on the CombatHitContext, so sharing is safe and lets the
## pipeline dedupe by identity (a passive both combatants carry runs once).
##
## Only migrated passives appear here; unknown/not-yet-coded names resolve to
## null and are simply skipped. Passives that hook non-combat dispatch points
## (auras, pathfinding, AI move-pick) will register here too as those phases are
## added to CombatEffect and wired to their call sites.
class_name PassiveRegistry
extends RefCounted


static var _handlers: Dictionary = {}  # String -> CombatEffect
static var _initialized: bool = false


static func _ensure_initialized() -> void:
	if _initialized:
		return
	_handlers["Bellows"] = BellowsPassive.new()
	_handlers["Reliable"] = ReliablePassive.new()
	_handlers["Low Profile"] = LowProfilePassive.new()
	_handlers["Competitive"] = CompetitivePassive.new()
	_handlers["Ghost"] = GhostPassive.new()
	_handlers["Capricious"] = CapriciousPassive.new()
	_handlers["Glib"] = GlibPassive.new()
	_handlers["Impetuous"] = ImpetuousPassive.new()
	_handlers["Flippant"] = FlippantPassive.new()
	_handlers["Impulsive"] = ImpulsivePassive.new()
	_handlers["Anti-Gravity"] = AntiGravityPassive.new()
	_handlers["Regenerator"] = RegeneratorPassive.new()
	_handlers["Jury Rig"] = JuryRigPassive.new()
	_handlers["Waste Not"] = WasteNotPassive.new()
	_handlers["Stellar"] = StellarPassive.new()
	_handlers["Extendo"] = ExtendoPassive.new()
	_handlers["Protector"] = ProtectorPassive.new()
	_handlers["Bravery"] = BraveryPassive.new()
	_handlers["Close Ranks"] = CloseRanksPassive.new()
	_handlers["Temper"] = TemperPassive.new()
	_handlers["Hardy"] = HardyPassive.new()
	_handlers["Grudge"] = GrudgePassive.new()
	_handlers["Wary"] = WaryPassive.new()
	_handlers["Loner"] = LonerPassive.new()
	_handlers["Shaken"] = ShakenPassive.new()
	_handlers["Press On"] = PressOnPassive.new()
	_handlers["Pathfinder"] = PathfinderPassive.new()
	_handlers["Stonewall"] = StonewallPassive.new()
	_handlers["Big Gut"] = BigGutPassive.new()
	_handlers["Still Standing"] = StillStandingPassive.new()
	_handlers["On Duty"] = OnDutyPassive.new()
	_handlers["Dead Weight"] = DeadWeightPassive.new()
	_handlers["Thick Skin"] = ThickSkinPassive.new()
	_handlers["Gloat"] = GloatPassive.new()
	_handlers["Outburst"] = OutburstPassive.new()
	_handlers["Grateful"] = GratefulPassive.new()
	_handlers["Panic"] = PanicPassive.new()
	_handlers["Tag Along"] = TagAlongPassive.new()
	_handlers["Moonwalk"] = MoonwalkPassive.new()
	_handlers["Grounding"] = GroundingPassive.new()
	_handlers["Follow Through"] = FollowThroughPassive.new()
	_handlers["Lookout"] = LookoutPassive.new()
	_handlers["Triage"] = TriagePassive.new()
	_handlers["Hang Back"] = HangBackPassive.new()
	_handlers["Skittish"] = SkittishPassive.new()
	_handlers["Stabilize"] = StabilizePassive.new()
	_handlers["Slapdash"] = SlapdashPassive.new()
	_handlers["Scamper"] = ScamperPassive.new()
	_handlers["Slippery"] = SlipperyPassive.new()
	_handlers["Fight Dirty"] = FightDirtyPassive.new()
	_handlers["Level Head"] = LevelHeadPassive.new()
	_handlers["Ruthless"] = RuthlessPassive.new()
	_handlers["Airborne"] = AirbornePassive.new()
	_handlers["Thrill"] = ThrillPassive.new()
	_handlers["Salty"] = SaltyPassive.new()
	_handlers["Cutthroat"] = CutthroatPassive.new()
	_handlers["Greed"] = GreedPassive.new()
	_handlers["Studied"] = StudiedPassive.new()
	_handlers["Petulant"] = PetulantPassive.new()
	_handlers["Pious"] = PiousPassive.new()
	_handlers["Discipline"] = DisciplinePassive.new()
	_handlers["Footwork"] = FootworkPassive.new()
	_handlers["Fieldcraft"] = FieldcraftPassive.new()
	_handlers["Stride"] = StridePassive.new()
	_handlers["Sadist"] = SadistPassive.new()
	_handlers["Uncouth"] = UncouthPassive.new()
	_handlers["Splurge"] = SplurgePassive.new()
	_handlers["Swagger"] = SwaggerPassive.new()
	_handlers["Sticky Fingers"] = StickyFingersPassive.new()
	_handlers["Pickpocket"] = PickpocketPassive.new()
	_handlers["Fencing Lessons"] = FencingLessonsPassive.new()
	_handlers["Catch Me"] = CatchMePassive.new()
	_handlers["Runt"] = RuntPassive.new()
	_handlers["Dutiful"] = DutifulPassive.new()
	_handlers["Underdog"] = UnderdogPassive.new()
	_handlers["Earnest"] = EarnestPassive.new()
	_handlers["Backbone"] = BackbonePassive.new()
	_handlers["Entourage"] = EntouragePassive.new()
	_handlers["Blame"] = BlamePassive.new()
	_handlers["Dread"] = DreadPassive.new()
	# NB: Maximum has no handler — it's a stat-calc rule (the clamp in
	# StatusEffectSystem._recalculate_stat_modifiers reads has_maximum_protection),
	# not a dispatchable effect. Stellar above just sets the maximum_from_aura flag.
	_initialized = true


## Handler for a single passive name, or null if not coded yet.
static func get_handler(passive_name: String) -> CombatEffect:
	_ensure_initialized()
	return _handlers.get(passive_name, null)


## The passive name a handler is registered under ("" for none).
static func name_of(handler: CombatEffect) -> String:
	_ensure_initialized()
	var passive_name: Variant = _handlers.find_key(handler)
	return "" if passive_name == null else str(passive_name)


## All coded handlers for a unit's equipped passives, deduped. Returns shared
## singletons — never mutate them.
##
## When `unit` is supplied, passive slots locked by VOID (unit.is_passive_index_locked)
## are skipped, so a void-locked passive's combat effect goes inert. The argument is
## optional and defaults to null (no gating) to keep the many non-combat callers and
## the tests that pass only character_data working unchanged. Pass the unit from any
## call site that has it so locking is honored consistently.
static func get_handlers_for(character_data: Variant, unit: Node2D = null) -> Array[CombatEffect]:
	_ensure_initialized()
	var out: Array[CombatEffect] = []
	if character_data == null:
		return out
	var passives: Variant = character_data.get("equipped_passives")
	if passives == null:
		return out
	var can_check_lock: bool = unit != null and unit.has_method("is_passive_index_locked")
	for index: int in range(passives.size()):
		if can_check_lock and unit.is_passive_index_locked(index):
			continue
		var handler: CombatEffect = _handlers.get(passives[index], null)
		if handler != null and not out.has(handler):
			out.append(handler)
	return out
