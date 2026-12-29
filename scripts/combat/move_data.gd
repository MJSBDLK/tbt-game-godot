## Loads move definitions from JSON and creates Move Resources.
## Usage: MoveData.get_move("Bonk") -> Move (fresh copy with own PP tracking)
##
## THE JSON SHAPE (data/moves/basic_move_bank.json). The top-level key is the
## display name and the default moveId. Every field has a default, so an entry
## can be a name plus a few fields. Wishlist and design notes live in
## data/design/moves-and-passives.md; everything in the bank is castable.
## tests/unit/test_move_sweep.gd uses every entry once and fails when it doesn't
## do what it says: a new onHit key needs a line in its _promises.
##
##   abbrevName    short chip label, ≲9 chars        default: the name
##   moveId        stable id                          default: name lowercased
##   description   help text                          default: ""
##   range / targetType                               1 / Single
##                 targetType: Single | Self | Ally | AllyNotSelf
##   area          an AreaShape picture or shorthand  default: none (one target)
##                 ["1 1 1"], "diamond(2)": its header is the format
##   aoeAffects    enemies | allies | all             default: enemies
##   basePower / damageType / elementType / accuracy  0 / Physical / None / 90
##                 damageType: Physical | Special | Support
##   hits          swings per use, damage split between them  default: 1
##   randomTargets self-cast AoE: each hit picks one unit in the area
##   watch         true: casting it keeps the assigned move (Vigil)
##   decimate      self-cast area: one unit picked at random loses this share
##                 of its max HP, the rest take the payload (Decimate)
##   usagesOffset  added to the PP tier derived from basePower
##                 (≤3→30, ≤7→15, ≤11→8, else 5), clamped 1..99
##   heal          true → heals (caster.special + basePower) instead of damaging
##   immune        predicate name; matching targets take nothing ("brave")
##   statusEffect  {effect, chance, stacks, replaces, target: target|self|area,
##                  conditional: {predicate, then: {...}, else: {...}}}
##   defensePierce share of defense/resistance ignored, 0..1  default: 0
##   onHit         {cleanse: [names], selfCleanse: [names], displace: {...},
##                  scheduled: {...}, oneOf: [...], selfEffect: {...}, steal: [...], pact}
##                 cleanse: status names, or "Buff" / "Debuff" for the whole slot
##                 selfCleanse: the same, cleared from the user (Boot Knife)
##                 selfEffect: {effect, stacks} the user takes on hit (Arm Twist)
##                 steal: "Buff" / "Debuff": that slot moves from target to user
##                 give: the same, from user to target (Favor)
##                 swap: true: user and target trade tiles (Retreat)
##                 pact: true: user and target can't attack each other until the
##                       user's next turn (Parley)
##                 displace: {subject: target|self|others_in_shape, shape, distance, vector,
##                            on_blocked: stop|bonus_damage|swap|fall_through,
##                            save: {contest, against, margin}}
##                 scheduled: {effect, delay, marker, stacks, + effect params}
##                 oneOf: one picked per cast: {healPct} or {effect, stacks, replaces}
##   animationClip / animationStyle                   "" / auto
class_name MoveData
extends RefCounted


static var _move_database: Dictionary = {}  # String -> Move
static var _is_loaded: bool = false


static func load_move_bank(json_path: String = "res://data/moves/basic_move_bank.json") -> void:
	var file_content := FileAccess.get_file_as_string(json_path)
	if file_content.is_empty():
		push_error("MoveData: Failed to read '%s'" % json_path)
		return

	var json_result: Variant = JSON.parse_string(file_content)
	if json_result == null or not json_result is Dictionary:
		push_error("MoveData: Failed to parse '%s'" % json_path)
		return

	var data: Dictionary = json_result
	_move_database.clear()

	for move_name: String in data.keys():
		var entry: Dictionary = data[move_name]
		var move := _parse_move_entry(move_name, entry)
		_move_database[move_name] = move

	_is_loaded = true
	print("MoveData: Loaded %d moves from '%s'" % [_move_database.size(), json_path])


