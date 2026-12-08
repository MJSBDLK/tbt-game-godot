## CombatExchange — one unit's move against another, from the first beat to the
## last: the attack, the counters, the follow-up hits, each hit itself (damage,
## heal, support), the area pass, the passives' answers (Big Gut, Moonwalk) and
## the reaction swings they set off (Lookout). LOGIC lives here — rolls, damage,
## the effect pipeline, live range re-checks, XP banking. Every visual moment is
## a beat on a CombatPresenter (its header is the living map of the
## battle-animation system).
##
## Static functions on the units involved; Unit.execute_combat_sequence is the
## entry point callers use. The per-unit combat memory passives read stays on
## Unit (attacks_this_turn, missed_last_swing, attacked_this_turn_by), and so do
## XP and defeat (award_*_xp, flush_xp_feedback, handle_defeat).
class_name CombatExchange
extends RefCounted


const HIT_DELAY: float = 0.3  # Seconds between combat hits under FAST pacing (a presenter breath; skip → 0)
const VOLLEY_HIT_GAP: float = 0.1  # Seconds between the hits of one multi-hit swing: a flurry, not a new exchange
# A Bellows-boosted fire hit never lands soft: impact weight floors here so the
# flash/shake/hitlag sell the boost (crits floor at 0.8 — this is the lesser
# beat).
const BELLOWS_IMPACT_FLOOR: float = 0.6

# Units mid-fight; untyped so a freed one can sit here without a crash.
static var _fighters: Array = []


## True from a fight's first beat to its last result beat (XP bars, a
## level-up reveal): the map camera sits the whole fight out
## (CameraController._is_input_blocked). A fighter freed mid-fight stops
## counting, so a coroutine that never resumes can't lock the camera.
static func is_fight_running() -> bool:
	for fighter: Variant in _fighters:
		if is_instance_valid(fighter):
			return true
	return false


## Run one full exchange: `attacker`'s move against `defender`, counters,
## multi-hits, and everything that rides on them, then any reaction swings it
## set off. Pass a presenter to choose the presentation (tests hand in a
## RecordingPresenter); null lets CombatPresenter.for_exchange decide.
static func run(attacker: Unit, defender: Unit, attacker_move: Move,
		presenter: CombatPresenter = null) -> void:
	_fighters.append(attacker)
	# Statuses its attack spends (BROKE) are named first, so one picked up
	# during this attack waits for the next. A support cast isn't an attack.
	var spent_by_this_attack: Array[String] = []
	if attacker_move != null and attacker_move.damage_type != Enums.DamageType.SUPPORT:
		spent_by_this_attack = StatusEffectSystem.spent_on_attack(attacker)
	await _run_combat_sequence(attacker, defender, attacker_move, presenter)
	for effect_type_name: String in spent_by_this_attack:
		StatusEffectSystem.remove_status_effect(attacker, effect_type_name)
	# Swings the exchange set off (Lookout) play once it has closed.
	await PassiveEffectsSystem.run_reaction_swings(presenter)
	_fighters.erase(attacker)


