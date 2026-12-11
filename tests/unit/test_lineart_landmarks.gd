## Line-art landmarks: the eyes, chin and floor the art board saves beside
## each line art as <name>.landmarks.json, with the character's height in
## inches from its lineup (tools/art_dashboard/landmarks.js and lineup.js;
## format in tools/art_dashboard/README.md). The board drops a field it can't
## read without a word, so a hand edit or a bad merge is caught here instead.
extends GutTest


const LINEART_DIRECTORY: String = "res://art/lineart_fullres/"
const SUFFIX: String = ".landmarks.json"
const KEYS: Array[String] = ["eyes", "chin", "floor", "top", "facing", "crop_scale", "crop_offset", "height"]
const FACINGS: Array[String] = ["left", "front", "right"]


func test_every_landmarks_file_is_well_formed_and_beside_its_art() -> void:
	var files := Array(DirAccess.get_files_at(LINEART_DIRECTORY)).filter(
			func(file_name: String) -> bool: return file_name.ends_with(SUFFIX))
	if files.is_empty():
		pass_test("no line art has landmarks yet")
		return
	for file_name: String in files:
		var art_path := LINEART_DIRECTORY + file_name.trim_suffix(SUFFIX) + ".png"
		assert_true(FileAccess.file_exists(art_path), "%s sits beside its art, %s" % [file_name, art_path])
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(LINEART_DIRECTORY + file_name))
		if not parsed is Dictionary:
			fail_test("%s isn't a JSON object" % file_name)
			continue
		_assert_landmarks(parsed, file_name)


func _assert_landmarks(landmarks: Dictionary, file_name: String) -> void:
	for key: String in landmarks:
		assert_has(KEYS, key, "%s: '%s' is a landmark field" % [file_name, key])
	for key: String in ["eyes", "chin"]:
		if landmarks.has(key):
			assert_true(_is_point(landmarks[key]), "%s: %s is [x, y], fractions of the art" % [file_name, key])
	for key: String in ["floor", "top"]:
		if landmarks.has(key):
			assert_true(_is_fraction(landmarks[key]), "%s: %s is a fraction of the height" % [file_name, key])
	assert_has(FACINGS, str(landmarks.get("facing", "front")), "%s: facing" % file_name)
	if landmarks.has("crop_scale"):
		assert_gt(float(landmarks.crop_scale), 0.0, "%s: crop_scale" % file_name)
	if landmarks.has("crop_offset"):
		var offset: Variant = landmarks.crop_offset
		assert_true(offset is Array and offset.size() == 2
				and offset.all(func(each: Variant) -> bool: return (each is float or each is int) and absf(each) <= 1.0),
				"%s: crop_offset is [x, y], the dragged square's move in its own side lengths" % file_name)
	if landmarks.has("height"):
		assert_true(landmarks.height is float or landmarks.height is int, "%s: height is a number" % file_name)
		assert_gt(float(landmarks.height), 0.0, "%s: height, in inches" % file_name)
	if _is_point(landmarks.get("eyes")) and _is_point(landmarks.get("chin")):
		assert_gt(float(landmarks.chin[1]), float(landmarks.eyes[1]), "%s: the chin is below the eyes" % file_name)
	if _is_point(landmarks.get("chin")) and _is_fraction(landmarks.get("floor")):
		assert_gt(float(landmarks.floor), float(landmarks.chin[1]), "%s: the floor is below the chin" % file_name)
	if _is_fraction(landmarks.get("top")) and _is_fraction(landmarks.get("floor")):
		assert_gt(float(landmarks.floor), float(landmarks.top), "%s: Height to is above the floor" % file_name)


func _is_fraction(value: Variant) -> bool:
	return (value is float or value is int) and value >= 0 and value <= 1


func _is_point(value: Variant) -> bool:
	return value is Array and value.size() == 2 and _is_fraction(value[0]) and _is_fraction(value[1])
