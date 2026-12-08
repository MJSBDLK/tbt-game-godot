## How an enemy weighs its options: the weights EnemyTactics multiplies its
## scores by. Rolled once at spawn from the character's pool ("personalities"
## in its JSON), so two Bandits can fight differently while each keeps one
## readable style. Presets: data/ai/personalities.json.
class_name EnemyPersonality
extends RefCounted


const PRESETS_PATH: String = "res://data/ai/personalities.json"
const DEFAULT_KEY: String = "steady"

var key: String = DEFAULT_KEY
var display_name: String = ""
var description: String = ""
## Damage dealt and ground closed.
var aggression: float = 1.0
## The counter it draws and the danger it ends its turn in.
var caution: float = 1.0
## Statuses, heals and cleanses.
var support: float = 1.0
## A chance to drop a foe, or a share in dropping the side's mark.
var finisher: float = 1.0
## Forms up with its pack before crossing into the foes' reach (EnemyPlan).
## False: it goes the moment it can, alone if it must.
var waits_for_pack: bool = true
## Commits to a strike a phase after it began, not with the rest.
var trails_charge: bool = false

static var _presets: Dictionary = {}


## The preset called `preset_key`; the default for an unknown key.
static func named(preset_key: String) -> EnemyPersonality:
	var presets := _load_presets()
	if not presets.has(preset_key):
		assert(preset_key == "", "EnemyPersonality: no preset '%s'" % preset_key)
		preset_key = DEFAULT_KEY
	var data: Dictionary = presets[preset_key]
	var personality := EnemyPersonality.new()
	personality.key = preset_key
	personality.display_name = str(data.get("name", preset_key.capitalize()))
	personality.description = str(data.get("description", ""))
	personality.aggression = float(data.get("aggression", 1.0))
	personality.caution = float(data.get("caution", 1.0))
	personality.support = float(data.get("support", 1.0))
	personality.finisher = float(data.get("finisher", 1.0))
	personality.waits_for_pack = bool(data.get("waits_for_the_pack", true))
	personality.trails_charge = bool(data.get("trails_the_charge", false))
	return personality


## One preset from the pool in the character JSON at `json_path`, at random;
## the default when it names none.
static func roll_for(json_path: String) -> EnemyPersonality:
	var pool: Array = []
	if json_path != "" and FileAccess.file_exists(json_path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(json_path))
		if parsed is Dictionary:
			pool = parsed.get("personalities", [])
	if pool.is_empty():
		return named(DEFAULT_KEY)
	return named(str(pool[GameRng.randi() % pool.size()]))


static func _load_presets() -> Dictionary:
	if _presets.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PRESETS_PATH))
		assert(parsed is Dictionary and parsed.has(DEFAULT_KEY), "EnemyPersonality: %s is missing or has no '%s'" % [PRESETS_PATH, DEFAULT_KEY])
		_presets = parsed
	return _presets