static func _run_combat_sequence(attacker: Unit, defender: Unit, attacker_move: Move,
		presenter: CombatPresenter) -> void:
	if defender == null or attacker_move == null:
		return
	# Deferred walk: the sprite must have walked before it swings — commit
	# paths await play_deferred_walk() first.
	assert(not attacker.has_deferred_walk(),
			"combat with a staged walk pending — play_deferred_walk() must run first")

	# Friendly casts: ally-targeting moves, self-casts (Fortify, Roar) and
	# support casts at a foe (Staredown) all resolve as a single application —
	# no counter, no multi-hit, no corruption retarget, no Protector body-block.
	var is_ally_move := attacker_move.targets_allies() \
			or attacker_move.target_type == Enums.TargetType.SELF \
			or attacker_move.damage_type == Enums.DamageType.SUPPORT

	# Friendly fire (Corruption injury): the attacker has been "acting shifty."
	# On a proc, retarget a random ally in range. If no ally is in range, the
	# attack proceeds against the original target — Corruption never fizzles
	# (isolating a corrupted unit from its allies is the counterplay, so
	# standing alone must be safe, not wasted).
	# Skipped for ally-targeting moves (they're already friendly).
	# This is a MAP beat on purpose: it explains the retarget before any
	# presenter opens, so the scene always shows the real combatants.
	var data: CharacterData = attacker.character_data
	if not is_ally_move and data != null and data.friendly_fire_chance_pct() > 0.0:
		if GameRng.randf() * 100.0 < data.friendly_fire_chance_pct():
			var victim: Unit = attacker.resolve_friendly_fire_victim(defender, attacker_move)
			if victim == defender:
				DebugConfig.log_combat("FriendlyFire: %s procced with no ally in range — attack proceeds normally" % attacker.unit_name)
			else:
				# Surface the proc to the player BEFORE the swing animation so the
				# cause-and-effect ("Corruption fired → I hit my ally") reads cleanly
				# instead of looking like a bug. Brief pause lets the callout register
				# before the attacker pivots toward the new target.
				attacker.spawn_text_callout("CORRUPTION", GameColors.TEXT_DANGER)
				await attacker.get_tree().create_timer(0.4).timeout
				DebugConfig.log_combat("FriendlyFire: %s redirected attack from %s to %s" % [
					attacker.unit_name, defender.unit_name, victim.unit_name])
				defender = victim

	# Protector: a ranged offensive attack that passes over an ally-bodyguard of
	# the target hits the bodyguard instead. No-op for ally moves, off-axis shots,
	# or adjacency. Runs after friendly-fire (if that procced, the target is now
	# our own ally and nothing redirects). Single point that covers player + AI.
	if not is_ally_move:
		defender = MoveTargeting.resolve_actual_target(attacker, defender, attacker_move)
		# Earnest: an ally of the target trades places with it and takes the attack.
		var earnest: Unit = EarnestPassive.steps_in_for(attacker, defender, attacker_move)
		if earnest != null:
			await EarnestPassive.step_in(earnest, defender)
			defender = earnest

	# The presentation is chosen once, AFTER the combatants are final.
	if presenter == null:
		presenter = CombatPresenter.for_exchange(attacker, defender, attacker_move)

	attacker.combat_started.emit(attacker, defender)
	# Count this move use for the turn (Impetuous reads it). Counters go through
	# execute_single_hit, not here, so they don't count.
	attacker.attacks_this_turn += 1
	if attacker_move.damage_type != Enums.DamageType.SUPPORT:
		attacker.damaging_moves_this_turn += 1
	DebugConfig.log_combat("Combat: %s (move=%s) vs %s" % [attacker.unit_name, attacker_move.move_name, defender.unit_name])
	await presenter.open(attacker, defender, attacker_move)

	# Friendly casts (heals, buffs, self-target support): single application, no
	# counter, no multi-hit. A self-cast whose payload is entirely for OTHERS
	# (Roar's shout, Shriek's mark — nothing self-directed) skips the primary
	# self application; the cast flourish + AoE pass below ARE the move.
	if is_ally_move:
		attacker_move.consume_use()
		var area_victims := MoveTargeting.get_area_victims(attacker, defender.current_tile, attacker_move)
		if defender != attacker or self_cast_has_self_payload(attacker_move):
			await execute_single_hit(attacker, defender, attacker_move, true, presenter)
		else:
			await presenter.cast_flourish(attacker, attacker_move)
		await _execute_area_applications(attacker, defender, attacker_move, area_victims, presenter)
		# Non-heal support casts pay flat XP once per CAST (a 5-victim Roar is
		# one cast, not five awards). Heals award inside _execute_heal_hit —
		# skipping them here prevents a double grant. No meaningful-effect
		# check needed at this point: has_meaningful_effect_on gates targeting
		# (chip greyed, tile invalid), so a cast that executed is a cast that
		# mattered — and re-checking NOW would wrongly fail, since the buff has
		# already landed and the target reads as "already buffed."
		# A damaging self-AoE (Elbows) earns combat XP per victim instead.
		if attacker_move.damage_type == Enums.DamageType.SUPPORT and not attacker_move.heals:
			attacker.award_support_xp(attacker_move)
		await presenter.close()
		await attacker.flush_xp_feedback()
		attacker.combat_completed.emit(attacker, defender)
		return

	var completed_normally: bool = await _run_offensive_exchange(attacker, defender, attacker_move, presenter)
	# XP feedback and the mid-battle level-up play on the MAP, after the
	# presenter has closed — never under a scene overlay.
	await presenter.close()
	assert(not presenter.is_open(), "presenter still open after close")
	if not completed_normally:
		# A combatant fell on hit 1 / counter 1: no bonus hits, no survival XP,
		# no Capricious reroll (the exchange never reached its natural end).
		# The survivor's XP still flushes HERE, or a first-hit kill (the most
		# common kill) would hide its +XP callout and level-up until the
		# killer's next exchange. Pinned by test_combat_xp's first-hit-kill test.
		if not attacker.is_defeated():
			await attacker.flush_xp_feedback()
		if is_instance_valid(defender) and not defender.is_defeated():
			await defender.flush_xp_feedback()
		attacker.combat_completed.emit(attacker, defender)
		return

	# Survival XP: the defender lived through an enemy's offensive engagement
	# (tank or dodge — the sequence ran either way). First engagement from
	# THIS attacker only; repeats are tracked per battle on the defender.
	defender.award_survival_xp(attacker)

	# Capricious: each combatant who has the passive re-rolls their assigned_move
	# for next combat. Within THIS combat the move was locked in (so a multi-hit
	# counter doesn't swap moves mid-chain — per design); the reroll happens once
	# now, after every hit landed, so the next time this unit fights they're
	# using a different move.
	capricious_post_combat_reroll(attacker)
	capricious_post_combat_reroll(defender)

	# XP feedback, batched per combatant. XP earned by a unit that then died
	# stays banked (earned before dying counts) — only its popup is skipped;
	# handle_defeat may have started freeing the node.
	if not attacker.is_defeated():
		await attacker.flush_xp_feedback()
	if is_instance_valid(defender) and not defender.is_defeated():
		await defender.flush_xp_feedback()

	attacker.combat_completed.emit(attacker, defender)
	DebugConfig.log_combat("Combat complete: %s HP=%d, %s HP=%d" % [
		attacker.unit_name, attacker.current_hp, defender.unit_name, defender.current_hp])


