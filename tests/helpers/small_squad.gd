## A squad of four between missions, for tests of what can be done with them.
## _field puts them in a campaign, on a map with as much room as the test wants;
## the real squad and campaign come back afterwards. Extend it by path.
extends GutTest


## Only ever counted, never loaded.
const MAP: String = "res://a_map_that_is_only_counted.tscn"

var _campaign_before: Dictionary = {}
var _roster_before: Dictionary = {}
var _paths_before: Dictionary = {}
var _pool_before: int = 0


func before_each() -> void:
	_campaign_before = CampaignManager.capture_save_state()
	_roster_before = SquadManager._roster_by_id
	_paths_before = SquadManager._path_by_id.duplicate()
	_pool_before = SquadManager.bonus_xp_pool


func after_each() -> void:
	CampaignManager.restore_save_state(_campaign_before)
	CampaignManager._player_spawns.erase(MAP)
	CampaignManager._recruit_offer = []
	SquadManager._roster_by_id = _roster_before
	SquadManager._path_by_id = _paths_before
	SquadManager.bonus_xp_pool = _pool_before


func _unit(id: String, unit_name: String, level: int, base: Dictionary = {}) -> CharacterData:
	var data := CharacterData.new()
	data.character_id = id
	data.character_name = unit_name
	data.level = level
	for key: String in base:
		data.set(key, base[key])
	return data


## Levels chosen so a level sort has both a clear winner and a tie.
func _squad() -> Array[CharacterData]:
	return [
		_unit("maam", "Ma'am", 11, {"base_strength": 12, "base_skill": 9}),
		_unit("ernesto", "Ernesto", 5, {"base_strength": 8, "base_skill": 11}),
		_unit("max", "Max Stellar", 5, {"base_strength": 10, "base_skill": 7}),
		_unit("elf", "Elf Pirate", 3, {"base_strength": 6, "base_skill": 8}),
	]


func _field(roster: Array[CharacterData], deployed: Array[String], cap: int) -> void:
	SquadManager._roster_by_id = {}
	for character: CharacterData in roster:
		SquadManager._roster_by_id[character.character_id] = character
	CampaignManager.restore_save_state({"mission_paths": [MAP], "current_mission_index": 0,
			"start_level": 5, "deployment_selection": deployed, "deployment_chosen": true})
	CampaignManager._player_spawns[MAP] = cap


func _member(id: String) -> CharacterData:
	return SquadManager.get_character_by_id(id)
