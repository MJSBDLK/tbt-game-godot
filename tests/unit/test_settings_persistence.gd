## A test run must never write the player's user://settings.cfg: tests switch
## motion and the combat scene off, every save writes every setting, and the
## next real game would load them.
extends GutTest

const PROBE_PATH: String = "user://_settings_persistence_probe.cfg"

var _path_before: String
var _persist_before: bool
var _motion_before: bool


func before_each() -> void:
	_path_before = Settings.settings_path
	_persist_before = Settings.persistence_enabled
	_motion_before = Settings.ui_motion_enabled
	Settings.settings_path = PROBE_PATH
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PROBE_PATH))


func after_each() -> void:
	Settings.settings_path = _path_before
	Settings.persistence_enabled = _persist_before
	Settings.ui_motion_enabled = _motion_before
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PROBE_PATH))


## Holds without .gutconfig.json too: run this file with `-gconfig=` to see it.
func test_a_test_run_starts_off_disk() -> void:
	assert_true(Settings.is_test_run())
	assert_false(_persist_before, "no test or hook has to ask for it")


func test_setters_apply_in_memory_but_do_not_write_while_disabled() -> void:
	Settings.persistence_enabled = false
	Settings.set_ui_motion_enabled(not _motion_before)
	assert_eq(Settings.ui_motion_enabled, not _motion_before, "the value still changes")
	assert_false(FileAccess.file_exists(PROBE_PATH), "nothing reached disk")


func test_setters_write_the_whole_block_when_enabled() -> void:
	Settings.persistence_enabled = true
	Settings.set_ui_motion_enabled(not _motion_before)  # a real change — same-value calls short-circuit
	assert_true(FileAccess.file_exists(PROBE_PATH), "a persisting setter writes the file")
	var config := ConfigFile.new()
	assert_eq(config.load(PROBE_PATH), OK)
	assert_eq(int(config.get_value("visuals", "battle_animations", -1)), int(Settings.battle_animations),
			"every setting is written on any save — which is why the suite must stay disabled")