## The offensive exchange proper: hit 1, counter 1, bonus hits, bonus
## counters, with the live range re-checks between them. Returns false when
## a combatant fell on hit 1 or counter 1 (the sequence ends there — no
## bonus hits, and the caller skips the post-combat rewards, as it always
## has); true when the exchange ran to its natural end.
static func _run_offensive_exchange(attacker: Unit, defender: Unit, attacker_move: Move,
		presenter: CombatPresenter) -> bool:
	# A support swing never rolls to hit, so missed_last_swing (read below for
	# after_attacked) would be stale.
	assert(attacker_move.damage_type != Enums.DamageType.SUPPORT,
			"'%s' is a support cast: it resolves as a single application" % attacker_move.move_name)
	var attacker_hits := DamageCalculator.calculate_attack_count(attacker, defender)
	# Only ELIGIBILITY (alive, usable damaging move) locks in up front. The
	# range half is checked live before every counter, because displacement
	# cuts both ways: a shove can deny a counter that was in range at planning,
	# and a pull (Grav Hook) can GRANT one to a defender that started out of
	# reach. `had_counter_range` remembers the planning-time verdict purely for
	# the out-of-range callout — a melee defender plinked by an archer three
	# tiles away just doesn't counter, silently, same as always.
	var defender_counter_eligible := DamageCalculator.is_counter_eligible(defender)
	var defender_had_counter_range := defender_counter_eligible \
			and DamageCalculator.is_within_attack_range(defender, attacker, defender.assigned_move)
	var defender_hits := 0
	if defender_counter_eligible:
		defender_hits = DamageCalculator.calculate_attack_count(defender, attacker)

	# The attacker pays PP up front. The defender pays at counter time instead:
	# displacement can shove either combatant out of range between hits (denying
	# the counter is knockback's tactical payoff), and a counter that never
	# fires shouldn't cost PP. One consume covers the whole counter chain.
	# Each side announces a range-denied follow-up at most once per combat.
	attacker_move.consume_use()
	var defender_counter_paid := false
	var attacker_denial_shown := false
	var defender_denial_shown := false

	# Read before the first swing: a kill or a shove can't move the area.
	var area_victims := MoveTargeting.get_area_victims(attacker, defender.current_tile, attacker_move)

	# === Hit 1: Attacker ===
	# Every "hit" below is a volley: a multi-hit move's hits (Pound's two),
	# one for everything else. Did any of the attacker's land? after_attacked
	# passives (Big Gut) answer only a landed hit. The rest of an area takes
	# its hits with this swing, before any counter.
	var landed_a_hit: bool = await execute_volley(attacker, defender, attacker_move, true, presenter)
	if defender.is_defeated():
		await _defender_fell(attacker, defender, attacker_move, presenter)
		await _execute_area_applications(attacker, defender, attacker_move, area_victims, presenter)
		return false
	await _execute_area_applications(attacker, defender, attacker_move, area_victims, presenter)

	# === Counter 1: Defender ===
	# Range checked at execution time, not planning — hit 1 may have displaced
	# someone, in either direction: shoved out (counter denied) or pulled in
	# (counter granted to a defender that started beyond reach).
	if defender_counter_eligible and not defender.is_defeated():
		if DamageCalculator.is_within_attack_range(defender, attacker, defender.assigned_move):
			defender.assigned_move.consume_use()
			defender_counter_paid = true
			await presenter.breath(HIT_DELAY)
			await execute_volley(defender, attacker, defender.assigned_move, true, presenter, true)
			if attacker.is_defeated():
				await attacker.handle_defeat(presenter)
				return false
		elif defender_had_counter_range and not defender_denial_shown:
			defender_denial_shown = true
			await presenter.out_of_range(defender)

	# === Bonus attacker hits (2nd through Nth) ===
	# A knockback move's own shove can push the target out of reach mid-chain —
	# the remaining hits are forfeit, not teleporting lunges.
	for i: int in range(1, attacker_hits):
		if defender.is_defeated():
			break
		if not DamageCalculator.is_within_attack_range(attacker, defender, attacker_move):
			if not attacker_denial_shown:
				attacker_denial_shown = true
				await presenter.out_of_range(attacker)
			break
		await presenter.breath(HIT_DELAY)
		var bonus_landed: bool = await execute_volley(attacker, defender, attacker_move, false, presenter)
		landed_a_hit = landed_a_hit or bonus_landed

	if defender.is_defeated():
		await _defender_fell(attacker, defender, attacker_move, presenter)

	# === Bonus defender counters (2nd through Nth) ===
	if defender_counter_eligible:
		for i: int in range(1, defender_hits):
			if attacker.is_defeated() or defender.is_defeated():
				break
			if not DamageCalculator.is_within_attack_range(defender, attacker, defender.assigned_move):
				# Announce only when a counter was actually taken away — they
				# had range at planning or already landed counter 1 (a pulled-
				# in defender the bonus hits shoved back out again).
				if (defender_had_counter_range or defender_counter_paid) \
						and not defender_denial_shown:
					defender_denial_shown = true
					await presenter.out_of_range(defender)
				break
			if not defender_counter_paid:
				defender.assigned_move.consume_use()
				defender_counter_paid = true
			await presenter.breath(HIT_DELAY)
			await execute_volley(defender, attacker, defender.assigned_move, false, presenter, true)

	if attacker.is_defeated():
		await attacker.handle_defeat(presenter)
	elif not defender.is_defeated():
		# After the counters, so a bounce (Big Gut) never denies the defender's own.
		if landed_a_hit:
			await PassiveEffectsSystem.notify_attacked(defender, attacker, attacker_move, presenter)
		# The attacker's own answer (Moonwalk) comes last, hit or miss. The bounce
		# is a displacement, so re-check that both still stand.
		if not attacker.is_defeated() and not defender.is_defeated():
			PassiveEffectsSystem.notify_engaged(defender, attacker)
			var defender_cell := Vector2i(defender.current_tile.grid_x, defender.current_tile.grid_y)
			await PassiveEffectsSystem.notify_attacking(attacker, defender, defender_cell,
					attacker_move, presenter)
	return true


