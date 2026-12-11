## Loads character definitions from JSON files and creates CharacterData Resources.
## Usage: CharacterDataLoader.load_character("res://data/characters/spaceman.json")
class_name CharacterDataLoader
extends RefCounted


static func load_character(json_path: String) -> CharacterData:
	var file_content := FileAccess.get_file_as_string(json_path)
	if file_content.is_empty():
		push_error("CharacterDataLoader: Failed to read '%s'" % json_path)
		return null

	var json_result: Variant = JSON.parse_string(file_content)
	if json_result == null or not json_result is Dictionary:
		push_error("CharacterDataLoader: Failed to parse '%s'" % json_path)
		return null

	var character := _parse_character_json(json_result as Dictionary)

	if character == null:
		return null
	# Fall back to deriving character_id from the JSON filename if not declared.
	if character.character_id == "":
		character.character_id = _derive_id_from_path(json_path)
	# Trees are keyed by the JSON's file name, not characterId (elfPirate).
	Learnset.adopt(character, _derive_id_from_path(json_path))
	return character


## Strip directories and extension from a JSON path to produce a fallback character_id.
## "res://data/characters/spaceman.json" -> "spaceman"
static func _derive_id_from_path(json_path: String) -> String:
	var base: String = json_path.get_file()
	if base.ends_with(".json"):
		base = base.substr(0, base.length() - 5)
	return base.to_lower()


static func _parse_character_json(data: Dictionary) -> CharacterData:
	var character := CharacterData.new()

	# Identity
	character.character_id = data.get("characterId", data.get("id", ""))
	character.character_name = data.get("characterName", "Unknown")
	character.primary_type = Enums.string_to_elemental_type(data.get("primaryType", "None"))
	character.secondary_type = Enums.string_to_elemental_type(data.get("secondaryType", "None"))
	character.current_class = _parse_character_class(data.get("currentClass", "Spaceman"))
	# character.specialization = _parse_specialization(data.get("specialization", "None"))
	character.level = int(data.get("level", 0))
	character.tier = int(data.get("tier", 1))

	# Portrait
	character.portrait_path = data.get("portraitPath", "")
	character.lineart_path = data.get("lineartPath", "")
	character.service_record = data.get("serviceRecord", "")
	var atlas_dict: Variant = data.get("lineartAtlases", {})
	if atlas_dict is Dictionary:
		for key: Variant in atlas_dict.keys():
			character.lineart_atlases[str(key)] = str(atlas_dict[key])
	character.lineart_scale = float(data.get("lineartScale", 1.0))
	assert(character.lineart_scale > 0.0, "%s: lineartScale must be above zero" % character.character_name)
	character.lineart_faces_right = str(data.get("lineartFaces", "left")) == "right"

	# Sprite data
	var sprite_data: Dictionary = data.get("sprite", {})
	character.sprite_sheet_path = sprite_data.get("sheetPath", "")
	character.sprite_atlas_path = sprite_data.get("atlasPath", "")
	character.sprite_frame_index = int(sprite_data.get("frameIndex", 0))
	# Optional blob-shadow override; absent → -1 sentinel → measured stance.
	character.shadow_blob_radius = float(sprite_data.get("shadowBlobRadius", -1.0))

	# Animation clips (optional), keyed by vocabulary name — see
	# UnitAnimationResolver's header. Keys lower-cased so JSON casing can't
	# split "Melee" from "melee". A legacy `use_when` block is ignored (the
	# resolver is direction-free) and warned about once per character.
	var animations_data: Variant = data.get("animations", {})
	if animations_data is Dictionary:
		for clip_name: Variant in animations_data.keys():
			var clip_value: Variant = animations_data[clip_name]
			if clip_value is Dictionary:
				var clip: Dictionary = (clip_value as Dictionary).duplicate()
				if clip.has("use_when"):
					push_warning("CharacterDataLoader: %s clip '%s' carries a legacy use_when — ignored (clips are picked by intent now; see UnitAnimationResolver)" % [
							character.character_id, clip_name])
					clip.erase("use_when")
				character.attack_animations[str(clip_name).to_lower()] = clip
	var overrides_data: Variant = data.get("animation_overrides", {})
	if overrides_data is Dictionary:
		for override_key: Variant in overrides_data.keys():
			character.animation_overrides[str(override_key).to_lower()] = str(overrides_data[override_key]).to_lower()

	# Base stats
	var stats: Dictionary = data.get("baseStats", {})
	character.base_max_hp = int(stats.get("maxHP", 20))
	character.base_strength = int(stats.get("strength", 5))
	character.base_special = int(stats.get("special", 5))
	character.base_skill = int(stats.get("skill", 5))
	character.base_agility = int(stats.get("agility", 5))
	character.base_athleticism = int(stats.get("athleticism", 5))
	character.base_defense = int(stats.get("defense", 5))
	character.base_resistance = int(stats.get("resistance", 5))

	# Growth rates
	var growth: Dictionary = data.get("growthRates", {})
	character.growth_rate_hp = int(growth.get("hp", 50))
	character.growth_rate_strength = int(growth.get("strength", 50))
	character.growth_rate_special = int(growth.get("special", 50))
	character.growth_rate_skill = int(growth.get("skill", 50))
	character.growth_rate_agility = int(growth.get("agility", 50))
	character.growth_rate_athleticism = int(growth.get("athleticism", 50))
	character.growth_rate_defense = int(growth.get("defense", 50))
	character.growth_rate_resistance = int(growth.get("resistance", 50))

	# Physical attributes
	var physical: Dictionary = data.get("physicalAttributes", {})
	character.move_distance = int(physical.get("moveDistance", 3))
	character.constitution = int(physical.get("constitution", 5))
	character.carry = int(physical.get("carry", 8))

	# Placeholder pools: what a character knows until its class schedule is all
	# built (Learnset.adopt replaces them then, and does the equipping).
	for move_name: Variant in data.get("basePoolMoves", []):
		character.base_pool_moves.append(str(move_name))
	for passive_name: Variant in data.get("basePoolPassives", []):
		character.base_pool_passives.append(str(passive_name))

	return character


static func _parse_character_class(class_string: String) -> Enums.CharacterClass:
	var upper := class_string.to_upper().replace(" ", "_")
	for key: String in Enums.CharacterClass.keys():
		if key == upper:
			return Enums.CharacterClass[key]
	return Enums.CharacterClass.SPACEMAN


# Commented out pending specialization redesign (free-form ±10% stat picks)
#static func _parse_specialization(spec_string: String) -> Enums.Specialization:
#	var upper := spec_string.to_upper().replace(" ", "_")
#	for key: String in Enums.Specialization.keys():
#		if key == upper:
#			return Enums.Specialization[key]
#	return Enums.Specialization.NONE
