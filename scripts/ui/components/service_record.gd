## A character's service record: the corp AI's file on them, with the holes in it.
## UnitWorkbench shows it under the portrait.
##
## Authors write unknown canon inline as `[[note about the gap]]`: the note names
## what's missing ("Ernesto's last name — undecided") and NEVER renders. In the
## game the span reads [ DATA CORRUPTED ], muted, shaking when motion is on: the
## squad may have tampered with their own records.
##
## `[[ NO DATA ]]` renders a still, muted [ NO DATA ]: the AI never had the fact
## and nobody tampered. Any case; `[[ NO DATA: note ]]` adds an author's note when
## the absence is also a canon gap to fill (a bare one is canonical and stays off
## the backlog). Every open gap:
##   grep -o '\[\[[^]]*\]\]' data/characters/*.json
class_name ServiceRecord


const GAP_OPEN: String = "[["
const GAP_CLOSE: String = "]]"
const CORRUPTED_TEXT: String = "[ DATA CORRUPTED ]"
const NO_DATA_TEXT: String = "[ NO DATA ]"
const NO_DATA_MARKER: String = "NO DATA"


## Splits a record into segments: {text: String, kind: String} where kind is
## "prose" | "corrupted" | "no_data". Marked segments carry the AUTHOR'S gap
## note as their text ("" for a bare NO DATA) — callers decide whether to
## render the placeholder (the game) or the note (tooling).
static func segments_of(record: String) -> Array[Dictionary]:
	var segments: Array[Dictionary] = []
	var cursor: int = 0
	while cursor < record.length():
		var open: int = record.find(GAP_OPEN, cursor)
		if open == -1:
			segments.append({"text": record.substr(cursor), "kind": "prose"})
			break
		if open > cursor:
			segments.append({"text": record.substr(cursor, open - cursor), "kind": "prose"})
		var close: int = record.find(GAP_CLOSE, open + GAP_OPEN.length())
		if close == -1:
			# Unterminated marker — render the tail verbatim rather than eating it.
			segments.append({"text": record.substr(open), "kind": "prose"})
			break
		segments.append(_classify_marker(record.substr(open + GAP_OPEN.length(),
				close - open - GAP_OPEN.length())))
		cursor = close + GAP_CLOSE.length()
	return segments


## What a [[...]] body means. "NO DATA" (any case, optional ": note") is the
## still, untampered absence; everything else is a corrupted-record gap whose
## body is the author's note. The NO DATA match is deliberately exact — a note
## that merely STARTS with the words ("No data on next of kin recovered")
## stays a corrupted note, only the bare marker or the colon form switch kind.
static func _classify_marker(raw: String) -> Dictionary:
	var stripped: String = raw.strip_edges()
	if stripped.to_upper() == NO_DATA_MARKER:
		return {"text": "", "kind": "no_data"}
	var colon_form: String = NO_DATA_MARKER + ":"
	if stripped.length() > colon_form.length() \
			and stripped.substr(0, colon_form.length()).to_upper() == colon_form:
		return {"text": stripped.substr(colon_form.length()).strip_edges(),
				"kind": "no_data"}
	return {"text": raw, "kind": "corrupted"}


## Every open canon gap in a record — the notes inside [[...]]. A bare
## [[ NO DATA ]] contributes nothing (canonical absence, not a to-do); the
## colon form's note is a gap like any other. Tooling/tests sugar over the
## segments.
static func gaps_in(record: String) -> Array[String]:
	var gaps: Array[String] = []
	for segment: Dictionary in segments_of(record):
		if segment["kind"] != "prose" and str(segment["text"]) != "":
			gaps.append(str(segment["text"]))
	return gaps


## The record as bbcode: prose in PRIMARY; [[gap]]s as [ DATA CORRUPTED ] in
## the MUTED body, shaking when motion is enabled, tamper story in a hover
## hint; [[ NO DATA ]]s as a still muted [ NO DATA ] with its own hint. The
## gap note itself never renders.
static func to_bbcode(record: String, motion: bool) -> String:
	var out: String = ""
	var muted_hex: String = GameColors.TEXT_MUTED.to_html(false)
	for segment: Dictionary in segments_of(record):
		match str(segment["kind"]):
			"corrupted":
				var span: String = "[color=#%s]%s[/color]" % [muted_hex,
						_escape_bbcode(CORRUPTED_TEXT)]
				if motion:
					span = "[shake rate=16.0 level=4]%s[/shake]" % span
				out += "[hint=records integrity check failed]%s[/hint]" % span
			"no_data":
				# Never shakes: absence is bureaucratic, not tampered — the
				# stillness IS the contrast with the corrupted spans.
				out += "[hint=no record on file][color=#%s]%s[/color][/hint]" % [
						muted_hex, _escape_bbcode(NO_DATA_TEXT)]
			_:
				out += _escape_bbcode(str(segment["text"]))
	return out


## Naive sequential replaces clobber each other — the "]" inside an inserted
## "[lb]" gets re-escaped by the "]" pass. Route "[" through a sentinel first.
static func _escape_bbcode(text: String) -> String:
	var sentinel: String = char(1)
	return text.replace("[", sentinel).replace("]", "[rb]").replace(sentinel, "[lb]")