## The defender fell to this exchange: its death plays, then the attacker's
## own answer, from the cell it fell on (Moonwalk steps back from a kill too).
static func _defender_fell(attacker: Unit, defender: Unit, attacker_move: Move,
		presenter: CombatPresenter) -> void:
	var fell_on: Tile = defender.current_tile
	await defender.handle_defeat(presenter)
	if fell_on != null and not attacker.is_defeated():
		await PassiveEffectsSystem.notify_attacking(attacker, defender,
				Vector2i(fell_on.grid_x, fell_on.grid_y), attacker_move, presenter)


## A swing outside `unit`'s own turn (Lookout): one volley of its counter move
## at `target`, nothing countering it, shown as its own short exchange.
## PassiveEffectsSystem.run_reaction_swings calls it once the exchange that set
## it off has closed, so XP feedback plays on the map as usual. `presenter`:
## null lets CombatPresenter.for_exchange decide.
static func reaction_swing(unit: Unit, target: Unit, callout_text: String,
		presenter: CombatPresenter = null) -> void:
	var move: Move = unit.assigned_move
	assert(DamageCalculator.is_counter_eligible(unit)
			and DamageCalculator.is_within_attack_range(unit, target, move),
			"reaction_swing: %s can't reach %s with its counter move" % [unit.unit_name, target.unit_name])
	if presenter == null:
		presenter = CombatPresenter.for_exchange(unit, target, move)
	_fighters.append(unit)
	DebugConfig.log_combat("Reaction swing: %s (move=%s) at %s" % [unit.unit_name, move.move_name, target.unit_name])
	await presenter.open(unit, target, move)
	presenter.callout(unit, callout_text, GameColors.TEXT_SECONDARY)
	move.consume_use()
	await execute_volley(unit, target, move, true, presenter)
	if target.is_defeated():
		await target.handle_defeat(presenter)
	await presenter.close()
	if not unit.is_defeated():
		await unit.flush_xp_feedback()
	_fighters.erase(unit)


