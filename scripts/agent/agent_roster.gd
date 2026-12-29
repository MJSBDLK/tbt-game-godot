## The agent CLI between missions: the squad in words, and orders for a member
## of it. What each can do, and doing it, is Actions' (for_member).
class_name AgentRoster
extends RefCounted


## Why the last command was refused; empty when it went through.
var problem: String = ""


## The squad, or the member `words` name and what can be done with them.
func text(words: PackedStringArray) -> String:
	problem = ""
	if words.is_empty():
		return _squad_text()
	var member := _find(words[0])
	return "" if member == null else "%s\n%s" % [_member_text(member), _options_text(member)]


## <member> <action> [<slot or amount>]. Answers with the member as they are now.
func act(words: PackedStringArray) -> String:
	problem = ""
	var member := _find("" if words.is_empty() else words[0])
	if member == null:
		return ""
	var action := plan(member, words.slice(1))
	if action == null:
		return ""
	var before := LevelUpStatPanel.stat_snapshot(member)
	Actions.perform(action)
	var now := _member_text(member)
	return now if member.level == before.level else "%s\n\n%s" % [AgentView.level_text(before, member), now]


## The action `words` order, ready to perform; null, with the problem set, when
## it can't be done. No action's name ends in a number, so one there is its slot
## or amount.
func plan(member: CharacterData, words: PackedStringArray) -> GameAction:
	problem = ""
	var number := 0
	if not words.is_empty() and words[words.size() - 1].is_valid_int():
		number = int(words[words.size() - 1])
		words = words.slice(0, words.size() - 1)
	var wanted := AgentEvents.handle_for_name(" ".join(words))
	var can: PackedStringArray = []
	for action: GameAction in Actions.for_member(member):
		if AgentEvents.handle_for_name(action.label) == wanted:
			action.number = number
			var reason := Actions.why_not(action)
			if reason.is_empty() and number != 0 and action.most == 0:
				reason = "it takes no number"
			if reason.is_empty():
				return action
			problem = "Not %s: %s." % [action.label, reason]
			return null
		if action.blocked.is_empty():
			can.append(_order_text(action))
	problem = "%s %s can: %s." % ["Then what?" if wanted.is_empty() else "There's no '%s' to do." % " ".join(words),
			AgentEvents.handle_for_name(member.character_name), ", ".join(can)]
	return null


func _squad_text() -> String:
	var lines: PackedStringArray = ["%s Bonus XP to give: %d." % [_places_text(), SquadManager.bonus_xp_pool]]
	for member: CharacterData in SquadManager.get_active_roster():
		var line := "  %s  L%d  %s" % [AgentEvents.handle_for_name(member.character_name), member.level,
				_seat_text(member)]
		if member.unspent_stat_ups() > 0:
			line += "  %d StatUp to spend" % member.unspent_stat_ups()
		lines.append(line)
	lines.append("> roster <unit>  |  act <unit> <action>")
	return "\n".join(lines)


func _member_text(member: CharacterData) -> String:
	var lines: PackedStringArray = ["%s is %s. %s Bonus XP to give: %d." % [
			AgentEvents.handle_for_name(member.character_name), _seat_text(member), _places_text(),
			SquadManager.bonus_xp_pool]]
	lines.append_array(AgentView.character_lines(member))
	var spent: PackedStringArray = []
	for row: Array in UnitSheet.STAT_ROWS:
		if member.get_allocated_points(row[0]) > 0:
			spent.append("%s +%d" % [row[1], member.get_allocated_points(row[0])])
	lines.append("StatUps: %d to spend%s" % [member.unspent_stat_ups(),
			"" if spent.is_empty() else "; spent on " + ", ".join(spent)])
	return "\n".join(lines)


func _options_text(member: CharacterData) -> String:
	var lines: PackedStringArray = ["> act %s ..." % AgentEvents.handle_for_name(member.character_name)]
	for action: GameAction in Actions.for_member(member):
		if action.blocked.is_empty():
			var about := _about(action)
			lines.append("  " + _order_text(action) + ("" if about.is_empty() else ": " + about))
	return "\n".join(lines)


## An action as it's ordered: its button's words, and the number it takes.
static func _order_text(action: GameAction) -> String:
	if action.most == 0:
		return action.label
	return "%s <%s 1-%d>" % [action.label, action.counts, action.most]


## What the screen says beside the button.
static func _about(action: GameAction) -> String:
	match action.kind:
		GameAction.Kind.STAT_UP, GameAction.Kind.TAKE_BACK_STAT_UP:
			return UnitSheet.alloc_tooltip(action.member, action.subject, UnitSheet.stat_label(action.subject),
					1 if action.kind == GameAction.Kind.STAT_UP else -1)
		GameAction.Kind.EQUIP:
			return AgentView.move_text(action.move) if action.move != null \
					else "passive. " + PassiveData.get_description(action.subject)
	return ""


static func _places_text() -> String:
	return "%d of %d places filled." % [CampaignManager.get_deployed_roster().size(), CampaignManager.get_squad_cap()]


static func _seat_text(member: CharacterData) -> String:
	return "deployed" if CampaignManager.is_deployed(member.character_id) else "benched"


func _find(word: String) -> CharacterData:
	var wanted := AgentEvents.handle_for_name(word)
	var names: PackedStringArray = []
	for member: CharacterData in SquadManager.get_active_roster():
		var handle := AgentEvents.handle_for_name(member.character_name)
		if not wanted.is_empty() and handle.begins_with(wanted):
			return member
		names.append(handle)
	problem = "Nobody in the squad is '%s'. There's %s." % [word, ", ".join(names)]
	return null