## Returns a fresh duplicate of the named move (per-unit PP tracking).
## Every move name in the bank, sorted — for pickers (the combat sandbox).
static func get_move_names() -> Array[String]:
	if not _is_loaded:
		load_move_bank()
	var names: Array[String] = []
	for key: Variant in _move_database.keys():
		names.append(str(key))
	names.sort()
	return names


## Is `move_name` in the bank? Quiet, unlike get_move: for checks that expect
## a miss (Learnset's is-the-kit-built test).
static func has_move(move_name: String) -> bool:
	if not _is_loaded:
		load_move_bank()
	return _move_database.has(move_name)


static func get_move(move_name: String) -> Move:
	if not _is_loaded:
		load_move_bank()
	if _move_database.has(move_name):
		var move: Move = _move_database[move_name].duplicate() as Move
		move.current_uses = move.max_uses  # duplicate() skips non-exported vars
		return move
	push_warning("MoveData: Unknown move '%s'" % move_name)
	return null


static func _parse_move_entry(move_name: String, data: Dictionary) -> Move:
	var move := Move.new()
	move.move_name = move_name
	move.abbrev_name = data.get("abbrevName", move_name)
	move.move_id = data.get("moveId", move_name.to_lower().replace(" ", "_"))
	move.description = data.get("description", "")
	move.attack_range = int(data.get("range", 1))
	assert(not data.has("areaOfEffect"),
			"MoveData: '%s' areaOfEffect is gone: write \"area\": \"diamond(N)\", or nothing" % move_name)
	if data.has("area"):
		move.area = AreaShape.picture_from(data["area"])
		var problem := AreaShape.picture_problem(move.area)
		assert(problem == "", "MoveData: '%s' area: %s" % [move_name, problem])
	move.base_power = int(data.get("basePower", 0))
	move.accuracy = int(data.get("accuracy", 90))
	move.animation_style = String(data.get("animationStyle", "auto")).to_lower()
	move.animation_clip = String(data.get("animationClip", "")).to_lower()

	move.defense_pierce_pct = clampf(float(data.get("defensePierce", 0.0)), 0.0, 1.0)
	move.hits = int(data.get("hits", 1))
	assert(move.hits >= 1, "MoveData: '%s' hits must be 1 or more" % move_name)
	move.random_targets = bool(data.get("randomTargets", false))
	move.keeps_watch = bool(data.get("watch", false))
	move.decimate_share = float(data.get("decimate", 0.0))

	# PP from power tier + optional offset
	var base_pp := Move.calculate_max_uses_from_power(move.base_power)
	var pp_offset: int = int(data.get("usagesOffset", 0))
	move.max_uses = clampi(base_pp + pp_offset, 1, 99)
	move.current_uses = move.max_uses

	# Parse enums from strings
	var element_string: String = data.get("elementType", "None")
	move.element_type = Enums.string_to_elemental_type(element_string)

	var damage_string: String = data.get("damageType", "Physical")
	match damage_string.to_upper():
		"SPECIAL":
			move.damage_type = Enums.DamageType.SPECIAL
		"SUPPORT":
			move.damage_type = Enums.DamageType.SUPPORT
		_:
			move.damage_type = Enums.DamageType.PHYSICAL

	var target_string: String = data.get("targetType", "Single")
	match target_string.to_upper():
		"SELF":
			move.target_type = Enums.TargetType.SELF
		"AOE":
			assert(false, "MoveData: '%s' targetType AOE is gone: aim it as Single with an \"area\"" % move_name)
		"ALLY":
			move.target_type = Enums.TargetType.ALLY
		"ALLYNOTSELF":
			move.target_type = Enums.TargetType.ALLY_NOT_SELF
		_:
			move.target_type = Enums.TargetType.SINGLE

	# Heal flag (formula: caster.special + base_power, applied in CombatExchange.execute_single_hit)
	move.heals = bool(data.get("heal", false))

	# AoE faction filter + move-wide immunity predicate (see Move field docs).
	move.aoe_affects = String(data.get("aoeAffects", "enemies")).to_lower()
	move.immune_predicate = String(data.get("immune", "")).to_lower()

	# On-hit instant effects (displacement, cleanse). Non-lingering, post-damage.
	# Displacement schema is documented in displacement_system.gd's header.
	var on_hit_data: Variant = data.get("onHit", null)
	if on_hit_data is Dictionary:
		var displace_data: Variant = on_hit_data.get("displace", null)
		if displace_data is Dictionary:
			move.displace_distance = int(displace_data.get("distance", 0))
			move.displace_subject = String(displace_data.get("subject", "target"))
			move.displace_shape = AreaShape.picture_from(displace_data.get("shape", "single"))
			var shape_problem := AreaShape.picture_problem(move.displace_shape)
			assert(shape_problem == "", "MoveData: '%s' displace shape: %s" % [move_name, shape_problem])
			move.displace_vector = String(displace_data.get("vector", "away_from_attacker"))
			move.displace_on_blocked = String(displace_data.get("on_blocked", "stop"))
			var save_data: Variant = displace_data.get("save", null)
			if save_data is Dictionary:
				move.displace_contest_stat = String(save_data.get("contest", "constitution"))
				move.displace_contest_margin = int(save_data.get("margin", 0))
				move.displace_contest_against = PackedStringArray(save_data.get("against", []))
		move.cleanse_effects = _upper_names(on_hit_data.get("cleanse", []))
		move.self_cleanse_effects = _upper_names(on_hit_data.get("selfCleanse", []))
		var one_of_data: Variant = on_hit_data.get("oneOf", null)
		if one_of_data is Array:
			for entry: Variant in one_of_data:
				assert(entry is Dictionary and (entry.has("healPct") or entry.has("effect")),
						"MoveData: '%s' oneOf entries need healPct or effect" % move_name)
				if entry.has("healPct"):
					move.random_payloads.append({"heal_pct": float(entry["healPct"])})
				else:
					move.random_payloads.append({"effect": String(entry["effect"]).to_upper(),
							"stacks": int(entry.get("stacks", 0)),
							"replaces": bool(entry.get("replaces", false))})
		var self_effect_data: Variant = on_hit_data.get("selfEffect", null)
		if self_effect_data is Dictionary:
			assert(self_effect_data.has("effect"), "MoveData: '%s' selfEffect needs an effect" % move_name)
			move.self_rider = {"effect": String(self_effect_data["effect"]).to_upper(),
					"stacks": int(self_effect_data.get("stacks", 0))}
		var steal_data: Variant = on_hit_data.get("steal", null)
		if steal_data is Array:
			for entry: Variant in steal_data:
				var slot := String(entry).to_upper()
				assert(CleanseEffect.SLOT_NAMES.has(slot),
						"MoveData: '%s' steal takes \"Buff\" or \"Debuff\", not '%s'" % [move_name, entry])
				move.steal_slots.append(slot)
		var give_data: Variant = on_hit_data.get("give", null)
		if give_data is Array:
			for entry: Variant in give_data:
				var slot := String(entry).to_upper()
				assert(CleanseEffect.SLOT_NAMES.has(slot),
						"MoveData: '%s' give takes \"Buff\" or \"Debuff\", not '%s'" % [move_name, entry])
				move.give_slots.append(slot)
		move.swaps_places = bool(on_hit_data.get("swap", false))
		move.makes_pact = bool(on_hit_data.get("pact", false))
		var scheduled_data: Variant = on_hit_data.get("scheduled", null)
		if scheduled_data is Dictionary:
			# Everything that isn't schema plumbing rides through as a handler
			# param, so new knobs don't need a parser change.
			var params: Dictionary = {}
			for key: Variant in scheduled_data.keys():
				if String(key) not in ["effect", "delay", "marker", "stacks"]:
					params[String(key)] = scheduled_data[key]
			move.scheduled_effect = {
				"effect": String(scheduled_data.get("effect", "")),
				"delay": maxi(1, int(scheduled_data.get("delay", 1))),
				"marker": String(scheduled_data.get("marker", "")).to_upper(),
				"stacks": int(scheduled_data.get("stacks", 0)),
				"params": params,
			}

	# Status effect / crit (the single secondary slot — mutually exclusive).
	var status_data: Variant = data.get("statusEffect", null)
	if status_data is Dictionary and status_data.has("conditional"):
		# Conditional-by-target branch (Phase 4): which effect lands depends on
		# a per-target predicate. Mutually exclusive with the flat form below.
		var conditional: Variant = status_data.get("conditional")
		if conditional is Dictionary:
			move.status_conditional = {
				"predicate": String(conditional.get("predicate", "")).to_lower(),
				"then": _parse_conditional_branch(conditional.get("then", null)),
				"else": _parse_conditional_branch(conditional.get("else", null)),
			}
	elif status_data is Dictionary:
		var effect_name: String = status_data.get("effect", "")
		var effect_upper: String = effect_name.to_upper()
		var status_target: String = String(status_data.get("target", "target")).to_lower()
		if effect_upper == "CRIT" or effect_upper == "CRITICAL":
			# Crit is resolved as a damage event in the pipeline, not a status.
			# target: "self" banks a crit for the next attack (Exhale, Uppercut);
			# otherwise the roll crits this hit.
			move.crit_chance = float(status_data.get("chance", 0.0))
			move.crit_self_target = status_target == "self"
		else:
			move.status_effect_chance = float(status_data.get("chance", 0.0))
			move.status_effect_type = _parse_status_effect(effect_name)
			move.status_effect_stacks = int(status_data.get("stacks", 0))
			move.status_effect_replaces = bool(status_data.get("replaces", false))
			move.status_effect_self_target = status_target == "self"
			move.status_effect_area_only = status_target == "area"

	assert(not move.random_targets or (move.target_type == Enums.TargetType.SELF and move.has_area()),
			"MoveData: '%s' randomTargets needs a self-cast AoE to pick from" % move_name)
	assert((not move.status_effect_area_only and move.decimate_share <= 0.0)
			or (move.target_type == Enums.TargetType.SELF and move.has_area()),
			"MoveData: '%s' status target \"area\" and decimate need a self-cast AoE" % move_name)
	# The AoE pass gives each victim one hit; only randomTargets spends a swing's hits.
	assert(move.hits == 1 or not move.has_area() or move.random_targets,
			"MoveData: '%s' is a multi-hit area move without randomTargets" % move_name)
	if move.has_area():
		_check_area(move_name, move)
	return move