## After combat, record what move `combatant` just used and (if they have a
## move-randomizer passive, i.e. Capricious) re-pick assigned_move from their
## remaining usable moves so their next combat — including counter-attacks from
## enemies later this turn — uses a different move. Skips silently for units
## without the capability and for defeated units.
static func capricious_post_combat_reroll(combatant: Unit) -> void:
	if combatant == null or combatant.is_defeated():
		return
	var data: CharacterData = combatant.character_data
	if data == null:
		return
	# Only move-randomizer passives (Capricious) reroll. Read from the handlers.
	var should_randomize: bool = false
	for handler: CombatEffect in PassiveRegistry.get_handlers_for(data, combatant):
		if handler.randomizes_move():
			should_randomize = true
			break
	if not should_randomize:
		return
	if combatant.assigned_move != null:
		combatant.last_used_move_index = data.equipped_moves.find(combatant.assigned_move)

	var usable_indices: Array[int] = []
	for index: int in range(data.equipped_moves.size()):
		var move: Move = data.equipped_moves[index]
		if move.has_uses_remaining() and not combatant.is_move_index_locked(index):
			usable_indices.append(index)

	# Prefer a move different from the one just used. If only one usable
	# move remains, keep the current assignment — Capricious can't conjure
	# variety out of nothing.
	var different: Array[int] = []
	for idx: int in usable_indices:
		if idx != combatant.last_used_move_index:
			different.append(idx)
	if different.is_empty():
		return
	var chosen: int = different[GameRng.randi() % different.size()]
	combatant.assigned_move = data.equipped_moves[chosen]


## One swing of `move` by `striker` at `target`: DamageCalculator.volley_hits
## hits (Pound's two, plus Outburst's), each with its own hit roll.
## `apply_status` holds for every hit of the swing, so each rolls its own crit
## and secondary. Stops early once the target falls or a hit's shove takes it
## out of reach. `counter`: the defender answering (see execute_single_hit).
## Returns whether any hit landed.
static func execute_volley(striker: Unit, target: Unit, move: Move, apply_status: bool,
		presenter: CombatPresenter, counter: bool = false) -> bool:
	var hits := DamageCalculator.volley_hits(striker, move)
	assert(hits >= 1, "'%s' swings %d hits" % [move.move_name, hits])
	var landed := false
	for hit_index: int in range(hits):
		if hit_index > 0:
			if target.is_defeated() or striker.is_defeated() \
					or not DamageCalculator.is_within_attack_range(striker, target, move):
				break
			await presenter.hold(VOLLEY_HIT_GAP)
		presenter.volley_hit = hit_index
		await execute_single_hit(striker, target, move, apply_status, presenter, false, false, counter)
		# missed_last_swing is the striker's own roll, set by every hit.
		landed = landed or not striker.missed_last_swing
	presenter.volley_hit = 0
	return landed


