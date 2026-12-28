## The agent CLI between missions: what Manage Units offers, as commands.
## The rules are that screen's own (RosterRail, UnitWorkbench, StatAllocation).
class_name AgentRoster
extends RefCounted


const VERBS: Array[String] = ["roster", "deploy", "bench", "statup", "equip", "bexp"]

## Why the last command was refused; empty when it went through.
var problem: String = ""


func run(verb: String, words: PackedStringArray) -> String:
	problem = ""
	if verb == "roster" and words.is_empty():
		return _roster_text()
	var character := _find(words[0] if not words.is_empty() else "")
	if character == null:
		return ""
	match verb:
		"deploy", "bench":
			_seat(character, verb == "deploy")
		"statup":
			_spend_stat_up(character, words.slice(1))
		"equip":
			_equip(character, words.slice(1))
		"bexp":
			_pour_bonus_xp(character, words.slice(1))
	if not problem.is_empty():
		return ""
	# The hub's own lines count the squad and its StatUps.
	(SceneRouter.get_current_scene() as IntermissionHub)._on_squad_state_changed(SquadManager.bonus_xp_pool)
	return _roster_text() if verb == "deploy" or verb == "bench" else _character_text(character)


func _roster_text() -> String:
	var deployed := CampaignManager.get_deployment()
	var lines: PackedStringArray = ["%d of %d places filled. Bonus XP to give: %d." % [
			deployed.size(), _cap(), SquadManager.bonus_xp_pool]]
	for character: CharacterData in SquadManager.get_active_roster():
		var line := "  %s  L%d  %s" % [AgentEvents.handle_for_name(character.character_name), character.level,
				"deployed" if deployed.has(character.character_id) else "benched"]
		if character.unspent_stat_ups() > 0:
			line += "  %d StatUp to spend" % character.unspent_stat_ups()
		lines.append(line)
	lines.append("> roster <unit>  |  deploy|bench <unit>  |  statup <unit> <stat>  |  equip <unit> <slot> <move or passive>  |  bexp <unit> <amount>")
	return "\n".join(lines)


func _character_text(character: CharacterData) -> String:
	var lines := AgentView.character_lines(character)
	var spent: PackedStringArray = []
	for row: Array in UnitSheet.STAT_ROWS:
		if character.get_allocated_points(row[0]) > 0:
			spent.append("%s +%d" % [row[1], character.get_allocated_points(row[0])])
	lines.append("StatUps: %d to spend%s" % [character.unspent_stat_ups(),
			"" if spent.is_empty() else "; spent on " + ", ".join(spent)])
	for move_name: String in UnitWorkbench.move_bank(character, {}, {}):
		lines.append("Not equipped: %s" % AgentView.move_text(MoveData.get_move(move_name)))
	for passive_name: String in UnitWorkbench.passive_bank(character):
		lines.append("Not equipped: %s (passive). %s" % [passive_name, PassiveData.get_description(passive_name)])
	return "\n".join(lines)


func _find(word: String) -> CharacterData:
	var wanted := AgentEvents.handle_for_name(word)
	var names: PackedStringArray = []
	for character: CharacterData in SquadManager.get_active_roster():
		var handle := AgentEvents.handle_for_name(character.character_name)
		if not wanted.is_empty() and handle.begins_with(wanted):
			return character
		names.append(handle)
	problem = "Nobody in the squad is '%s'. There's %s." % [word, ", ".join(names)]
	return null


static func _cap() -> int:
	return TilemapGridBuilder.count_player_spawns(CampaignManager.get_current_mission_path())


func _seat(character: CharacterData, wants_in: bool) -> void:
	var deployed: Dictionary = {}
	for character_id: String in CampaignManager.get_deployment():
		deployed[character_id] = true
	if deployed.has(character.character_id) == wants_in:
		problem = "%s is already %s." % [character.character_name, "deployed" if wants_in else "benched"]
		return
	problem = RosterRail.pip_inert_reason(not wants_in, deployed.size(), _cap())
	if not problem.is_empty():
		return
	if wants_in:
		deployed[character.character_id] = true
	else:
		deployed.erase(character.character_id)
	CampaignManager.set_deployment(RosterRail.deployment_in_roster_order(
			SquadManager.get_active_roster(), deployed))


## A stat's name or its short label; "-strength" takes one back.
func _spend_stat_up(character: CharacterData, words: PackedStringArray) -> void:
	var wanted := words[0].to_lower() if not words.is_empty() else ""
	var change := -1 if wanted.begins_with("-") else 1
	wanted = wanted.trim_prefix("-")
	var labels: PackedStringArray = []
	for row: Array in UnitSheet.STAT_ROWS:
		labels.append(row[1])
		if wanted != str(row[0]).to_lower() and wanted != str(row[1]).to_lower():
			continue
		var points := character.get_allocated_points(row[0]) + change
		if points < 0:
			problem = "No StatUp in %s to take back." % row[1]
		elif points > StatAllocation.PER_STAT_CAP:
			problem = "%s can't take more than %d StatUps." % [row[1], StatAllocation.PER_STAT_CAP]
		elif change > 0 and character.unspent_stat_ups() <= 0:
			problem = "%s has no StatUp to spend." % character.character_name
		else:
			character.set_allocated_points(row[0], points)
		return
	problem = "Which stat? One of %s." % ", ".join(labels)


func _equip(character: CharacterData, words: PackedStringArray) -> void:
	var slot := int(words[0]) - 1 if not words.is_empty() and words[0].is_valid_int() else -1
	var wanted := AgentEvents.handle_for_name(" ".join(words.slice(1)))
	var equipped: Array = character.equipped_passives.duplicate()
	for move: Move in character.equipped_moves:
		equipped.append(move.move_name)
	for equipped_name: Variant in equipped:
		if equipped_name != null and AgentEvents.handle_for_name(str(equipped_name)) == wanted:
			problem = "%s has %s equipped already." % [character.character_name, equipped_name]
			return
	for move_name: String in UnitWorkbench.move_bank(character, {}, {}):
		if AgentEvents.handle_for_name(move_name) == wanted:
			if slot < 0 or slot >= Learnset.MOVE_SLOTS:
				problem = "Move slots are 1 to %d." % Learnset.MOVE_SLOTS
			else:
				UnitWorkbench.equip_move(character, slot, move_name)
			return
	for passive_name: String in UnitWorkbench.passive_bank(character):
		if AgentEvents.handle_for_name(passive_name) == wanted:
			if slot < 0 or slot >= Learnset.passive_slots(character.level):
				problem = "%s has %d passive slots." % [character.character_name, Learnset.passive_slots(character.level)]
			else:
				UnitWorkbench.equip_passive(character, slot, passive_name)
			return
	var handle := AgentEvents.handle_for_name(character.character_name)
	problem = "%s doesn't know that one. `roster %s` lists what they do; then: equip %s <slot> <name>" % [
			character.character_name, handle, handle]


func _pour_bonus_xp(character: CharacterData, words: PackedStringArray) -> void:
	var amount := int(words[0]) if not words.is_empty() and words[0].is_valid_int() else 0
	if amount <= 0 or amount > SquadManager.bonus_xp_pool:
		problem = "Give an amount from 1 to %d." % SquadManager.bonus_xp_pool
		return
	SquadManager.commit_bexp_pour(character, amount)