## Area rules the resolver relies on. A self-cast lands on its user, who is
## never a victim, so only an aimed move needs a full-hit middle; a self-cast
## has no direction to turn to, so it must be even (cones aimed from the user
## need a new way of aiming).
static func _check_area(move_name: String, move: Move) -> void:
	if move.target_type == Enums.TargetType.SELF:
		assert(AreaShape.is_even(move.area),
				"MoveData: '%s' self-cast area must look the same every way round" % move_name)
	else:
		assert(AreaShape.landing_tier(move.area) == AreaShape.FULL,
				"MoveData: '%s' area: the middle cell (the target) must be a 1" % move_name)
	assert(not (move.heals and AreaShape.has_splash(move.area)),
			"MoveData: '%s' a heal can't splash yet: splash only halves damage" % move_name)


## One arm of a conditional statusEffect. {} in the JSON (or an absent arm)
## means "these targets get nothing" — a legal way to author e.g. "brave units
## are simply unaffected." Effect names are validated at apply time by
## StatusEffectSystem (unknown → logged error, no crash).
static func _parse_conditional_branch(branch_data: Variant) -> Dictionary:
	if not branch_data is Dictionary or (branch_data as Dictionary).is_empty():
		return {}
	var branch: Dictionary = branch_data
	return {
		"effect": String(branch.get("effect", "")).to_upper(),
		"chance": float(branch.get("chance", 1.0)),
		"stacks": int(branch.get("stacks", 0)),
		"replaces": bool(branch.get("replaces", false)),
	}


static func _parse_status_effect(effect_name: String) -> Enums.StatusEffectType:
	var upper := effect_name.to_upper()
	for key: String in Enums.StatusEffectType.keys():
		if key == upper:
			return Enums.StatusEffectType[key]
	return Enums.StatusEffectType.NONE


## A JSON list of status names, upper-cased the way StatusEffectSystem keys them.
static func _upper_names(names: Variant) -> PackedStringArray:
	var upper := PackedStringArray()
	if names is Array:
		for entry: Variant in names:
			upper.append(String(entry).to_upper())
	return upper