## Execute a single hit by `striker` against a target. Calculates damage (or
## healing for support moves), optionally applies status effects, runs on-hit
## riders. Sequence: strike to contact → hitlag freeze → release + impact +
## damage + popup. Every visual moment is a `presenter` beat (see
## CombatPresenter); null means "whatever the map does" — direct callers
## (tests, the AoE pass's fallback) never need to care. `splash`: an area's
## splash cell (AreaShape), half damage; its caller passes apply_status false.
## `sure`: no hit roll, it lands (a Slapdash stray). `counter`: the defender
## answering the attacker's swing; a missed counter doesn't count as a dodge
## (after_dodging), so the attacker's own swing never walks it away (Footwork).
static func execute_single_hit(striker: Unit, target: Unit, move: Move, apply_status: bool,
		presenter: CombatPresenter = null, splash: bool = false, sure: bool = false,
		counter: bool = false) -> void:
	if presenter == null:
		# A lone hit is not an exchange — never the scene (tests, AoE victims).
		presenter = MapPresenter.new()
	if move.heals:
		await _execute_heal_hit(striker, target, move, apply_status, presenter)
		return
	if move.damage_type == Enums.DamageType.SUPPORT:
		await _execute_support_hit(striker, target, move, apply_status, presenter)
		return

	# Hit roll. Miss path plays the approach but skips damage/flash/popup/status
	# so the swing reads as a swing-and-dodge rather than "nothing happened."
	# Move usage is NOT refunded on miss — RD style.
	var hit_pct := DamageCalculator.hit_chance_pct(striker, target, move, counter)
	if not sure and GameRng.randi() % 100 >= hit_pct:
		striker.missed_last_swing = true
		await presenter.miss(striker, target, move)
		DebugConfig.log_combat("Miss: %s -> %s (hit %d%%)" % [striker.unit_name, target.unit_name, hit_pct])
		await _stray_hit(striker, target, move, apply_status, presenter)
		if not counter:
			await PassiveEffectsSystem.notify_dodged(target, striker, move, presenter)
		return

	# Build the combat context + gather effect handlers, then run damage modifiers
	# (crit, etc.) so the final damage drives impact weight, the hit, and the
	# popup. Phase 0 has no damage-modifying handlers, so damage == base.
	var ctx := CombatHitContext.new()
	ctx.attacker = striker
	ctx.defender = target
	ctx.move = move
	ctx.apply_status = apply_status
	ctx.presenter = presenter
	ctx.is_counter = counter
	var effects := CombatEffectPipeline.gather(ctx)

	ctx.base_damage = DamageCalculator.calculate_damage(striker, target, move)
	if splash:
		ctx.base_damage = AreaShape.splash_damage(ctx.base_damage)
	ctx.damage = ctx.base_damage
	CombatEffectPipeline.run_modify_damage(ctx, effects)
	var damage := ctx.damage
	# After modify_damage: Temper has already read the miss this swing answers.
	striker.missed_last_swing = false

	var type_multiplier := DamageCalculator.get_type_effectiveness(striker, target, move)
	var effectiveness_text := TypeChart.get_effectiveness_text(type_multiplier)
	var impact_weight := DamageCalculator.calculate_impact_weight(damage, target.character_data.max_hp if target.character_data else 1)

	# Crits hit harder — floor the impact so even a low-power crit gets a weighty
	# flash/shake/hitlag. The doubled damage already shows in the popup.
	if ctx.is_crit:
		impact_weight = maxf(impact_weight, 0.8)

	# Bellows-boosted swing: announce the exact
	# multiplier over the attacker BEFORE the approach — the pips on the icon
	# are one pixel, and "obliterated on the next hit" needs a named cause.
	# Same number the calculator applied (one helper), element ink like the
	# AI's move-name callouts (this is "what's firing," not a warning), and a
	# warm hit flash + impact floor so the target side sells it too.
	var bellows_scale := DamageCalculator.bellows_multiplier(striker, move)
	var hit_flash_tint := Color.TRANSPARENT
	if bellows_scale > 1.0:
		impact_weight = maxf(impact_weight, BELLOWS_IMPACT_FLOOR)
		hit_flash_tint = GameColorPalette.get_color("Orange", 7)
		presenter.callout(striker, Unit.bellows_callout_text(bellows_scale),
				GameColors.get_move_chip_foreground(Enums.ElementalType.FIRE))

	# Phase 1: Approach — through the hit frame of a matching clip, or the
	# boop nudge when there is none. The presenter decides which.
	await presenter.strike_to_contact(striker, target, move)

	# Phase 2: Hitlag — both units freeze at moment of contact
	var hitlag_duration := CombatPresenter.hitlag_seconds(impact_weight)
	await presenter.hold(hitlag_duration)

	# Phase 3: Snap back + hit flash + screenshake + damage (all fire together as hitlag releases)
	presenter.release_contact(striker)
	presenter.impact(target, impact_weight, hit_flash_tint)

	target.take_damage(damage, {
		"element": move.element_type,
		"damage_type": move.damage_type,
		"name": move.move_name,
	})
	# RD-style XP grant: only player units accumulate XP. The kill check has
	# to read is_defeated AFTER take_damage but before handle_defeat clears
	# state — both are fine at this point in the sequence.
	striker.award_combat_xp(target, target.is_defeated())
	striker.combat_hit.emit(striker, target, damage)

	presenter.show_damage(striker, target, damage, effectiveness_text, type_multiplier)
	if ctx.is_crit:
		presenter.callout(striker, "CRIT!", GameColors.TEXT_SECONDARY)

	DebugConfig.log_combat("Hit: %s -> %s for %d damage (x%.2f %s, bellows=x%.2f, impact=%.2f, hitlag=%.3fs)" % [
		striker.unit_name, target.unit_name, damage, type_multiplier, effectiveness_text, bellows_scale, impact_weight, hitlag_duration])

	# On-hit rider effects (afflictions, cleanse, displacement) and per-hit passive
	# triggers (e.g. Bellows) run through the combat effect pipeline using the
	# handlers gathered above. Affliction applies on first hit only (apply_status);
	# cleanse, displacement, and passive triggers run every hit.
	await CombatEffectPipeline.run_on_hit(ctx, effects)

	# On-kill effects (e.g. Waste Not refunds the killer's move use) when this hit
	# defeated the target. Handlers gate on the relevant unit (killer = attacker).
	if target.is_defeated():
		CombatEffectPipeline.run_on_kill(ctx, effects)
		PassiveEffectsSystem.notify_defeated_by(target, striker)


