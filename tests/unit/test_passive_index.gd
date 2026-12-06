## The Passives index in moves-and-passives.md lists every passive twice, by
## when it fires and by what it does. /brainstorm's duplicate check reads only
## the index, so a passive missing from it is invisible to that check.
extends GutTest


const Generator = preload("res://tools/art_dashboard/game_data_generator.gd")
const INDEX_HEADING: String = "### Index — by trigger and by payoff"
const PAYOFF_HEADING: String = "**What it does**"
# Unnamed ideas ("Recovers HP when displaced — ...") parse as rows; they have
# no name to index.
const NEEDS_LIST_HEADING: String = "### Wanted — the needs list"


func test_every_passive_is_in_both_index_lists() -> void:
	var text := FileAccess.get_file_as_string(Generator.DESIGN_DOC_PATH)
	assert_true(text.contains(INDEX_HEADING) and text.contains(PAYOFF_HEADING), "the index is where the test looks")
	# Wrapping can split a name across lines ("Catch\n  Me"): match on one-space text.
	var index := RegEx.create_from_string("\\s+").sub(text.get_slice(INDEX_HEADING, 1).get_slice("\n### ", 0), " ", true)
	var by_trigger := index.get_slice(PAYOFF_HEADING, 0)
	var by_payoff := index.get_slice(PAYOFF_HEADING, 1)
	var needs_list := text.get_slice(NEEDS_LIST_HEADING, 1).get_slice("\n### ", 0)
	var names: Array = Generator.passive_catalog(Generator.read_json(Generator.PASSIVES_PATH),
			Generator.read_design_doc(text).passives, Generator.coded_passives()).keys()
	for coded_name: String in Generator.coded_passives():
		if not names.has(coded_name):
			names.append(coded_name)
	var checked := 0
	for passive_name: String in names:
		if needs_list.contains("+ %s — " % passive_name):
			continue
		var whole_word := RegEx.create_from_string("\\b%s\\b" % passive_name)
		assert_not_null(whole_word.search(by_trigger), "%s is missing from the index's \"When it fires\" list" % passive_name)
		assert_not_null(whole_word.search(by_payoff), "%s is missing from the index's \"What it does\" list" % passive_name)
		checked += 1
	assert_gt(checked, 50, "the passive catalog was read")
