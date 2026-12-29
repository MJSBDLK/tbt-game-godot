## One thing that can be done in the game right now: a button on screen, an
## order in the agent CLI, a foe's turn. Actions lists them and performs them.
class_name GameAction
extends RefCounted


enum Kind {
	USE_MOVE, ARM_MOVE, WAIT,  # a unit's
	DEPLOY, BENCH, STAT_UP, TAKE_BACK_STAT_UP, EQUIP, GIVE_BONUS_XP,  # a squad member's, between missions
	END_TURN, SAVE, LOAD, NEW_CAMPAIGN, BEGIN_MISSION, RECRUIT,
}

## Why a move can't be used. The action menu hides a move that reaches nobody
## and greys out the other two.
const LOCKED: String = "it's locked right now"
const SPENT: String = "it has no uses left"
const REACHES_NOBODY: String = "nobody is in its reach"

var kind: Kind
## The words on its button, and in an order.
var label: String = ""
## Why it can't be done now; empty when it can.
var blocked: String = ""
## Who does it on the board, or null.
var unit: Unit = null
## Whom it's about between missions, where nobody is a Unit, or null.
var member: CharacterData = null
var move: Move = null
## Whom it can be aimed at from `stand`.
var targets: Array[Unit] = []
## For a push that asks which way (Gust): {target: {side: Tile}}.
var landings: Dictionary = {}
## The stat a StatUp goes into, or the name of what's equipped.
var subject: String = ""
## What its number is ("slot", "amount") and how high it goes, from 1. Most
## actions take none.
var counts: String = ""
var most: int = 0

# Filled in by whoever takes the action.

## Where the unit walks first; its own tile for none.
var stand: Tile = null
var target: Unit = null
## A key of the target's `landings`.
var side: int = 0
## The slot to equip, or the bonus XP to give.
var number: int = 0
## The file picked: a save to load or overwrite, a recruit (Actions.choices_for).
var path: String = ""


func _init(action_kind: Kind, words: String, actor: Unit = null, with_move: Move = null) -> void:
	kind = action_kind
	label = words
	unit = actor
	move = with_move
	if actor != null:
		stand = actor.current_tile


func needs_target() -> bool:
	return kind == Kind.USE_MOVE


## Done without spending the unit's turn, and as often as you like.
func is_free() -> bool:
	return kind == Kind.ARM_MOVE