## Heal-side counterpart to execute_single_hit. No hit flash, no screenshake,
## no displacement. Heal amount = caster.special + move.base_power. The
## approach is a friendly nudge, never a swing — a healer with a melee clip
## must not slash the ally it's mending.
static func _execute_heal_hit(healer: Unit, target: Unit, move: Move, apply_status: bool,
		presenter: CombatPresenter) -> void:
	var heal_amount: int = DamageCalculator.calculate_heal_amount(healer, target, move)

	await presenter.nudge_to_contact(healer, target)
	# Brief beat for the heal to feel weighty without the full damage hitlag.
	await presenter.hold(CombatPresenter.HITLAG_MIN)
	presenter.release_contact(healer)

	target.heal(heal_amount)
	healer.award_heal_xp(target, heal_amount)
	healer.combat_hit.emit(healer, target, -heal_amount)
	presenter.show_heal(healer, target, heal_amount)

	DebugConfig.log_combat("Heal: %s -> %s for %d HP (move=%s)" % [
		healer.unit_name, target.unit_name, heal_amount, move.move_name])

	# On-hit riders (affliction on first hit, cleanse every hit). Heals never
	# displace, so the pipeline omits displacement for is_heal contexts.
	var ctx := CombatHitContext.new()
	ctx.attacker = healer
	ctx.defender = target
	ctx.move = move
	ctx.is_heal = true
	ctx.apply_status = apply_status
	ctx.presenter = presenter
	var effects := CombatEffectPipeline.gather(ctx)
	await CombatEffectPipeline.run_on_hit(ctx, effects)


## Support-side counterpart to execute_single_hit for non-heal, non-damage
## applications (Fortify's buff, Roar's shout landing on a victim, Shriek's
## mark). Support moves auto-hit — no accuracy roll (their riders' own chance
## fields are the gate), no damage, no XP, no approach animation (the cast
## flourish or the primary combat beat already carried the motion). Everything
## lands through the pipeline so afflictions, conditionals, marks, cleanses,
## and support shoves use the same machinery as combat hits.
static func _execute_support_hit(caster: Unit, target: Unit, move: Move, apply_status: bool,
		presenter: CombatPresenter = null) -> void:
	var ctx := CombatHitContext.new()
	ctx.attacker = caster
	ctx.defender = target
	ctx.move = move
	ctx.apply_status = apply_status
	ctx.is_support = true
	ctx.presenter = presenter
	var effects := CombatEffectPipeline.gather(ctx)
	DebugConfig.log_combat("Support: %s -> %s (move=%s)" % [
		caster.unit_name, target.unit_name, move.move_name])
	await CombatEffectPipeline.run_on_hit(ctx, effects)


## The AoE pass: after the primary application, every OTHER unit the move's
## area covers takes its own hit, full or splash (AreaShape: splash is half
## damage, no status roll). `victims` is MoveTargeting.get_area_victims, read
## BEFORE the first swing, so a kill or a shove on the primary can't move the
## area off what the board footprint showed. AoE victims never counter and
## never trigger multi-hit — that belongs to the primary exchange.
static func _execute_area_applications(caster: Unit, primary: Unit, move: Move,
		victims: Dictionary, presenter: CombatPresenter) -> void:
	if not move.has_area():
		return
	if move.random_targets:
		var epicenter: Tile = primary.current_tile if primary != null else caster.current_tile
		await _execute_random_area_hits(caster, epicenter, move, presenter)
		return
	var decimated: Unit = null
	if move.decimate_share > 0.0 and not victims.is_empty():
		var standing: Array = victims.keys()
		decimated = standing[GameRng.randi() % standing.size()]
		await _decimate(caster, decimated, move, presenter)
	# Untyped: a victim read before the swing is checked before it's used.
	for victim: Variant in victims:
		if caster.is_defeated():
			return
		if victim == primary or victim == decimated or not is_instance_valid(victim) \
				or (victim as Unit).is_defeated():
			continue
		await _execute_area_hit(caster, victim, move, victims[victim], presenter)


