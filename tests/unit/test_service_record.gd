## ServiceRecord: author's [[gap notes]] become [ DATA CORRUPTED ] or [ NO DATA ],
## and never reach the player.
extends GutTest


# =============================================================================
# SERVICE-RECORD GAP MARKUP — [[gap note]] -> [ DATA CORRUPTED ]
# =============================================================================

func test_gap_notes_never_reach_the_screen() -> void:
	var record: String = "Asset X [[real name — undecided]]. Cleared for duty."
	var rendered: String = ServiceRecord.to_bbcode(record, false)
	assert_false(rendered.contains("undecided"),
			"the author's note is for the canon list, not the player")
	assert_string_contains(rendered, "DATA CORRUPTED")
	assert_string_contains(rendered, "Cleared for duty.")


func test_gaps_are_listable_for_the_canon_backlog() -> void:
	var record: String = "A [[first gap]] B [[second gap]] C"
	assert_eq(ServiceRecord.gaps_in(record),
			["first gap", "second gap"] as Array[String])
	assert_eq(ServiceRecord.gaps_in("no gaps here").size(), 0)


func test_prose_brackets_cannot_break_the_markup() -> void:
	# A record containing literal [ ] must render as text, not parse as bbcode.
	var rendered: String = ServiceRecord.to_bbcode("Filed under [misc].", false)
	assert_string_contains(rendered, "[lb]misc[rb]", "brackets escape to bbcode literals")


func test_an_unterminated_marker_renders_verbatim_rather_than_eating_the_tail() -> void:
	var record: String = "Asset Y [[oops no close"
	var rendered: String = ServiceRecord.to_bbcode(record, false)
	assert_string_contains(rendered, "oops no close",
			"a typo'd marker should be visible in playtests, not silently swallowed")


func test_the_shake_effect_is_motion_gated() -> void:
	var record: String = "[[gap]]"
	assert_string_contains(ServiceRecord.to_bbcode(record, true), "[shake")
	assert_false(ServiceRecord.to_bbcode(record, false).contains("[shake"),
			"reduced-motion players get a still corrupted span")


# =============================================================================
# [[ NO DATA ]] — untampered absence, distinct from tampering
# =============================================================================

func test_a_bare_no_data_marker_renders_still_and_stays_off_the_backlog() -> void:
	var record: String = "Next of kin: [[ NO DATA ]]."
	var rendered: String = ServiceRecord.to_bbcode(record, true)
	assert_string_contains(rendered, "NO DATA")
	assert_false(rendered.contains("DATA CORRUPTED"),
			"absence is not tampering — the two placeholders never mix")
	assert_false(rendered.contains("[shake"),
			"nobody tampered with nothing: NO DATA holds still even with motion on")
	assert_string_contains(rendered, "no record on file", "its own hover hint")
	assert_eq(ServiceRecord.gaps_in(record).size(), 0,
			"a bare NO DATA is canonical absence, not a canon to-do")


func test_the_marker_is_case_insensitive() -> void:
	assert_string_contains(
			ServiceRecord.to_bbcode("[[no data]]", false), "NO DATA")
	assert_false(ServiceRecord.to_bbcode("[[No Data]]", false)
			.contains("DATA CORRUPTED"))


func test_the_colon_form_carries_an_author_note_onto_the_backlog() -> void:
	var record: String = "Homeworld: [[ NO DATA: which planet — undecided ]]."
	var rendered: String = ServiceRecord.to_bbcode(record, false)
	assert_string_contains(rendered, "NO DATA")
	assert_false(rendered.contains("undecided"), "the note is for us, not the player")
	assert_eq(ServiceRecord.gaps_in(record),
			["which planet — undecided"] as Array[String])


func test_a_note_merely_starting_with_the_words_stays_corrupted() -> void:
	# "No data recovered from the wreck" is an author note that happens to
	# open with the magic words — only the bare marker or the colon form
	# switch kind.
	var record: String = "[[No data recovered from the wreck]]"
	assert_string_contains(
			ServiceRecord.to_bbcode(record, false), "DATA CORRUPTED")
	assert_eq(ServiceRecord.gaps_in(record),
			["No data recovered from the wreck"] as Array[String])


func test_both_marker_kinds_coexist_in_one_record() -> void:
	var record: String = "A [[real name — undecided]] B [[ NO DATA ]] C"
	var rendered: String = ServiceRecord.to_bbcode(record, false)
	assert_string_contains(rendered, "DATA CORRUPTED")
	assert_string_contains(rendered, "NO DATA")
	assert_eq(ServiceRecord.gaps_in(record),
			["real name — undecided"] as Array[String])