## Decimate: `victim` loses the move's share of its max HP, no roll, no
## defense. It can drop it.
static func _decimate(caster: Unit, victim: Unit, move: Move, presenter: CombatPresenter) -> void:
	var loss: int = maxi(1, ceili(victim.character_data.max_hp * move.decimate_share))
	DebugConfig.log_combat("Decimate: %s loses %d HP to %s" % [victim.unit_name, loss, caster.unit_name])
	victim.take_damage(loss, {"element": move.element_type, "damage_type": move.damage_type, "name": move.move_name})
	presenter.show_damage(caster, victim, loss, "", 1.0)
	if victim.is_defeated():
		await victim.handle_defeat(presenter)


## Tantrum: each hit of the swing lands on one unit picked at random from
## whoever still stands in the area, friends included when the move says
## "all". Victims never counter.
static func _execute_random_area_hits(caster: Unit, epicenter: Tile, move: Move,
		presenter: CombatPresenter) -> void:
	for hit_index: int in range(DamageCalculator.volley_hits(caster, move)):
		var victims := MoveTargeting.get_area_victims(caster, epicenter, move)
		if victims.is_empty() or caster.is_defeated():
			return
		if hit_index > 0:
			await presenter.hold(VOLLEY_HIT_GAP)
		var standing: Array = victims.keys()
		var victim: Unit = standing[GameRng.randi() % standing.size()]
		await _execute_area_hit(caster, victim, move, victims[victim], presenter)


static func _execute_area_hit(caster: Unit, victim: Unit, move: Move, tier: int,
		presenter: CombatPresenter) -> void:
	var splash := tier == AreaShape.SPLASH
	await execute_single_hit(caster, victim, move, not splash, presenter, splash)
	if victim.is_defeated():
		await victim.handle_defeat(presenter)


## Slapdash: `striker` just missed `target` with a single-target swing from 2+
## tiles; with a strays_on_miss passive, the throw lands on a random unit next
## to the target instead, friends included, as a sure hit. The swing at the
## target still counts as a miss (missed_last_swing), so the target's
## after_attacked answers (Big Gut, Skittish) don't fire for a hit it never took.
static func _stray_hit(striker: Unit, target: Unit, move: Move, apply_status: bool,
		presenter: CombatPresenter) -> void:
	if move.has_area() or striker.current_tile == null or target.current_tile == null:
		return
	if absi(striker.current_tile.grid_x - target.current_tile.grid_x) \
			+ absi(striker.current_tile.grid_y - target.current_tile.grid_y) < 2:
		return
	if not PassiveRegistry.get_handlers_for(striker.character_data, striker).any(
			func(handler: CombatEffect) -> bool: return handler.strays_on_miss()):
		return
	var neighbors: Array[Unit] = []
	for offset: Vector2i in [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]:
		var tile := GridManager.get_tile(target.current_tile.grid_x + offset.x,
				target.current_tile.grid_y + offset.y)
		if tile != null and tile.current_unit is Unit and tile.current_unit != striker \
				and not (tile.current_unit as Unit).is_defeated():
			neighbors.append(tile.current_unit as Unit)
	if neighbors.is_empty():
		return
	var victim: Unit = GameRng.pick_random(neighbors)
	assert(victim != target and victim != striker, "Slapdash: a stray lands on a neighbour")
	presenter.callout(striker, "SLAPDASH", GameColors.TEXT_SECONDARY)
	DebugConfig.log_combat("Slapdash: %s's miss lands on %s" % [striker.unit_name, victim.unit_name])
	await execute_single_hit(striker, victim, move, apply_status, presenter, false, true)
	striker.missed_last_swing = true
	if victim.is_defeated():
		await victim.handle_defeat(presenter)


## Does a SELF-cast of this move do anything to the caster themselves? Heals,
## flat statuses, cleanses, and displacement are self-directed on a self-cast;
## conditional statuses and scheduled effects on a self-cast AoE are for the
## VICTIMS (skipping the primary self application keeps Roar from shocking
## its own caster).
static func self_cast_has_self_payload(move: Move) -> bool:
	return move.heals \
			or (move.status_effect_type != Enums.StatusEffectType.NONE and not move.status_effect_area_only) \
			or not move.cleanse_effects.is_empty() \
			or not move.random_payloads.is_empty() \
			or move.displace_distance > 0
